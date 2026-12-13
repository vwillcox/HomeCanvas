import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/config/app_config.dart';
import 'package:home_canvas/services/main_volume_service.dart';
import 'package:home_canvas/widgets/multi_finger_gestures.dart';

/// What the gestures were asked to do.
class _Panel {
  int brightness = 50;
  final brightnessSet = <int>[];
  double volume = 0.4;
  bool muted = false;
  final volumeSet = <double>[];
  int reads = 0, plays = 0, nexts = 0, previouses = 0, offs = 0, listens = 0;
  bool canListen = false;

  GestureActions get actions => GestureActions(
    brightness: () => brightness,
    setBrightness: (v) {
      brightnessSet.add(v);
      brightness = v;
    },
    volume: () => (level: volume, muted: muted),
    readVolume: () => reads++,
    setVolume: (v) {
      volumeSet.add(v);
      volume = v;
    },
    playPause: () {
      plays++;
      return (icon: Icons.pause, label: 'Paused');
    },
    nextTrack: () {
      nexts++;
      return (icon: Icons.skip_next, label: 'Next track');
    },
    previousTrack: () {
      previouses++;
      return null;
    },
    screenOff: () => offs++,
    listen: () {
      listens++;
      return canListen;
    },
  );
}

Duration ms(int n) => Duration(milliseconds: n);

