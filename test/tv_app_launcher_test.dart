import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/services/tv_app_launcher.dart';

/// A box that takes [wakes] looks to wake, and drops the first [deaf] apps
/// asked of it.
class _Box {
  _Box({this.state = 'on', this.app = 'home', this.wakes = 2, this.deaf = 0});
  String state;
  String app;
  int wakes;
  int deaf;
  bool waking = false;
  final asked = <String?>[];

  late final launcher = TvAppLauncher(
    step: Duration.zero,
    settle: Duration.zero,
    read: (_) async {
      if (waking && --wakes <= 0) {
        state = 'on';
        waking = false;
      }
      return (state: state, app: app);
    },
    turnOn: (_, a) async {
      asked.add(a);
      if (state != 'on') {
        waking = true;
      } else if (a != null && deaf-- <= 0) {
        app = 'a.b';
      }
      return true;
    },
    pressHome: (_) async {
      asked.add('home');
      app = 'my.launcher';
      return true;
    },
  );
}

void main() {
  test('on: the app, asked for once', () async {
    final box = _Box();
    expect(await box.launcher.open('remote.box', 'a.b', 'ab://'), isTrue);
    expect(box.asked, ['ab://']);
  });

  test('already in front: nothing asked', () async {
    final box = _Box(app: 'a.b');
    expect(await box.launcher.open('remote.box', 'a.b', 'ab://'), isTrue);
    expect(box.asked, isEmpty);
  });

  test('asleep: woken once, and only then asked for the app', () async {
    final box = _Box(state: 'off', wakes: 5);
    expect(await box.launcher.open('remote.box', 'a.b', 'ab://'), isTrue);
    expect(box.asked, [null, 'ab://']);
  });

  test('one that never wakes is not pressed again', () async {
    final box = _Box(state: 'off', wakes: 1000);
    expect(await box.launcher.open('remote.box', 'a.b', 'ab://'), isFalse);
    expect(box.asked, [null]);
  });

  test('missed while starting: asked a second time, then given up', () async {
    final once = _Box(deaf: 1);
    expect(await once.launcher.open('remote.box', 'a.b', 'ab://'), isTrue);
    expect(once.asked, ['ab://', 'ab://']);
    final never = _Box(deaf: 100);
    expect(await never.launcher.open('remote.box', 'a.b', 'ab://'), isFalse);
    expect(never.asked.length, 2);
  });

  test('gone from Home Assistant: nothing asked', () async {
    final box = _Box(state: 'unavailable');
    expect(await box.launcher.open('remote.box', 'a.b', 'ab://'), isFalse);
    expect(box.asked, isEmpty);
  });

  test('the box’s home screen, by its Home button', () async {
    final box = _Box(app: 'a.b');
    expect(
      await box.launcher.open('remote.box', 'my.launcher', 'HOME'),
      isTrue,
    );
    expect(box.asked, ['home']);
  });
}
