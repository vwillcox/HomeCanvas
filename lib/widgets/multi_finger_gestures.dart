import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../look.dart';
import '../services/brightness_service.dart';
import 'glass.dart';

/// A way three fingers went across the screen.
enum ChordSwipe { up, down, left, right }

/// What two or three fingers turned out to be doing, as [FingerChords]
/// tells it.
sealed class ChordEvent {
  const ChordEvent();
}

/// Two fingers began to move together along [axis].
class ChordAdjustStart extends ChordEvent {
  const ChordAdjustStart(this.axis);
  final Axis axis;
}

/// Two fingers moved [by] logical pixels along [axis]: positive is to the
/// right, or up — more, either way.
class ChordAdjust extends ChordEvent {
  const ChordAdjust(this.axis, this.by);
  final Axis axis;
  final double by;
}

/// The two fingers let go.
class ChordAdjustEnd extends ChordEvent {
  const ChordAdjustEnd(this.axis);
  final Axis axis;
}

/// Two fingers touched and let go, without moving.
class ChordTap extends ChordEvent {
  const ChordTap();
}

/// Three fingers went across the screen, [direction].
class ChordSwiped extends ChordEvent {
  const ChordSwiped(this.direction);
  final ChordSwipe direction;
}

enum _Phase {
  /// No fingers, or one: nothing of ours.
  idle,

  /// Two or three fingers down, not yet moved enough to say what for.
  pending,

  /// Two fingers moving together along an axis.
  adjusting,

  /// Done with, one way or another, until every finger is off: a tap or a
  /// swipe already acted on, fingers drawn together or apart (the
  /// dashboard's pinch, not ours), or more fingers than we know.
  done,
}

/// Works out, from where each finger is, what two or three fingers are
/// doing. Knows nothing of widgets, so it can be tested by itself: fed each
/// finger going down, moving and coming up, it says what that amounted to.
class FingerChords {
  FingerChords({
    this.slop = 24,
    this.swipe = 90,
    this.tapTime = const Duration(milliseconds: 300),
  });

  /// How far fingers move, in logical pixels, before it counts as moving.
  final double slop;

  /// How far three fingers go before it is a swipe.
  final double swipe;

  /// The longest a two-finger tap lasts.
  final Duration tapTime;

  final Map<int, Offset> _start = {};
  final Map<int, Offset> _now = {};
  final Map<int, Duration> _downAt = {};
  _Phase _phase = _Phase.idle;
  int _most = 0;
  Axis? _axis;
  Offset _last = Offset.zero;
  double _spread = 0;

  /// Fingers on the screen now.
  int get fingers => _now.length;

  /// Two fingers moving together, setting a level.
  bool get adjusting => _phase == _Phase.adjusting;

  /// Two or three fingers down, and still ours: what they touch should not
  /// also take them as a tap, a scroll or a page turned.
  bool get claims =>
      fingers >= 2 && (_phase == _Phase.pending || _phase == _Phase.adjusting);

  List<ChordEvent> down(int id, Offset at, Duration time) {
    final events = <ChordEvent>[];
    if (_now.isEmpty) _reset();
    _now[id] = at;
    _start[id] = at;
    _downAt[id] = time;
    final n = _now.length;
    if (n > _most) _most = n;
    switch (n) {
      case 2 || 3 when _phase == _Phase.idle || _phase == _Phase.pending:
        // Measured from now, with every finger down.
        _phase = _Phase.pending;
        _start.addAll(_now);
        _spread = _spreadNow();
      case 1:
        break;
      default:
        // A third finger on two already setting a level, or a fourth.
        if (_phase == _Phase.adjusting) events.add(ChordAdjustEnd(_axis!));
        _phase = _Phase.done;
    }
    return events;
  }

  List<ChordEvent> move(int id, Offset at, Duration time) {
    if (!_now.containsKey(id)) return const [];
    _now[id] = at;
    final n = _now.length;
    switch (_phase) {
      case _Phase.pending when n == 2:
        final moved = _centroid(_now) - _centroid(_start);
        final pinched = (_spreadNow() - _spread).abs();
        if (pinched > slop * 1.5 && pinched > moved.distance) {
          // Drawn together or apart: the dashboard's pinch.
          _phase = _Phase.done;
          return const [];
        }
        if (moved.distance <= slop) return const [];
        final axis = moved.dx.abs() >= moved.dy.abs()
            ? Axis.horizontal
            : Axis.vertical;
        _axis = axis;
        _phase = _Phase.adjusting;
        _last = _centroid(_now);
        return [ChordAdjustStart(axis), ChordAdjust(axis, _along(axis, moved))];
      case _Phase.pending when n == 3:
        final moved = _centroid(_now) - _centroid(_start);
        if (moved.distance <= swipe) return const [];
        _phase = _Phase.done;
        final direction = moved.dx.abs() >= moved.dy.abs()
            ? (moved.dx > 0 ? ChordSwipe.right : ChordSwipe.left)
            : (moved.dy > 0 ? ChordSwipe.down : ChordSwipe.up);
        return [ChordSwiped(direction)];
      case _Phase.adjusting when n == 2:
        final c = _centroid(_now);
        final by = _along(_axis!, c - _last);
        _last = c;
        return by == 0 ? const [] : [ChordAdjust(_axis!, by)];
      default:
        return const [];
    }
  }