void main() {
  group('FingerChords', () {
    test('two fingers across set a level, to the right being more', () {
      final c = FingerChords();
      c.down(1, const Offset(100, 300), ms(0));
      c.down(2, const Offset(200, 300), ms(10));
      expect(c.claims, isTrue);
      final events = <ChordEvent>[];
      for (var x = 10.0; x <= 200; x += 10) {
        events
          ..addAll(c.move(1, Offset(100 + x, 302), ms(20 + x.toInt())))
          ..addAll(c.move(2, Offset(200 + x, 298), ms(20 + x.toInt())));
      }
      expect(events.first, isA<ChordAdjustStart>());
      expect((events.first as ChordAdjustStart).axis, Axis.horizontal);
      final moved = events.whereType<ChordAdjust>().fold<double>(
        0,
        (sum, e) => sum + e.by,
      );
      expect(moved, closeTo(200, 1));
      expect(c.adjusting, isTrue);
      expect(c.up(1, ms(400)).single, isA<ChordAdjustEnd>());
      expect(c.up(2, ms(410)), isEmpty);
      expect(c.claims, isFalse);
    });

    test('two fingers up and down set the other, up being more', () {
      final c = FingerChords();
      c.down(1, const Offset(300, 500), ms(0));
      c.down(2, const Offset(420, 500), ms(5));
      final events = <ChordEvent>[];
      for (var y = 10.0; y <= 150; y += 10) {
        events
          ..addAll(c.move(1, Offset(300, 500 - y), ms(100)))
          ..addAll(c.move(2, Offset(421, 500 - y), ms(100)));
      }
      expect((events.first as ChordAdjustStart).axis, Axis.vertical);
      final moved = events.whereType<ChordAdjust>().fold<double>(
        0,
        (sum, e) => sum + e.by,
      );
      expect(moved, closeTo(150, 1), reason: 'up is positive');
    });

    test('fingers drawn together are a pinch: not ours', () {
      final c = FingerChords();
      c.down(1, const Offset(100, 300), ms(0));
      c.down(2, const Offset(500, 300), ms(0));
      final events = <ChordEvent>[];
      for (var d = 10.0; d <= 150; d += 10) {
        events
          ..addAll(c.move(1, Offset(100 + d, 300), ms(50)))
          ..addAll(c.move(2, Offset(500 - d, 300), ms(50)));
      }
      expect(events, isEmpty);
      expect(c.claims, isFalse, reason: 'the dashboard has it');
      expect(c.up(1, ms(100)), isEmpty);
    });

    test('two fingers tapped quickly, and still, are a tap', () {
      final c = FingerChords();
      c.down(1, const Offset(100, 100), ms(0));
      c.down(2, const Offset(200, 100), ms(40));
      c.move(1, const Offset(104, 102), ms(80));
      expect(c.up(2, ms(180)).single, isA<ChordTap>());
      expect(c.up(1, ms(200)), isEmpty, reason: 'once, not twice');

      // Held too long.
      c.down(1, const Offset(100, 100), ms(1000));
      c.down(2, const Offset(200, 100), ms(1000));
      expect(c.up(1, ms(1600)), isEmpty);
      c.up(2, ms(1600));

      // One held a while first, then the other tapped beside it.
      c.down(1, const Offset(100, 100), ms(2000));
      c.down(2, const Offset(200, 100), ms(3000));
      expect(c.up(2, ms(3100)), isEmpty);
      c.up(1, ms(3200));

      // Three fingers tapped are not two.
      c.down(1, const Offset(100, 100), ms(4000));
      c.down(2, const Offset(200, 100), ms(4000));
      c.down(3, const Offset(300, 100), ms(4000));
      c.up(3, ms(4100));
      expect(c.up(2, ms(4100)), isEmpty);
      c.up(1, ms(4100));

      // Taken away rather than lifted.
      c.down(1, const Offset(100, 100), ms(5000));
      c.down(2, const Offset(200, 100), ms(5000));
      expect(c.up(1, ms(5100), cancelled: true), isEmpty);
    });

    test('three fingers swiped, each way, once', () {
      for (final (by, way) in [
        (const Offset(0, -150), ChordSwipe.up),
        (const Offset(0, 150), ChordSwipe.down),
        (const Offset(-150, 10), ChordSwipe.left),
        (const Offset(150, -10), ChordSwipe.right),
      ]) {
        final c = FingerChords();
        final start = [
          const Offset(300, 300),
          const Offset(400, 300),
          const Offset(500, 300),
        ];
        for (var i = 0; i < 3; i++) {
          c.down(i, start[i], ms(0));
        }
        final events = <ChordEvent>[];
        for (var step = 1; step <= 10; step++) {
          for (var i = 0; i < 3; i++) {
            events.addAll(c.move(i, start[i] + by * (step / 10), ms(step)));
          }
        }
        expect(events, hasLength(1), reason: '$way');
        expect((events.single as ChordSwiped).direction, way);
      }
    });

    test('one finger, or four, are nothing of ours', () {
      final c = FingerChords();
      c.down(1, const Offset(100, 100), ms(0));
      expect(c.claims, isFalse);
      expect(c.move(1, const Offset(400, 100), ms(10)), isEmpty);
      c.up(1, ms(20));

      for (var i = 0; i < 4; i++) {
        c.down(i, Offset(100.0 + i * 80, 100), ms(0));
      }
      expect(c.claims, isFalse);
      final events = <ChordEvent>[];
      for (var i = 0; i < 4; i++) {
        events.addAll(c.move(i, Offset(100.0 + i * 80, 400), ms(10)));
      }
      expect(events, isEmpty);
    });
  });

  group('MultiFingerGestures', () {
    late _Panel panel;

    setUp(() => panel = _Panel());

    Future<void> pump(
      WidgetTester tester,
      Widget body, {
      bool enabled = true,
    }) => tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MultiFingerGestures(
          actions: panel.actions,
          enabled: enabled,
          child: child!,
        ),
        home: Scaffold(body: body),
      ),
    );

    /// [count] fingers side by side about [at], moved together by [by].
    Future<void> fingers(
      WidgetTester tester,
      int count,
      Offset at, {
      Offset by = Offset.zero,
    }) async {
      final down = <TestGesture>[];
      for (var i = 0; i < count; i++) {
        down.add(
          await tester.startGesture(
            at + Offset((i - (count - 1) / 2) * 90, 0),
            pointer: 40 + i,
          ),
        );
      }
      const steps = 20;
      for (var s = 0; s < steps && by != Offset.zero; s++) {
        for (final g in down) {
          await g.moveBy(by / steps.toDouble());
        }
        await tester.pump(const Duration(milliseconds: 8));
      }
      for (final g in down) {
        await g.up();
      }
      await tester.pump();
    }

    testWidgets('a two-finger tap plays or pauses, and presses nothing', (
      tester,
    ) async {
      var pressed = 0;
      await pump(
        tester,
        SizedBox.expand(
          child: ElevatedButton(
            onPressed: () => pressed++,
            child: const Text('A button'),
          ),
        ),
      );
      await fingers(tester, 2, const Offset(400, 300));
      expect(panel.plays, 1);
      expect(pressed, 0);
      expect(find.text('Paused'), findsOneWidget);

      // One finger still taps what it touches, and plays nothing.
      await tester.tap(find.text('A button'));
      await tester.pump();
      expect(pressed, 1);
      expect(panel.plays, 1);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('two fingers across set the brightness, and turn no page', (
      tester,
    ) async {
      await pump(
        tester,
        PageView(
          children: const [
            Center(child: Text('Page one')),
            Center(child: Text('Page two')),
          ],
        ),
      );
      await fingers(
        tester,
        2,
        const Offset(500, 300),
        by: const Offset(-240, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Page one'), findsOneWidget);
      expect(panel.brightnessSet, isNotEmpty);
      // 240 of 800 px wide, at 100% per 60% of the width, is 50 down from
      // 50 — but it stops at the panel's least.
      expect(panel.brightness, 5);
      expect(panel.brightnessSet.every((v) => v >= 5), isTrue);
      expect(find.text('Brightness'), findsOneWidget);

      // One finger still turns it.
      await tester.fling(find.text('Page one'), const Offset(-400, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Page two'), findsOneWidget);
    });

    testWidgets('two fingers up set the main volume, and scroll no list', (
      tester,
    ) async {
      await pump(
        tester,
        ListView(children: [for (var i = 0; i < 60; i++) Text('Row $i')]),
      );
      await fingers(
        tester,
        2,
        const Offset(400, 400),
        by: const Offset(0, -180),
      );
      await tester.pumpAndSettle();
      expect(find.text('Row 0'), findsOneWidget);
      expect(panel.reads, 1, reason: 'read fresh as the fingers land');
      // 180 of 600 px high, at full per 60% of the height: half up.
      expect(panel.volume, closeTo(0.9, 0.02));
      expect(find.text('Volume'), findsOneWidget);
    });

    testWidgets('three fingers: next track, listen, the screen off', (
      tester,
    ) async {
      await pump(tester, const SizedBox.expand());
      await fingers(
        tester,
        3,
        const Offset(400, 300),
        by: const Offset(-200, 0),
      );
      expect(panel.nexts, 1);
      expect(find.text('Next track'), findsOneWidget);

      await fingers(
        tester,
        3,
        const Offset(400, 300),
        by: const Offset(200, 0),
      );
      expect(panel.previouses, 1);
      expect(find.text('Nothing playing'), findsOneWidget);

      await fingers(
        tester,
        3,
        const Offset(400, 400),
        by: const Offset(0, -200),
      );
      expect(panel.listens, 1);
      expect(find.text('Voice control is off'), findsOneWidget);

      await fingers(
        tester,
        3,
        const Offset(400, 200),
        by: const Offset(0, 200),
      );
      expect(panel.offs, 1);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('left alone on something using two fingers itself', (
      tester,
    ) async {
      await pump(
        tester,
        const NoMultiFingerGestures(
          child: SizedBox.expand(child: ColoredBox(color: Colors.black)),
        ),
      );
      await fingers(tester, 2, const Offset(400, 300));
      await fingers(
        tester,
        2,
        const Offset(400, 300),
        by: const Offset(200, 0),
      );
      expect(panel.plays, 0);
      expect(panel.brightnessSet, isEmpty);
    });

    testWidgets('nothing at all when switched off', (tester) async {
      await pump(tester, const SizedBox.expand(), enabled: false);
      await fingers(tester, 2, const Offset(400, 300));
      await fingers(
        tester,
        2,
        const Offset(400, 300),
        by: const Offset(0, -200),
      );
      await fingers(
        tester,
        3,
        const Offset(400, 200),
        by: const Offset(0, 200),
      );
      expect(panel.plays + panel.offs + panel.reads, 0);
      expect(panel.volumeSet, isEmpty);
    });
  });

  group('MainVolumeService', () {
    test('reads wpctl, muted or not', () {
      expect(MainVolumeService.parse('Volume: 0.40\n'), (
        level: 0.4,
        muted: false,
      ));
      expect(MainVolumeService.parse('Volume: 0.25 [MUTED]\n'), (
        level: 0.25,
        muted: true,
      ));
      expect(MainVolumeService.parse('Volume: 1.50'), (
        level: 1.0,
        muted: false,
      ));
      expect(MainVolumeService.parse('No such node'), isNull);
    });

    test('passes on only the latest of levels set quickly', () async {
      final calls = <List<String>>[];
      var held = Completer<void>();
      final volume = MainVolumeService(
        run: (exe, args) async {
          calls.add(args);
          if (args.first == 'get-volume') {
            return ProcessResult(0, 0, 'Volume: 0.20 [MUTED]', '');
          }
          await held.future;
          return ProcessResult(0, 0, '', '');
        },
      );
      await volume.refresh();
      expect(volume.known, isTrue);
      expect(volume.muted, isTrue);

      volume.set(0.3);
      volume.set(0.4);
      volume.set(0.5);
      expect(volume.level, 0.5);
      expect(volume.muted, isFalse, reason: 'turned up, so heard');
      await Future<void>.delayed(Duration.zero);
      held.complete();
      held = Completer<void>()..complete();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final sets = [
        for (final c in calls)
          if (c.first == 'set-volume') c.last,
      ];
      expect(sets, ['0.30', '0.50'], reason: '0.4 was passed by');
      expect(calls.where((c) => c.first == 'set-mute'), hasLength(1));
    });
  });

  test('the gestures are on unless switched off, and stay as set', () {
    expect(ScreenSettings().gestures, isTrue);
    expect(ScreenSettings.fromJson({}).gestures, isTrue);
    final off = ScreenSettings(gestures: false);
    expect(ScreenSettings.fromJson(off.toJson()).gestures, isFalse);
  });
}
