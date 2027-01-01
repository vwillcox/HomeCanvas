import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../l10n/l10n.dart';
import '../map_text.dart';
import 'home_assistant_service.dart';
import 'playback_source.dart';
import 'radio_service.dart';
import 'radio_stations.dart';
import 'voice_commands.dart';

/// One thing that plays music, and when it last did.
abstract class MusicPlayer {
  String get id;

  /// What it is called, for saying that it cannot be reached.
  String get name;

  /// Whether it is there to be asked at all.
  bool get available;
  bool get playing;

  /// Whether it is heard from the panel, so that two of these at once would
  /// play over each other.
  bool get here => true;

  /// When it started, for one that is playing; when it last stopped, for one
  /// that is not. Null when it is not known ever to have played.
  DateTime? lastPlayed;

  /// Each says whether it was done.
  Future<bool> play();
  Future<bool> pause();
  Future<bool> next();
  Future<bool> previous();

  /// 0 to 1, or null when it has none to set.
  double? get volume;
  Future<bool> setVolume(double to);
  bool get muted;
  Future<bool> setMuted(bool to);
}

/// The radio: no pause, so it is stopped, and tuned in again.
class _Radio extends MusicPlayer {
  _Radio(this.radio);
  final RadioService radio;

  /// The station on last, kept over a restart.
  RadioStation? station;

  @override
  String get id => 'radio';
  @override
  String get name => tr('widget.radio.name', 'Radio');
  @override
  bool get available => (radio.station ?? station) != null;
  @override
  bool get playing => radio.playing;
  @override
  Future<bool> play() async {
    final s = radio.station ?? station;
    if (s == null) return false;
    await radio.play(s);
    return true;
  }

  @override
  Future<bool> pause() => radio.stop().then((_) => true);
  // Along the dashboard's stations: see MusicPlayers.run.
  @override
  Future<bool> next() async => false;
  @override
  Future<bool> previous() async => false;
  @override
  double get volume => radio.volume / 100;
  @override
  Future<bool> setVolume(double to) =>
      radio.setVolume(to * 100).then((_) => true);
  @override
  bool get muted => false;
  @override
  Future<bool> setMuted(bool to) => to ? pause() : play();
}

/// Spotify, or a phone or computer over Bluetooth.
class _Source extends MusicPlayer {
  _Source(this.id, this.source, this._name);
  final PlaybackSource source;
  final String Function() _name;

  @override
  final String id;
  @override
  String get name => _name();
  @override
  bool get available => source.available;
  @override
  bool get playing => source.available && source.now.isPlaying;
  @override
  Future<bool> play() async {
    if (!playing) await source.playPause();
    return true;
  }

  @override
  Future<bool> pause() async {
    if (playing) await source.playPause();
    return true;
  }

  @override
  Future<bool> next() => source.next().then((_) => true);
  @override
  Future<bool> previous() => source.previous().then((_) => true);
  @override
  double? get volume => source.hasVolume ? source.volume : null;
  @override
  Future<bool> setVolume(double to) => source.setVolume(to).then((_) => true);
  @override
  bool get muted => source.muted;
  @override
  Future<bool> setMuted(bool to) async {
    if (source.muted != to) await source.toggleMute();
    return true;
  }
}

/// A speaker Home Assistant knows: one of Music Assistant's, mostly.
class _Speaker extends MusicPlayer {
  _Speaker(this._home, this.entity, {required this.here});
  final HomeAssistantService _home;
  final HaEntity entity;

  @override
  final bool here;

  @override
  String get id => entity.id;
  @override
  String get name => entity.name;
  bool get musicAssistant =>
      entity.attributes['mass_player_type'] != null ||
      entity.attributes['app_id'] == 'music_assistant';
  @override
  bool get available => !entity.unavailable;
  @override
  bool get playing => entity.state == 'playing' || entity.state == 'buffering';

  Future<bool> _ask(String service, [Map<String, Object?> more = const {}]) =>
      _home.service('media_player', service, {'entity_id': id, ...more});

  /// Carries its queue on. One of Music Assistant's with nothing queued is
  /// given something: its favourites, or anything else in the library.
  @override
  Future<bool> play() async {
    if (musicAssistant) {
      final queue = (await _home.serviceReply('music_assistant', 'get_queue', {
        'entity_id': id,
      }))?[id];
      if (queue is Map && queue['items'] == 0) return _playLibrary();
    }
    return _ask('media_play');
  }

