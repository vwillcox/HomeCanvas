import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/services/config_service.dart';
import 'package:home_canvas/services/dashboard_service.dart';

/// Saving is counted, not done: the real save writes the kiosk's own config.
class _Config extends ConfigService {
  @override
  Future<void> save() async => notifyListeners();
}

/// The editor's own pages and scripts, sent gzipped to a browser that takes
/// it, and the panel's answers never.
void main() {
  // The pages are read from the app's assets, which needs the binding. It
  // swaps in an HttpClient that answers everything with a 400, and these
  // tests talk to a real server, so the real one is put back.
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late DashboardService dashboard;
  late HttpServer server;
  String? code;

  setUp(() async {
    code = null;
    dashboard = DashboardService(_Config());
    dashboard.signIn.showCode = (c) => code = c;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(dashboard.handle);
  });

  tearDown(() async {
    await server.close(force: true);
    dashboard.dispose();
  });

  /// [path] as the bytes on the wire, asking for [encoding] or for none.
  Future<(HttpClientResponse, List<int>)> raw(
    String path, {
    String method = 'GET',
    String? encoding,
    String? cookie,
    Object? json,
  }) async {
    final client = HttpClient()..autoUncompress = false;
    addTearDown(client.close);
    final request = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:${server.port}$path'),
    );
    request.headers.removeAll(HttpHeaders.acceptEncodingHeader);
    if (encoding != null) {
      request.headers.set(HttpHeaders.acceptEncodingHeader, encoding);
    }
    if (cookie != null) request.headers.set(HttpHeaders.cookieHeader, cookie);
    if (json != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(json));
    }
    final response = await request.close();
    final bytes = await response.fold<List<int>>([], (a, b) => a..addAll(b));
    return (response, bytes);
  }

  test("the editor's pages go gzipped to a browser that takes it", () async {
    for (final (path, file) in [
      ('/', 'editor.html'),
      ('/addons', 'addons.html'),
      ('/i18n.js', 'i18n.js'),
    ]) {
      final page = File('assets/dashboard/$file').readAsStringSync();
      final (zipped, wire) = await raw(path, encoding: 'gzip, deflate, br');
      expect(zipped.statusCode, 200, reason: path);
      expect(zipped.headers.value(HttpHeaders.contentEncodingHeader), 'gzip');
      expect(
        zipped.headers[HttpHeaders.varyHeader]!.join(',').toLowerCase(),
        contains('accept-encoding'),
      );
      expect(wire.length, lessThan(page.length ~/ 2), reason: path);
      expect(utf8.decode(gzip.decode(wire)), page, reason: path);

      // Not asked for, or refused, it is not sent.
      for (final encoding in [null, 'identity', 'gzip;q=0']) {
        final (plain, bytes) = await raw(path, encoding: encoding);
        expect(
          plain.headers.value(HttpHeaders.contentEncodingHeader),
          isNull,
          reason: '$path, $encoding',
        );
        expect(utf8.decode(bytes), page, reason: '$path, $encoding');
      }
    }
  });

  test('what the panel answers is never gzipped', () async {
    // The API's answers hold widgets' passwords: only the pages, which are
    // the same for everybody, are compressed.
    expect((await raw('/api/session/code', method: 'POST')).$1.statusCode, 200);
    final (signed, _) = await raw(
      '/api/session',
      method: 'POST',
      json: {'code': code},
    );
    expect(signed.statusCode, 200);
    final cookie = signed.cookies.map((c) => '${c.name}=${c.value}').join('; ');
    for (final path in ['/api/schema', '/api/dashboard', '/api/strings']) {
      final (response, bytes) = await raw(
        path,
        encoding: 'gzip',
        cookie: cookie,
      );
      expect(response.statusCode, 200, reason: path);
      expect(
        response.headers.value(HttpHeaders.contentEncodingHeader),
        isNull,
        reason: path,
      );
      expect(() => jsonDecode(utf8.decode(bytes)), returnsNormally);
    }
  });
}
