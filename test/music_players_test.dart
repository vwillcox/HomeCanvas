import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_canvas/services/config_service.dart';
import 'package:home_canvas/services/home_assistant_service.dart';
import 'package:home_canvas/services/music_players.dart';
import 'package:home_canvas/services/now_playing_service.dart';
import 'package:home_canvas/services/playback_source.dart';
import 'package:home_canvas/services/radio_service.dart';
import 'package:home_canvas/services/radio_stations.dart';
import 'package:home_canvas/services/voice_commands.dart';

const _station = RadioStation('s', 'Soundtracks', 'Internet', 'https://a.b/c');

class _Player extends ChangeNotifier implements PlaybackSource {
  @override
  NowPlaying now = const NowPlaying(status: 'paused');
  @override
  bool available = true;
  final did = <String>[];

  void set(bool playing) {
    now = NowPlaying(status: playing ? 'playing' : 'paused');
    notifyListeners();
  }

  @override
  Future<void> playPause() async {
    did.add(now.isPlaying ? 'pause' : 'play');
    set(!now.isPlaying);
  }

  @override
  Future<void> next() async => did.add('next');
  @override
  bool get hasVolume => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Radio extends RadioService {
  final did = <String>[];
  RadioStation? on;
  bool going = false;
  @override
  RadioStation? get station => on;
  @override
  bool get playing => going;
  @override
  Future<void> play(RadioStation station, {double? volume}) async {
    did.add('play ${station.name}');
    on = station;
    going = true;
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    did.add('stop');
    going = false;
    notifyListeners();
  }
}

/// Home Assistant, with speakers in the states given.
class _Home implements HttpClientAdapter {
  final states = <String, (String state, String name)>{};
  final past = <String, List<(DateTime, String)>>{};
  final did = <String>[];
  int queued = 3;
  bool refuses = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    final path = o.uri.path;
    Object? reply = const [];
    if (path == '/api/states') {
      reply = [
        for (final MapEntry(:key, :value) in states.entries)
          {
            'entity_id': key,
            'state': value.$1,
            'attributes': {
              'friendly_name': value.$2,
              if (!key.contains('television')) 'mass_player_type': 'player',
              'volume_level': 0.5,
            },
          },
      ];
    } else if (path.startsWith('/api/history')) {
      reply = [
        for (final MapEntry(:key, :value) in past.entries)
          [
            for (final (at, state) in value)
              {
                'entity_id': key,
                'state': state,
                'last_changed': at.toUtc().toIso8601String(),
              },
          ],
      ];
    } else if (path == '/api/template') {
      return ResponseBody.fromString('ENTRY', 200);
    } else if (path.endsWith('get_queue')) {
      reply = {
        'service_response': {
          (o.data as Map)['entity_id']: {'items': queued},
        },
      };
    } else if (path.endsWith('get_library')) {
      reply = {
        'service_response': {
          'items': [
            {'uri': 'library://track/1'},
          ],
        },
      };
    } else if (path.startsWith('/api/services')) {
      if (refuses) return ResponseBody.fromString('no', 500);
      did.add(
        '${path.split('/').last} ${(o.data as Map)['entity_id']}'.replaceAll(
          'media_player.',
          '',
        ),
      );
    }
    return ResponseBody.fromString(
      jsonEncode(reply),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Player spotify, phone;
  late _Radio radio;
  late _Home home;
  late DateTime now;
  late List<String> said;
  late MusicPlayers music;

  MusicPlayers make({String? file}) {
    final config = ConfigService();
    config.config.homeAssistant
      ..baseUrl = 'http://ha.example:8123'
      ..token = 'made-up';
    return MusicPlayers(
      radio: radio,
      spotify: spotify,
      phone: phone,
      home: HomeAssistantService(config, dio: Dio()..httpClientAdapter = home),
      file: file,
      say: said.add,
      host: 'wall',
      clock: () => now,
    );
  }

  setUp(() {
    spotify = _Player();
    phone = _Player();
    radio = _Radio();
    home = _Home();
    now = DateTime.now();
    said = [];
    music = make();
  });

  void later([int minutes = 5]) => now = now.add(Duration(minutes: minutes));
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 60));

  test('pause and play go to whichever played last', () async {
    spotify.set(true);
    later();
    spotify.set(false);
    later();
    phone.set(true);
    later();

    expect(music.run(VoiceMusicAsk.pause), 'paused');
    expect(phone.did, ['pause']);
    later();
    expect(music.run(VoiceMusicAsk.play), 'playing');
    expect(phone.did, ['pause', 'play']);
    expect(spotify.did, isEmpty);
  });

  test('the radio, tuned in again', () async {
    phone.set(true);
    phone.set(false);
    later();
    await radio.play(_station);
    later();
    expect(music.run(VoiceMusicAsk.pause), 'radio off');
    expect(music.run(VoiceMusicAsk.resume), 'playing');
    expect(radio.did, ['play Soundtracks', 'stop', 'play Soundtracks']);
    expect(phone.did, isEmpty);
  });

