import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:homecanvas_link/homecanvas_link.dart';

import 'desktop.dart';
import 'store.dart';

/// How long the panel is asked to hold a request with nothing to send:
/// under the minute a reverse proxy usually lets one sit idle. The panel
/// would hold one for up to five minutes, which the phone app uses to save
/// its battery; a computer has none to save, and the panel tells it is on by
/// its asking.
const holdFor = Duration(seconds: 50);

/// A "switch off" older than this when it arrives is not done: it waited in
/// the panel's outbox while this computer was off, and the asking is over.
const powerFresh = Duration(seconds: 120);

/// How long the notice is up before switching off, with a way to stop it.
const powerNotice = Duration(seconds: 30);

/// The panel answered, and said no.
class PanelRefused implements Exception {
  PanelRefused(this.status, this.said);

  final int status;
  final String said;

  @override
  String toString() => status == HttpStatus.unauthorized
      ? 'The panel turned the token down: was this computer removed?'
      : 'The panel answered $status: $said';
}

/// Asks the panel for what it has for this computer, and does it.
///
/// The panel cannot reach a computer, so this asks it: a request held open,
/// answered the moment something is sent, then asked again. Everything is
/// sealed to this computer's own key — see `package:homecanvas_link`.
class Collector {
  Collector({
    required this.store,
    required this.desktop,
    void Function(String message)? log,
    this.notice = powerNotice,
    DateTime Function()? now,
    Future<void> Function(Duration)? pause,
  }) : log = log ?? stdout.writeln,
       _now = now ?? DateTime.now,
       _pause = pause ?? Future<void>.delayed;

  final Store store;
  final Desktop desktop;
  final void Function(String message) log;
  final Duration notice;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _pause;

  String? _wake;
  DateTime? _wakeAt;

  /// Collects until stopped — or, with [once], what is waiting. The exit
  /// code: 1 when it is not set up, or [once] could not collect.
  Future<int> run({bool once = false}) async {
    final config = await store.config();
    if (config == null) {
      log(
        'Not set up. Run: homecanvas-links setup ADDRESS TOKEN\n'
        "(the panel's address and a token from its Settings → Sharing)",
      );
      return 1;
    }
    final key = await store.deviceKey();
    log(
      'Collecting links from ${config.address} — this computer\'s key is '
      '${await store.deviceKeyId()}, as the panel\'s Settings → Sharing '
      'should show it.',
    );
    var after = await store.after();
    var retry = const Duration(seconds: 2);
    while (true) {
      final List<Object?> items;
      try {
        items = await collect(
          config,
          key,
          after: after,
          hold: once ? Duration.zero : holdFor,
        );
        retry = const Duration(seconds: 2);
      } catch (e) {
        log(e is PanelRefused ? '$e' : 'Could not reach the panel: $e');
        if (once) return 1;
        final refused =
            e is PanelRefused && e.status == HttpStatus.unauthorized;
        await _pause(refused ? const Duration(minutes: 5) : retry);
        retry = Duration(seconds: min(retry.inSeconds * 2, 60));
        continue;
      }

      final things = <Map<String, dynamic>>[];
      for (final item in items) {
        if (item is! Map<String, dynamic>) continue;
        try {
          final plain = await open(key, item['sealed'] as Map<String, dynamic>);
          things.add(jsonDecode(utf8.decode(plain)) as Map<String, dynamic>);
        } catch (e) {
          // One bad one must not stop the rest.
          log('Could not open something sent: $e');
        }
        final id = item['id'];
        if (id is int) after = max(after, id);
      }
      // Written before anything is done with them: a "switch off" must not
      // be collected again after the computer comes back.
      if (items.isNotEmpty) await store.saveAfter(after);
      for (final thing in things) {
        try {
          await handle(thing);
        } catch (e) {
          log('Could not act on it: $e');
        }
      }
      if (once) return 0;
    }
  }

