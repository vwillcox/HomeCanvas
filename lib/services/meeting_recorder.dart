import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'voice_service.dart';

/// One thing said in a meeting, as the recorder heard it: a stretch of
/// speech between pauses.
class HeardLine {
  HeardLine({
    required this.id,
    required this.start,
    required this.end,
    required this.text,
    this.speaker,
  });

  /// Counts up from 0 through the meeting.
  final int id;

  /// Seconds since the recording began.
  final double start;
  final double end;

  final String text;

  /// Who said it — 0, 1, 2… in the order they first spoke — once the
  /// recording has stopped and the voices have been told apart. Null until
  /// then, or when they could not be.
  int? speaker;

  Map<String, Object?> toJson() => {
    'id': id,
    'start': start,
    'end': end,
    'text': text,
    'speaker': ?speaker,
  };

  static HeardLine? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], start = j['start'], end = j['end'], text = j['text'];
    if (id is! int || start is! num || end is! num || text is! String) {
      return null;
    }
    final speaker = j['speaker'];
    return HeardLine(
      id: id,
      start: start.toDouble(),
      end: end.toDouble(),
      text: text,
      speaker: speaker is int ? speaker : null,
    );
  }
}

/// What a recording came to, once stopped.
class MeetingHeard {
  const MeetingHeard({
    required this.lines,
    required this.speakers,
    required this.length,
    this.complete = true,
  });

  final List<HeardLine> lines;

  /// How many voices there were; 0 when they were not told apart.
  final int speakers;

  /// How long it recorded for.
  final Duration length;

  /// False when the recorder stopped by itself partway — what it had heard
  /// by then is still here, without the voices told apart.
  final bool complete;
}

/// A microphone PipeWire offers, for choosing one to record with.
class Microphone {
  const Microphone({
    required this.name,
    required this.description,
    this.isDefault = false,
  });

  /// PipeWire's name for it: `alsa_input.usb-…`, given to pw-record.
  final String name;

  /// What it is called on screen: "USB Webcam Analog Stereo".
  final String description;

  /// Whether it is the one recorded from when none is chosen.
  final bool isDefault;
}

/// Where the recorder has got to.
enum RecorderState {
  /// Nothing recording; the microphone is not held for a meeting.
  idle,

  /// Loading its models and opening the microphone.
  starting,

  /// Listening, and writing down what is said as it goes.
  recording,

  /// Told to stop: finishing what was being said and telling the voices
  /// apart.
  finishing,

  /// It could not record, or stopped by itself: [MeetingRecorder.problem]
  /// says why.
  failed,
}

/// The recorder's program, running: what it says, a line of JSON at a time,
/// a way to tell it things, and a way to make it go.
class MeetingWorker {
  MeetingWorker({required this.lines, required this.send, required this.kill});

  /// See `deploy/meeting_recorder.py` for what they say.
  final Stream<String> lines;
  final void Function(Map<String, Object?> message) send;
  final Future<void> Function() kill;
}

/// Starts the recorder's program with [args]. Injectable so the service can
/// be tested without one.
typedef MeetingWorkerOpener = Future<MeetingWorker> Function(List<String> args);

/// Records a meeting on the panel and writes down what is said, as it is
/// said — for an add-on, such as the note taker, to make notes of.
///
/// The hearing is done by `deploy/meeting_recorder.py`, with the same
/// speech engine as voice control, on the Pi itself. It runs only while
/// recording. The sound never leaves it and is never written down: only
/// the words come out, each line as it is heard, and when the recording
/// stops, which voice said which. Voice control goes on listening for "hey
/// canvas" meanwhile; PipeWire lets both hear the same microphone.
///
/// One recording at a time. Offered to add-ons as a `MeetingRecorder`
/// (see `AddonHost.find`).
class MeetingRecorder extends ChangeNotifier {
  MeetingRecorder({MeetingWorkerOpener? open, DateTime Function()? clock})
    : _open = open ?? _startWorker,
      _clock = clock ?? DateTime.now;

  final MeetingWorkerOpener _open;
  final DateTime Function() _clock;

  MeetingWorker? _worker;
  StreamSubscription<String>? _sub;
  Completer<MeetingHeard?>? _stopped;
  final _heard = StreamController<HeardLine>.broadcast();

  /// Starts the notes of a meeting, or stops them, for a key elsewhere —
  /// a StreamerDeck key. Set by the add-on that takes the notes (the Note
  /// taker); null while there is none.
  Future<void> Function()? startOrStop;