  Future<bool> _playLibrary() async {
    final entry = await _home.template('{{ config_entry_id("$id") }}');
    if (entry == null || entry.isEmpty || entry == 'None') return false;
    for (final favourites in [true, false]) {
      final reply = await _home.serviceReply('music_assistant', 'get_library', {
        'config_entry_id': entry,
        'media_type': 'track',
        'order_by': 'random',
        'limit': 50,
        if (favourites) 'favorite': true,
      });
      final items = reply?['items'];
      final tracks = [
        if (items is List)
          for (final t in items)
            if (t is Map && t['uri'] is String) t['uri'] as String,
      ];
      if (tracks.isEmpty) continue;
      return _home.service('music_assistant', 'play_media', {
        'entity_id': id,
        'media_id': tracks,
        'enqueue': 'replace',
      });
    }
    return false;
  }

  @override
  Future<bool> pause() => _ask('media_pause');
  @override
  Future<bool> next() => _ask('media_next_track');
  @override
  Future<bool> previous() => _ask('media_previous_track');
  @override
  double? get volume => switch (entity.attributes['volume_level']) {
    final num v => v.toDouble(),
    _ => null,
  };
  @override
  Future<bool> setVolume(double to) => _ask('volume_set', {'volume_level': to});
  @override
  bool get muted => entity.attributes['is_volume_muted'] == true;
  @override
  Future<bool> setMuted(bool to) =>
      _ask('volume_mute', {'is_volume_muted': to});
}

/// Everything that plays music, for "pause", "play" and "resume" to go to
/// whichever played last — or to the one that was named.
///
/// The panel's own are watched as they play. Home Assistant's are asked
/// about when somebody speaks, its history saying when each last played:
/// nothing is polled for the sake of a command that may never come.
class MusicPlayers {
  MusicPlayers({
    required RadioService radio,
    required PlaybackSource spotify,
    required PlaybackSource phone,
    required this.home,
    this.file,
    this.say,
    String? host,
    DateTime Function()? clock,
  }) : _radio = _Radio(radio),
       _host = (host ?? Platform.localHostname).toLowerCase(),
       _clock = clock ?? DateTime.now {
    _own = [
      _Source(spotifyId, spotify, () => 'Spotify'),
      _Source(phoneId, phone, () {
        final device = phone.now.deviceName;
        return device.isEmpty ? tr('music.phone', 'The phone') : device;
      }),
      _radio,
    ];
    for (final p in _own) {
      _wasPlaying[p.id] = false;
    }
    for (final Listenable l in [radio, spotify, phone]) {
      l.addListener(_watch);
    }
  }

  static const spotifyId = 'spotify';
  static const phoneId = 'phone';

  /// Music Assistant itself, on whichever of its speakers.
  static const musicAssistantId = 'music_assistant';

  final _Radio _radio;
  final HomeAssistantService home;
  final String _host;
  final DateTime Function() _clock;

  /// Where what played last is kept, over a restart. Null keeps nothing.
  final String? file;

  /// Says that a player asked for could not do it.
  final void Function(String words)? say;

  late final List<MusicPlayer> _own;
  final _wasPlaying = <String, bool>{};

  /// When Home Assistant's players last started or stopped, by entity.
  Map<String, DateTime> _homeTimes = {};
  DateTime? _homeAsked;

  /// How long what Home Assistant said is gone by. Older than this, a
  /// speaker it had playing may long since have stopped.
  static const homeFresh = Duration(minutes: 1);

  /// How far back Home Assistant is asked about.
  static const _homeBack = Duration(days: 3);

  /// How long after the music stopped "resume" still means the music, and
  /// not the dashboard's pages.
  static const resumeWithin = Duration(hours: 12);

  void _watch() {
    var changed = false;
    for (final p in _own) {
      final playing = p.playing;
      if (playing == _wasPlaying[p.id]) continue;
      _wasPlaying[p.id] = playing;
      p.lastPlayed = _clock();
      if (playing && p == _radio) _radio.station = _radio.radio.station;
      changed = true;
    }
    // One after another, so two at once cannot write over each other.
    if (changed) _kept = _kept.then((_) => _keep());
  }

  /// Reads what played last before the panel was restarted.
  Future<void> load() async {
    await _read();
    // Playing before this was made to watch.
    _watch();
  }

  Future<void> _read() async {
    final path = file;
    if (path == null) return;
    try {
      final f = File(path);
      if (!await f.exists()) return;
      final data = jsonDecode(await f.readAsString());
      if (data is! Map) return;
      for (final p in _own) {
        final at = DateTime.tryParse('${data[p.id]}');
        // One already playing knows better.
        if (at != null) p.lastPlayed ??= at;
      }
      final s = data['station'];
      if (s is Map && '${s['url'] ?? ''}'.isNotEmpty) {
        _radio.station ??= RadioStation(
          '${s['id']}',
          '${s['name']}',
          '${s['country']}',
          '${s['url']}',
          badge: s['badge'] as String?,
        );
      }
    } catch (e) {
      debugPrint('Music: could not read $path: $e');
    }
  }

  Future<void> _kept = Future.value();