  /// A finger off the screen, or taken away from us ([cancelled]).
  List<ChordEvent> up(int id, Duration time, {bool cancelled = false}) {
    if (!_now.containsKey(id)) return const [];
    final events = <ChordEvent>[];
    final wasTwo = _now.length == 2;
    switch (_phase) {
      case _Phase.adjusting:
        events.add(ChordAdjustEnd(_axis!));
        _phase = _Phase.done;
      case _Phase.pending:
        final quick =
            time - _downAt.values.reduce((a, b) => a < b ? a : b) <=
            tapTime + const Duration(milliseconds: 150);
        final still = _now.keys.every(
          (k) => (_now[k]! - _start[k]!).distance <= slop,
        );
        if (!cancelled && wasTwo && _most == 2 && quick && still) {
          events.add(const ChordTap());
        }
        _phase = _Phase.done;
      case _Phase.idle || _Phase.done:
        break;
    }
    _now.remove(id);
    if (_now.isEmpty) _reset();
    return events;
  }

  void _reset() {
    _start.clear();
    _now.clear();
    _downAt.clear();
    _phase = _Phase.idle;
    _most = 0;
    _axis = null;
  }

  double _spreadNow() {
    final p = _now.values.toList();
    var most = 0.0;
    for (var i = 0; i < p.length; i++) {
      for (var j = i + 1; j < p.length; j++) {
        final d = (p[i] - p[j]).distance;
        if (d > most) most = d;
      }
    }
    return most;
  }

  static Offset _centroid(Map<int, Offset> points) {
    var sum = Offset.zero;
    for (final p in points.values) {
      sum += p;
    }
    return sum / points.length.toDouble();
  }

  /// Along [axis], more being right or up.
  static double _along(Axis axis, Offset d) =>
      axis == Axis.horizontal ? d.dx : -d.dy;
}

/// What a gesture did, to show for a moment: [label] beside [icon].
typedef GestureSaid = ({IconData icon, String label});

/// What the gestures do, given by whoever owns the services.
class GestureActions {
  const GestureActions({
    required this.brightness,
    required this.setBrightness,
    required this.volume,
    required this.readVolume,
    required this.setVolume,
    required this.playPause,
    required this.nextTrack,
    required this.previousTrack,
    required this.screenOff,
    required this.listen,
  });

  /// The backlight now, in percent.
  final int Function() brightness;
  final void Function(int percent) setBrightness;

  /// The main volume now, 0 to 1, and whether it is muted.
  final ({double level, bool muted}) Function() volume;

  /// Asks the panel for the main volume again; called as two fingers land,
  /// so it is fresh by the time they move.
  final VoidCallback readVolume;
  final void Function(double level) setVolume;

  /// Two fingers tapped. What it did, or null with nothing to play.
  final GestureSaid? Function() playPause;

  /// Three fingers to the left, and to the right.
  final GestureSaid? Function() nextTrack;
  final GestureSaid? Function() previousTrack;

  /// Three fingers down.
  final VoidCallback screenOff;

  /// Three fingers up. False when voice control can't listen.
  final bool Function() listen;
}

/// Two and three fingers anywhere on the panel:
///
/// * two across — brightness; two up and down — the main volume;
/// * two tapped — play or pause;
/// * three down — the screen off; three up — listen, as for "hey canvas";
/// * three to the left — the next track or station; to the right — back.
///
/// Over the whole app, so it works on any screen; away from anything that
/// uses two fingers itself, which is wrapped in [NoMultiFingerGestures].
///
/// Once two fingers are down they are claimed in the gesture arena, so what
/// they touch does not also take them as a tap, a scroll or a page turned.
/// The dashboard's pinch for its overview watches the fingers without the
/// arena, and is left to it: fingers drawn together are not ours.
class MultiFingerGestures extends StatefulWidget {
  const MultiFingerGestures({
    super.key,
    required this.actions,
    required this.child,
    this.enabled = true,
  });

  final GestureActions actions;
  final bool enabled;
  final Widget child;

  /// Fingers that came down on something using two fingers itself.
  static final Set<int> _handsOff = {};

