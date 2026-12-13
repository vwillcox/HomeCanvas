import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/dashboard/dashboard_model.dart';
import 'package:home_canvas/services/hue_relay.dart';

void main() {
  test('every /api path the editor answers is kept from the Hue relay', () {
    // A path added to the editor but not to the relay's list works on the
    // editor's own port and goes to Hue on port 80 — which is how the
    // language picker once came up empty.
    final served = {
      for (final m
          in RegExp(r"(?:path == |startsWith\()'(/api/[\w.\-]+)").allMatches(
            File('lib/services/dashboard_service.dart').readAsStringSync(),
          ))
        m[1]!,
    };
    expect(served, containsAll(['/api/strings', '/api/session']));
    for (final path in served) {
      expect(HueRelay.handles(path), isFalse, reason: path);
    }
  });

  test('Alexa\'s Hue requests go on; the editor\'s own stay', () {
    for (final hue in [
      '/description.xml',
      '/api',
      '/api/',
      '/api/1f2e3d4c5b6a79880f1e2d3c4b5a6978/lights',
      '/api/1f2e3d4c5b6a79880f1e2d3c4b5a6978/lights/7/state',
      '/api/someone/config',
    ]) {
      expect(HueRelay.handles(hue), isTrue, reason: hue);
    }
    for (final own in [
      '/',
      '/notes',
      '/api/schema',
      '/api/lists',
      '/api/dashboard',
      '/api/volume',
      '/api/sounds/file',
      '/api/background.jpg',
      '/youtube',
      '/api/youtube',
      '/floatplane',
      '/api/floatplane',
      '/nebula',
      '/api/nebula',
      '/api/session',
      '/api/session/code',
      '/api/sessions',
      '/fonts/Inter.ttf',
    ]) {
      expect(HueRelay.handles(own), isFalse, reason: own);
    }
  });

  test('a request and its answer are passed through whole', () async {
    final hue = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    hue.listen((r) async {
      final body = await utf8.decoder.bind(r).join();
      r.response
        ..statusCode = 201
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'method': r.method,
            'path': r.uri.path,
            'query': r.uri.query,
            'body': body,
          }),
        );
      await r.response.close();
    });
    final relay = HueRelay(Uri.parse('http://127.0.0.1:${hue.port}'));
    final front = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    front.listen(relay.forward);

    final client = HttpClient();
    final req = await client.put(
      '127.0.0.1',
      front.port,
      '/api/abc/lights/1/state?x=1',
    );
    req.write('{"on":true}');
    final res = await req.close();
    final got = jsonDecode(await utf8.decoder.bind(res).join());
    expect(res.statusCode, 201);
    expect(got, {
      'method': 'PUT',
      'path': '/api/abc/lights/1/state',
      'query': 'x=1',
      'body': '{"on":true}',
    });

    client.close(force: true);
    await front.close(force: true);
    await hue.close(force: true);
  });

  test('nobody there is a bad gateway, not a hang', () async {
    // A port nothing is listening on.
    final gone = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = gone.port;
    await gone.close(force: true);
    final front = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    front.listen(HueRelay(Uri.parse('http://127.0.0.1:$port')).forward);
    final client = HttpClient();
    final res = await (await client.get(
      '127.0.0.1',
      front.port,
      '/api',
    )).close();
    expect(res.statusCode, HttpStatus.badGateway);
    client.close(force: true);
    await front.close(force: true);
  });

  test('port 80 by default with nothing to relay; both kept once set', () {
    final s = DashboardSettings.fromJson({});
    expect(s.webPort, 80);
    expect(s.hueRelay, '');
    final back = DashboardSettings.fromJson(
      (DashboardSettings.fromJson({})
            ..webPort = 0
            ..hueRelay = 'http://10.0.0.2:8300')
          .toJson(),
    );
    expect(back.webPort, 0);
    expect(back.hueRelay, 'http://10.0.0.2:8300');
  });
}
