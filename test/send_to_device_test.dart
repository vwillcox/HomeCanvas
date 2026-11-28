import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:home_canvas/addons/addon_abilities.dart';
import 'package:home_canvas/services/link_outbox.dart';
import 'package:home_canvas/widgets/send_to_device.dart';

void main() {
  /// Opens "Send to…" on a panel with [kinds] paired, and the PC control
  /// add-on when [pc].
  Future<void> open(
    WidgetTester tester, {
    required List<String> kinds,
    required bool pc,
  }) async {
    final outbox = LinkOutbox(senders: () => ['S'], persist: false);
    for (final (i, kind) in kinds.indexed) {
      await outbox.poll(
        sender: 'S',
        publicKey: List<int>.filled(32, i + 1),
        name: 'a $kind',
        kind: kind,
      );
    }
    final abilities = AddonAbilities()
      ..start(installed: {if (pc) 'pc_control': (_) {}});
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LinkOutbox?>.value(value: outbox),
          Provider<AddonAbilities>.value(value: abilities),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SendToDeviceButton(url: 'https://example.org/a'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Send to…'));
    await tester.pumpAndSettle();
  }

  testWidgets('without PC control, computers are not offered', (tester) async {
    await open(tester, kinds: ['phone', 'computer'], pc: false);
    expect(find.text('a phone'), findsOneWidget);
    expect(find.text('a computer'), findsNothing);
  });

  testWidgets('with it, they are', (tester) async {
    await open(tester, kinds: ['phone', 'computer'], pc: true);
    expect(find.text('a phone'), findsOneWidget);
    expect(find.text('a computer'), findsOneWidget);
  });

  testWidgets('only a computer paired, and no PC control: says how', (
    tester,
  ) async {
    await open(tester, kinds: ['computer'], pc: false);
    expect(find.textContaining('add PC control'), findsOneWidget);
  });
}
