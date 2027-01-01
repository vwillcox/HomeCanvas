import 'package:flutter/foundation.dart';

import '../config/app_config.dart' show TvAppSettings;

/// Opens an app on the streaming box plugged into the television — a Google
/// TV or Android TV — through its remote in Home Assistant, waking the box
/// first if it is asleep.
class TvAppLauncher {
  TvAppLauncher({
    required this.read,
    required this.turnOn,
    required this.pressHome,
    this.step = const Duration(milliseconds: 500),
    this.settle = const Duration(seconds: 2),
  });

  /// The remote as Home Assistant has it now: its state, "on", and the app in
  /// front. Null when it could not be asked.
  final Future<({String state, String app})?> Function(String remote) read;

  /// Calls `remote.turn_on`, with a link to open or none; whether it was
  /// taken.
  final Future<bool> Function(String remote, String? link) turnOn;

  /// Presses the box's Home button.
  final Future<bool> Function(String remote) pressHome;

  /// Between one look at the box and the next.
  final Duration step;

  /// What a box just woken is given before it is asked for an app.
  final Duration settle;

  /// Opens [app], a package name, on [remote] by its [link] — see
  /// `TvAppSettings.linkFor`; whether it came up.
  Future<bool> open(String remote, String app, String link) async {
    Future<bool> ask() =>
        link == TvAppSettings.home ? pressHome(remote) : turnOn(remote, link);
    final now = await read(remote);
    if (now == null || now.state == 'unavailable' || now.state == 'unknown') {
      return false;
    }
    if (now.state != 'on') {
      // Once only: Home Assistant wakes it with the power key, which pressed
      // again before the box says it is on puts it back to sleep.
      if (!await turnOn(remote, null)) return false;
      if (!await _until(remote, (s) => s.state == 'on', tries: 24)) {
        debugPrint('TV app: $remote did not wake');
        return false;
      }
      await Future<void>.delayed(settle);
    }
    // Twice, for a box still starting.
    for (var i = 0; i < 2; i++) {
      final s = await read(remote);
      if (s?.app == app) return true;
      if (s?.state != 'on' || !await ask()) return false;
      if (await _until(remote, (s) => s.app == app, tries: 16)) return true;
    }
    debugPrint('TV app: $app did not open on $remote');
    return false;
  }

  Future<bool> _until(
    String remote,
    bool Function(({String state, String app}) s) ok, {
    required int tries,
  }) async {
    for (var i = 0; i < tries; i++) {
      await Future<void>.delayed(step);
      final s = await read(remote);
      if (s != null && ok(s)) return true;
    }
    return false;
  }
}
