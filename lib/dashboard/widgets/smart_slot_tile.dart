import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../../services/home_assistant_service.dart';
import '../../services/now_playing_service.dart';
import '../../services/spotify_service.dart';
import '../../widgets/pause_when_hidden.dart';
import '../../widgets/shown_timers.dart';
import '../dashboard_model.dart';
import '../smart_slot.dart';
import '../widget_registry.dart';
import 'tile_bits.dart';

/// A smart slot, for the editor's palette and its settings form. It is drawn
/// by `DashboardTile`, which gives its place to the widget [SmartSlot]
/// chooses; what is built here is only for a slot with nothing in it.
final smartSlotWidgetType = DashboardWidgetType(
  type: smartSlotType,
  name: 'Smart slot',
  description:
      'Several widgets sharing one place. It shows the first whose condition '
      'is true: the player while music is on, photos when it is not.',
  glyph: '🔀',
  category: WidgetCategory.photosAndMedia,
  defaultWidth: 4,
  defaultHeight: 3,
  options: const [
    WidgetOption(
      key: slotWidgetsKey,
      label: 'Widgets, in order',
      kind: OptionKind.widgets,
      help:
          'The first one whose condition is true is shown. Put one that is '
          'always shown last, for when nothing else is.',
    ),
    WidgetOption(
      key: slotLingerKey,
      label: 'Seconds to wait before changing back',
      kind: OptionKind.number,
      defaultValue: slotLingerDefault,
      help:
          'How long a widget stays once what it was shown for has stopped, so '
          'a gap between songs does not change it.',
    ),
  ],
  preview: const [
    PreviewLine('🔀', scale: 0.3, centre: true),
    PreviewLine('Smart slot', scale: 0.12, muted: true, centre: true),
  ],
  build: (context, w) => TileMessage(
    SlotEntry.of(w.config).isEmpty
        ? tr(
            'widget.smart_slot.empty',
            'Choose this slot’s widgets in the editor',
          )
        : tr('widget.smart_slot.nothingNow', 'Nothing to show just now'),
    theme: w.theme,
  ),
);

/// Chooses which of [slot]'s widgets to show, and has [builder] draw it.
///
/// Watches only what the conditions are about, and only while it can be
/// seen. Home Assistant is asked from here: the widget that would otherwise
/// ask is not there until its music has been noticed.
class SmartSlot extends StatefulWidget {
  const SmartSlot({super.key, required this.slot, required this.builder});

  final DashboardWidgetConfig slot;

  /// Draws the widget chosen, or null when there is none to show.
  final Widget Function(DashboardWidgetConfig? chosen) builder;

  /// How often Home Assistant is asked, and the clock looked at. Just over
  /// the five seconds [HomeAssistantService.refresh] shares an answer for.
  static const every = Duration(seconds: 6);

  @override
  State<SmartSlot> createState() => _SmartSlotState();
}

class _SmartSlotState extends State<SmartSlot>
    with PauseWhenHidden, ShownTimers {
  SpotifyService? _spotify;
  NowPlayingService? _phone;
  HomeAssistantService? _ha;
  List<SlotEntry> _entries = const [];
  DashboardWidgetConfig? _chosen;

  @override
  void initState() {
    super.initState();
    _spotify = context.read<SpotifyService?>()?..addListener(_look);
    _phone = context.read<NowPlayingService?>()?..addListener(_look);
    _ha = context.read<HomeAssistantService?>()?..addListener(_look);
    _choose();
    everyWhileShown(SmartSlot.every, () {
      _ask();
      _look();
    });
    // Its answer tells every listener, which may not be during a build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _ask();
    });
  }

  @override
  void didUpdateWidget(SmartSlot old) {
    super.didUpdateWidget(old);
    _choose();
  }

  @override
  void dispose() {
    _spotify?.removeListener(_look);
    _phone?.removeListener(_look);
    _ha?.removeListener(_look);
    super.dispose();
  }

  void _ask() {
    final ha = _ha;
    if (ha == null || !ha.configured) return;
    if (_entries.any((e) => e.when.asksHomeAssistant)) unawaited(ha.refresh());
  }

  void _choose() {
    _entries = SlotEntry.of(widget.slot);
    _chosen = SlotChooser.forSlot(
      widget.slot.id,
    ).choose(_entries, _facts(), SlotEntry.lingerOf(widget.slot))?.widget;
  }

  /// Chooses again, and draws again only if that changed anything: Spotify
  /// says something every second that music plays.
  void _look() {
    if (!mounted || !shown) return;
    final was = _chosen?.id;
    _choose();
    if (_chosen?.id != was) setState(() {});
  }

  @override
  void onShownChanged(bool shown) {
    super.onShownChanged(shown);
    if (!shown) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  SlotFacts _facts() {
    final spotify = _spotify, phone = _phone;
    // One that has stopped answering says nothing, rather than what it last
    // said for ever.
    final ha = _ha?.error == null ? _ha : null;
    return SlotFacts(
      now: DateTime.now(),
      spotify: spotify != null && spotify.available && spotify.now.isPlaying,
      phone: phone != null && phone.available && phone.now.isPlaying,
      musicAssistant:
          ha != null &&
          ha.all.any(
            (e) =>
                e.domain == 'media_player' &&
                e.state == 'playing' &&
                // Music Assistant's own players say so.
                e.attributes.containsKey('mass_player_type'),
          ),
      stateOf: (id) => ha?.entity(id)?.state,
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 400),
    layoutBuilder: (current, previous) =>
        Stack(fit: StackFit.expand, children: [...previous, ?current]),
    child: KeyedSubtree(
      key: ValueKey(_chosen?.id),
      child: widget.builder(_chosen),
    ),
  );
}
