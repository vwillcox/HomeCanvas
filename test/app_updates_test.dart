import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/services/app_updates.dart';
import 'package:home_canvas/services/code_widgets.dart';

/// Which version of HomeCanvas the panel runs, and switching it: to the
/// newest stable one, to a testing branch, or back.
void main() {
  final a = 'a' * 40, b = 'b' * 40, c = 'c' * 40, d = 'd' * 40, e = 'e' * 40;

  late Directory dir;
  late List<List<String>> started;
  late Map<String, ({int code, String out})> git;
  late List<String> asked;
  late Map<String, String> pubspecs;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('app_updates_test');
    started = [];
    asked = [];
    pubspecs = {'main': 'name: home_canvas\nversion: 2.1.1+14\n'};
    // A panel the installer set up: on main, nothing of its own.
    git = {
      'rev-parse HEAD': (code: 0, out: a),
      'symbolic-ref --short -q HEAD': (code: 0, out: 'main'),
      'remote get-url origin': (
        code: 0,
        out: 'https://github.com/someone/HomeCanvas.git',
      ),
      'diff --name-only HEAD': (code: 0, out: ''),
      'rev-list -n 1 HEAD --not --remotes': (code: 0, out: ''),
      'ls-remote --heads origin': (
        code: 0,
        out: [
          '$a\trefs/heads/main',
          '$b\trefs/heads/try-sound',
          '$c\trefs/heads/weblate-homecanvas-app',
          '$d\trefs/heads/addons-updates-first',
        ].join('\n'),
      ),
    };
  });

  tearDown(() => dir.deleteSync(recursive: true));

  AppUpdates updates({
    String? root = '/home/pi/homecanvas',
    String appVersion = '2.1.1',
  }) => AppUpdates(
    appVersion: appVersion,
    code: CodeWidgets(
      root: root,
      sources: '${dir.path}/src',
      state: '${dir.path}/state',
      run: (command) async {
        started.add(command);
        return true;
      },
    ),
    // Trimmed, as the real one trims what git prints: a status line that
    // starts with a space loses it, which once cost a file name its first
    // letter and a panel its updates.
    git: (args) async {
      final r = git[args.join(' ')] ?? (code: 1, out: '');
      return (code: r.code, out: r.out.trim());
    },
    fetch: (url, most) async {
      asked.add(url);
      final branch = RegExp(
        r'^https://raw\.githubusercontent\.com/[^/]+/[^/]+/(.+)/pubspec\.yaml$',
      ).firstMatch(url)?.group(1);
      final text = pubspecs[Uri.decodeFull(branch ?? '')];
      if (text == null) throw const HttpException('404');
      return utf8.encode(text);
    },
  );

  void noteRollback(Map<String, dynamic> j) {
    Directory('${dir.path}/state').createSync(recursive: true);
    File('${dir.path}/state/rollback.json').writeAsStringSync(jsonEncode(j));
  }

  group('what the page is told', () {
    test(
      'on the newest of main: nothing to do, and the testing branches',
      () async {
        final s = await updates().status();
        expect(s['version'], '2.1.1');
        expect(s['branch'], 'main');
        expect(s['testing'], isFalse);
        expect(s['canSwitch'], isTrue);
        expect(s['update'], isFalse);
        expect(s['latest'], '2.1.1');
        // Weblate's branch carries translations, not a version to run.
        expect(
          [for (final x in s['branches'] as List) x['name']],
          ['addons-updates-first', 'try-sound'],
        );
        expect(s['rollback'], isNull);
        // Read from where this copy came from.
        expect(
          asked.single,
          startsWith(
            'https://raw.githubusercontent.com/someone/HomeCanvas/main/',
          ),
        );
      },
    );

    test('main moving on is an update only once its version does', () async {
      git['ls-remote --heads origin'] = (code: 0, out: '$e\trefs/heads/main');
      expect((await updates().status())['update'], isFalse);

      pubspecs['main'] = 'version: 2.2.0+15\n';
      final s = await updates().status();
      expect(s['update'], isTrue);
      expect(s['latest'], '2.2.0');
    });

    test(
      'on a testing branch: any new commit is an update, and it says it is testing',
      () async {
        git['symbolic-ref --short -q HEAD'] = (code: 0, out: 'try-sound');
        git['rev-parse HEAD'] = (code: 0, out: b);
        pubspecs['try-sound'] = 'version: 2.2.0+15\n';
        var s = await updates().status();
        expect(s['testing'], isTrue);
        expect(s['update'], isFalse);
        expect(s['newest'], '2.2.0');
        expect(s['gone'], isFalse);

        git['rev-parse HEAD'] = (code: 0, out: e);
        s = await updates().status();
        expect(s['update'], isTrue);
      },
    );

    test(
      'a test build the stable version has caught up with is offered it',
      () async {
        git['symbolic-ref --short -q HEAD'] = (code: 0, out: 'try-sound');
        git['rev-parse HEAD'] = (code: 0, out: b);
        pubspecs['try-sound'] = 'version: 2.1.2-b+16\n';
        Future<Map<String, dynamic>> on(String version) =>
            updates(appVersion: version).status();

        // Main still behind the test build: nothing to offer.
        var s = await on('2.1.2-b');
        expect(s['testing'], isTrue);
        expect(s['stableNewer'], isFalse);

        // 2.1.2 itself out.
        pubspecs['main'] = 'version: 2.1.2+17\n';
        s = await on('2.1.2-b');
        expect(s['stableNewer'], isTrue);
        expect(s['latest'], '2.1.2');
        // Its own branch has nothing new: that is no update of its own.
        expect(s['update'], isFalse);

        // Also once the testing branch has gone, merged into main.
        git['ls-remote --heads origin'] = (code: 0, out: '$e\trefs/heads/main');
        s = await on('2.1.2-b');
        expect(s['gone'], isTrue);
        expect(s['stableNewer'], isTrue);

        // A test build ahead of main (2.1.3-a on 2.1.2) is not offered it.
        s = await on('2.1.3-a');
        expect(s['stableNewer'], isFalse);
      },
    );

    test(
      'on main, a newer stable version is an update, not stableNewer',
      () async {
        git['ls-remote --heads origin'] = (code: 0, out: '$e\trefs/heads/main');
        pubspecs['main'] = 'version: 2.2.0+15\n';
        final s = await updates().status();
        expect(s['update'], isTrue);
        expect(s['stableNewer'], isFalse);
      },
    );

    test(
      'a testing branch that has gone from the remote is said to have',
      () async {
        git['symbolic-ref --short -q HEAD'] = (code: 0, out: 'merged-already');
        final s = await updates().status();
        expect(s['testing'], isTrue);
        expect(s['gone'], isTrue);
        expect(s['update'], isFalse);
      },
    );

    test(
      'a copy put there without git is told of a newer version, and that it cannot fetch it',
      () async {
        git['rev-parse HEAD'] = (code: 128, out: '');
        pubspecs['main'] = 'version: 2.2.0+15\n';
        final s = await updates().status();
        expect(s['git'], isFalse);
        expect(s['canSwitch'], isFalse);
        expect(s['why'], 'copy');
        expect(s['testing'], isFalse);
        expect(s['branches'], isEmpty);
        expect(s['update'], isTrue);
        expect(
          asked.single,
          startsWith(
            'https://raw.githubusercontent.com/${AppUpdates.defaultRepo}/main/',
          ),
        );
      },
    );

    test(
      'changes of its own stop it switching; what a build rewrites does not',
      () async {
        git['diff --name-only HEAD'] = (
          code: 0,
          out:
              'lib/dashboard/widgets/custom/custom_registry.dart\n'
              'linux/flutter/generated_plugins.cmake\npubspec.lock',
        );
        expect((await updates().status())['canSwitch'], isTrue);

        git['diff --name-only HEAD'] = (code: 0, out: 'lib/main.dart');
        var s = await updates().status();
        expect(s['canSwitch'], isFalse);
        expect(s['why'], 'changes');

        git['diff --name-only HEAD'] = (code: 0, out: '');
        git['rev-list -n 1 HEAD --not --remotes'] = (code: 0, out: e);
        s = await updates().status();
        expect(s['why'], 'commits');
      },
    );

    test(
      'the remote is asked again only after five minutes, or when asked to',
      () async {
        final u = updates();
        await u.status();
        git['ls-remote --heads origin'] = (
          code: 0,
          out: '$a\trefs/heads/main\n$e\trefs/heads/new-one',
        );
        expect([
          for (final x in (await u.status())['branches'] as List) x['name'],
        ], contains('try-sound'));
        expect(
          [
            for (final x in (await u.status(fresh: true))['branches'] as List)
              x['name'],
          ],
          ['new-one'],
        );
      },
    );

    test(
      'a remote that cannot be reached is said so, and nothing is offered',
      () async {
        git['ls-remote --heads origin'] = (code: 128, out: '');
        final s = await updates().status();
        expect(s['error'], isNotNull);
        expect(s['branches'], isEmpty);
      },
    );

    test(
      'what it ran before the last switch is read back for going back to',
      () async {
        noteRollback({
          'branch': 'main',
          'commit': a,
          'version': '2.1.1',
          'at': '2026-12-15T20:00:00Z',
        });
        expect((await updates().status())['rollback'], {
          'branch': 'main',
          'commit': a,
          'version': '2.1.1',
          'at': '2026-12-15T20:00:00Z',
        });
        noteRollback({'branch': 'main', 'commit': 'not a commit'});
        expect((await updates().status())['rollback'], isNull);
      },
    );
  });

  group('switching', () {
    test(
      'to a testing branch the remote has starts the builder on it',
      () async {
        expect(await updates().switchTo('try-sound'), isNull);
        expect(started.single, [
          'bash',
          '/home/pi/homecanvas/scripts/widget-build.sh',
          'update',
          'try-sound',
        ]);
      },
    );

    test('to main needs no listing', () async {
      git['ls-remote --heads origin'] = (code: 128, out: '');
      expect(await updates().switchTo('main'), isNull);
      expect(started.single.last, 'main');
    });

    test('names that are no branch, or none offered, are refused', () async {
      for (final name in [
        '-x',
        '--upload-pack=touch',
        'a..b',
        'x.lock',
        '/x',
        'x/',
        'with space',
        'nowhere',
        'weblate-homecanvas-app',
      ]) {
        expect(await updates().switchTo(name), isNotNull, reason: name);
      }
      expect(started, isEmpty);
    });

    test('a copy that cannot switch says why, and starts nothing', () async {
      git['diff --name-only HEAD'] = (code: 0, out: 'lib/main.dart');
      expect(await updates().switchTo('main'), contains('changes of its own'));
      git['rev-parse HEAD'] = (code: 128, out: '');
      expect(
        await updates().switchTo('main'),
        contains('not downloaded with git'),
      );
      expect(started, isEmpty);
    });

    test('going back needs something to go back to', () async {
      expect(await updates().rollback(), contains('no version from before'));
      noteRollback({'branch': 'main', 'commit': a, 'version': '2.1.1'});
      expect(await updates().rollback(), isNull);
      expect(started.single.sublist(2), ['rollback', '']);
    });

    test('one build at a time', () async {
      Directory('${dir.path}/state').createSync(recursive: true);
      File('${dir.path}/state/status.json').writeAsStringSync(
        jsonEncode({
          'state': 'building',
          'started': DateTime.now().toUtc().toIso8601String(),
        }),
      );
      expect(
        await updates().switchTo('try-sound'),
        'A build is already running.',
      );
      expect(started, isEmpty);
    });
  });
}