  Future<void> _keep() async {
    final path = file;
    if (path == null) return;
    final s = _radio.station;
    try {
      final f = File(path);
      await f.parent.create(recursive: true);
      await f.writeAsString(
        jsonEncode({
          for (final p in _own)
            if (p.lastPlayed != null) p.id: p.lastPlayed!.toIso8601String(),
          if (s != null)
            'station': {
              'id': s.id,
              'name': s.name,
              'country': s.country,
              'url': s.url,
              'badge': s.badge,
            },
        }),
        flush: true,
      );
    } catch (e) {
      debugPrint('Music: could not keep what played in $path: $e');
    }
  }

  /// Asks Home Assistant what is playing and what played last. On the wake
  /// words, so it is known by the time the rest has been said.
  Future<void> refresh() async {
    if (!home.configured) return;
    await home.refresh();
    if (home.error != null) return;
    final now = _clock();
    final ids = [for (final e in _entities) e.id];
    if (ids.isNotEmpty) {
      final past = await home.stateHistory(ids, now.subtract(_homeBack));
      _homeTimes = {
        for (final MapEntry(:key, :value) in past.entries)
          key: ?lastPlayedIn(value),
      };
    }
    _homeAsked = now;
  }

  /// From an entity's states, oldest first: when it started, if it is
  /// playing, or when it last stopped. Null when it never played.
  @visibleForTesting
  static DateTime? lastPlayedIn(List<(DateTime, String)> states) {
    for (var i = states.length - 1; i >= 0; i--) {
      if (states[i].$2 != 'playing') continue;
      if (i + 1 < states.length) return states[i + 1].$1;
      while (i > 0 && states[i - 1].$2 == 'playing') {
        i--;
      }
      return states[i].$1;
    }
    return null;
  }

  /// Home Assistant's players that are for music: a television's own is not,
  /// though Music Assistant's for the same television is.
  Iterable<HaEntity> get _entities => home.all.where((e) {
    if (e.domain != 'media_player') return false;
    // The same Spotify, by another way in.
    if (e.id.contains('spotify') && _own.first.available) return false;
    final a = e.attributes;
    return a['mass_player_type'] != null ||
        a['app_id'] == 'music_assistant' ||
        a.text('device_class') == 'speaker';
  });

  List<_Speaker> get _speakers => [
    for (final e in _entities)
      _Speaker(home, e, here: _isPanel(e.name))..lastPlayed = _homeTimes[e.id],
  ];

  /// Whether a speaker of this name is the panel's own.
  bool _isPanel(String name) {
    final n = name.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
    final host = _host.replaceAll(RegExp('[^a-z0-9]'), '');
    return n.contains('homecanvas') || (host.length > 3 && n.contains(host));
  }

  bool get _homeKnown {
    final asked = _homeAsked;
    return asked != null && _clock().difference(asked) < homeFresh;
  }

  List<MusicPlayer> get _all => [..._own, if (_homeKnown) ..._speakers];

  /// What each is called when it is asked for by name.
  List<MusicName> get names {
    final speakers = _speakers;
    return [
      const MusicName(spotifyId, ['spotify', 'spotty fi', 'spot ify']),
      MusicName(phoneId, [
        'phone',
        'bluetooth',
        if (_own[1].available) _own[1].name,
      ]),
      if (speakers.any((s) => s.musicAssistant))
        const MusicName(musicAssistantId, [
          'music assistant',
          'music assistants',
          'music assistance',
        ]),
      for (final s in speakers) MusicName(s.id, [s.name], speaker: true),
    ];
  }

  /// The latest of [among]: of those playing the last to start, or of those
  /// not, the last to stop. Any known to have played before any not.
  MusicPlayer? _latest(Iterable<MusicPlayer> among) {
    MusicPlayer? best;
    for (final p in among) {
      final at = p.lastPlayed, bestAt = best?.lastPlayed;
      if (best == null ||
          (at != null && (bestAt == null || at.isAfter(bestAt)))) {
        best = p;
      }
    }
    // A speaker is often there twice, as itself and as Music Assistant's,
    // which is the one holding the queue.
    final picked = best;
    if (picked is _Speaker && !picked.musicAssistant) {
      for (final p in among) {
        if (p is _Speaker &&
            p.musicAssistant &&
            p.lastPlayed != null &&
            p.lastPlayed!.difference(picked.lastPlayed ?? p.lastPlayed!).abs() <
                const Duration(seconds: 10)) {
          return p;
        }
      }
    }
    return best;
  }

  /// Whether anything is playing, so far as is known.
  bool get playing => _all.any((p) => p.playing);

  /// Whether "resume" has music to go to: some was paused, not too long ago,
  /// and none is playing.
  bool get canResume {
    if (playing) return false;
    final at = _target(null, starting: true)?.lastPlayed;
    return at != null && _clock().difference(at) < resumeWithin;
  }

