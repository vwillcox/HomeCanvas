import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/services/voice_service.dart';
import 'package:home_canvas/services/wake_word.dart';

void main() {
  late StreamController<String> lines;
  late int opened;
  late int stopped;
  late bool on;
  late bool meeting;
  late int wakes;
  late List<String> acted;
  late VoiceService voice;
  late WakeWord words;
  late String? heardFor;
  late List<Map<String, Object?>> sent;

  Future<VoiceListener> open(WakeWord wake) async {
    opened++;
    heardFor = wake.phrase;
    lines = StreamController<String>();
    return VoiceListener(
      lines: lines.stream,
      stop: () async => stopped++,
      send: sent.add,
    );
  }

  setUp(() {
    opened = 0;
    stopped = 0;
    on = false;
    meeting = false;
    wakes = 0;
    acted = [];
    words = WakeWord();
    heardFor = null;
    sent = [];
    voice = VoiceService(
      enabled: () => on,
      paused: () => meeting,
      wake: () => words,
      act: (heard) {
        acted.add(heard);
        return heard.contains('stocks') ? 'page 7' : null;
      },
      onWake: () => wakes++,
      open: open,
    );
  });

  testWidgets(
    'nothing runs, and no microphone is open, until it is switched on',
    (tester) async {
      voice.sync();
      await tester.pump();
      expect(opened, 0);
      expect(voice.status, VoiceStatus.off);

      on = true;
      voice.sync();
      await tester.pump();
      expect(opened, 1);
      expect(voice.status, VoiceStatus.starting);
      lines.add('{"event": "ready"}');
      await tester.pump();
      expect(voice.status, VoiceStatus.listening);
    },
  );

  testWidgets('it rests while a meeting is noted, and listens again after', (
    tester,
  ) async {
    on = true;
    voice.sync();
    await tester.pump();
    lines.add('{"event": "ready"}');
    await tester.pump();
    expect(voice.status, VoiceStatus.listening);

    meeting = true;
    voice.sync();
    await tester.pump();
    expect(stopped, 1, reason: 'the microphone is the meeting\'s');
    expect(voice.status, VoiceStatus.paused);

    // Switched off and on during the meeting, it still rests.
    on = false;
    voice.sync();
    await tester.pump();
    expect(voice.status, VoiceStatus.off);
    on = true;
    voice.sync();
    await tester.pump();
    expect(voice.status, VoiceStatus.paused);
    expect(opened, 1);

    meeting = false;
    voice.sync();
    await tester.pump();
    expect(opened, 2);
    expect(voice.status, VoiceStatus.starting);
  });

  testWidgets('a meeting with voice control off leaves it off', (tester) async {
    meeting = true;
    voice.sync();
    await tester.pump();
    expect(voice.status, VoiceStatus.off);
    meeting = false;
    voice.sync();
    await tester.pump();
    expect(opened, 0);
  });

  testWidgets('switching it off stops the listener', (tester) async {
    on = true;
    voice.sync();
    await tester.pump();
    on = false;
    voice.sync();
    await tester.pump();
    expect(stopped, 1);
    expect(voice.status, VoiceStatus.off);
    // And it stays stopped.
    await tester.pump(const Duration(minutes: 5));
    expect(opened, 1);
  });

  testWidgets('the wake words, then what was said, done and shown a while', (
    tester,
  ) async {
    on = true;
    voice.sync();
    await tester.pump();
    lines.add('{"event": "ready"}');
    lines.add('{"event": "wake"}');
    await tester.pump();
    expect(voice.status, VoiceStatus.awake);
    expect(wakes, 1);
    expect(acted, isEmpty);

    lines.add('{"event": "heard", "text": "hey canvas show stocks"}');
    await tester.pump();
    expect(acted, ['hey canvas show stocks']);
    expect(voice.status, VoiceStatus.done);
    expect(voice.heard, 'hey canvas show stocks');

    await tester.pump(const Duration(seconds: 5));
    expect(voice.status, VoiceStatus.listening);
  });

  testWidgets('says so when what was said meant nothing, or was nothing', (
    tester,
  ) async {
    on = true;
    voice.sync();
    await tester.pump();
    lines.add('{"event": "wake"}');
    lines.add('{"event": "heard", "text": "make the tea"}');
    await tester.pump();
    expect(voice.status, VoiceStatus.missed);

    lines.add('{"event": "wake"}');
    lines.add('{"event": "heard", "text": ""}');
    await tester.pump();
    expect(voice.status, VoiceStatus.missed);
    expect(acted, ['make the tea'], reason: 'nothing is not acted on');
    // What was heard is still on show; put away with the service.
    voice.dispose();
  });

  testWidgets('tries the second hearing when the first means nothing', (
    tester,
  ) async {
    on = true;
    voice.sync();
    await tester.pump();
    lines.add('{"event": "wake"}');
    lines.add(
      '{"event": "heard", "text": "hey canvas show socks", "other": "hey canvas show stocks"}',
    );
    await tester.pump();
    expect(acted, ['hey canvas show socks', 'hey canvas show stocks']);
    expect(voice.status, VoiceStatus.done);
    expect(voice.heard, 'hey canvas show stocks');
    voice.dispose();
  });

  testWidgets(
    'what it makes nothing of is asked elsewhere, and the answer shown',
    (tester) async {
      final asked = <String>[];
      final ha = VoiceService(
        enabled: () => true,
        act: (_) => null,
        ask: (heard) async {
          VoiceAnswer? found;
          for (final h in heard) {
            asked.add(h);
            await Future<void>.delayed(const Duration(milliseconds: 100));
            if (h.contains('lamp')) {
              found = (heard: h, answer: 'Turned on the lamp');
              break;
            }
          }
          return found;
        },
        open: open,
      );
      ha.sync();
      await tester.pump();
      lines.add('{"event": "wake"}');
      lines.add(
        '{"event": "heard", "text": "hey canvas turn on the lump", "other": "hey canvas turn on the lamp"}',
      );
      await tester.pump();
      expect(ha.status, VoiceStatus.asking);
      await tester.pump(const Duration(milliseconds: 250));
      expect(asked, [
        'hey canvas turn on the lump',
        'hey canvas turn on the lamp',
      ]);
      expect(ha.status, VoiceStatus.done);
      expect(ha.heard, 'hey canvas turn on the lamp');
      expect(ha.answer, 'Turned on the lamp');
      // An answer is up longer than words alone, to be read.
      await tester.pump(const Duration(seconds: 5));
      expect(ha.status, VoiceStatus.done);
      await tester.pump(const Duration(seconds: 4));
      expect(ha.status, VoiceStatus.listening);

      lines.add('{"event": "heard", "text": "make the tea"}');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(ha.status, VoiceStatus.missed);
      expect(ha.answer, isEmpty);
      ha.dispose();
    },
  );

  testWidgets('an answer that comes back after something newer is dropped', (
    tester,
  ) async {
    final ha = VoiceService(
      enabled: () => true,
      act: (heard) => heard == 'next page' ? 'next page' : null,
      ask: (heard) async {
        await Future<void>.delayed(const Duration(seconds: 1));
        return (heard: heard.first, answer: 'Turned on the lamp');
      },
      open: open,
    );
    ha.sync();
    await tester.pump();
    lines.add('{"event": "heard", "text": "turn on the lamp"}');
    await tester.pump();
    lines.add('{"event": "heard", "text": "next page"}');
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(ha.heard, 'next page');
    expect(ha.answer, isEmpty);
    ha.dispose();
  });

  testWidgets('a listener that dies is started again, while it is wanted', (
    tester,
  ) async {
    on = true;
    voice.sync();
    await tester.pump();
    lines.add('{"event": "ready"}');
    lines.add('{"event": "error", "message": "the microphone stopped"}');
    await tester.pump();
    unawaited(lines.close());
    await tester.pump();
    expect(voice.status, VoiceStatus.starting);
    expect(voice.error, isNotNull);

    await tester.pump(const Duration(seconds: 10));
    expect(opened, 2);
  });

  testWidgets('nothing installed to listen with is said once, not retried', (
    tester,
  ) async {
    final none = VoiceService(
      enabled: () => true,
      act: (_) => null,
      open: (_) async {
        opened++;
        throw const ProcessException('python', [], 'not installed');
      },
    );
    none.sync();
    await tester.pump();
    expect(none.status, VoiceStatus.unavailable);
    await tester.pump(const Duration(minutes: 10));
    expect(opened, 1);
  });

  testWidgets('what a library prints is not mistaken for something heard', (
    tester,
  ) async {
    on = true;
    voice.sync();
    await tester.pump();
    lines.add('onnxruntime: some warning');
    lines.add('[1, 2, 3]');
    lines.add('{"event": "ready"}');
    await tester.pump();
    expect(voice.status, VoiceStatus.listening);
    expect(acted, isEmpty);
  });

  testWidgets('other wake words start the listener again, listening for them', (
    tester,
  ) async {
    on = true;
    voice.sync();
    await tester.pump();
    expect(heardFor, 'hey canvas');

    voice.sync(); // Nothing changed: left alone.
    await tester.pump();
    expect(opened, 1);

    words = WakeWord(phrase: 'hey jarvis');
    voice.sync();
    await tester.pump();
    expect(stopped, 1);
    expect(opened, 2);
    expect(heardFor, 'hey jarvis');
  });

  group('an answer to something the panel asked', () {
    Future<void> listening(WidgetTester tester) async {
      on = true;
      voice.sync();
      await tester.pump();
      lines.add('{"event": "ready"}');
      await tester.pump();
    }

    testWidgets('said without the wake words, and not done as a command', (
      tester,
    ) async {
      await listening(tester);
      List<String>? answer;
      unawaited(
        voice
            .listenForAnswer('Heater on or off?', choices: ['On', 'Off'])
            .then((a) => answer = a),
      );
      await tester.pump();
      expect(sent, [
        {'listen': 7.0},
      ]);
      expect(voice.status, VoiceStatus.answering);
      expect(voice.question, 'Heater on or off?');
      expect(voice.choices, ['On', 'Off']);

      lines.add('{"event": "heard", "text": "on please", "other": "on"}');
      await tester.pump();
      expect(answer, ['on please', 'on']);
      expect(acted, isEmpty);
      expect(voice.status, VoiceStatus.done);
      expect(voice.choices, isEmpty);

      // And after it, the wake words are wanted again.
      lines.add('{"event": "heard", "text": "hey canvas show stocks"}');
      await tester.pump();
      expect(acted, ['hey canvas show stocks']);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('touched on the screen', (tester) async {
      await listening(tester);
      List<String>? answer;
      unawaited(
        voice
            .listenForAnswer('Heater on or off?', choices: ['On', 'Off'])
            .then((a) => answer = a),
      );
      await tester.pump();
      voice.choose('Off');
      await tester.pump();
      expect(answer, ['Off']);
      // A late hearing is a command again, not the answer.
      lines.add('{"event": "heard", "text": "on"}');
      await tester.pump();
      expect(acted, ['on']);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('nothing said, as the listener tells it', (tester) async {
      await listening(tester);
      var answered = false;
      List<String>? answer = ['not yet'];
      unawaited(
        voice.listenForAnswer('Heater on or off?').then((a) {
          answered = true;
          answer = a;
        }),
      );
      await tester.pump();
      lines.add('{"event": "heard", "text": ""}');
      await tester.pump();
      expect(answered, isTrue);
      expect(answer, isNull);
      expect(voice.status, VoiceStatus.missed);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('nothing said, and the listener says nothing either', (
      tester,
    ) async {
      await listening(tester);
      var answered = false;
      List<String>? answer = ['not yet'];
      unawaited(
        voice.listenForAnswer('Heater on or off?').then((a) {
          answered = true;
          answer = a;
        }),
      );
      await tester.pump(const Duration(seconds: 20));
      expect(answered, isFalse);
      await tester.pump(const Duration(seconds: 3));
      expect(answered, isTrue);
      expect(answer, isNull);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('switched off while it waits', (tester) async {
      await listening(tester);
      var answered = false;
      List<String>? answer = ['not yet'];
      unawaited(
        voice.listenForAnswer('Heater on or off?').then((a) {
          answered = true;
          answer = a;
        }),
      );
      await tester.pump();
      on = false;
      voice.sync();
      await tester.pump();
      expect(answered, isTrue);
      expect(answer, isNull);
      expect(voice.status, VoiceStatus.off);
    });
  });

  testWidgets('a three-finger swipe up listens without the wake words', (
    tester,
  ) async {
    // Off: nothing to ask.
    expect(voice.listenNow(), isFalse);

    on = true;
    voice.sync();
    await tester.pump();
    // Still starting: not yet.
    expect(voice.listenNow(), isFalse);
    lines.add('{"event": "ready"}');
    await tester.pump();

    expect(voice.listenNow(), isTrue);
    expect(voice.status, VoiceStatus.awake);
    expect(wakes, 1, reason: 'lit and beeped, as for the wake words');
    expect(sent.last, {'listen': 7.0});

    // Asked again while it listens: it goes on listening.
    expect(voice.listenNow(), isTrue);
    expect(sent, hasLength(1));

    lines.add('{"event": "heard", "text": "show stocks"}');
    await tester.pump();
    expect(acted, ['show stocks']);
    expect(voice.status, VoiceStatus.done);
    await tester.pump(const Duration(seconds: 10));
  });
}
