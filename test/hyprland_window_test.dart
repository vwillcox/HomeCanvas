import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/services/hyprland_window.dart';

void main() {
  late List<String> said;
  HyprlandWindow window(String appId, {bool ok = true}) => HyprlandWindow(
    appId,
    kioskAppId: 'info.talktech.homecanvas',
    eval: (lua) async {
      said.add(lua);
      return ok;
    },
  );
  setUp(() => said = []);

  const at = (x: 668, y: 287, w: 1228, h: 829);

  test('places from the kiosk’s own corner, floating and on top', () async {
    expect(await window('homecanvas-tile').place(at), isTrue);
    final lua = said.single;
    expect(lua, contains('k.at.x + 668, k.at.y + 287'));
    expect(lua, contains('size = "1228 829"'));
    expect(lua, contains('resize({ x = 1228, y = 829, window = a })'));
    expect(lua, contains('alter_zorder({ mode = "top"'));
    expect(lua, isNot(contains('pin')), reason: 'pinned is every workspace');
  });

  test('an Android app’s dots are only dots', () {
    final lua = window('waydroid.app.organicmaps').placeLua(at);
    expect(lua, contains(r'class = "^waydroid\\.app\\.organicmaps$"'));
    expect(lua, contains('find("waydroid.app.organicmaps")'));
  });

  test('hiding keeps it running, out of sight', () async {
    await window('Waydroid').hide();
    expect(said.single, contains('special:homecanvas-away'));
    expect(said.single, contains('follow = false'));
  });

  test('says when the compositor would not', () async {
    expect(await window('Waydroid', ok: false).place(at), isFalse);
  });

  test('takes nothing that could leave the quotes', () {
    expect(() => window('x" .. os.exit() .. "'), throwsArgumentError);
    expect(() => window(''), throwsArgumentError);
  });
}