  test('one named, pausing what it would play over', () async {
    phone.set(true);
    music.run(VoiceMusicAsk.play, on: MusicPlayers.spotifyId);
    await settle();
    expect(spotify.did, ['play']);
    expect(phone.did, ['pause']);
  });

  test('resume is music only when some was paused, and lately', () {
    expect(music.canResume, isFalse);
    spotify.set(true);
    expect(music.canResume, isFalse);
    spotify.set(false);
    expect(music.canResume, isTrue);
    later(13 * 60);
    expect(music.canResume, isFalse);
  });

  test('kept over a restart', () async {
    final dir = await Directory.systemTemp.createTemp('music');
    addTearDown(() => dir.delete(recursive: true));
    final file = '${dir.path}/last.json';
    music = make(file: file);
    phone.set(true);
    phone.set(false);
    later();
    await radio.play(_station);
    await radio.stop();
    await settle();

    radio = _Radio();
    music = make(file: file);
    await music.load();
    later();
    music.run(VoiceMusicAsk.play);
    expect(radio.did, ['play Soundtracks']);
  });

  group('Home Assistant’s', () {
    setUp(() {
      home.states.addAll({
        'media_player.panel': ('idle', 'HomeCanvas panel'),
        'media_player.bed': ('idle', 'Bedroom'),
        'media_player.television': ('playing', 'Television'),
      });
    });

    test('played last, by its history', () async {
      spotify.set(true);
      spotify.set(false);
      home.past['media_player.bed'] = [
        (now.add(const Duration(minutes: 1)), 'playing'),
        (now.add(const Duration(minutes: 9)), 'idle'),
      ];
      later(20);
      await music.refresh();
      music.run(VoiceMusicAsk.play);
      await settle();
      expect(home.did, ['media_play bed']);
      expect(spotify.did, isEmpty);
    });

    test('Music Assistant is played here, not where it last was', () async {
      home.past['media_player.bed'] = [(now, 'playing'), (now, 'idle')];
      phone.set(true);
      await music.refresh();
      music.run(VoiceMusicAsk.play, on: MusicPlayers.musicAssistantId);
      await settle();
      expect(home.did, ['media_play panel']);
      expect(phone.did, ['pause']);
    });

    test('nothing queued: something from the library', () async {
      home.queued = 0;
      await music.refresh();
      music.run(VoiceMusicAsk.play, on: MusicPlayers.musicAssistantId);
      await settle();
      expect(home.did, ['play_media panel']);
    });

    test('playing in another room is left alone by music here', () async {
      home.states['media_player.bed'] = ('playing', 'Bedroom');
      home.states['media_player.panel'] = ('playing', 'HomeCanvas panel');
      final paused = await music.quiet();
      expect(home.did, ['media_pause panel']);
      home.did.clear();
      music.carryOn(paused);
      await settle();
      expect(home.did, ['media_play panel']);
    });

    test('what was playing a while ago is not taken as playing', () async {
      home.states['media_player.bed'] = ('playing', 'Bedroom');
      await music.refresh();
      expect(music.playing, isTrue);
      later();
      expect(music.playing, isFalse);
    });

    test('one that will not says so', () async {
      home.refuses = true;
      await music.refresh();
      music.run(VoiceMusicAsk.pause, on: 'media_player.nowhere');
      expect(said, hasLength(1));
      music.run(VoiceMusicAsk.play, on: 'media_player.bed');
      await settle();
      expect(said.last, 'Bedroom isn’t answering just now.');
    });

    test('a television is not one of the music’s', () async {
      await music.refresh();
      expect([
        for (final n in music.names) n.id,
      ], isNot(contains('media_player.television')));
    });
  });

  test('when an entity last played, from its history', () {
    final t = DateTime(2026, 12, 31, 10);
    DateTime at(int m) => t.add(Duration(minutes: m));
    DateTime? last(List<(DateTime, String)> s) => MusicPlayers.lastPlayedIn(s);
    expect(last([(at(0), 'idle')]), isNull);
    expect(last([(at(0), 'idle'), (at(5), 'playing')]), at(5));
    expect(
      last([(at(0), 'playing'), (at(5), 'paused'), (at(6), 'idle')]),
      at(5),
    );
  });

  test('the device a Bluetooth player is on', () {
    expect(
      NowPlayingService.devicePathOf(
        '/org/bluez/hci0/dev_02_00_00_AA_BB_CC/avrcp/player0',
      ),
      '/org/bluez/hci0/dev_02_00_00_AA_BB_CC',
    );
    expect(NowPlayingService.devicePathOf('/org/bluez/hci0'), isNull);
  });
}