  /// Two fingers setting a level: the dashboard holds back its pinch.
  static ValueListenable<bool> get busy => _busy;
  static final ValueNotifier<bool> _busy = ValueNotifier(false);

  @override
  State<MultiFingerGestures> createState() => _MultiFingerGesturesState();
}

/// Leaves two and three fingers on [child] to it: a photo pinched to zoom,
/// a keyboard typed on with two thumbs.
class NoMultiFingerGestures extends StatelessWidget {
  const NoMultiFingerGestures({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
    // Sees the finger before the gestures do: they are further up.
    onPointerDown: (e) => MultiFingerGestures._handsOff.add(e.pointer),
    child: child,
  );
}

class _MultiFingerGesturesState extends State<MultiFingerGestures> {
  final _chords = FingerChords();

  /// A finger here belongs to something else: nothing is done until every
  /// finger is off.
  bool _handsOff = false;

  /// A level being set by these fingers: it goes on until they lift, even
  /// if a finger added later is not ours.
  bool _setting = false;

  double _value = 0;
  final _shown = ValueNotifier<_Shown?>(null);
  final _visible = ValueNotifier(false);
  Timer? _hide;

  bool get _claims => widget.enabled && !_handsOff && _chords.claims;

  bool _wants(PointerDownEvent e) =>
      widget.enabled && !MultiFingerGestures._handsOff.contains(e.pointer);

  @override
  void dispose() {
    _hide?.cancel();
    _shown.dispose();
    _visible.dispose();
    MultiFingerGestures._busy.value = false;
    super.dispose();
  }

  void _down(PointerDownEvent e) {
    // A new gesture: whatever took the last one's fingers has let go. (A
    // single tap ends with this turned away in the arena, after the finger
    // is up.)
    if (_chords.fingers == 0) {
      _handsOff = false;
      _setting = false;
    }
    if (!_wants(e)) _handsOff = true;
    _act(_chords.down(e.pointer, e.position, e.timeStamp));
    if (_claims && _chords.fingers == 2) widget.actions.readVolume();
  }

  void _move(PointerMoveEvent e) =>
      _act(_chords.move(e.pointer, e.position, e.timeStamp));

  void _up(PointerEvent e) {
    _act(
      _chords.up(e.pointer, e.timeStamp, cancelled: e is PointerCancelEvent),
    );
    MultiFingerGestures._handsOff.remove(e.pointer);
    if (_chords.fingers == 0) {
      _handsOff = false;
      MultiFingerGestures._handsOff.clear();
    }
  }

  /// Something below took one of the fingers before two were down.
  void _lost() {
    if (!_setting) _handsOff = true;
  }

  void _act(List<ChordEvent> events) {
    if (events.isEmpty || !widget.enabled) return;
    final size = MediaQuery.sizeOf(context);
    final a = widget.actions;
    for (final event in events) {
      if (_handsOff && !_setting) continue;
      switch (event) {
        case ChordAdjustStart(axis: Axis.horizontal):
          _setting = true;
          _value = a.brightness().toDouble();
          MultiFingerGestures._busy.value = true;
          _showBrightness();
        case ChordAdjustStart(axis: Axis.vertical):
          _setting = true;
          _value = a.volume().level;
          MultiFingerGestures._busy.value = true;
          _showVolume();
        case ChordAdjust(axis: Axis.horizontal, :final by):
          // Dimmest to brightest across 60% of the screen.
          _value = (_value + by / (size.width * 0.6) * 100).clamp(
            BrightnessService.minimum.toDouble(),
            100,
          );
          a.setBrightness(_value.round());
          _showBrightness();
        case ChordAdjust(axis: Axis.vertical, :final by):
          // Silent to full up 60% of the screen.
          _value = (_value + by / (size.height * 0.6)).clamp(0.0, 1.0);
          a.setVolume(_value);
          _showVolume();
        case ChordAdjustEnd():
          _setting = false;
          MultiFingerGestures._busy.value = false;
          _hideSoon(const Duration(milliseconds: 900));
        case ChordTap():
          _say(
            a.playPause() ??
                (
                  icon: Icons.music_off,
                  label: tr('gestures.nothingToPlay', 'Nothing to play'),
                ),
          );
        case ChordSwiped(direction: ChordSwipe.left):
          _say(a.nextTrack() ?? _nothingPlaying());
        case ChordSwiped(direction: ChordSwipe.right):
          _say(a.previousTrack() ?? _nothingPlaying());
        case ChordSwiped(direction: ChordSwipe.up):
          if (!a.listen()) {
            _say((
              icon: Icons.mic_off,
              label: tr('gestures.voiceOff', 'Voice control is off'),
            ));
          }
        case ChordSwiped(direction: ChordSwipe.down):
          // Nothing shown: it would be waiting, frozen, when the screen
          // came back.
          _hide?.cancel();
          _visible.value = false;
          a.screenOff();
      }
    }
  }

