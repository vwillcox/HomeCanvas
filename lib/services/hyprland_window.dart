import 'dart:io';

/// A place on the kiosk's screen, in whole logical pixels.
typedef WindowPlace = ({int x, int y, int w, int h});

/// Lays another program's window over a tile, on Hyprland.
///
/// What `SideBrowser` does on labwc by writing a window rule into `rc.xml`,
/// Hyprland takes over its own socket: `hyprctl eval` runs a few lines of the
/// Lua its configuration is written in. Nothing is written to anybody's
/// configuration, and a reload forgets it.
///
/// The window floats on the kiosk's own workspace and is raised, which is
/// what lets a floating window show over a full-screen one. It is not pinned:
/// a pinned window is on every workspace, so it would lie over the TV remote
/// too. Hiding moves it to a special workspace nobody shows; Hyprland has no
/// minimising, and only passes on `wlrctl toplevel minimize` as an event.
class HyprlandWindow {
  HyprlandWindow(
    this.appId, {
    required this.kioskAppId,
    Future<bool> Function(String lua)? eval,
  }) : _eval = eval ?? _hyprctl {
    // Both go into Lua, inside quotes.
    if (!_plain.hasMatch(appId) || !_plain.hasMatch(kioskAppId)) {
      throw ArgumentError('not an app_id: $appId, $kioskAppId');
    }
  }

  /// The window's Wayland app_id: `waydroid.<package>` for an Android app in
  /// a window of its own, `Waydroid` for the whole Android screen.
  final String appId;
  final String kioskAppId;
  final Future<bool> Function(String lua) _eval;

  static final RegExp _plain = RegExp(r'^[A-Za-z0-9._-]+$');

  /// Whether this is Hyprland, configured in Lua: one still on the older
  /// configuration language has no `eval`.
  static Future<bool> available() async =>
      Platform.isLinux &&
      (Platform.environment['HYPRLAND_INSTANCE_SIGNATURE'] ?? '').isNotEmpty &&
      await _hyprctl('return 1');

  /// Puts the window at [at], measured from the kiosk's own corner: now, if
  /// it is open — bringing it back if it was hidden — and when it opens, if
  /// it is not.
  Future<bool> place(WindowPlace at) => _eval(placeLua(at));

  /// Takes the window off the screen, still running.
  Future<bool> hide() => _eval(hideLua());

  String get _find =>
      'local function find(c) for _, w in ipairs(hl.get_windows()) do '
      'if w.mapped and w.class == c then return w end end end ';

  /// The Lua behind [place].
  String placeLua(WindowPlace at) {
    final pattern = appId.replaceAll('.', r'\\.');
    return '${_find}local k = find("$kioskAppId") '
        'if not k then error("the kiosk has no window") end '
        'local x, y = k.at.x + ${at.x}, k.at.y + ${at.y} '
        'local ws = k.workspace.id > 0 and tostring(k.workspace.id) '
        'or "name:" .. k.workspace.name '
        // For a window yet to open, so it is never seen anywhere else.
        'hl.window_rule({ name = "homecanvas-over-$appId", '
        'match = { class = "^$pattern\$" }, float = true, '
        'workspace = ws .. " silent", '
        'move = x .. " " .. y, size = "${at.w} ${at.h}", '
        'no_initial_focus = true, border_size = 0, rounding = 0, '
        'no_anim = true, no_shadow = true, '
        // Waydroid asks to be maximised.
        'suppress_event = "maximize fullscreen" }) '
        'local w = find("$appId") '
        'if w then local a = "address:" .. w.address '
        'local d, win = hl.dispatch, hl.dsp.window '
        'd(win.move({ workspace = ws, follow = false, window = a })) '
        'd(win.float({ action = "on", window = a })) '
        'd(win.resize({ x = ${at.w}, y = ${at.h}, window = a })) '
        'd(win.move({ x = x, y = y, window = a })) '
        'd(win.alter_zorder({ mode = "top", window = a })) end';
  }

  /// The Lua behind [hide].
  String hideLua() =>
      '${_find}local w = find("$appId") '
      'if w then hl.dispatch(hl.dsp.window.move({ '
      'workspace = "special:homecanvas-away", follow = false, '
      'window = "address:" .. w.address })) end';

  static Future<bool> _hyprctl(String lua) async {
    try {
      final r = await Process.run('hyprctl', ['eval', lua]);
      final said = '${r.stdout}'.trim();
      if (r.exitCode == 0 && said == 'ok') return true;
      stderr.writeln('HyprlandWindow: $said');
    } catch (e) {
      stderr.writeln('HyprlandWindow: $e');
    }
    return false;
  }
}
