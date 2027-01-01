import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/addons/addon_abilities.dart';
import 'package:home_canvas/config/app_config.dart';
import 'package:home_canvas/services/config_service.dart';
import 'package:home_canvas/services/dashboard_service.dart';
import 'package:home_canvas/services/editor_sign_in.dart';

/// Saving is counted, not done: the real save writes the kiosk's own config.
class _Config extends ConfigService {
  int saves = 0;

  @override
  Future<void> save() async {
    saves++;
    notifyListeners();
  }
}

/// Signing in to the editor's pages with a code from the panel's screen,
/// and the editor's port turning away everything else.
void main() {
  group('a code from the panel', () {
    late _Config config;
    late DateTime now;
    late EditorSignIn signIn;
    String? shown;

    setUp(() {
      config = _Config();
      now = DateTime(2026, 12, 9, 20);
      shown = null;
      signIn = EditorSignIn(config, clock: () => now)
        ..showCode = ((code) => shown = code)
        ..hideCode = (() => shown = null);
    });

    tearDown(() => signIn.dispose());

    String wrongFor(String code) => code == '000000' ? '000001' : '000000';

    test('is six digits on the panel, and signs one browser in', () async {
      expect(signIn.askForCode(), isNull);
      expect(shown, matches(RegExp(r'^\d{6}$')));
      final code = shown!;
      final tried = await signIn.tryCode(code, name: 'Firefox on Linux');
      final token = tried.token!;
      expect(shown, isNull, reason: 'taken off the panel once used');
      expect(signIn.sessionFor(token), isNotNull);
      expect(signIn.count, 1);
      expect(config.saves, 1);
      // A 256-bit token, kept only as its hash.
      expect(base64Url.decode('$token='), hasLength(32));
      final kept = config.config.editorSessions.single;
      expect(kept.hash, EditorSignIn.hashOf(token));
      expect(kept.name, 'Firefox on Linux');
      expect(jsonEncode(config.config.toJson()), isNot(contains(token)));
      // Once only.
      expect((await signIn.tryCode(code, name: 'x')).token, isNull);
    });

    test('may be typed with a space in it', () async {
      signIn.askForCode();
      final code = shown!;
      final spaced = '${code.substring(0, 3)} ${code.substring(3)}';
      expect((await signIn.tryCode(spaced, name: 'x')).token, isNotNull);
    });

    test('runs out after two minutes, and is taken off the panel', () async {
      signIn.askForCode();
      final code = shown!;
      now = now.add(EditorSignIn.codeLife);
      final tried = await signIn.tryCode(code, name: 'x');
      expect(tried.token, isNull);
      expect(tried.triesLeft, 0);
      expect(config.config.editorSessions, isEmpty);
    });

    test('stops working after five wrong tries, the right one too', () async {
      signIn.askForCode();
      final code = shown!;
      for (var left = EditorSignIn.triesPerCode - 1; left >= 0; left--) {
        final tried = await signIn.tryCode(wrongFor(code), name: 'x');
        expect(tried.token, isNull);
        expect(tried.triesLeft, left);
      }
      expect(shown, isNull, reason: 'taken off the panel once used up');
      expect((await signIn.tryCode(code, name: 'x')).token, isNull);
    });

    test('asked for again too soon, is not', () async {
      expect(signIn.askForCode(), isNull);
      final first = shown!;
      expect(signIn.askForCode(), const Duration(seconds: 10));
      now = now.add(const Duration(seconds: 10));
      // The same code again, while it lasts.
      shown = null;
      expect(signIn.askForCode(), isNull);
      expect(shown, first);
      // A code's worth of wrong tries, and the next is twice as far off.
      for (var i = 0; i < EditorSignIn.triesPerCode; i++) {
        await signIn.tryCode(wrongFor(first), name: 'x');
      }
      now = now.add(const Duration(seconds: 10));
      expect(signIn.askForCode(), const Duration(seconds: 10));
      now = now.add(const Duration(seconds: 10));
      expect(signIn.askForCode(), isNull);
    });

    test('is slower to come for each code guessed at, up to an hour', () async {
      for (var round = 0; round < 15; round++) {
        expect(signIn.askForCode(), isNull, reason: 'round $round');
        final code = shown!;
        for (var i = 0; i < EditorSignIn.triesPerCode; i++) {
          await signIn.tryCode(wrongFor(code), name: 'x');
        }
        now = now.add(const Duration(hours: 1));
      }
      // Twice ten seconds for each code used up, but never over an hour.
      signIn.askForCode();
      now = now.add(const Duration(minutes: 59));
      expect(signIn.askForCode(), const Duration(minutes: 1));
      now = now.add(const Duration(minutes: 1));
      expect(signIn.askForCode(), isNull);
      // Getting in starts it again from ten seconds.
      final tried = await signIn.tryCode(shown!, name: 'x');
      expect(tried.token, isNotNull);
      now = now.add(const Duration(seconds: 10));
      expect(signIn.askForCode(), isNull);
    });

    test('a session lasts a year, until it is signed out', () async {
      signIn.askForCode();
      final a = (await signIn.tryCode(shown!, name: 'a')).token!;
      now = now.add(const Duration(seconds: 10));
      signIn.askForCode();
      final b = (await signIn.tryCode(shown!, name: 'b')).token!;
      expect(signIn.sessionFor('nonsense'), isNull);
      expect(signIn.sessionFor(''), isNull);
      expect(signIn.sessionFor(null), isNull);

      await signIn.signOut(a);
      expect(signIn.sessionFor(a), isNull);
      expect(signIn.sessionFor(b), isNotNull);

      now = now.add(EditorSignIn.sessionLife);
      expect(signIn.sessionFor(b), isNull);
      expect(signIn.count, 0);
    });

    test('signing out everywhere signs every browser out', () async {
      final tokens = <String>[];
      for (var i = 0; i < 3; i++) {
        signIn.askForCode();
        tokens.add((await signIn.tryCode(shown!, name: '$i')).token!);
        now = now.add(const Duration(seconds: 10));
      }
      expect(signIn.count, 3);
      await signIn.signOutEverywhere();
      for (final t in tokens) {
        expect(signIn.sessionFor(t), isNull);
      }
      expect(config.config.editorSessions, isEmpty);
    });

    test('sessions are kept across a restart', () async {
      signIn.askForCode();
      final token = (await signIn.tryCode(shown!, name: 'x')).token!;
      final again = _Config()
        ..config.editorSessions.addAll(
          AppConfig.fromJson(config.config.toJson()).editorSessions,
        );
      expect(
        EditorSignIn(again, clock: () => now).sessionFor(token),
        isNotNull,
      );
    });
  });

  test("a sender's token is listed by its last four characters", () {
    const token = 'Kq3vT9xZbW2mLp8RfN4sYh7DcJ6gUe1A';
    final masked = DashboardService.maskToken(token);
    expect(masked, '••••••••Ue1A');
    expect(masked, isNot(contains(token.substring(0, 28))));
    expect(DashboardService.maskToken('short'), '••••••••');
    expect(DashboardService.maskToken(''), '••••••••');
  });

  group("the editor's port", () {
    const pcToken = 'Kq3vT9xZbW2mLp8RfN4sYh7DcJ6gUe1A';
    late _Config config;
    late DashboardService dashboard;
    late HttpServer server;
    final client = HttpClient();
    String? code;

    setUp(() async {
      config = _Config();
      config.config.shareInbox.senderTokens.add(
        SenderToken(name: 'PC', token: pcToken),
      );
      code = null;
      final abilities = AddonAbilities()
        ..start(
          installed: {
            'note_taker': (h) => h.addPages((request, rest) async {
              request.response.write('page "$rest"');
              await request.response.close();
              return true;
            }),
            'taker': (h) => h.addChanges((request, rest) async {
              request.response.write('changed "$rest"');
              await request.response.close();
              return true;
            }),
          },
        );
      dashboard = DashboardService(config)..addonPages = abilities.page;
      dashboard.signIn.showCode = (c) => code = c;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen(dashboard.handle);
    });

    tearDown(() async {
      await server.close(force: true);
      dashboard.dispose();
    });

    Future<(int, String, HttpClientResponse)> ask(
      String path, {
      String method = 'GET',
      String? cookie,
      String? bearer,
      String? origin,
      Object? json,
    }) async {
      final request = await client.openUrl(
        method,
        Uri.parse('http://127.0.0.1:${server.port}$path'),
      );
      if (cookie != null) {
        request.headers.set(
          HttpHeaders.cookieHeader,
          '${EditorSignIn.cookieName}=$cookie',
        );
      }
      if (bearer != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearer');
      }
      if (origin != null) request.headers.set('origin', origin);
      if (json != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(json));
      }
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      return (response.statusCode, body, response);
    }

    /// Signs in as a browser would: a code asked for, read off the panel,
    /// and typed in. The cookie it is given.
    Future<String> signedIn() async {
      expect((await ask('/api/session/code', method: 'POST')).$1, 200);
      final (status, _, response) = await ask(
        '/api/session',
        method: 'POST',
        json: {'code': code},
      );
      expect(status, 200);
      return response.cookies
          .singleWhere((c) => c.name == EditorSignIn.cookieName)
          .value;
    }

    test('tells the editor whether Immich is connected', () async {
      // Immich is optional: without it the editor's photo background says
      // so, in the panel's language, instead of offering photos it can't have.
      final cookie = await signedIn();
      Map<String, dynamic> immich(String body) =>
          (jsonDecode(body) as Map<String, dynamic>)['immich']
              as Map<String, dynamic>;
      var (status, body, _) = await ask('/api/schema', cookie: cookie);
      expect(status, 200);
      expect(immich(body)['connected'], isFalse);
      expect(immich(body)['notConnected'], 'Not connected to Immich');

      config.config.immichUrl = 'https://photos.example.com';
      config.config.apiKey = 'key';
      (status, body, _) = await ask('/api/schema', cookie: cookie);
      expect(immich(body)['connected'], isTrue);
    });

    test('an add-on is changed only from a page here, signed in', () async {
      final cookie = await signedIn();
      final here = 'http://127.0.0.1:${server.port}';
      Future<int> post({String? cookie, String? bearer, String? origin}) async {
        final (status, _, _) = await ask(
          '/addon/taker/x',
          method: 'POST',
          cookie: cookie,
          bearer: bearer,
          origin: origin,
        );
        return status;
      }

      expect(await post(cookie: cookie, origin: here), 200);
      expect(await post(origin: here), 401);
      expect(await post(bearer: pcToken, origin: here), 401);
      expect(await post(cookie: cookie, origin: 'http://evil.example'), 403);
      expect(await post(cookie: cookie, origin: 'null'), 403);
      expect(await post(cookie: cookie), 403, reason: 'no Origin at all');
    });

    test('without signing in, curl gets nothing but the way in', () async {
      for (final (method, path) in [
        ('GET', '/api/senders'),
        ('POST', '/api/senders'),
        ('GET', '/api/dashboard'),
        ('PUT', '/api/dashboard'),
        ('GET', '/api/widgets/build'),
        ('POST', '/api/widgets/code'),
        ('GET', '/api/app'),
        ('POST', '/api/app/update'),
        ('POST', '/api/app/rollback'),
        ('GET', '/api/sessions'),
        ('DELETE', '/api/sessions'),
        ('GET', '/addon/note_taker/'),
        ('GET', '/addon/note_taker/live.json'),
        ('GET', '/addon/note_taker/m/abc.md'),
        ('GET', '/api/nothing-here'),
      ]) {
        final (status, body, _) = await ask(path, method: method);
        expect(status, 401, reason: '$method $path');
        expect(body, isNot(contains(pcToken)));
      }
      final (status, body, _) = await ask('/api/session');
      expect(status, 200);
      expect(jsonDecode(body), {'signedIn': false});
    });

    test('a browser signed in with the code gets in, senders masked', () async {
      final cookie = await signedIn();
      final (status, body, _) = await ask('/api/senders', cookie: cookie);
      expect(status, 200);
      final senders = (jsonDecode(body) as Map)['senders'] as List;
      expect(senders.single['name'], 'PC');
      expect(senders.single['token'], DashboardService.maskToken(pcToken));
      expect(body, isNot(contains(pcToken)));
      final page = await ask('/addon/note_taker/live.json', cookie: cookie);
      expect(page.$1, 200);
      expect(page.$2, 'page "live.json"');
      expect(jsonDecode((await ask('/api/session', cookie: cookie)).$2), {
        'signedIn': true,
      });
      expect(jsonDecode((await ask('/api/sessions', cookie: cookie)).$2), {
        'sessions': 1,
      });
    });

    test('only a new sender is answered with its token whole', () async {
      final cookie = await signedIn();
      final (status, body, _) = await ask(
        '/api/senders',
        method: 'POST',
        cookie: cookie,
        json: {'name': 'Phone'},
      );
      expect(status, 200);
      final made = (jsonDecode(body) as Map)['token'] as String;
      expect(made, hasLength(32));
      expect(
        (await ask('/api/senders', cookie: cookie)).$2,
        isNot(contains(made)),
      );
    });

    test('the cookie is HttpOnly, SameSite=Strict, for a year', () async {
      await ask('/api/session/code', method: 'POST');
      final (_, _, response) = await ask(
        '/api/session',
        method: 'POST',
        json: {'code': code},
      );
      final set = response.headers[HttpHeaders.setCookieHeader]!.single
          .toLowerCase();
      expect(set, contains('httponly'));
      expect(set, contains('samesite=strict'));
      expect(set, contains('path=/'));
      expect(set, contains('max-age=${const Duration(days: 365).inSeconds}'));
      expect(set, isNot(contains('secure')));
    });

    test('a wrong code is refused, and after five it is gone', () async {
      await ask('/api/session/code', method: 'POST');
      final wrong = code == '000000' ? '000001' : '000000';
      for (var i = 1; i < EditorSignIn.triesPerCode; i++) {
        final (status, body, _) = await ask(
          '/api/session',
          method: 'POST',
          json: {'code': wrong},
        );
        expect(status, 401);
        expect(jsonDecode(body), {'triesLeft': EditorSignIn.triesPerCode - i});
      }
      final last = await ask(
        '/api/session',
        method: 'POST',
        json: {'code': wrong},
      );
      expect(last.$1, 410);
      final right = await ask(
        '/api/session',
        method: 'POST',
        json: {'code': code},
      );
      expect(right.$1, 410);
      expect(right.$3.cookies, isEmpty);
      // And another is not to be had straight away.
      expect((await ask('/api/session/code', method: 'POST')).$1, 429);
    });

    test('a cookie never given out, or signed out, gets nothing', () async {
      expect((await ask('/api/senders', cookie: 'made-up')).$1, 401);
      final cookie = await signedIn();
      expect((await ask('/api/senders', cookie: cookie)).$1, 200);
      final (status, _, response) = await ask(
        '/api/session',
        method: 'DELETE',
        cookie: cookie,
      );
      expect(status, 200);
      expect(
        response.cookies.singleWhere((c) => c.name == EditorSignIn.cookieName),
        isA<Cookie>().having((c) => c.maxAge, 'maxAge', 0),
      );
      expect((await ask('/api/senders', cookie: cookie)).$1, 401);
    });

    test('signing out everywhere takes this browser with it', () async {
      final cookie = await signedIn();
      expect(
        (await ask('/api/sessions', method: 'DELETE', cookie: cookie)).$1,
        200,
      );
      expect((await ask('/api/dashboard', cookie: cookie)).$1, 401);
    });

    test(
      "a paired device's token reads add-on pages and nothing else",
      () async {
        final page = await ask('/addon/note_taker/live.json', bearer: pcToken);
        expect(page.$1, 200);
        expect(page.$2, 'page "live.json"');
        expect(
          (await ask('/addon/note_taker/', bearer: 'not-a-token')).$1,
          401,
        );
        for (final (method, path) in [
          ('POST', '/addon/note_taker/'),
          ('GET', '/api/senders'),
          ('GET', '/api/dashboard'),
          ('PUT', '/api/dashboard'),
          ('GET', '/api/sessions'),
        ]) {
          expect(
            (await ask(path, method: method, bearer: pcToken)).$1,
            401,
            reason: '$method $path',
          );
        }
      },
    );

    test('a page elsewhere is refused even by a browser signed in', () async {
      final cookie = await signedIn();
      const evil = 'http://evil.example';
      expect((await ask('/api/senders', cookie: cookie, origin: evil)).$1, 403);
      // Nor can a page elsewhere switch the panel to another version.
      for (final path in ['/api/app/update', '/api/app/rollback']) {
        expect(
          (await ask(
            path,
            method: 'POST',
            cookie: cookie,
            origin: evil,
            json: {'branch': 'main'},
          )).$1,
          403,
          reason: path,
        );
      }
      expect(
        (await ask(
          '/api/dashboard',
          method: 'PUT',
          cookie: cookie,
          origin: evil,
          json: {'widgets': []},
        )).$1,
        403,
      );
      expect(
        (await ask('/api/session/code', method: 'POST', origin: evil)).$1,
        403,
      );
      expect(
        (await ask(
          '/api/session',
          method: 'POST',
          origin: evil,
          json: {'code': '123456'},
        )).$1,
        403,
      );
    });
  });
}
