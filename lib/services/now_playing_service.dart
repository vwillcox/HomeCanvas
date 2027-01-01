import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Icons, IconData;

import '../l10n/l10n.dart';
import 'http_client.dart';
import 'itunes_art.dart';
import 'playback_source.dart';
import 'screen_state.dart';

/// What the connected phone is playing, read from BlueZ over D-Bus.
class NowPlaying {
  final String title;
  final String artist;
  final String album;
  final Duration duration;
  final Duration position;
  final String status; // 'playing' | 'paused' | 'stopped' | 'forward-seek' ...
  final String repeat; // 'off' | 'singletrack' | 'alltracks' | 'group'
  final bool shuffle;
  final String deviceName;

  /// Spotify's own track ID, for the library ("like") and playlist APIs.
  /// Empty for AVRCP, which has no such concept.
  final String trackId;

  const NowPlaying({
    this.title = '',
    this.artist = '',
    this.album = '',
    this.duration = Duration.zero,
    this.position = Duration.zero,
    this.status = 'stopped',
    this.repeat = 'off',
    this.shuffle = false,
    this.deviceName = '',
    this.trackId = '',
  });

  /// Only [position] can usefully change between real refreshes — everything
  /// else is only known from the source's own update, so isn't worth a full
  /// parameter list here.
  NowPlaying copyWith({Duration? position}) => NowPlaying(
    title: title,
    artist: artist,
    album: album,
    duration: duration,
    position: position ?? this.position,
    status: status,
    repeat: repeat,
    shuffle: shuffle,
    deviceName: deviceName,
    trackId: trackId,
  );

  bool get isPlaying => status == 'playing';

  /// True when there's a real track to show (AVRCP reports "Not Provided"
  /// before the phone sends anything useful).
  bool get hasTrack =>
      title.isNotEmpty && title != 'Not Provided' && status != 'stopped';

  double get progress => duration.inMilliseconds <= 0
      ? 0
      : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);

  /// Key used for artwork lookups — changes only when the track does.
  String get trackKey => '$artist|$title';
}

/// Reads "now playing" from a Bluetooth-connected phone via BlueZ's AVRCP
/// support (`org.bluez.MediaPlayer1`) and sends transport commands back.
///
/// The phone must be paired and streaming media audio to the Pi; that is what
/// brings the AVRCP control channel up. Album art isn't carried over AVRCP, so
/// it's looked up separately from the iTunes Search API by artist + title.
class NowPlayingService extends ChangeNotifier implements PlaybackSource {
  static const String _bluez = 'org.bluez';
  static const String _playerIface = 'org.bluez.MediaPlayer1';
  static const String _deviceIface = 'org.bluez.Device1';
  static const String _transportIface = 'org.bluez.MediaTransport1';

  /// AVRCP absolute volume is 0-127.
  static const int _maxVolume = 127;

  DBusClient? _client;
  DBusRemoteObject? _player;
  String? _playerPath;
  DBusRemoteObject? _transport;
  String? _transportPath;

  int _volume = 0; // raw AVRCP value, 0-127
  int _volumeBeforeMute = 0;

  /// Whether the Pi is set to take the phone's audio (A2DP sink enabled).
  /// When false the phone keeps its own audio — headphones, its own speaker —
  /// and this display is purely a remote control. AVRCP metadata and transport
  /// keep working either way.
  ///
  /// This mirrors the chosen setting rather than probing PipeWire links: links
  /// only exist while audio is actively streaming, so a paused track would
  /// otherwise look like the audio had been disconnected.
  bool get audioRouted => _preferAudioRouted;

  /// Volume as 0..1 for the UI.
  @override
  double get volume => (_volume / _maxVolume).clamp(0.0, 1.0);
  @override
  bool get muted => _volume == 0;
  @override
  bool get hasVolume => _transport != null;

  StreamSubscription<DBusSignal>? _signalSub;
  Timer? _positionTimer;

  /// How long the panel lingers after the music stops before hiding itself.
  static const Duration idleTimeout = Duration(minutes: 1);
  Timer? _idleTimer;
  bool _idleHidden = false;

  /// True once nothing has been playing for [idleTimeout]. Cleared the instant
  /// playback resumes, so the panel comes straight back.
  @override
  bool get idleHidden => _idleHidden;

  NowPlaying _now = const NowPlaying();
  @override
  NowPlaying get now => _now;

  @override
  bool get available => _player != null || _testing;

