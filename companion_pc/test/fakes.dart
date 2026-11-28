import 'dart:convert';
import 'dart:io';

import 'package:homecanvas_link/homecanvas_link.dart';
import 'package:homecanvas_links/desktop.dart';
import 'package:homecanvas_links/store.dart';

/// Refuses to run anything: no test switches this computer off.
Future<ProcessResult> _never(
  String program,
  List<String> arguments, {
  Map<String, String>? environment,
  Duration? within,
}) => throw StateError('a test tried to run $program');

/// A desktop that only notes what it was asked.
class FakeDesktop extends Desktop {
  FakeDesktop()
    : super(
        run: _never,
        start: (program, arguments) =>
            throw StateError('a test tried to start $program'),
      );

  final did = <String>[];

  /// Whether "Keep it on" is pressed.
  bool keep = false;
  String? mac = 'aa:bb:cc:dd:ee:ff';
  Future<void> Function()? onPower;
  Future<void> Function()? onAsk;

  @override
  Future<void> openUrl(String url) async => did.add('open $url');

  @override
  Future<void> notify(String title, String body) async =>
      did.add('notify $title | $body');

  @override
  Future<bool> askToKeepOn(String title, String body, Duration time) async {
    did.add('ask $title');
    await onAsk?.call();
    return keep;
  }

  @override
  Future<void> shutDown() async {
    await onPower?.call();
    did.add('shut down');
  }

  @override
  Future<void> sleep() async {
    await onPower?.call();
    did.add('sleep');
  }

  @override
  Future<String?> wakeAddress() async => mac;

  @override
  Future<String> install(String program) async => 'installed';

  @override
  Future<String> uninstall() async => 'removed';
}

/// Enough of the panel for the helper to collect from.
class FakePanel {
  FakePanel._(this._server);

  static Future<FakePanel> start() async {
    final panel = FakePanel._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    panel._server.listen(panel._answer);
    return panel;
  }

  final HttpServer _server;
  final token = 'right';
  final waiting = <Map<String, Object?>>[];
  final asked = <Map<String, String>>[];
  var _id = 0;

  String get address => '127.0.0.1:${_server.port}';

  List<int>? _key;

  /// [body] sealed for the computer that last asked — or for [key].
  Future<void> send(Map<String, Object?> body, {List<int>? key}) async {
    waiting.add({
      'id': ++_id,
      'sealed': await seal(
        publicKey: key ?? _key!,
        plaintext: utf8.encode(jsonEncode(body)),
      ),
    });
  }

  Future<void> close() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final headers = <String, String>{};
    request.headers.forEach((name, values) => headers[name] = values.first);
    asked.add({...headers, 'path': '${request.uri}'});
    if (headers['authorization'] != 'Bearer $token') {
      request.response.statusCode = HttpStatus.unauthorized;
      await request.response.close();
      return;
    }
    _key = base64Decode(headers['x-device-key']!);
    final after = int.parse(request.uri.queryParameters['after']!);
    request.response
      ..headers.contentType = ContentType.json
      ..write(
        jsonEncode({
          'kid': keyId(_key!),
          'items': [
            for (final i in waiting)
              if ((i['id']! as int) > after) i,
          ],
        }),
      );
    await request.response.close();
  }
}

/// A store in a folder of its own, noting the permissions it asked for.
Future<(Store, List<String>)> tempStore() async {
  final dir = await Directory.systemTemp.createTemp('hc-links');
  final modes = <String>[];
  final store = Store(
    Directory('${dir.path}/homecanvas-links'),
    chmod: (mode, path) async =>
        modes.add('$mode ${path.substring(dir.path.length)}'),
  );
  return (store, modes);
}
