import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../config/app_config.dart' show EditorSession;
import 'config_service.dart';
import 'panel_link.dart';

/// Signing a browser in to the editor's pages, with a code the panel shows
/// on its own screen.
///
/// The editor answers the whole home network, and what the browser checks
/// — where a page came from, what it is called — stop a web page, not curl
/// or a compromised gadget. Being in front of the panel is what proves you
/// live here: a browser asks, the panel shows six digits for two minutes,
/// and typing them in gets it a cookie for a year. Only the cookie's hash is
/// kept, in config.json, so a restart signs nobody out and a copy of the
/// file signs nobody in.
///
/// Guessing is held back. A code stops working after [triesPerCode] wrong
/// tries, and another can be asked for only so often: ten seconds apart at
/// first, twice as long for each code's worth of wrong tries since anyone
/// last got in, and never more than an hour apart — by which time every
/// code that came up on the panel will have been seen there.
class EditorSignIn {
  /// [clock] is for tests.
  EditorSignIn(this._config, {DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  final ConfigService _config;
  final DateTime Function() _now;

  static const cookieName = 'homecanvas_session';
  static const codeLife = Duration(minutes: 2);
  static const triesPerCode = 5;

  /// How long a browser stays signed in, as long as its cookie lasts.
  static const sessionLife = Duration(days: 365);

  /// The most kept at once; the oldest go first.
  static const _mostSessions = 50;

  static const _firstWait = Duration(seconds: 10);
  static const _longestWait = Duration(hours: 1);

  static final _random = Random.secure();

  /// Puts a code up on the panel's screen. [hideCode] takes it down again,
  /// once it has been used, used up or has run out. Set by the app.
  void Function(String code)? showCode;
  void Function()? hideCode;

  String? _code;
  DateTime _codeUntil = DateTime.fromMillisecondsSinceEpoch(0);
  int _tries = 0;

  /// Wrong codes typed since anyone last got in.
  int _misses = 0;
  DateTime? _asked;
  Timer? _runOut;

  List<EditorSession> get _sessions => _config.config.editorSessions;

  bool get _codeLive => _code != null && _now().isBefore(_codeUntil);

  /// How long from one code being asked for to the next.
  Duration get _gap {
    final gap = _firstWait * (1 << min(_misses ~/ triesPerCode, 10));
    return gap > _longestWait ? _longestWait : gap;
  }

  /// Puts a code up on the panel for a browser to sign in with: the one
  /// already there while it lasts, or a new one. Null once it is up; how
  /// long to wait first when the last was asked for too recently.
  Duration? askForCode() {
    final now = _now();
    final asked = _asked;
    if (asked != null) {
      final wait = asked.add(_gap).difference(now);
      if (wait > Duration.zero) return wait;
    }
    _asked = now;
    if (!_codeLive) {
      _code = _random.nextInt(1000000).toString().padLeft(6, '0');
      _codeUntil = now.add(codeLife);
      _tries = 0;
    }
    _runOut?.cancel();
    _runOut = Timer(_codeUntil.difference(now), _forgetCode);
    showCode?.call(_code!);
    return null;
  }

  /// [code] as typed into a browser called [name]: a new session's token
  /// when it is the code on the panel; otherwise none, and how many more
  /// tries it has — none once it has run out or been used up.
  Future<({String? token, int triesLeft})> tryCode(
    String code, {
    required String name,
  }) async {
    if (!_codeLive) return (token: null, triesLeft: 0);
    if (!PanelLink.sameSecret(_code!, code.replaceAll(RegExp(r'\s'), ''))) {
      _misses++;
      final left = triesPerCode - ++_tries;
      if (left <= 0) _forgetCode();
      return (token: null, triesLeft: max(left, 0));
    }
    _forgetCode();
    _misses = 0;
    final token = base64Url
        .encode([for (var i = 0; i < 32; i++) _random.nextInt(256)])
        .replaceAll('=', '');
    _sessions
      ..removeWhere((s) => !_current(s))
      ..add(
        EditorSession(
          hash: hashOf(token),
          name: name.length > 200 ? name.substring(0, 200) : name,
          created: _now(),
        ),
      );
    if (_sessions.length > _mostSessions) {
      _sessions.removeRange(0, _sessions.length - _mostSessions);
    }
    await _config.save();
    return (token: token, triesLeft: 0);
  }

  void _forgetCode() {
    _runOut?.cancel();
    _runOut = null;
    if (_code == null) return;
    _code = null;
    hideCode?.call();
  }

  /// The session [token] opens — one this panel gave out, not taken back
  /// and not out of date — or null.
  EditorSession? sessionFor(String? token) {
    if (token == null || token.isEmpty) return null;
    final hash = hashOf(token);
    EditorSession? found;
    // Every one compared in full, as the paired devices' tokens are.
    for (final s in _sessions) {
      if (PanelLink.sameSecret(s.hash, hash) && _current(s)) found ??= s;
    }
    return found;
  }

  bool _current(EditorSession s) => _now().difference(s.created) < sessionLife;

  /// Whether [request] comes from a browser signed in.
  bool signedIn(HttpRequest request) => sessionFor(tokenIn(request)) != null;

  /// How many browsers are signed in.
  int get count => _sessions.where(_current).length;

  /// Signs out the browser [token] is the cookie of.
  Future<void> signOut(String? token) async {
    final session = sessionFor(token);
    if (session == null) return;
    _sessions.remove(session);
    await _config.save();
  }

  /// Signs out every browser: each then needs a code from the panel again.
  Future<void> signOutEverywhere() async {
    _sessions.clear();
    await _config.save();
  }

  /// The session cookie [request] carries, or null. Read from the header
  /// rather than [HttpRequest.cookies], which throws at one it cannot parse.
  static String? tokenIn(HttpRequest request) {
    for (final header
        in request.headers[HttpHeaders.cookieHeader] ?? const <String>[]) {
      for (final pair in header.split(';')) {
        final at = pair.indexOf('=');
        if (at > 0 && pair.substring(0, at).trim() == cookieName) {
          return pair.substring(at + 1).trim();
        }
      }
    }
    return null;
  }

  /// The cookie that carries [token]; an empty one signs the browser out.
  /// Not Secure, since the panel is plain http on the home network; never
  /// sent by a page elsewhere, nor read by script.
  static Cookie cookie(String token) => Cookie(cookieName, token)
    ..path = '/'
    ..httpOnly = true
    ..sameSite = SameSite.strict
    ..maxAge = token.isEmpty ? 0 : sessionLife.inSeconds;

  static String hashOf(String token) =>
      sha256.convert(utf8.encode(token)).toString();

  void dispose() => _runOut?.cancel();
}