  /// Asks once: what is waiting after [after], sealed, oldest first. The
  /// panel holds the request for up to [hold] while there is nothing.
  Future<List<Object?>> collect(
    Config config,
    SimpleKeyPair key, {
    required int after,
    required Duration hold,
  }) async {
    final publicKey = (await key.extractPublicKey()).bytes;
    final wake = await _wakeAddress();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    Future<List<Object?>> ask() async {
      final request = await client.getUrl(
        Uri.parse(
          '${config.address}$outboxPath?after=$after&wait=${hold.inSeconds}',
        ),
      );
      request.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer ${config.token}')
        ..set(deviceKeyHeader, base64Encode(publicKey))
        ..set(
          deviceNameHeader,
          Uri.encodeComponent(config.name ?? Platform.localHostname),
        )
        ..set(deviceKindHeader, 'computer')
        ..set(deviceCanHeader, '$canShutDown,$canSleep');
      // For switching it on from the panel.
      if (wake != null) request.headers.set(deviceWakeHeader, wake);
      final response = await request.close();
      final body = await utf8.decodeStream(response);
      if (response.statusCode != HttpStatus.ok) {
        throw PanelRefused(
          response.statusCode,
          body.substring(0, min(body.length, 200)),
        );
      }
      final answer = jsonDecode(body);
      final items = answer is Map ? answer['items'] : null;
      return items is List ? items : const [];
    }

    try {
      // A connection a sleeping computer left behind can otherwise wait
      // for ever.
      return await ask().timeout(hold + const Duration(seconds: 20));
    } finally {
      client.close(force: true);
    }
  }

  /// Looked up every few minutes: on Windows it takes a while.
  Future<String?> _wakeAddress() async {
    final at = _wakeAt;
    if (at != null && _now().difference(at) < const Duration(minutes: 10)) {
      return _wake;
    }
    try {
      _wake = await desktop.wakeAddress();
    } catch (e) {
      log('Could not find the address this wakes on: $e');
      _wake = null;
    }
    _wakeAt = _now();
    return _wake;
  }

  /// One thing from the panel: a link to open, or a command.
  Future<void> handle(Map<String, dynamic> thing) async {
    if (!thing.containsKey('do')) return _show(thing);
    if (thing['do'] == 'power' && thing['state'] == 'off') {
      return _switchOff(thing);
    }
    log('Not something this does: ${thing['do']} ${thing['state'] ?? ''}');
  }

  /// Opens a web page and says where it came from. Nothing but a web page:
  /// a link that is anything else is not opened, whoever sealed it.
  Future<void> _show(Map<String, dynamic> link) async {
    final url = '${link['url'] ?? ''}';
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      log('Not opening "$url": not a web page');
      return;
    }
    log('Opening $uri');
    await desktop.openUrl('$uri');
    var title = '${link['title'] ?? url}';
    if (title.length > 200) title = '${title.substring(0, 199)}…';
    try {
      await desktop.notify(
        'From the panel · ${link['from'] ?? uri.host}',
        title,
      );
    } catch (_) {
      // The page is open; the notice is only to say why.
    }
  }

  /// When the panel asked for the last notice put up, by its clock.
  DateTime? _asked;

  /// Switches this computer off, or to sleep, as the panel asked — after a
  /// notice with a button to keep it on. Asked too long ago, it is not done.
  Future<void> _switchOff(Map<String, dynamic> command) async {
    final at = DateTime.tryParse('${command['at']}');
    if (at == null) {
      log('Not switching off: the asking has no time on it');
      return;
    }
    final age = _now().difference(at);
    if (age > powerFresh) {
      log('Not switching off: asked ${age.inSeconds} seconds ago');
      return;
    }
    // Pressed twice, or said as well as pressed: the first one's notice was
    // the answer to both. Done after it, this would undo "Keep it on", or put
    // a computer just woken back to sleep.
    final last = _asked;
    if (last != null && !at.isAfter(last.add(notice))) {
      log('Not switching off: asked again while the last notice was up');
      return;
    }
    // How, as chosen on the panel for this computer. A panel from before
    // 2.1 does not say, and means shut down.
    final how = command['how'] ?? 'shutdown';
    if (how != 'shutdown' && how != 'sleep') {
      log('Not switching off: "$how" is not a way this knows');
      return;
    }
    final sleeping = how == 'sleep';
    _asked = at;
    log(
      'The panel asked this computer to ${sleeping ? 'sleep' : 'switch off'}',
    );
    final waited = Stopwatch()..start();
    var kept = false;
    try {
      kept = await desktop.askToKeepOn(
        '${sleeping ? 'Going to sleep' : 'Switching off'} in '
            '${notice.inSeconds} seconds',
        'Asked for on the HomeCanvas panel.',
        notice,
      );
    } catch (e) {
      log('Could not show the notice: $e');
    }
    if (kept) {
      log('Kept on: the notice\'s button was pressed');
      return;
    }
    // Closed early is not "keep it on": the rest of the time still.
    final left = notice - waited.elapsed;
    if (left > Duration.zero) await _pause(left);
    // Looked at again: one put to sleep during the notice must not act on it
    // hours later, as it wakes.
    if (_now().difference(at) > powerFresh + notice) {
      log('Not switching off: this computer slept before the notice was up');
      return;
    }
    log(sleeping ? 'Going to sleep' : 'Switching off');
    await (sleeping ? desktop.sleep() : desktop.shutDown());
  }
}
