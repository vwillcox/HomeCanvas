import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/services/meeting_recorder.dart';

/// The recorder's program, played by the test: what it says, and what it
/// was told.
class _Worker {
  final out = StreamController<String>();
  final told = <Map<String, Object?>>[];
  List<String> args = const [];
  bool killed = false;

  void say(String event, [Map<String, Object?> more = const {}]) =>
      out.add(jsonEncode({'event': event, ...more}));

  Future<MeetingWorker> open(List<String> args) async {
    this.args = args;
    return MeetingWorker(
      lines: out.stream,
      send: told.add,
      kill: () async {
        killed = true;
        await out.close();
      },
    );
  }
}

void main() {
  late _Worker worker;
  late MeetingRecorder recorder;
  var now = DateTime(2026, 12, 5, 10);

  setUp(() {
    worker = _Worker();
    now = DateTime(2026, 12, 5, 10);
    recorder = MeetingRecorder(open: worker.open, clock: () => now);
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('records: ready, lines as they are heard, a level', () async {
    expect(await recorder.start(), isTrue);
    expect(recorder.state, RecorderState.starting);
    expect(worker.args, isEmpty);
    worker.say('ready');
    await settle();
    expect(recorder.state, RecorderState.recording);
    now = now.add(const Duration(minutes: 2));
    expect(recorder.elapsed, const Duration(minutes: 2));

    final heard = <String>[];
    recorder.heard.listen((l) => heard.add(l.text));
    worker
      ..say('level', {'value': 0.4})
      ..say('segment', {'id': 0, 'start': 1.0, 'end': 3.5, 'text': 'Hello.'})
      ..say('segment', {'id': 1, 'start': 4, 'end': 6, 'text': 'Hi there.'})
      ..out.add('not JSON at all')
      ..say('segment', {'id': 2, 'text': 'missing its times'});
    await settle();
    expect(recorder.level, 0.4);
    expect([for (final l in recorder.lines) l.text], ['Hello.', 'Hi there.']);
    expect(heard, ['Hello.', 'Hi there.']);
  });

  test('a microphone and a number of voices go to the program', () async {
    await recorder.start(microphone: 'alsa_input.usb-cam', speakers: 3);
    expect(worker.args, ['--target', 'alsa_input.usb-cam', '--speakers', '3']);
  });

  test('stopping tells the voices apart and gives back the lot', () async {
    await recorder.start();
    worker
      ..say('ready')
      ..say('segment', {'id': 0, 'start': 0, 'end': 2, 'text': 'One.'})
      ..say('segment', {'id': 1, 'start': 3, 'end': 5, 'text': 'Two.'});
    await settle();
    final stopping = recorder.stop();
    expect(worker.told, [
      {'stop': true},
    ]);
    expect(recorder.state, RecorderState.finishing);
    expect(await recorder.start(), isFalse, reason: 'one at a time');
    worker
      ..say('stopping')
      ..say('speakers', {
        'count': 2,
        'of': {'0': 0, '1': 1},
      })
      ..say('done', {'seconds': 61.5});
    final heard = (await stopping)!;
    expect(heard.complete, isTrue);
    expect(heard.speakers, 2);
    expect(heard.length, const Duration(milliseconds: 61500));
    expect([for (final l in heard.lines) l.speaker], [0, 1]);
    expect(recorder.state, RecorderState.idle);
  });

  test('stopping twice waits for the same end', () async {
    await recorder.start();
    worker.say('ready');
    await settle();
    final a = recorder.stop(), b = recorder.stop();
    expect(worker.told.length, 1);
    worker.say('done', {'seconds': 1});
    expect((await a)?.length, (await b)?.length);
  });

  test('cancelling throws it all away', () async {
    await recorder.start();
    worker
      ..say('ready')
      ..say('segment', {'id': 0, 'start': 0, 'end': 2, 'text': 'Secret.'});
    await settle();
    await recorder.cancel();
    expect(worker.told, [
      {'cancel': true},
    ]);
    expect(worker.killed, isTrue);
    expect(recorder.lines, isEmpty);
    expect(recorder.state, RecorderState.idle);
  });

  test('a program that cannot start says why', () async {
    await recorder.start();
    worker.say('error', {'message': 'Run scripts/setup-voice.sh'});
    await worker.out.close();
    await settle();
    expect(recorder.state, RecorderState.failed);
    expect(recorder.problem, 'Run scripts/setup-voice.sh');
    recorder.dismiss();
    expect(recorder.state, RecorderState.idle);
  });

  test('one that stops by itself keeps what it heard, unfinished', () async {
    await recorder.start();
    worker
      ..say('ready')
      ..say('segment', {'id': 0, 'start': 0, 'end': 9.5, 'text': 'Kept.'});
    await settle();
    final stopping = recorder.stop();
    await worker.out.close();
    final heard = (await stopping)!;
    expect(heard.complete, isFalse);
    expect(heard.speakers, 0);
    expect(heard.length, const Duration(milliseconds: 9500));
    expect([for (final l in heard.lines) l.text], ['Kept.']);
    expect(recorder.state, RecorderState.failed);
  });

  test('a line keeps its speaker through JSON', () {
    final line = HeardLine(id: 4, start: 1, end: 2, text: 'x', speaker: 1);
    final back = HeardLine.fromJson(jsonDecode(jsonEncode(line.toJson())))!;
    expect((back.id, back.start, back.end, back.text, back.speaker),
        (4, 1.0, 2.0, 'x', 1));
    expect(HeardLine.fromJson({'id': 'x'}), isNull);
  });

  test('the microphones, from what pw-dump prints, the default first', () {
    final dump = jsonEncode([
      {
        'type': 'PipeWire:Interface:Node',
        'info': {
          'props': {
            'media.class': 'Audio/Source',
            'node.name': 'bluez_input.phone',
            'node.description': 'Phone',
          },
        },
      },
      {
        'type': 'PipeWire:Interface:Node',
        'info': {
          'props': {'media.class': 'Audio/Sink', 'node.name': 'speaker'},
        },
      },
      {
        'type': 'PipeWire:Interface:Node',
        'info': {
          'props': {
            'media.class': 'Audio/Source',
            'node.name': 'alsa_input.usb-webcam',
            'node.description': 'Webcam Analog Stereo',
          },
        },
      },
      {
        'type': 'PipeWire:Interface:Metadata',
        'props': {'metadata.name': 'default'},
        'metadata': [
          {
            'subject': 0,
            'key': 'default.audio.source',
            'value': {'name': 'alsa_input.usb-webcam'},
          },
        ],
      },
    ]);
    final mics = MeetingRecorder.microphonesIn(dump);
    expect([for (final m in mics) (m.description, m.isDefault)], [
      ('Webcam Analog Stereo', true),
      ('Phone', false),
    ]);
    expect(MeetingRecorder.microphonesIn('nonsense'), isEmpty);
  });
}