  RecorderState _state = RecorderState.idle;
  RecorderState get state => _state;

  /// Whether it is busy with a recording: starting, recording or finishing.
  bool get busy =>
      _state == RecorderState.starting ||
      _state == RecorderState.recording ||
      _state == RecorderState.finishing;

  /// Why it could not record, or stopped, when [state] is
  /// [RecorderState.failed].
  String? get problem => _problem;
  String? _problem;

  /// How loud the room is now, 0 to 1, while recording.
  double get level => _level;
  double _level = 0;

  /// What has been heard so far in this recording — or the last one, until
  /// the next starts.
  List<HeardLine> get lines => List.unmodifiable(_lines);
  final _lines = <HeardLine>[];

  /// Each line as it is heard.
  Stream<HeardLine> get heard => _heard.stream;

  /// When the microphone opened; null before it has.
  DateTime? get since => _since;
  DateTime? _since;

  /// How long it has been recording.
  Duration get elapsed {
    final since = _since;
    return since == null ? Duration.zero : _clock().difference(since);
  }

  /// Whether this machine has what it takes: the voice engine's Python and
  /// the recorder's program. The models it needs as well are checked by the
  /// program itself, which says what to run when one is missing.
  static bool get installed =>
      File(VoiceService.python).existsSync() &&
      File(VoiceService.deployFile('meeting_recorder.py')).existsSync();

  /// Starts recording from [microphone] — one of [microphones], by its
  /// name; the default one when null. [speakers], when known, is how many
  /// voices to tell apart. False when it is already busy, or the program
  /// could not be started ([problem] says why).
  Future<bool> start({String? microphone, int? speakers}) async {
    if (busy) return false;
    _lines.clear();
    _since = null;
    _level = 0;
    _speakers = 0;
    _problem = null;
    _set(RecorderState.starting);
    final MeetingWorker worker;
    try {
      worker = await _open([
        if (microphone != null && microphone.isNotEmpty) ...[
          '--target',
          microphone,
        ],
        if (speakers != null && speakers > 0) ...['--speakers', '$speakers'],
      ]);
    } catch (e) {
      debugPrint('Meeting recorder: could not start: $e');
      _fail(
        e is ProcessException && e.message.isNotEmpty
            ? e.message
            : 'The recorder could not start.',
      );
      return false;
    }
    _worker = worker;
    _sub = worker.lines.listen(
      _onLine,
      onDone: _onGone,
      onError: (Object e) => debugPrint('Meeting recorder: $e'),
    );
    return true;
  }

  /// Stops recording, and gives back what was heard once the voices have
  /// been told apart. Null when nothing was recording.
  Future<MeetingHeard?> stop() {
    final worker = _worker;
    if (worker == null || !busy) return Future.value(null);
    final stopped = _stopped ??= Completer<MeetingHeard?>();
    if (_state != RecorderState.finishing) {
      worker.send({'stop': true});
      _set(RecorderState.finishing);
    }
    return stopped.future;
  }

  /// Stops recording and throws away what was heard.
  Future<void> cancel() async {
    final worker = _worker;
    _worker = null;
    await _sub?.cancel();
    _sub = null;
    if (worker != null) {
      worker.send({'cancel': true});
      await worker.kill();
    }
    _lines.clear();
    _since = null;
    _level = 0;
    _finish(null);
    _set(RecorderState.idle);
  }

  /// Back to idle after a failure has been seen.
  void dismiss() {
    if (_state != RecorderState.failed) return;
    _problem = null;
    _set(RecorderState.idle);
  }

  void _onLine(String line) {
    final Object? message;
    try {
      message = jsonDecode(line);
    } catch (_) {
      return; // Not one of its lines: a library talking.
    }
    if (message is! Map) return;
    switch (message['event']) {
      case 'ready':
        _since = _clock();
        _set(RecorderState.recording);
      case 'level':
        final value = message['value'];
        if (value is num) {
          _level = value.toDouble().clamp(0.0, 1.0);
          notifyListeners();
        }
      case 'segment':
        final heard = HeardLine.fromJson(message);
        if (heard == null) return;
        _lines.add(heard);
        _heard.add(heard);
        notifyListeners();
      case 'stopping':
        _set(RecorderState.finishing);
      case 'speakers':
        final of = message['of'];
        if (of is Map) {
          for (final line in _lines) {
            final who = of['${line.id}'];
            if (who is int) line.speaker = who;
          }
        }
        final count = message['count'];
        _speakers = count is int ? count : 0;
      case 'done':
        final seconds = message['seconds'];
        _finish(
          MeetingHeard(
            lines: List.of(_lines),
            speakers: _speakers,
            length: seconds is num
                ? Duration(milliseconds: (seconds * 1000).round())
                : elapsed,
          ),
        );
        _release();
        _level = 0;
        _set(RecorderState.idle);
      case 'error':
        final why = message['message'];
        _problem = why is String && why.isNotEmpty
            ? why
            : 'The recorder stopped.';
    }
  }

