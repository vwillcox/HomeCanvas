import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_canvas/services/guest_screen.dart';

class FakeButton implements GuestButton {
  final _touches = StreamController<void>();
  bool closed = false;
  void touch() => _touches.add(null);
  @override
  Stream<void> get touches => _touches.stream;
  @override
  void close() {
    closed = true;
    unawaited(_touches.close());
  }
}

void main() {
  const maps = 'app.organicmaps';
  late List<String> calls;
  late List<Map<String, Object>> windows;
  late String front;
  late String workspace;
  late List<FakeButton> buttons;
  late GuestScreen screen;

  Future<ProcessResult> run(String program, List<String> a) async {
    calls.add('$program ${a.join(' ')}');
    final said = switch (a) {
      ['-j', 'clients'] => jsonEncode(windows),
      ['-j', 'activewindow'] => jsonEncode({'class': front}),
      ['-j', 'activeworkspace'] => jsonEncode({'name': workspace}),
      ['toplevel', 'list'] =>
        windows.map((w) => '${w['class']}: A title: with more').join('\n'),
      _ => 'ok',
    };
    return ProcessResult(1, 0, said, '');
  }

  GuestScreen make({bool hyprland = true}) => GuestScreen(
    run: run,
    hyprland: hyprland,
    settle: Duration.zero,
    startButton: () async {
      buttons.add(FakeButton());
      return buttons.last;
    },
  );

  setUp(() {
    calls = [];
    buttons = [];
    front = '';
    workspace = '1';
    windows = [
      {'class': 'info.talktech.homecanvas', 'address': '0xaa', 'mapped': true},
      {'class': 'waydroid.$maps', 'address': '0xbb', 'mapped': true},
    ];
    screen = make();
  });
  tearDown(() => screen.end());

  void state(WidgetTester tester, AppLifecycleState s) =>
      tester.binding.handleAppLifecycleStateChanged(s);

  testWidgets('an app comes to the front with the button over it', (_) async {
    await screen.prepare();
    expect(calls.single, contains('name:android'));
    expect(calls.single, contains('fullscreen = true'));
    expect(await screen.isOpen(maps), isTrue);
    expect(await screen.isOpen('org.none'), isFalse);
    await screen.show(maps);
    expect(calls.last, contains('address:0xbb'));
    expect(screen.buttonShown, isTrue);
    await screen.show(maps);
    expect(buttons, hasLength(1));
  });

  testWidgets('a touch brings the dashboard back', (tester) async {
    await screen.show(maps);
    buttons.single.touch();
    await tester.pump();
    await tester.pump();
    expect(calls.last, contains('address:0xaa'));
    expect(buttons.single.closed, isTrue);
    expect(screen.buttonShown, isFalse);
  });

  testWidgets('it follows what is in front, however that came about', (
    tester,
  ) async {
    state(tester, AppLifecycleState.resumed);
    await screen.show(maps);
    front = 'waydroid.$maps';
    state(tester, AppLifecycleState.inactive);
    state(tester, AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 1));
    expect(buttons.first.closed, isTrue);

    front = 'com.vwillcox.vidaa_remote';
    state(tester, AppLifecycleState.inactive);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(screen.buttonShown, isFalse, reason: 'the TV remote is not Android');
    state(tester, AppLifecycleState.resumed);

    front = 'waydroid.$maps';
    state(tester, AppLifecycleState.inactive);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(screen.buttonShown, isTrue);
    state(tester, AppLifecycleState.resumed);
  });

  testWidgets('Android stopped: no empty screen is left', (_) async {
    await screen.show(maps);
    workspace = 'android';
    await screen.end();
    expect(buttons.single.closed, isTrue);
    expect(calls.last, contains('address:0xaa'));
    // Somewhere else by then, nothing is taken away from there.
    workspace = '9';
    calls.clear();
    await screen.end();
    expect(calls, ['hyprctl -j activeworkspace']);
  });

  testWidgets('closed while it starts, the button does not stay', (
    tester,
  ) async {
    final slow = Completer<GuestButton>();
    final button = FakeButton();
    screen = GuestScreen(
      run: run,
      hyprland: true,
      startButton: () => slow.future,
    );
    final shown = screen.show(maps);
    await tester.pump();
    await tester.pump();
    await screen.home();
    slow.complete(button);
    await shown;
    expect(button.closed, isTrue);
    expect(screen.buttonShown, isFalse);
  });

  testWidgets('without Hyprland it is asked through wlrctl', (_) async {
    screen = make(hyprland: false);
    await screen.prepare();
    expect(calls, isEmpty);
    expect(await screen.isOpen(maps), isTrue);
    await screen.show(maps);
    expect(calls.last, 'wlrctl toplevel focus app_id:waydroid.$maps');
    expect(screen.buttonShown, isTrue);
  });

  testWidgets('with nobody to ask, it says so', (_) async {
    screen = GuestScreen(
      run: (p, a) async => throw ProcessException(p, a, 'none', 2),
      hyprland: false,
      startButton: () async => throw const ProcessException('python3', []),
    );
    expect(await screen.isOpen(maps), isNull);
    await screen.show(maps);
    expect(screen.buttonShown, isFalse);
  });
}
