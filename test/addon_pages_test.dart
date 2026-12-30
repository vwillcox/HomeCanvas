import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/addons/addon_abilities.dart';

/// An add-on's own pages on the panel's web address, under `/addon/<id>/`.
void main() {
  late HttpServer server;
  late AddonAbilities abilities;
  final client = HttpClient();

  setUp(() async {
    abilities = AddonAbilities()
      ..start(
        installed: {
          'note_taker': (h) => h.addPages((request, rest) async {
            if (rest == 'missing') return false;
            request.response.write('page "$rest"');
            await request.response.close();
            return true;
          }),
          'broken': (h) => h.addPages((_, _) async => throw StateError('x')),
          'quiet': (h) {},
          'taker': (h) => h
            ..addPages((request, rest) async {
              await request.response.close();
              return true;
            })
            ..addChanges((request, rest) async {
              request.response.write('changed "$rest"');
              await request.response.close();
              return true;
            }),
        },
      );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (!await abilities.page(request)) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      }
    });
  });

  tearDown(() => server.close(force: true));

  Future<(int, String)> ask(String path, {String method = 'GET'}) async {
    final request = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:${server.port}$path'),
    );
    final response = await request.close();
    return (response.statusCode, await response.transform(utf8.decoder).join());
  }

  test('each add-on answers under its own name, with the rest of the path',
      () async {
    expect(await ask('/addon/note_taker/'), (200, 'page ""'));
    expect(await ask('/addon/note_taker'), (200, 'page ""'));
    expect(await ask('/addon/note_taker/m/abc'), (200, 'page "m/abc"'));
  });

  test('what an add-on has not got, or one with no pages, is not found',
      () async {
    expect((await ask('/addon/note_taker/missing')).$1, 404);
    expect((await ask('/addon/quiet/')).$1, 404);
    expect((await ask('/addon/nobody/')).$1, 404);
    expect((await ask('/addon/')).$1, 404);
    expect((await ask('/addons')).$1, 404);
  });

  test('pages are for reading: nothing but GET and HEAD reaches them',
      () async {
    expect((await ask('/addon/note_taker/', method: 'POST')).$1, 405);
    expect((await ask('/addon/note_taker/', method: 'DELETE')).$1, 405);
    expect((await ask('/addon/note_taker/', method: 'HEAD')).$1, 200);
  });

  test('a change reaches only an add-on that takes them, as a POST', () async {
    expect(
      await ask('/addon/taker/thing', method: 'POST'),
      (200, 'changed "thing"'),
    );
    expect((await ask('/addon/taker/thing', method: 'PUT')).$1, 405);
    expect((await ask('/addon/taker/thing', method: 'DELETE')).$1, 405);
    expect((await ask('/addon/quiet/thing', method: 'POST')).$1, 404);
  });

  test('one that throws is answered for it', () async {
    expect((await ask('/addon/broken/')).$1, 500);
  });

  test('where the pages are follows the web address', () {
    String? web;
    abilities.webAddress = () => web;
    expect(abilities.pagesAddress('note_taker'), isNull);
    web = 'http://192.0.2.10';
    expect(abilities.pagesAddress('note_taker'),
        'http://192.0.2.10/addon/note_taker/');
  });
}
