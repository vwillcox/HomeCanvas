import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/addons/addon_abilities.dart';
import 'package:home_canvas/config/app_config.dart';
import 'package:home_canvas/services/config_service.dart';
import 'package:home_canvas/services/device_channel.dart';
import 'package:home_canvas/services/link_outbox.dart';
import 'package:home_canvas/services/panel_link.dart';
import 'package:home_canvas/services/share_inbox_service.dart';

/// The panel's port for paired devices: open only while something uses it,
/// and nothing answered without a token.
void main() {
  late ConfigService config;
  late LinkOutbox outbox;
  late PanelLink panel;

  /// A free port, for the link to bind.
  Future<int> freePort() async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = s.port;
    await s.close();
    return port;
  }

  setUp(() async {
    config = ConfigService();
    config.config.shareInbox
      ..listenPort = await freePort()
      ..senderTokens = [SenderToken(name: 'Study PC', token: 'right')];
    outbox = LinkOutbox(senders: () => ['Study PC'], persist: false);
    panel = PanelLink(config, outbox: outbox);
  });

  tearDown(() => panel.close());

  Future<int> ask(String method, String path, {String? token = 'right'}) async {
    final client = HttpClient();
    try {
      final r = await client.openUrl(
        method,
        Uri.parse(
          'http://127.0.0.1:${config.config.shareInbox.listenPort}'
          '$path',
        ),
      );
      if (token != null) r.headers.set('authorization', 'Bearer $token');
      final response = await r.close();
      await response.drain<void>();
      return response.statusCode;
    } finally {
      client.close();
    }
  }

  test('nothing using it: the panel listens to nobody', () async {
    await panel.start();
    expect(panel.inUse, isFalse);
    expect(panel.port, isNull);
    await expectLater(ask('GET', '/outbox'), throwsA(isA<SocketException>()));
  });

  test('listens once something uses it, whichever comes first', () async {
    outbox.use('pc_control');
    expect(panel.port, isNull, reason: 'not before it is started');
    await panel.start();
    expect(panel.port, config.config.shareInbox.listenPort);
  });

  test('and listens as soon as something does, once started', () async {
    await panel.start();
    panel.use('share_inbox');
    panel.use('pc_control');
    await panel.refreshFromSettings();
    expect(panel.port, config.config.shareInbox.listenPort);
  });

  test('a change of port moves it', () async {
    panel.use('share_inbox');
    await panel.start();
    final moved = await freePort();
    config.config.shareInbox.listenPort = moved;
    await panel.refreshFromSettings();
    expect(panel.port, moved);
    // Answered there, if only to say what is missing.
    expect(await ask('GET', '/outbox'), HttpStatus.badRequest);
  });

  test('a route answers paired devices only, by name', () async {
    String? who;
    panel
      ..use('test')
      ..route('POST', '/thing', (request, device) async {
        who = device;
        await request.response.close();
      });
    await panel.start();
    expect(await ask('POST', '/thing'), HttpStatus.ok);
    expect(who, 'Study PC');
    expect(
      await ask('POST', '/thing', token: 'wrong'),
      HttpStatus.unauthorized,
    );
    expect(await ask('POST', '/thing', token: null), HttpStatus.unauthorized);
    expect(await ask('GET', '/thing'), HttpStatus.notFound);
    expect(await ask('POST', '/other'), HttpStatus.notFound);
    panel.route('POST', '/thing', null);
    expect(await ask('POST', '/thing'), HttpStatus.notFound);
  });

  test('a route that throws is answered 500', () async {
    panel
      ..use('test')
      ..route(
        'GET',
        '/broken',
        (request, device) async => throw StateError(''),
      );
    await panel.start();
    expect(await ask('GET', '/broken'), HttpStatus.internalServerError);
  });

  test('an add-on that talks to devices uses the channel', () async {
    await panel.start();
    AddonAbilities()
      ..provide<DeviceChannel>(outbox)
      ..start(
        installed: {
          'pc_control': (host) => host.find<DeviceChannel>()?.use(host.id),
        },
      );
    await panel.refreshFromSettings();
    expect(panel.port, isNotNull);
  });

  test('the deck is answered once StreamerDeck asks for it', () async {
    final inbox = ShareInboxService(config, link: panel);
    await panel.start();
    expect(panel.inUse, isFalse);
    inbox.onDeck = (request, device) async {
      request.response.write(device);
      await request.response.close();
    };
    await panel.refreshFromSettings();
    expect(await ask('GET', '/deck'), HttpStatus.ok);
    inbox.onDeck = null;
    expect(await ask('GET', '/deck'), HttpStatus.notFound);
  });
}
