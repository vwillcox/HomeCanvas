import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homecanvas_links/collector.dart';
import 'package:homecanvas_links/desktop.dart';
import 'package:homecanvas_links/store.dart';

import 'package:home_canvas/config/app_config.dart';
import 'package:home_canvas/services/computer_power.dart';
import 'package:home_canvas/services/config_service.dart';
import 'package:home_canvas/services/link_outbox.dart';
import 'package:home_canvas/services/panel_link.dart';

/// The computer's helper against the panel's own channel: what one seals
/// and asks, the other opens and answers. The desktop is a pretend one —
/// nothing here switches anything off.
void main() {
  late Directory dir;
  late PanelLink panel;
  late HttpServer server;
  late _Desktop desktop;
  late Collector helper;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hc-helper');
    final config = ConfigService();
    config.config.shareInbox.senderTokens = [
      SenderToken(name: 'Study PC', token: 'right'),
    ];
    panel = PanelLink(
      config,
      outbox: LinkOutbox(senders: () => ['Study PC'], persist: false),
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(panel.handle);
    final store = Store(Directory('${dir.path}/links'), chmod: (_, _) async {});
    await store.saveConfig(
      Config.of('127.0.0.1:${server.port}', 'right', 'study'),
    );
    desktop = _Desktop();
    helper = Collector(
      store: store,
      desktop: desktop,
      log: (_) {},
      pause: (_) async {},
    );
    // The first time it asks is how the panel comes to know it.
    expect(await helper.run(once: true), 0);
  });

  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  test('the panel lists it, by name and with what it wakes on', () {
    final pc = panel.outbox.devices.single;
    expect(pc.name, 'study');
    expect(pc.kind, 'computer');
    expect(pc.sender, 'Study PC');
    expect(pc.wakeMac, 'aa:bb:cc:dd:ee:ff');
  });

  test('a link sent from the panel opens there', () async {
    await panel.outbox.send(
      panel.outbox.devices.single,
      url: 'https://example.com/story',
      title: 'A story',
      from: 'News',
    );
    await helper.run(once: true);
    expect(desktop.did, [
      'open https://example.com/story',
      'notify From the panel · News: A story',
    ]);
  });

  test('"turn the PC off" on the panel switches it off there', () async {
    final power = ComputerPower(panel.outbox);
    expect(await power.setPower(false), PcSwitch.notChosen);
    await panel.outbox.configure(
      panel.outbox.devices.single,
      'off',
      'shutdown',
    );
    expect(await power.setPower(false), PcSwitch.done);
    await helper.run(once: true);
    expect(desktop.did, ['ask Switching off in 30 seconds', 'shut down']);
  });

  test('or puts it to sleep, as chosen: it says it can', () async {
    final pc = panel.outbox.devices.single;
    expect(pc.can, {'shutdown', 'sleep'});
    await panel.outbox.configure(pc, 'off', 'sleep');
    expect(await ComputerPower(panel.outbox).setPower(false), PcSwitch.done);
    await helper.run(once: true);
    expect(desktop.did, ['ask Going to sleep in 30 seconds', 'sleep']);
  });
}

class _Desktop extends Desktop {
  _Desktop()
    : super(
        run: (program, arguments, {environment, within}) =>
            throw StateError('a test tried to run $program'),
        start: (program, arguments) =>
            throw StateError('a test tried to start $program'),
      );

  final did = <String>[];

  @override
  Future<void> openUrl(String url) async => did.add('open $url');
  @override
  Future<void> notify(String title, String body) async =>
      did.add('notify $title: $body');
  @override
  Future<bool> askToKeepOn(String title, String body, Duration time) async {
    did.add('ask $title');
    return false;
  }

  @override
  Future<void> shutDown() async => did.add('shut down');
  @override
  Future<void> sleep() async => did.add('sleep');
  @override
  Future<String?> wakeAddress() async => 'aa:bb:cc:dd:ee:ff';
  @override
  Future<String> install(String program) async => '';
  @override
  Future<String> uninstall() async => '';
}
