import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Runs a program and gives back what it printed: [Process.run] in the
/// kiosk, something canned in a test.
typedef VolumeRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

/// The panel's main volume: its default audio output, which everything the
/// panel plays goes through — music, the radio, videos, timers, the voice.
/// Each source keeps a level of its own as well (what "louder" changes);
/// this is the one over all of them.
///
/// Read and set with `wpctl`, PipeWire's own tool, on the default sink.
/// Set as a finger moves, so the calls are run one at a time and only the
/// latest level waits behind the one running: a slow `wpctl` never queues
/// up a backlog of levels the finger has already left behind.
class MainVolumeService extends ChangeNotifier {
  MainVolumeService({VolumeRunner? run}) : _run = run ?? Process.run;

  final VolumeRunner _run;

  static const _sink = '@DEFAULT_AUDIO_SINK@';

  double _level = 0.5;
  bool _muted = false;
  bool _known = false;

  /// 0 to 1, as `wpctl` shows it.
  double get level => _level;

  /// Muted at the output, whatever [level] says.
  bool get muted => _muted;

  /// Whether [level] has been read from the panel yet. Until it has, it is
  /// only a guess.
  bool get known => _known;

  double? _pending;
  bool _applying = false;

  /// [level] and [muted] as the panel has them now.
  Future<void> refresh() async {
    try {
      final r = await _run('wpctl', ['get-volume', _sink]);
      final read = parse('${r.stdout}');
      if (r.exitCode != 0 || read == null) return;
      _level = read.level;
      _muted = read.muted;
      _known = true;
      notifyListeners();
    } catch (e) {
      debugPrint('Main volume: could not read it: $e');
    }
  }

  /// A new level, 0 to 1, shown at once and passed on to the panel. Raising
  /// it from muted unmutes: whoever turns it up wants to hear it.
  void set(double level) {
    final v = level.clamp(0.0, 1.0);
    final unmute = _muted && v > 0;
    if (v == _level && !unmute) return;
    _level = v;
    if (unmute) _muted = false;
    notifyListeners();
    _pending = v;
    if (unmute) unawaited(_quietly(['set-mute', _sink, '0']));
    if (!_applying) unawaited(_apply());
  }

  Future<void> _apply() async {
    _applying = true;
    try {
      while (_pending != null) {
        final v = _pending!;
        _pending = null;
        await _quietly(['set-volume', _sink, v.toStringAsFixed(2)]);
      }
    } finally {
      _applying = false;
    }
  }

  Future<void> _quietly(List<String> arguments) async {
    try {
      final r = await _run('wpctl', arguments);
      if (r.exitCode != 0) {
        debugPrint('Main volume: wpctl ${arguments.first}: ${r.stderr}');
      }
    } catch (e) {
      debugPrint('Main volume: wpctl ${arguments.first}: $e');
    }
  }

  /// What `wpctl get-volume` printed — `Volume: 0.40`, with ` [MUTED]` when
  /// it is — as a level and whether muted; null for anything else.
  static ({double level, bool muted})? parse(String printed) {
    final m = RegExp(r'Volume:\s*([0-9.]+)').firstMatch(printed);
    final level = m == null ? null : double.tryParse(m.group(1)!);
    if (level == null) return null;
    return (level: level.clamp(0.0, 1.0), muted: printed.contains('[MUTED]'));
  }
}
