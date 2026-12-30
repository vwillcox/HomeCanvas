import 'package:flutter/foundation.dart';

import 'dashboard_model.dart';
import 'schedule.dart';

/// The widget type of a smart slot: one place on the dashboard shared by
/// several widgets, showing the first whose condition is true.
const String smartSlotType = 'smart_slot';

/// The slot's options: its widgets, in order, and how many seconds one stays
/// once its condition has stopped being true.
const String slotWidgetsKey = 'widgets';
const String slotLingerKey = 'linger';
const int slotLingerDefault = 60;

/// When a slot shows one of its widgets.
@immutable
class SlotCondition {
  const SlotCondition({
    this.kind = always,
    this.entity = '',
    this.not = false,
    this.state = 'on',
    this.schedule = Schedule.always,
  });

  final String kind;

  /// For [homeAssistant]: the entity, and the state it is in — or, with
  /// [not], is not in. Several states are split by commas.
  final String entity;
  final bool not;
  final String state;

  /// For [time].
  final Schedule schedule;

  static const always = 'always';
  static const musicAssistant = 'music_assistant';
  static const spotify = 'spotify';
  static const phone = 'phone';

  /// Spotify or a phone: whatever the Now playing widget has to show.
  static const music = 'music';
  static const homeAssistant = 'ha_state';
  static const time = 'time';

  /// Whether Home Assistant has to be asked.
  bool get asksHomeAssistant => kind == musicAssistant || kind == homeAssistant;

  /// Whether it is about something going on, which can stop and start again
  /// a moment later — a gap between songs — rather than the clock.
  bool get isHappening => kind != always && kind != time;

  static SlotCondition fromJson(Object? j) => j is! Map
      ? const SlotCondition()
      : SlotCondition(
          kind: '${j['kind'] ?? always}',
          entity: '${j['entity'] ?? ''}',
          not: j['not'] == true,
          state: '${j['state'] ?? 'on'}',
          schedule: Schedule.fromJson(j),
        );

  /// Whether it is true, given [facts]. A kind from a newer version never
  /// is, so its widget is passed over rather than stuck on.
  bool holds(SlotFacts facts) => switch (kind) {
    always => true,
    musicAssistant => facts.musicAssistant,
    spotify => facts.spotify,
    phone => facts.phone,
    music => facts.spotify || facts.phone,
    homeAssistant => _inState(facts.stateOf(entity)),
    time => schedule.activeAt(facts.now),
    _ => false,
  };

  /// An entity that is not there, or not answering, is in no state: neither
  /// "is" nor "is not" is true of it.
  bool _inState(String? now) {
    if (now == null || now == 'unavailable' || now == 'unknown') return false;
    final wanted = state
        .split(',')
        .map((s) => s.trim().toLowerCase())
        .where((s) => s.isNotEmpty);
    if (wanted.isEmpty) return false;
    return wanted.contains(now.toLowerCase()) != not;
  }
}

/// What conditions are judged by.
@immutable
class SlotFacts {
  const SlotFacts({
    required this.now,
    this.musicAssistant = false,
    this.spotify = false,
    this.phone = false,
    this.stateOf = _none,
  });

  final DateTime now;
  final bool musicAssistant;
  final bool spotify;
  final bool phone;

  /// A Home Assistant entity's state, or null when it cannot be told.
  final String? Function(String entity) stateOf;

  static String? _none(String _) => null;
}

/// One of a slot's widgets: what it is, and when it is shown.
@immutable
class SlotEntry {
  const SlotEntry({required this.widget, required this.when});

  /// The widget as it would be on the grid: in the slot's place, in its
  /// font, with settings of its own.
  final DashboardWidgetConfig widget;
  final SlotCondition when;

  String get id => widget.id;

  /// The widgets of [slot], in order. One not chosen yet is left out, and so
  /// is a slot in a slot.
  static List<SlotEntry> of(DashboardWidgetConfig slot) {
    final rows = slot.options[slotWidgetsKey];
    if (slot.type != smartSlotType || rows is! List) return const [];
    return [
      for (final row in rows.whereType<Map>())
        if ('${row['id'] ?? ''}'.isNotEmpty &&
            '${row['type'] ?? ''}'.isNotEmpty &&
            row['type'] != smartSlotType)
          SlotEntry(
            when: SlotCondition.fromJson(row['when']),
            widget: DashboardWidgetConfig(
              id: '${row['id']}',
              type: '${row['type']}',
              x: slot.x,
              y: slot.y,
              width: slot.width,
              height: slot.height,
              page: slot.page,
              fontFamily: slot.fontFamily,
              fontScale: slot.fontScale,
              schedule: slot.schedule,
              // The saved map itself, not a copy: putting a key back in it
              // (see DashboardService.keepSecrets) puts it back in the slot.
              options: (row['options'] as Map?)?.cast<String, dynamic>(),
            ),
          ),
    ];
  }

  static Duration lingerOf(DashboardWidgetConfig slot) {
    final v = slot.options[slotLingerKey];
    return Duration(
      seconds: (v is num ? v.toInt() : slotLingerDefault).clamp(0, 3600),
    );
  }
}

/// Which of a slot's widgets is showing, and what it needs to remember to
/// choose the next.
class SlotChooser {
  /// The id of the one showing, or null for none.
  String? get showing => _showing;
  String? _showing;

  /// When each last had its condition true, and when it last became so.
  final _held = <String, DateTime>{};
  final _since = <String, DateTime>{};

  static final _all = <String, SlotChooser>{};

  /// The one for the slot with this id. Kept apart from the widget, so that
  /// a slot brought close, or come back to on its page, carries on from
  /// where it was.
  static SlotChooser forSlot(String id) => _all[id] ??= SlotChooser();

  /// The widget of [slot] that was last chosen to be shown, if it is a slot.
  static DashboardWidgetConfig? showingIn(DashboardWidgetConfig slot) {
    if (slot.type != smartSlotType) return null;
    final id = _all[slot.id]?.showing;
    return SlotEntry.of(slot).where((e) => e.id == id).firstOrNull?.widget;
  }

  /// Chooses from [entries]: the first whose condition is true.
  ///
  /// One higher up takes over at once. Falling back to one lower down waits
  /// until the one showing has been over for [linger], so a gap between two
  /// songs does not flash up a photo — unless something else has started
  /// since, as when music is stopped in one place and put on in another.
  SlotEntry? choose(List<SlotEntry> entries, SlotFacts facts, Duration linger) {
    final now = facts.now;
    final before = {..._held};
    var first = -1, current = -1;
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      if (e.id == _showing) current = i;
      if (e.when.holds(facts)) {
        if (first < 0) first = i;
        _since.putIfAbsent(e.id, () => now);
        _held[e.id] = now;
      } else {
        _since.remove(e.id);
      }
    }
    var chosen = first;
    if (current >= 0 && current != first && (first < 0 || current < first)) {
      final was = entries[current];
      final last = before[was.id];
      final over = last == null || now.difference(last) >= linger;
      final started =
          first >= 0 &&
          entries[first].when.isHappening &&
          last != null &&
          _since[entries[first].id]!.isAfter(last);
      if (was.when.isHappening && !over && !started) chosen = current;
    }
    final entry = chosen < 0 ? null : entries[chosen];
    _showing = entry?.id;
    return entry;
  }
}
