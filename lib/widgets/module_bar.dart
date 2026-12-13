import 'dart:io';

import 'package:flutter/material.dart';
import '../look.dart';
import 'package:provider/provider.dart';

import '../screens/dashboard_screen.dart';
import '../screens/locked_folder_screen.dart';
import '../screens/pin_screen.dart';
import '../screens/settings_screen.dart';
import '../services/camera_service.dart';
import '../services/config_service.dart';
import '../services/locked_folder_service.dart';
import 'glass.dart';
import 'pause_when_hidden.dart';
import 'shown_timers.dart';
import '../l10n/l10n.dart';

/// The kiosk's top-level places.
/// The pill of buttons at the top right of the dashboard: the way to the
/// kiosk's other parts, and the handful of switches worth having one tap
/// away. The dashboard is the first screen, so this is the kiosk's own bar.
class ModuleBar extends StatefulWidget {
  const ModuleBar({
    super.key,
    this.onRefresh,
    this.colour,
    this.accent,
    this.onAgain,
  });

  /// What touching the lit Dashboard button does: every page at once.
  /// Nothing, unless given.
  final VoidCallback? onAgain;

  /// Shown as a Refresh button when given.
  final VoidCallback? onRefresh;

  /// Icon colour. White on the kiosk's own screens; the dashboard passes its
  /// theme's, so the bar reads under a light theme too.
  /// The theme's text colour unless given.
  final Color? colour;

  /// The lit button's colour. The app's accent unless given.
  final Color? accent;

  @override
  State<ModuleBar> createState() => _ModuleBarState();
}

/// The TV remote app's window, as the compositor knows it.
const String tvRemoteAppId = 'com.vwillcox.vidaa_remote';

/// Brings the TV remote app to the front. Quietly nothing without wlrctl,
/// or with the remote not running.
Future<void> focusTvRemote() async {
  try {
    await Process.run('wlrctl', ['toplevel', 'focus', 'app_id:$tvRemoteAppId']);
  } catch (_) {}
}

/// lcarsOS's shell, when the panel runs lcarsOS.
const String lcarsShell = '/usr/bin/lcars-shell';

/// Leaves full screen for the LCARS desktop: lcarsOS's bar, window frames and
/// other stations show, with the dashboard in its tile (MAX there brings it
/// back). An lcarsOS too old for `desktop` opens its app tray instead.
Future<void> showLcarsDesktop() async {
  try {
    final r = await Process.run(lcarsShell, ['desktop']);
    if (r.exitCode != 0) await Process.run(lcarsShell, ['launcher', 'open']);
  } catch (_) {}
}

class _ModuleBarState extends State<ModuleBar>
    with PauseWhenHidden, ShownTimers {
  /// Whether the TV remote app is running, so its button only appears when
  /// it can actually flip to it.
  bool _remoteRunning = false;

  /// Whether this is lcarsOS, so there is an LCARS desktop to go to.
  final bool _lcars = File(lcarsShell).existsSync();
  @override
  void initState() {
    super.initState();
    _checkRemote();
    // A process started to ask, so not often, and only while the bar can
    // be seen: every 4 seconds it was fifteen processes a minute, all day.
    everyWhileShown(const Duration(seconds: 10), _checkRemote);
  }

  /// Detect the remote's window via wlrctl; hide the button if wlrctl is
  /// missing or the remote isn't running.
  Future<void> _checkRemote() async {
    var running = false;
    try {
      final r = await Process.run('wlrctl', ['toplevel', 'list']);
      running =
          r.exitCode == 0 &&
          (r.stdout as String)
              .split('\n')
              .any((line) => line.startsWith('$tvRemoteAppId:'));
    } catch (_) {
      running = false;
    }
    if (mounted && running != _remoteRunning) {
      setState(() => _remoteRunning = running);
    }
  }

  /// The albums tile: its page, and the tile brought close.
  void _toPhotos() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    DashboardScreen.showPhotos(context.read<ConfigService>().config.dashboard);
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent ?? Theme.of(context).colorScheme.primary;
    final c = widget.colour ?? context.look.textPrimary;
    // Only with an albums tile to go to: the photos are an add-on.
    final photos =
        DashboardScreen.photosTile(
          context.watch<ConfigService>().config.dashboard,
        ) !=
        null;
    final camera = context.watch<CameraService>();

    return Glass(
      strip: true,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The dashboard, lit: it is where the bar is. Touched, every page
          // at once.
          PillIconButton(
            icon: Icons.dashboard_outlined,
            tooltip: tr('modules.dashboard', 'Dashboard'),
            colour: accent,
            selected: true,
            selectedColour: accent,
            onPressed: widget.onAgain,
          ),
          if (photos)
            PillIconButton(
              icon: Icons.photo_library_outlined,
              tooltip: tr('modules.photos', 'Photos'),
              colour: c,
              onPressed: _toPhotos,
            ),
          if (_remoteRunning)
            PillIconButton(
              icon: Icons.settings_remote,
              tooltip: tr('modules.tvRemote', 'TV Remote'),
              colour: c,
              onPressed: focusTvRemote,
            ),
          if (_lcars)
            PillIconButton(
              icon: Icons.desktop_windows_outlined,
              tooltip: tr('modules.lcarsDesktop', 'LCARS desktop'),
              colour: c,
              onPressed: showLcarsDesktop,
            ),
          // A hairline between "where to go" and "what to switch".
          Container(
            width: 1,
            height: 34,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            color: c.withValues(alpha: 0.18),
          ),
          if (context.watch<LockedFolderService>().canUse)
            PillIconButton(
              icon: Icons.lock_outline,
              tooltip: tr('modules.lockedFolder', 'Locked Folder'),
              colour: c,
              onPressed: () => openLockedFolder(context),
            ),
          if (camera.isConfigured)
            PillIconButton(
              icon: camera.isOpen
                  ? Icons.videocam_off_outlined
                  : Icons.videocam_outlined,
              tooltip: tr('modules.camera', 'Camera'),
              colour: c,
              onPressed: camera.toggleOpen,
            ),
          DndSwitch(colour: c, accent: accent),
          if (widget.onRefresh != null)
            PillIconButton(
              icon: Icons.refresh,
              tooltip: tr('modules.refresh', 'Refresh'),
              colour: c,
              onPressed: widget.onRefresh,
            ),
          PillIconButton(
            icon: Icons.settings_outlined,
            tooltip: tr('modules.settings', 'Settings'),
            colour: c,
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
    );
  }
}