  MusicPlayer? _target(String? on, {required bool starting}) {
    final all = _all;
    if (on == null) {
      final playing = _latest(all.where((p) => p.playing));
      if (playing != null) return playing;
      // A speaker elsewhere in the house, or one switched off, that has not
      // played in days is nobody's last player.
      return _latest(
        all.where(
          (p) =>
              p.lastPlayed != null &&
                  (p.available ||
                      _clock().difference(p.lastPlayed!) < resumeWithin) ||
              p.available && p is! _Speaker,
        ),
      );
    }
    if (on != musicAssistantId) {
      return all.where((p) => p.id == on).firstOrNull;
    }
    final its = all
        .whereType<_Speaker>()
        .where((p) => p.musicAssistant && p.available)
        .toList();
    // Asked to play, with no room said: here, where it was asked.
    final here = its.where((p) => p.here).firstOrNull;
    if (starting && here != null) return here;
    return _latest(its.where((p) => p.playing)) ?? here ?? _latest(its);
  }

  /// Does [ask] to the player that played last, or to [on]. [stations] are
  /// what the radio steps through. Says what was done, or null when there
  /// is nothing to do it to.
  String? run(
    VoiceMusicAsk ask, {
    String? on,
    List<RadioStation> stations = const [],
  }) {
    final starting = ask == VoiceMusicAsk.play || ask == VoiceMusicAsk.resume;
    final p = _target(on, starting: starting);
    if (p == null) {
      if (on == null) return null;
      _cannot(names.where((n) => n.id == on).firstOrNull?.names.first ?? on);
      return 'nothing to play';
    }
    if (!p.available) {
      _cannot(p.name);
      return 'nothing to play';
    }
    void doing(Future<bool> done) => unawaited(
      done.then((ok) {
        if (!ok) _cannot(p.name);
      }),
    );
    switch (ask) {
      case VoiceMusicAsk.play || VoiceMusicAsk.resume:
        if (!p.playing) {
          // Not over what the panel is playing already.
          if (p.here) unawaited(quiet(except: p));
          doing(p.play());
        }
        return 'playing';
      case VoiceMusicAsk.pause:
        if (p.playing) doing(p.pause());
        return p == _radio ? 'radio off' : 'paused';
      case VoiceMusicAsk.next || VoiceMusicAsk.previous:
        final by = ask == VoiceMusicAsk.next ? 1 : -1;
        if (p == _radio) {
          final to = _radio.radio.stepFrom(stations, by);
          if (to == null) return null;
          unawaited(_radio.radio.play(to));
          return to.name;
        }
        doing(by > 0 ? p.next() : p.previous());
        return by > 0 ? 'next track' : 'previous track';
      case VoiceMusicAsk.louder || VoiceMusicAsk.quieter:
        final now = p.volume;
        if (now == null) return null;
        final up = ask == VoiceMusicAsk.louder;
        doing(p.setVolume((now + (up ? 0.1 : -0.1)).clamp(0.0, 1.0)));
        return up ? 'louder' : 'quieter';
      case VoiceMusicAsk.mute || VoiceMusicAsk.unmute:
        if (p.volume == null) return null;
        final mute = ask == VoiceMusicAsk.mute;
        if (p == _radio) {
          // No mute of its own: off, and on again.
          if (mute == p.playing) doing(p.setMuted(mute));
          return mute ? 'radio off' : 'playing';
        }
        doing(p.setMuted(mute));
        return mute ? 'muted' : 'unmuted';
    }
  }

  void _cannot(String name) => say?.call(
    tr('music.cannot', '{player} isn’t answering just now.', {'player': name}),
  );

  /// Pauses whatever is heard from the panel but [except], and gives what
  /// it paused, for [carryOn]. The panel's own at once; Music Assistant's
  /// speaker here once Home Assistant has said it is playing.
  Future<List<MusicPlayer>> quiet({MusicPlayer? except}) async {
    final paused = <MusicPlayer>[];
    final waits = <Future<bool>>[];
    void stop(MusicPlayer p) {
      if (!p.playing || p.id == except?.id) return;
      paused.add(p);
      waits.add(p.pause());
    }

    _own.forEach(stop);
    if (home.configured) {
      await refresh();
      if (_homeKnown) _speakers.where((s) => s.here).forEach(stop);
    }
    await Future.wait(waits);
    return paused;
  }

  /// As [quiet], when the radio is what is starting.
  Future<void> quietForRadio() => quiet(except: _radio);

  /// Plays again what [quiet] paused, unless something else has started.
  void carryOn(List<MusicPlayer> paused) {
    if (paused.isEmpty || _own.any((p) => p.playing)) return;
    for (final p in paused) {
      unawaited(p.play());
    }
  }
}
