import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:homecanvas_links/collector.dart';
import 'package:homecanvas_links/store.dart';
import 'package:test/test.dart';

import 'fakes.dart';

void main() {
  late FakePanel panel;
  late FakeDesktop desktop;
  late Store store;
  late List<String> said;
  late DateTime now;
  late List<Duration> paused;

  Collector collector() => Collector(
    store: store,
    desktop: desktop,
    log: said.add,
    notice: const Duration(seconds: 30),
    now: () => now,
    pause: (d) async => paused.add(d),
  );

  /// Sends, then collects once. The first collection tells the panel the
  /// key to seal to.
  Future<void> sent(List<Map<String, Object?>> things) async {
    await collector().run(once: true);
    for (final t in things) {
      await panel.send(t);
    }
    await collector().run(once: true);
  }

  Map<String, Object?> off({String? how, Duration ago = Duration.zero}) => {
    'do': 'power',
    'state': 'off',
    'how': ?how,
    'at': now.subtract(ago).toUtc().toIso8601String(),
  };

  setUp(() async {
    panel = await FakePanel.start();
    desktop = FakeDesktop();
    (store, _) = await tempStore();
    await store.saveConfig(
      Config.of(panel.address, panel.token, 'Study PC & co'),
    );
    said = [];
    paused = [];
    now = DateTime.utc(2026, 11, 3, 12);
  });

  tearDown(() async {
    await panel.close();
    await store.dir.parent.delete(recursive: true);
  });

  test('says who it is, and what it wakes on', () async {
    expect(await collector().run(once: true), 0);
    final asked = panel.asked.single;
    expect(asked['path'], '/outbox?after=0&wait=0');
    expect(asked['x-device-kind'], 'computer');
    expect(asked['x-device-name'], 'Study%20PC%20%26%20co');
    expect(asked['x-device-wake'], 'aa:bb:cc:dd:ee:ff');
    expect(asked['x-device-can'], 'shutdown,sleep');
    expect(base64Decode(asked['x-device-key']!), hasLength(32));
  });

  test('a link sent is opened, and said where from', () async {
    await sent([
      {'url': 'https://example.com/a', 'title': 'A story', 'from': 'News'},
    ]);
    expect(desktop.did, [
      'open https://example.com/a',
      'notify From the panel · News | A story',
    ]);
    expect(await store.after(), 1);
    // Collected, so not again.
    desktop.did.clear();
    await collector().run(once: true);
    expect(desktop.did, isEmpty);
  });

  test('nothing but a web page is opened', () async {
    await sent([
      {'url': 'file:///etc/passwd'},
      {'url': 'javascript:alert(1)'},
      {'url': 'https:nowhere'},
      {'title': 'no link at all'},
      {'do': 'run', 'url': 'https://example.com/'},
    ]);
    expect(desktop.did, isEmpty);
    expect(await store.after(), 5);
  });

  test('one that cannot be opened does not stop the rest', () async {
    await collector().run(once: true);
    final other = await X25519().newKeyPair();
    await panel.send({
      'url': 'https://example.com/not-ours',
    }, key: (await other.extractPublicKey()).bytes);
    await panel.send({'url': 'https://example.com/ours'});
    await collector().run(once: true);
    expect(desktop.did.first, 'open https://example.com/ours');
    expect(said, contains(startsWith('Could not open something sent')));
    expect(await store.after(), 2);
  });

  test('switched off after a notice, the rest of its time waited', () async {
    await sent([off()]);
    expect(desktop.did, ['ask Switching off in 30 seconds', 'shut down']);
    expect(paused.single, greaterThan(const Duration(seconds: 29)));
  });

  test('or put to sleep, when the panel says so', () async {
    await sent([off(how: 'sleep')]);
    expect(desktop.did, ['ask Going to sleep in 30 seconds', 'sleep']);
  });

  test('"Keep it on" keeps it on', () async {
    desktop.keep = true;
    await sent([off()]);
    expect(desktop.did, ['ask Switching off in 30 seconds']);
  });

  test('put to sleep during the notice: not done on waking', () async {
    desktop.onAsk = () async => now = now.add(const Duration(hours: 3));
    await sent([off()]);
    expect(desktop.did, ['ask Switching off in 30 seconds']);
    expect(said.last, contains('slept before the notice was up'));
  });

  test('asked again while the notice was up: that one is moot', () async {
    desktop.keep = true;
    await sent([off(), off(ago: const Duration(seconds: -10))]);
    expect(desktop.did, ['ask Switching off in 30 seconds']);
    // Asked later on, it is asked for itself.
    now = now.add(const Duration(minutes: 5));
    await panel.send(off(how: 'sleep'));
    final c = collector();
    await c.run(once: true);
    expect(desktop.did.last, 'ask Going to sleep in 30 seconds');
  });

  test('asked too long ago, or in a way it does not know: left on', () async {
    await sent([
      off(ago: const Duration(seconds: 121)),
      off(how: 'hibernate'),
      {'do': 'power', 'state': 'off'},
      {'do': 'power', 'state': 'restart', 'at': now.toIso8601String()},
    ]);
    expect(desktop.did, isEmpty);
  });

  test('what was collected is written down before it is done', () async {
    late int atShutDown;
    desktop.onPower = () async => atShutDown = await store.after();
    await sent([off()]);
    expect(atShutDown, 1);
  });

  test('a token turned down is said, and once gives up', () async {
    await store.saveConfig(Config.of(panel.address, 'wrong'));
    expect(await collector().run(once: true), 1);
    expect(said.last, contains('turned the token down'));
  });

  test('not set up: says how', () async {
    final (fresh, _) = await tempStore();
    final c = Collector(store: fresh, desktop: desktop, log: said.add);
    expect(await c.run(), 1);
    expect(said.single, contains('homecanvas-links setup'));
    await fresh.dir.parent.delete(recursive: true);
  });

  group('kept', () {
    test('an address as typed', () {
      expect(
        Config.of('panel.local:8081/', 't').address,
        'http://panel.local:8081',
      );
      expect(
        Config.of(' https://example.com//', 't').address,
        'https://example.com',
      );
    });

    test('the key, made once, readable by this user only', () async {
      final (fresh, modes) = await tempStore();
      final kid = await fresh.deviceKeyId();
      expect(await fresh.deviceKeyId(), kid);
      expect(modes, [
        '700 /homecanvas-links',
        '600 /homecanvas-links/device_key.part',
      ]);
      await fresh.dir.parent.delete(recursive: true);
    });

    test('a computer set up with the Python helper stays paired', () async {
      // Its files: a raw 32-byte key, and these two. The key id is the one
      // the Python helper prints for this key.
      await store.dir.create(recursive: true);
      await File(
        '${store.dir.path}/device_key',
      ).writeAsBytes(List.generate(32, (i) => i));
      await File('${store.dir.path}/config.json').writeAsString(
        '{\n  "address": "http://192.168.1.40:8081",\n  "token": "abc"\n}',
      );
      await File('${store.dir.path}/state.json').writeAsString('{"after": 7}');
      expect(await store.deviceKeyId(), 'eedd883da0a94515');
      expect((await store.config())!.token, 'abc');
      expect((await store.config())!.name, isNull);
      expect(await store.after(), 7);
    });

    test('in the folder each system has for it', () {
      String at(String os, Map<String, String> env) =>
          Store.defaultDir(os: os, environment: env).path;
      expect(
        at('linux', {'HOME': '/home/sam'}),
        '/home/sam/.config/homecanvas-links',
      );
      expect(
        at('linux', {'HOME': '/home/sam', 'XDG_CONFIG_HOME': '/x'}),
        '/x/homecanvas-links',
      );
      expect(
        at('macos', {'HOME': '/Users/sam'}),
        '/Users/sam/Library/Application Support/homecanvas-links',
      );
      expect(
        at('windows', {'APPDATA': r'C:\Users\sam\AppData\Roaming'}),
        r'C:\Users\sam\AppData\Roaming/homecanvas-links',
      );
    });
  });
}
