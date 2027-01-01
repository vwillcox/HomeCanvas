import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../l10n/l10n.dart';
import 'kiosk_browser.dart';
import 'voice_service.dart';

/// Runs a program to its end: [Process.run] in the kiosk, a stand-in in tests.
typedef GuestRunner =
    Future<ProcessResult> Function(String program, List<String> arguments);

/// The button over a full-screen Android app, while it is up.
abstract class GuestButton {
  /// A line for each touch. Done when the button has gone.
  Stream<void> get touches;
  void close();
}

/// Android apps with the whole screen, and the way back from them by touch.
///
/// They come from Waydroid as windows of their own, which cover the kiosk.
/// While one is in front a small button is kept above it
/// (`deploy/dashboard_button.py`): a touch brings the dashboard back and
/// leaves Android running, as it was.
///
/// On Hyprland they are given a workspace to themselves. Beside the kiosk on
/// its own workspace, a new window takes it out of full screen, and lcarsOS
/// then lays the two side by side.
class GuestScreen {
  GuestScreen({
    GuestRunner? run,
    Future<GuestButton> Function()? startButton,
    bool? hyprland,
    this.settle = const Duration(milliseconds: 300),
  }) : _run = run ?? Process.run,
       _startButton = startButton ?? _PythonButton.start,
       _hyprland =
           hyprland ??
           (Platform.environment['HYPRLAND_INSTANCE_SIGNATURE'] ?? '')
               .isNotEmpty;

  static final GuestScreen instance = GuestScreen();

  /// The Hyprland workspace Android apps are given.
  static const String workspace = 'android';

  final GuestRunner _run;
  final Future<GuestButton> Function() _startButton;
  final bool _hyprland;

  /// How long the compositor is given to say what is in front.
  final Duration settle;

  AppLifecycleListener? _watch;
  GuestButton? _button;

  /// Whether the button is wanted, which may change while it is starting.
  bool _wanted = false;
  bool _starting = false;

  /// Goes up each time the button comes down, so that a look begun before
  /// then does not put it back.
  int _dropped = 0;

  @visibleForTesting
  bool get buttonShown => _button != null;

  /// The window of one Android app, as Waydroid names it.
  static String windowOf(String package) => 'waydroid.$package';

  static final RegExp _android = RegExp(
    r'^waydroid(\.|$)',
    caseSensitive: false,
  );
  static final RegExp _plain = RegExp(r'^[A-Za-z0-9._-]+$');

  /// Call before an Android app is opened, so its window goes to the right
  /// place from the start.
  Future<void> prepare() async {
    if (!_hyprland) return;
    await _lua(
      'hl.window_rule({ name = "homecanvas-android", '
      r'match = { class = "^[Ww]aydroid(\\..*)?$" }, '
      'workspace = "name:$workspace", fullscreen = true, border_size = 0, '
      'rounding = 0, suppress_event = "maximize" })',
    );
  }

  /// Whether [package]'s window is open; null where nobody can say.
  Future<bool?> isOpen(String package) async {
    final want = windowOf(package);
    final open = await _windows();
    return open?.any((w) => w.appId == want);
  }

  /// Puts [package]'s window in front, with the button over it.
  Future<void> show(String package) async {
    final want = windowOf(package);
    if (_hyprland) {
      final window = (await _windows())
          ?.where((w) => w.appId == want)
          .firstOrNull;
      if (window != null) await _focus(window.address);
    } else {
      await _wlrctl(['toplevel', 'focus', 'app_id:$want']);
    }
    // The dashboard back by any other way takes the button down; an Android
    // app back in front by any other way puts it up again.
    _watch ??= AppLifecycleListener(
      onResume: _drop,
      onInactive: () => unawaited(_look()),
    );
    await _raise();
  }

