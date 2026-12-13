import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homecanvas_link/homecanvas_link.dart' as link;

import '../config/app_config.dart' show SenderToken, ShareInboxSettings;
import 'config_service.dart';
import 'link_outbox.dart';

/// What answers a request from a paired device: given the request, and the
/// name the device was paired as. It closes the response.
typedef LinkRoute = Future<void> Function(HttpRequest request, String device);

/// The panel's port for what is paired with it: the phone app, a computer's
/// helper, StreamerDeck.
///
/// A device is paired by name with a token of its own (Settings → Sharing →
/// Paired devices), sends it as a bearer token, and nothing is answered
/// without one. What a request does is up to whoever has a [route] for it;
/// collecting what has been sent to a device is the channel's own.
///
/// The port is open only while something [use]s it: with nothing that talks
/// to devices, the panel listens to nobody. Whatever makes it reachable from
/// outside the house — port forwarding, a reverse proxy — is the
/// household's own concern; this only binds a local port.
///
/// The settings are still kept as the Share Inbox's — `listenPort` and
/// `senderTokens` — which is what every panel before 2.1 wrote.
class PanelLink {
  PanelLink(this._config, {required this.outbox}) {
    outbox.onUse = use;
    route('GET', link.outboxPath, _collect);
  }

  final ConfigService _config;

  /// Links and commands waiting for devices to collect them.
  final LinkOutbox outbox;

  /// The longest a device's request for links is held open with nothing to
  /// send; each device asks for its own, up to this. The phone app asks for
  /// all of it — every answer wakes the phone, and once in five minutes
  /// sips its battery where once in 50 seconds did not — and drops to
  /// [proxyWait] if a reverse proxy cuts it short. The computer receiver
  /// asks for [proxyWait].
  static const outboxWait = Duration(minutes: 5);

  /// Under the minute a reverse proxy usually lets a request sit idle.
  static const proxyWait = Duration(seconds: 50);

  ShareInboxSettings get _settings => _config.config.shareInbox;

  final _routes = <(String, String), LinkRoute>{};
  final _users = <String>{};
  HttpServer? _server;
  bool _started = false;
  Future<void> _listening = Future.value();

  /// Whether anything talks to paired devices.
  bool get inUse => _users.isNotEmpty;

  /// The port it is listening on, or null while it is not.
  int? get port => _server?.port;

  /// Says that [who] talks to paired devices: the panel listens from then
  /// on.
  void use(String who) {
    if (_users.add(who)) unawaited(_listen());
  }

  /// Answers [method] [path] with [answer] for a paired device; null stops.
  void route(String method, String path, LinkRoute? answer) {
    if (answer == null) {
      _routes.remove((method, path));
    } else {
      _routes[(method, path)] = answer;
    }
  }

  /// Opens the port if anything uses it, and from now on as soon as
  /// anything does.
  Future<void> start() {
    _started = true;
    return _listen();
  }

  /// Call after Settings saves a change: rebinds if the port changed.
  Future<void> refreshFromSettings() => _listen();

  /// One bind at a time, however often it is asked for.
  Future<void> _listen() => _listening = _listening.then((_) => _bind());

  Future<void> _bind() async {
    if (!_started || !inUse) return;
    final wanted = _settings.listenPort;
    if (_server?.port == wanted) return;
    try {
      await _server?.close(force: true);
      _server = null;
      final server = await HttpServer.bind(InternetAddress.anyIPv4, wanted);
      _server = server;
      server.listen(
        handle,
        onError: (e) => debugPrint('PanelLink server error: $e'),
      );
      debugPrint('PanelLink listening on :$wanted');
    } catch (e) {
      debugPrint('PanelLink failed to bind :$wanted: $e');
    }
  }

  /// Stops listening, for a test that started it.
  @visibleForTesting
  Future<void> close() async {
    await _listening;
    await _server?.close(force: true);
    _server = null;
  }

  /// One request, as the port handles it; public for tests with a server of
  /// their own.
  Future<void> handle(HttpRequest request) async {
    final answer = _routes[(request.method, request.uri.path)];
    final device = answer == null ? null : deviceFor(request);
    try {
      if (answer == null || device == null) {
        request.response.statusCode = answer == null
            ? HttpStatus.notFound
            : HttpStatus.unauthorized;
        await request.response.close();
        return;
      }
      await answer(request, device);
    } catch (e) {
      debugPrint('PanelLink: ${request.method} ${request.uri.path}: $e');
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {}
    }
  }

  /// The name behind the bearer token, or null when it matches nobody.
  String? deviceFor(HttpRequest request) =>
      senderFor(request, _settings.senderTokens);

  /// Which of [senders] [request]'s bearer token is, by name, or null when
  /// it is none of them. The editor's port asks too, for add-ons' pages.
  static String? senderFor(HttpRequest request, Iterable<SenderToken> senders) {
    final auth = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (!auth.startsWith('Bearer ')) return null;
    final token = auth.substring(7);
    String? found;
    // Every token compared in full, whichever matches: how long a refusal
    // takes then says nothing about how close a guess came — this port is
    // meant to be reachable from outside the house.
    for (final t in senders) {
      if (sameSecret(t.token, token)) found ??= t.name;
    }
    return found;
  }

  /// [a] == [b], in a time that depends on their lengths alone. The
  /// editor's sign-in compares its codes and sessions with it too.
  static bool sameSecret(String a, String b) {
    final x = utf8.encode(a), y = utf8.encode(b);
    var diff = x.length ^ y.length;
    for (var i = 0; i < x.length; i++) {
      diff |= x[i] ^ (i < y.length ? y[i] : 0);
    }
    return diff == 0;
  }

  /// A device collecting what has been sent to it: see [LinkOutbox].
  ///
  /// Its headers are in `package:homecanvas_link`. `?after=` is the newest
  /// id it has handled, `?wait=` how many seconds it will wait for
  /// something, up to [outboxWait].
  Future<void> _collect(HttpRequest request, String device) async {
    List<int>? key;
    try {
      key = base64Decode(request.headers.value(link.deviceKeyHeader) ?? '');
    } on FormatException {
      key = null;
    }
    if (key == null || key.length != 32) {
      request.response
        ..statusCode = HttpStatus.badRequest
        ..write('X-Device-Key must be a base64 X25519 public key.');
      await request.response.close();
      return;
    }
    final kind = request.headers.value(link.deviceKindHeader) == 'computer'
        ? 'computer'
        : 'phone';
    var name = '';
    try {
      name = Uri.decodeComponent(
        request.headers.value(link.deviceNameHeader) ?? '',
      ).trim();
    } on ArgumentError {
      name = '';
    }
    if (name.isEmpty) name = kind == 'computer' ? 'Computer' : 'Phone';
    if (name.length > 60) name = name.substring(0, 60);
    final q = request.uri.queryParameters;
    final poll = await outbox.poll(
      sender: device,
      publicKey: key,
      name: name,
      kind: kind,
      after: int.tryParse(q['after'] ?? '') ?? 0,
      // Where it is, and what it wakes on, for switching a computer on —
      // see ComputerPower.
      address: request.connectionInfo?.remoteAddress,
      wakeMac: request.headers.value(link.deviceWakeHeader),
      can: {
        for (final c
            in (request.headers.value(link.deviceCanHeader) ?? '').split(','))
          if (c.trim() case final c when c.isNotEmpty) c,
      },
      wait: Duration(
        seconds: (int.tryParse(q['wait'] ?? '') ?? 0).clamp(
          0,
          outboxWait.inSeconds,
        ),
      ),
    );
    request.response
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(poll.toJson()));
    await request.response.close();
  }
}