  GestureSaid _nothingPlaying() => (
    icon: Icons.music_off,
    label: tr('gestures.nothingPlaying', 'Nothing playing'),
  );

  void _showBrightness() => _show(
    _Shown(
      icon: Icons.brightness_6,
      label: tr('gestures.brightness', 'Brightness'),
      level: _value / 100,
    ),
  );

  void _showVolume() {
    final muted = widget.actions.volume().muted;
    _show(
      _Shown(
        icon: muted || _value == 0
            ? Icons.volume_off
            : _value < 0.5
            ? Icons.volume_down
            : Icons.volume_up,
        label: tr('gestures.volume', 'Volume'),
        level: muted ? 0 : _value,
      ),
    );
  }

  void _say(GestureSaid said) {
    _show(_Shown(icon: said.icon, label: said.label));
    _hideSoon(const Duration(milliseconds: 1400));
  }

  void _show(_Shown shown) {
    _hide?.cancel();
    _shown.value = shown;
    _visible.value = true;
  }

  void _hideSoon(Duration after) {
    _hide?.cancel();
    _hide = Timer(after, () => _visible.value = false);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _down,
          onPointerMove: _move,
          onPointerUp: _up,
          onPointerCancel: _up,
          child: RawGestureDetector(
            behavior: HitTestBehavior.translucent,
            gestures: {
              _ChordClaim: GestureRecognizerFactoryWithHandlers<_ChordClaim>(
                () => _ChordClaim(this),
                (_) {},
              ),
            },
            child: widget.child,
          ),
        ),
        IgnorePointer(
          child: ValueListenableBuilder<bool>(
            valueListenable: _visible,
            builder: (context, visible, _) => AnimatedOpacity(
              opacity: visible ? 1 : 0,
              duration: Duration(milliseconds: visible ? 90 : 260),
              child: ValueListenableBuilder<_Shown?>(
                valueListenable: _shown,
                builder: (context, shown, _) => shown == null
                    ? const SizedBox.shrink()
                    : Center(child: _Display(shown)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Claims two or three fingers in the gesture arena once [FingerChords]
/// says they are ours, so nothing beneath also acts on them. Only claims:
/// what the fingers do is followed by the Listener round it, which sees
/// every finger, claimed or not.
class _ChordClaim extends OneSequenceGestureRecognizer {
  // Any kind of pointer: Linux has reported touches as a mouse before (see
  // _AppScrollBehavior), and only fingers come two or three at once.
  _ChordClaim(this._owner);

  final _MultiFingerGesturesState _owner;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (!_owner._wants(event)) return;
    startTrackingPointer(event.pointer, event.transform);
  }

  @override
  void handleEvent(PointerEvent event) {
    // The Listener above has already seen this event, so the chords are up
    // to date. Accepting again takes in any finger added since.
    if (_owner._claims) resolve(GestureDisposition.accepted);
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void rejectGesture(int pointer) {
    _owner._lost();
    stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'multi-finger gestures';
}

class _Shown {
  const _Shown({required this.icon, required this.label, this.level});
  final IconData icon;
  final String label;

  /// 0 to 1, for a level being set; null for something done.
  final double? level;
}

/// The level being set, or what was done, in the middle of the screen.
class _Display extends StatelessWidget {
  const _Display(this.shown);
  final _Shown shown;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final level = shown.level;
    final words = TextStyle(
      color: look.textPrimary,
      fontSize: 26,
      fontWeight: FontWeight.w600,
    );
    // In the theme's own floating surface, as the voice indicator is: nearly
    // solid so it reads over photos and pages alike, a console's black panel
    // on LCARS, and in the theme's type. The material gives the words the
    // theme's font; without it they would fall back to the system's.
    return Material(
      type: MaterialType.transparency,
      child: SizedBox(
        width: level == null ? null : 380,
        child: Glass(
          radius: 28,
          tint: 0.5,
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(shown.icon, color: look.accent, size: 40),
                  const SizedBox(width: 16),
                  Flexible(child: Text(shown.label, maxLines: 2, style: words)),
                  if (level != null) ...[
                    const SizedBox(width: 16),
                    Text(
                      '${(level * 100).round()}%',
                      style: words.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
              if (level != null) ...[
                const SizedBox(height: 20),
                ClipRRect(
                  borderRadius: BorderRadius.circular(look.isLcars ? 0 : 6),
                  child: LinearProgressIndicator(
                    value: level.clamp(0.0, 1.0),
                    minHeight: 12,
                    backgroundColor: look.textPrimary.withValues(alpha: 0.18),
                    color: look.accent,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
