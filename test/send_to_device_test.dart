import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:home_canvas/addons/addon_abilities.dart';
import 'package:home_canvas/services/link_outbox.dart';
import 'package:home_canvas/widgets/send_to_device.dart';

void main() {
  /// A panel with [kinds] paired, and whichever of the Phone sharing and PC
  /// control add-ons are said.
  Future<void> show(
    WidgetTester tester, {
    required List<String> kinds,
    bool phone = false,
    bool pc = false,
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
      ..start(
        installed: {
          if (phone) 'phone_share': (_) {},
          if (pc) 'pc_control': (_) {},
        },
      );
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
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('Send to…'));
    await tester.pumpAndSettle();
  }

  testWidgets('with neither add-on, there is nothing to send to', (
    tester,
  ) async {
    await show(tester, kinds: ['phone', 'computer']);
    expect(find.text('Send to…'), findsNothing);
  });

  testWidgets('phones with Phone sharing, computers with PC control', (
    tester,
  ) async {
    await show(tester, kinds: ['phone', 'computer'], phone: true);
    await open(tester);
    expect(find.text('a phone'), findsOneWidget);
    expect(find.text('a computer'), findsNothing);
  });

  testWidgets('PC control alone: computers only', (tester) async {
    await show(tester, kinds: ['phone', 'computer'], pc: true);
    await open(tester);
    expect(find.text('a phone'), findsNothing);
    expect(find.text('a computer'), findsOneWidget);
  });

  testWidgets('both', (tester) async {
    await show(tester, kinds: ['phone', 'computer'], phone: true, pc: true);
    await open(tester);
    expect(find.text('a phone'), findsOneWidget);
    expect(find.text('a computer'), findsOneWidget);
  });

  testWidgets('none to send to yet: says how to have one', (tester) async {
    await show(tester, kinds: ['computer'], phone: true);
    await open(tester);
    expect(find.textContaining('add PC control'), findsOneWidget);
  });

  testWidgets('and with PC control alone, about computers', (tester) async {
    await show(tester, kinds: ['phone'], pc: true);
    await open(tester);
    expect(find.textContaining('No computer is collecting'), findsOneWidget);
  });
}