  /// Set by HOMECANVAS_TEST_TRACK: a phone that isn't there, playing a song.
  bool _testing = false;

  String? _artUrl;
  @override
  String? get artUrl => _artUrl;
  String _artForKey = '';
  final Map<String, String?> _artCache = {};

  /// The title as the sender gave it, which [now] may not show: see
  /// [shownTitle].
  String _sentTitle = '';
  final _dio = httpClient();

  Future<void> start() async {
    final test = Platform.environment['HOMECANVAS_TEST_TRACK'] ?? '';
    if (test.isNotEmpty) return _pretend(test);
    try {
      _client = DBusClient.system();
      await _findPlayer();
      await _watchObjectManager();
      // BlueZ doesn't push Position updates, so poll while playing — and
      // while the screen is lit, since the position is only for showing.
      _positionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_screen?.lit ?? true) _refreshPosition();
      });
    } catch (e) {
      debugPrint('NowPlayingService.start error: $e');
    }
  }

  /// HOMECANVAS_TEST_TRACK=`artist|title|album|seconds|from`: plays that
  /// song from `from` seconds in, on no phone at all — the full player, its
  /// cover and its lyrics, on a machine with no Bluetooth to speak of.
  /// Several songs, split by `;`, play one after another, round and round.
  void _pretend(String spec) {
    final songs = spec.split(';').where((s) => s.trim().isNotEmpty).toList();
    var playing = 0;
    void play(int i) {
      final p = songs[i].split('|');
      String at(int i) => i < p.length ? p[i].trim() : '';
      _now = NowPlaying(
        artist: at(0),
        title: at(1),
        album: at(2),
        duration: Duration(seconds: int.tryParse(at(3)) ?? 240),
        position: Duration(seconds: int.tryParse(at(4)) ?? 0),
        status: 'playing',
        deviceName: 'Phone',
      );
      _artForKey = _now.trackKey;
      unawaited(_lookupArtwork(_now.artist, _now.title));
      notifyListeners();
    }

    _testing = true;
    play(playing);
    _positionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final next = _now.position + const Duration(seconds: 1);
      if (next >= _now.duration) {
        playing = (playing + 1) % songs.length;
        return play(playing);
      }
      _now = _now.copyWith(position: next);
      notifyListeners();
    });
  }

  /// One subscription covers everything under org.bluez: the phone appearing
  /// and disappearing, and live property updates for the active player.
  Future<void> _watchObjectManager() async {
    final root = DBusRemoteObjectManager(
      _client!,
      name: _bluez,
      path: DBusObjectPath('/'),
    );
    _signalSub = root.signals.listen((signal) {
      if (signal is DBusObjectManagerInterfacesAddedSignal) {
        if (signal.interfacesAndProperties.containsKey(_playerIface)) {
          _attach(signal.changedPath.value);
        }
      } else if (signal is DBusObjectManagerInterfacesRemovedSignal) {
        if (signal.interfaces.contains(_playerIface) &&
            signal.changedPath.value == _playerPath) {
          _detach();
          // Another may still be connected.
          unawaited(_findPlayer().catchError((_) {}));
        }
      } else if (signal is DBusObjectManagerInterfacesAddedSignal &&
          signal.interfacesAndProperties.containsKey(_transportIface)) {
        _attachTransport(signal.changedPath.value);
      } else if (signal is DBusPropertiesChangedSignal) {
        if (signal.propertiesInterface == _playerIface &&
            signal.path.value == _playerPath) {
          _applyProperties(signal.changedProperties);
        } else if (signal.propertiesInterface == _playerIface &&
            _saysPlaying(signal.changedProperties)) {
          // Two are connected, and the other one has started: that is the
          // one being listened to.
          unawaited(_follow(signal.path.value));
        } else if (signal.propertiesInterface == _transportIface &&
            signal.path.value == _transportPath) {
          // The phone can change volume at its end too.
          final v = signal.changedProperties['Volume'];
          if (v != null) {
            _volume = v.asUint16();
            if (_volume > 0) _volumeBeforeMute = _volume;
            notifyListeners();
          }
        }
      }
    });
  }

  Future<void> _findPlayer() async {
    final root = DBusRemoteObjectManager(
      _client!,
      name: _bluez,
      path: DBusObjectPath('/'),
    );
    final objects = await root.getManagedObjects();
    String? path;
    for (final entry in objects.entries) {
      final player = entry.value[_playerIface];
      if (player == null) continue;
      path = entry.key.value;
      if (_saysPlaying(player)) break;
    }
    if (path == null) return;
    await _attach(path);
    _transportOf(path, objects);
  }

  static bool _saysPlaying(Map<String, DBusValue> props) =>
      switch (props['Status']) {
        final DBusString s => s.value == 'playing',
        _ => false,
      };

  /// Shows and controls the player at [path] from here on.
  Future<void> _follow(String path) async {
    _detach();
    await _attach(path);
    try {
      final root = DBusRemoteObjectManager(
        _client!,
        name: _bluez,
        path: DBusObjectPath('/'),
      );
      _transportOf(path, await root.getManagedObjects());
    } catch (e) {
      debugPrint('NowPlaying: transport of $path: $e');
    }
  }

  /// Volume lives on the audio transport, not the player: the one of the
  /// device the player at [path] is on.
  void _transportOf(
    String path,
    Map<DBusObjectPath, Map<String, Map<String, DBusValue>>> objects,
  ) {
    final device = devicePathOf(path);
    if (device == null || path != _playerPath) return;
    for (final entry in objects.entries) {
      if (entry.value.containsKey(_transportIface) &&
          entry.key.value.startsWith('$device/')) {
        _attachTransport(entry.key.value);
      }
    }
  }

  /// "/org/bluez/hci0/dev_AA_BB" of anything beneath it.
  @visibleForTesting
  static String? devicePathOf(String path) =>
      RegExp(r'^.*/dev_[0-9A-F_]+(?=/|$)').firstMatch(path)?.group(0);

  void _attachTransport(String path) {
    _transportPath = path;
    _transport = DBusRemoteObject(
      _client!,
      name: _bluez,
      path: DBusObjectPath(path),
    );
    unawaited(_refreshVolume());
  }

  Future<void> _refreshVolume() async {
    try {
      final v = await _transport?.getProperty(_transportIface, 'Volume');
      if (v != null) {
        _volume = v.asUint16();
        if (_volume > 0) _volumeBeforeMute = _volume;
        notifyListeners();
      }
    } catch (_) {
      // Transport can disappear when the phone disconnects.
    }
  }

  /// Set volume from a 0..1 slider value.
  @override
  Future<void> setVolume(double fraction) async {
    final raw = (fraction.clamp(0.0, 1.0) * _maxVolume).round();
    _volume = raw;
    if (raw > 0) _volumeBeforeMute = raw;
    notifyListeners();
    try {
      await _transport?.setProperty(_transportIface, 'Volume', DBusUint16(raw));
    } catch (e) {
      debugPrint('setVolume error: $e');
    }
  }

  /// Mute drops the volume to zero and remembers where it was.
  @override
  Future<void> toggleMute() async {
    if (muted) {
      final restore = _volumeBeforeMute > 0
          ? _volumeBeforeMute
          : _maxVolume ~/ 3;
      await setVolume(restore / _maxVolume);
    } else {
      _volumeBeforeMute = _volume;
      await setVolume(0);
    }
  }

  Future<void> _attach(String path) async {
    _playerPath = path;
    _player = DBusRemoteObject(
      _client!,
      name: _bluez,
      path: DBusObjectPath(path),
    );
    await _refreshAll();
    // Re-apply the "control only" preference: PipeWire turns the audio profile
    // back on by itself when the phone reconnects.
    if (!_preferAudioRouted) await setAudioRouted(false);
  }

  /// Desired routing, set from Settings and re-applied on reconnect.
  bool _preferAudioRouted = true;
  set preferAudioRouted(bool v) {
    _preferAudioRouted = v;
    unawaited(setAudioRouted(v));
  }

  void _detach() {
    _player = null;
    _playerPath = null;
    _transport = null;
    _transportPath = null;
    _now = const NowPlaying();
    _sentTitle = '';
    _artUrl = null;
    _artForKey = '';
    _idleTimer?.cancel();
    _idleTimer = null;
    _idleHidden = false;
    notifyListeners();
  }

  /// Whether the sender said what is playing. AVRCP's "Not Provided" is it
  /// saying it has not.
  static bool named(String title) =>
      title.isNotEmpty && title != 'Not Provided';

  /// What to call the track. Some senders say they are playing and never say
  /// what — a Mac playing Spotify, for one — and showed as nothing playing
  /// while music came out of the panel. Named after the device instead, with
  /// the controls still working: as Spotify's own "Playing on Spotify" for
  /// audio it will not name. Paused and unnamed is nothing, as there.
  @visibleForTesting
  static String shownTitle(String title, String status, String device) {
    if (named(title) || status != 'playing') return title;
    return tr('nowPlaying.playingFrom', 'Playing from {device}', {
      'device': device.isEmpty ? 'Bluetooth' : device,
    });
  }

  /// Friendly name of the phone, from the parent Device1 object.
  Future<String> _deviceName() async {
    try {
      final path = _playerPath;
      if (path == null) return '';
      final devicePath = path.substring(0, path.lastIndexOf('/'));
      final dev = DBusRemoteObject(
        _client!,
        name: _bluez,
        path: DBusObjectPath(devicePath),
      );
      final v = await dev.getProperty(_deviceIface, 'Alias');
      return (v as DBusString).value;
    } catch (_) {
      return '';
    }
  }

  Future<void> _refreshAll() async {
    final p = _player;
    if (p == null) return;
    try {
      final props = await p.getAllProperties(_playerIface);
      final name = await _deviceName();
      _applyProperties(props, deviceName: name, notify: false);
      notifyListeners();
    } catch (e) {
      debugPrint('NowPlaying refresh error: $e');
    }
  }

  void _applyProperties(
    Map<String, DBusValue> props, {
    String? deviceName,
    bool notify = true,
  }) {
    var title = _sentTitle;
    var artist = _now.artist;
    var album = _now.album;
    var duration = _now.duration;

    final track = props['Track'];
    if (track != null) {
      final map = track.asStringVariantDict();
      String str(String key) =>
          map[key] is DBusString ? map[key]!.asString() : '';
      int uint(String key) => map[key] is DBusUint32 ? map[key]!.asUint32() : 0;
      title = str('Title');
      artist = str('Artist');
      album = str('Album');
      duration = Duration(milliseconds: uint('Duration'));
    }

    final status = props['Status'] is DBusString
        ? (props['Status'] as DBusString).value
        : _now.status;
    final repeat = props['Repeat'] is DBusString
        ? (props['Repeat'] as DBusString).value
        : _now.repeat;
    final shuffleRaw = props['Shuffle'] is DBusString
        ? (props['Shuffle'] as DBusString).value
        : (_now.shuffle ? 'alltracks' : 'off');
    final position = props['Position'] is DBusUint32
        ? Duration(milliseconds: (props['Position'] as DBusUint32).value)
        : _now.position;

    _sentTitle = title;
    final device = deviceName ?? _now.deviceName;
    _now = NowPlaying(
      title: shownTitle(title, status, device),
      artist: artist,
      album: album,
      duration: duration,
      position: position,
      status: status,
      repeat: repeat,
      shuffle: shuffleRaw != 'off',
      deviceName: device,
    );

    _updateIdleTimer();

    if (named(title) && _now.hasTrack && _now.trackKey != _artForKey) {
      _artForKey = _now.trackKey;
      unawaited(_lookupArtwork(_now.artist, _now.title));
    }
    if (notify) notifyListeners();
  }

  /// Playing -> show immediately and cancel any pending hide.
  /// Not playing -> start a one-shot timer that hides the panel afterwards.
  void _updateIdleTimer() {
    if (_now.isPlaying) {
      _idleTimer?.cancel();
      _idleTimer = null;
      if (_idleHidden) {
        _idleHidden = false;
        notifyListeners();
      }
      return;
    }
    // Already counting down: let the existing timer run rather than restarting
    // it on every unrelated property change.
    if (_idleHidden || _idleTimer != null) return;
    _idleTimer = Timer(idleTimeout, () {
      _idleTimer = null;
      if (!_now.isPlaying) {
        _idleHidden = true;
        notifyListeners();
      }
    });
  }

  Future<void> _refreshPosition() async {
    final p = _player;
    if (p == null || !_now.isPlaying) return;
    try {
      final v = await p.getProperty(_playerIface, 'Position');
      if (v is DBusUint32) {
        _now = NowPlaying(
          title: _now.title,
          artist: _now.artist,
          album: _now.album,
          duration: _now.duration,
          position: Duration(milliseconds: v.value),
          status: _now.status,
          repeat: _now.repeat,
          shuffle: _now.shuffle,
          deviceName: _now.deviceName,
        );
        notifyListeners();
      }
    } catch (_) {
      // The player can vanish mid-poll when the phone disconnects.
    }
  }

  // ---- Audio routing ------------------------------------------------------

  /// The Bluetooth card id in PipeWire, needed to switch its profile.
  Future<String?> _bluezCardId() async {
    try {
      final r = await Process.run('wpctl', ['status']);
      if (r.exitCode != 0) return null;
      for (final line in (r.stdout as String).split('\n')) {
        if (line.contains('[bluez5]')) {
          final m = RegExp(r'(\d+)\.').firstMatch(line);
          if (m != null) return m.group(1);
        }
      }
    } catch (e) {
      debugPrint('bluez card lookup error: $e');
    }
    return null;
  }

  /// Choose whether the Pi plays the phone's audio, or only controls it.
  ///
  /// Profile "off" stops the A2DP sink so the phone keeps its audio (e.g. to
  /// headphones) while AVRCP metadata and transport still work — verified on
  /// the device. Note PipeWire may re-enable the profile when the phone
  /// reconnects, so this is applied again on reconnect.
  Future<void> setAudioRouted(bool routed) async {
    _preferAudioRouted = routed;
    notifyListeners();
    final id = await _bluezCardId();
    if (id == null) return;
    try {
      // 0 = Off, 65536 = Audio Gateway (A2DP Source & HSP/HFP AG)
      await Process.run('wpctl', ['set-profile', id, routed ? '65536' : '0']);
    } catch (e) {
      debugPrint('setAudioRouted error: $e');
    }
  }

  // ---- Transport controls -------------------------------------------------

  Future<void> _call(String method) async {
    try {
      await _player?.callMethod(
        _playerIface,
        method,
        [],
        replySignature: DBusSignature(''),
      );
    } catch (e) {
      debugPrint('NowPlaying $method error: $e');
    }
  }

  @override
  Future<void> playPause() => _now.isPlaying ? _call('Pause') : _call('Play');
  @override
  Future<void> next() => _call('Next');
  @override
  Future<void> previous() => _call('Previous');

  /// BlueZ's AVRCP surface has no absolute-seek method, only relative
  /// fast-forward/rewind, so there's nothing faithful to do here.
  @override
  bool get canSeek => false;
  @override
  Future<void> seek(Duration position) async {}

  @override
  IconData get sourceIcon => Icons.bluetooth_audio;

  /// BlueZ's AVRCP surface has no library or playlist API — those are
  /// Spotify Web API concepts only.
  @override
  bool get canLike => false;
  @override
  bool get isLiked => false;
  @override
  Future<void> toggleLike() async {}
  @override
  bool get canAddToPlaylist => false;
  @override
  Future<List<PlaylistInfo>> loadPlaylists() async => const [];
  @override
  Future<void> addToPlaylist(String playlistId) async {}

  Future<void> _setProperty(String name, String value) async {
    try {
      await _player?.setProperty(_playerIface, name, DBusString(value));
    } catch (e) {
      debugPrint('NowPlaying set $name error: $e');
    }
  }

  /// Cycle off -> repeat this track -> repeat all -> off.
  @override
  Future<void> cycleRepeat() async {
    const order = ['off', 'singletrack', 'alltracks'];
    final i = order.indexOf(_now.repeat);
    await _setProperty('Repeat', order[(i + 1) % order.length]);
  }

  @override
  Future<void> toggleShuffle() =>
      _setProperty('Shuffle', _now.shuffle ? 'off' : 'alltracks');

  // ---- Album artwork ------------------------------------------------------

  /// AVRCP carries no cover art, so resolve it from the iTunes Search API.
  /// Searching by song (artist + title) is far more accurate than by album:
  /// AVRCP album strings often carry suffixes like "(Deluxe) [Explicit]".
  Future<void> _lookupArtwork(String artist, String title) async {
    final key = '$artist|$title';
    if (_artCache.containsKey(key)) {
      _artUrl = _artCache[key];
      notifyListeners();
      return;
    }
    _artUrl = null;
    notifyListeners();
    final art = await itunesSongArt(_dio, artist: artist, song: title);
    _artCache[key] = art;
    if (_artForKey == key) {
      _artUrl = art;
      notifyListeners();
    }
  }

  /// Whether the screen is lit — see [start].
  ScreenState? _screen;
  set screen(ScreenState screen) => _screen = screen;

  @override
  void dispose() {
    _positionTimer?.cancel();
    _idleTimer?.cancel();
    _signalSub?.cancel();
    _client?.close();
    super.dispose();
  }
}