/// Asks for the PIN, unlocks, and opens the Locked Folder — from wherever the
/// module bar is.
Future<void> openLockedFolder(BuildContext context) async {
  final locked = context.read<LockedFolderService>();
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final pin = await navigator.push<String>(
    MaterialPageRoute(
      builder: (_) => PinScreen(
        title: tr('modules.lockedFolder', 'Locked Folder'),
        subtitle: tr(
          'modules.enterYourImmichLockedFolder',
          'Enter your Immich Locked Folder PIN',
        ),
      ),
    ),
  );
  if (pin == null || !context.mounted) return;

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: CircularProgressIndicator()),
  );
  final result = await locked.unlock(pin);
  navigator.pop(); // dismiss loading

  void say(String m) => messenger.showSnackBar(SnackBar(content: Text(m)));
  switch (result) {
    case UnlockResult.success:
      navigator.push(
        MaterialPageRoute(builder: (_) => const LockedFolderScreen()),
      );
    case UnlockResult.wrongPin:
      say(tr('modules.incorrectPin', 'Incorrect PIN'));
    case UnlockResult.notConfigured:
      say(
        tr(
          'modules.lockedFolderLoginIsNot',
          'Locked Folder login is not configured',
        ),
      );
    case UnlockResult.error:
      say(
        tr(
          'modules.couldNotSignInTo',
          'Could not sign in to Immich for the Locked Folder',
        ),
      );
  }
}

/// Do Not Disturb: mutes every sound the panel makes by itself — the chime,
/// speech, the news reader and the timers — without changing their volumes.
/// A "slider" rather than an icon button
/// since that's specifically what was asked for, kept in the top bar so it's
/// reachable in one tap rather than buried in Settings.
class DndSwitch extends StatelessWidget {
  const DndSwitch({super.key, this.colour, this.accent});

  /// The theme's text colour unless given.
  final Color? colour;

  /// The switch's "on" colour — the dashboard theme's accent, so it does not
  /// stay the app's blue beside a theme's own. Null for the app's.
  final Color? accent;

  /// The app's switch, in [accent]: the track in the accent and the knob a
  /// deeper shade of it, as the app's own pairs a pale blue with a deep one.
  /// Left alone where the accent is the app's anyway.
  ThemeData _themed(ThemeData app) {
    final a = accent;
    if (a == null || a == app.colorScheme.primary) return app;
    final deep = HSLColor.fromColor(a).withLightness(0.45).toColor();
    return app.copyWith(
      colorScheme: app.colorScheme.copyWith(primary: a),
      switchTheme: app.switchTheme.copyWith(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? deep : Colors.grey,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = colour ?? context.look.textPrimary;
    final config = context.watch<ConfigService>();
    final muted = config.config.shareInbox.dndMuted;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            muted
                ? Icons.notifications_off_outlined
                : Icons.notifications_outlined,
            color: muted ? c.withValues(alpha: 0.54) : c,
            size: 26,
          ),
          Theme(
            data: _themed(Theme.of(context)),
            child: Switch(
              value: !muted,
              onChanged: (on) {
                config.config.shareInbox.dndMuted = !on;
                config.save();
              },
            ),
          ),
        ],
      ),
    );
  }
}