  int _speakers = 0;

  /// The program has gone: after "done", as it should; otherwise by itself,
  /// and what it heard until then is all there is.
  void _onGone() {
    if (_worker == null) return; // cancelled, or done
    _release();
    final heard = _lines.isEmpty
        ? null
        : MeetingHeard(
            lines: List.of(_lines),
            speakers: 0,
            length: Duration(milliseconds: (_lines.last.end * 1000).round()),
            complete: false,
          );
    _finish(heard);
    _fail(_problem ?? 'The recorder stopped by itself.');
  }

  void _release() {
    _worker = null;
    unawaited(_sub?.cancel());
    _sub = null;
  }

  void _finish(MeetingHeard? heard) {
    final stopped = _stopped;
    _stopped = null;
    if (stopped != null && !stopped.isCompleted) stopped.complete(heard);
  }

  void _fail(String why) {
    _problem = why;
    _level = 0;
    _set(RecorderState.failed);
  }

  void _set(RecorderState to) {
    _state = to;
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(cancel());
    unawaited(_heard.close());
    super.dispose();
  }

  /// The microphones PipeWire has, the default first. Empty when it cannot
  /// be asked.
  static Future<List<Microphone>> microphones() async {
    try {
      final r = await Process.run('pw-dump', const []);
      if (r.exitCode != 0) return const [];
      return microphonesIn('${r.stdout}');
    } catch (_) {
      return const [];
    }
  }

  /// The microphones in [dump], what `pw-dump` printed.
  @visibleForTesting
  static List<Microphone> microphonesIn(String dump) {
    final Object? all;
    try {
      all = jsonDecode(dump);
    } catch (_) {
      return const [];
    }
    if (all is! List) return const [];
    String? fallback;
    for (final o in all) {
      if (o is! Map || o['type'] != 'PipeWire:Interface:Metadata') continue;
      final props = o['props'];
      if (props is! Map || props['metadata.name'] != 'default') continue;
      final entries = o['metadata'];
      if (entries is! List) continue;
      for (final e in entries) {
        if (e is! Map || e['key'] != 'default.audio.source') continue;
        final value = e['value'];
        if (value is Map && value['name'] is String) fallback = value['name'];
      }
    }
    final found = <Microphone>[];
    for (final o in all) {
      if (o is! Map || o['type'] != 'PipeWire:Interface:Node') continue;
      final info = o['info'];
      final props = info is Map ? info['props'] : null;
      if (props is! Map || props['media.class'] != 'Audio/Source') continue;
      final name = props['node.name'];
      if (name is! String || name.isEmpty) continue;
      final description = props['node.description'];
      found.add(
        Microphone(
          name: name,
          description: description is String && description.isNotEmpty
              ? description
              : name,
          isDefault: name == fallback,
        ),
      );
    }
    found.sort((a, b) => (b.isDefault ? 1 : 0) - (a.isDefault ? 1 : 0));
    return found;
  }

  static Future<MeetingWorker> _startWorker(List<String> args) async {
    final python = VoiceService.python;
    final script = VoiceService.deployFile('meeting_recorder.py');
    if (!File(python).existsSync() || !File(script).existsSync()) {
      throw ProcessException(
        python,
        [script],
        'The speech engine is not installed: run '
        'install.sh --voice on the panel.',
      );
    }
    // Below the panel's own work, as the listener is: a dropped frame on
    // the wall is worse than a line written a moment later.
    final process = await Process.start('nice', [
      '-n', '10', python, script, ...args, //
    ]);
    unawaited(process.stderr.drain<void>().catchError((_) {}));
    unawaited(process.stdin.done.catchError((_) {}));
    return MeetingWorker(
      lines: process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter()),
      send: (message) {
        try {
          process.stdin.writeln(jsonEncode(message));
        } catch (e) {
          debugPrint('Meeting recorder: could not tell it: $e');
        }
      },
      kill: () async {
        process.kill();
        await process.exitCode;
      },
    );
  }
}