  /// Back to the dashboard. Android is left running.
  Future<void> home() async {
    _drop();
    if (_hyprland) {
      final kiosk = (await _windows())
          ?.where((w) => w.appId == KioskBrowser.kioskAppId)
          .firstOrNull;
      if (kiosk != null) await _focus(kiosk.address);
    } else {
      await KioskBrowser.focusKiosk();
    }
  }

  /// Android has stopped. Its workspace, now empty, is not left on screen.
  Future<void> end() async {
    _watch?.dispose();
    _watch = null;
    _drop();
    if (!_hyprland) return;
    final now = await _json(const ['-j', 'activeworkspace']);
    if (now is Map && now['name'] == workspace) await home();
  }

  Future<void> _look() async {
    if (!_hyprland) return;
    final asOf = _dropped;
    await Future<void>.delayed(settle);
    if (asOf != _dropped) return;
    final front = await _json(const ['-j', 'activewindow']);
    if (asOf == _dropped &&
        front is Map &&
        _android.hasMatch('${front['class']}')) {
      await _raise();
    }
  }

  Future<void> _raise() async {
    _wanted = true;
    if (_button != null || _starting) return;
    _starting = true;
    try {
      final button = await _startButton();
      if (!_wanted) {
        button.close();
        return;
      }
      _button = button;
      button.touches.listen(
        (_) => unawaited(home()),
        onDone: () {
          if (identical(_button, button)) _button = null;
        },
      );
    } catch (e) {
      // Without it there is still the voice, and Android's own time limit.
      debugPrint('GuestScreen: no Dashboard button: $e');
    } finally {
      _starting = false;
    }
  }

  void _drop() {
    _dropped++;
    _wanted = false;
    final button = _button;
    _button = null;
    button?.close();
  }

  Future<List<({String appId, String address})>?> _windows() async {
    if (_hyprland) {
      final all = await _json(const ['-j', 'clients']);
      if (all is! List) return null;
      return [
        for (final w in all.whereType<Map<String, dynamic>>())
          if (w['mapped'] != false)
            (appId: '${w['class']}', address: '${w['address']}'),
      ];
    }
    final said = await _wlrctl(const ['toplevel', 'list']);
    if (said == null) return null;
    return [
      for (final line in const LineSplitter().convert(said))
        if (line.contains(':'))
          (appId: line.substring(0, line.indexOf(':')).trim(), address: ''),
    ];
  }

  Future<void> _focus(String address) async {
    // It goes into Lua, inside quotes.
    if (!_plain.hasMatch(address)) return;
    await _lua('hl.dispatch(hl.dsp.focus({ window = "address:$address" }))');
  }

  Future<void> _lua(String lua) async {
    try {
      final r = await _run('hyprctl', ['eval', lua]);
      final said = '${r.stdout}'.trim();
      if (r.exitCode != 0 || said != 'ok') debugPrint('GuestScreen: $said');
    } on ProcessException catch (e) {
      debugPrint('GuestScreen: $e');
    }
  }

  Future<Object?> _json(List<String> arguments) async {
    try {
      final r = await _run('hyprctl', arguments);
      return r.exitCode == 0 ? jsonDecode('${r.stdout}') : null;
    } on ProcessException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<String?> _wlrctl(List<String> arguments) async {
    try {
      final r = await _run('wlrctl', arguments);
      return r.exitCode == 0 ? '${r.stdout}' : null;
    } on ProcessException {
      return null;
    }
  }
}

class _PythonButton implements GuestButton {
  _PythonButton(this._process)
    : touches = _process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .where((line) => line == 'dashboard');

  final Process _process;

  @override
  final Stream<void> touches;

  static Future<GuestButton> start() async {
    final process = await Process.start('/usr/bin/python3', [
      '-I',
      VoiceService.deployFile('dashboard_button.py'),
      '--label=${tr('guest.dashboard', 'Dashboard')}',
    ]);
    process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) => debugPrint('Dashboard button: $line'));
    unawaited(process.stdin.done.catchError((_) {}));
    return _PythonButton(process);
  }

  @override
  void close() => _process.kill();
}
