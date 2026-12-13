import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:homecanvas_link/homecanvas_link.dart' as link;
import 'package:path/path.dart' as p;

import '../app_paths.dart';
import 'device_channel.dart';
import 'private_file.dart';

/// A phone or computer that collects links from the panel: the companion
/// app with "Receive links" on, or the receiver on a computer.
class OutboxDevice {
  OutboxDevice({
    required this.kid,
    required this.publicKey,
    required this.name,
    required this.kind,
    required this.sender,
    required this.seen,
    this.address,
    this.wakeMac,
    this.can = const {},
    Map<String, String>? settings,
  }) : settings = settings ?? {};

  /// First eight bytes of SHA-256 over [publicKey], as hex — worked out
  /// here, not taken from the device.
  final String kid;

  /// The device's own X25519 key. Links are sealed to it, so only that
  /// device can read them, whatever they pass through on the way.
  final List<int> publicKey;

  /// What the device calls itself: "Pixel 8", a computer's host name.
  final String name;

  /// `phone` or `computer`, for the icon.
  final String kind;

  /// Whose token it collects with — a name from the Share Inbox's senders.
  final String sender;

  DateTime seen;

  /// Where on the home network it last asked from — never an address
  /// outside it — and the hardware address it says it wakes on: what a
  /// computer needs to be switched on from the panel. See `ComputerPower`.
  String? address;
  String? wakeMac;

  /// What it says it can do when told to switch off — `shutdown`, `sleep`.
  /// Empty for a phone, and for the computer receiver from before 2.1,
  /// which only shuts down.
  Set<String> can;

  /// What has been chosen for it on the panel: see [DeviceChannel.configure].
  final Map<String, String> settings;

  /// What it is called on the panel: the name chosen for it, or its own.
  String get label => settings['name'] ?? name;

  /// Whether it can be put to sleep, and not only shut down.
  bool get canSleep => can.contains(link.canSleep);

  static OutboxDevice? fromJson(Object? j) {
    if (j is! Map<String, dynamic>) return null;
    try {
      return OutboxDevice(
        kid: '${j['kid']}',
        publicKey: base64Decode('${j['key']}'),
        name: '${j['name'] ?? ''}',
        kind: '${j['kind'] ?? 'phone'}',
        sender: '${j['sender'] ?? ''}',
        seen:
            DateTime.tryParse('${j['seen']}') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        address: j['address'] as String?,
        wakeMac: j['wakeMac'] as String?,
        can: {for (final c in j['can'] as List? ?? const []) '$c'},
        settings: switch (j['settings']) {
          final Map<String, dynamic> m => {
            for (final e in m.entries) e.key: '${e.value}',
          },
          // Written before 2.1, when "switch off" meant shut down: a
          // computer paired then goes on doing so.
          _ when j['kind'] == 'computer' => {'off': 'shutdown'},
          _ => {},
        },
      );
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
    'kid': kid,
    'key': base64Encode(publicKey),
    'name': name,
    'kind': kind,
    'sender': sender,
    'seen': seen.toIso8601String(),
    'address': ?address,
    'wakeMac': ?wakeMac,
    if (can.isNotEmpty) 'can': can.toList(),
    // Written even when empty: without it, it is taken for one paired
    // before 2.1.
    'settings': settings,
  };
}

/// Links waiting for a device to collect them.
///
/// The panel cannot reach a phone, so a phone comes to it: the companion
/// app and the computer receiver each hold a request open on the Share
/// Inbox's port (`GET /outbox`), answered the moment a link is sent to them
/// or after [PanelLink.outboxWait] with nothing. A device that is
/// off or asleep collects what is waiting when it is next back, for up to
/// [keepFor].
///
/// Each link is sealed to the device's own key as it is queued — a fresh
/// X25519 key per link, as shares from the phone are — so it is only ever
/// stored and sent here in a form the one device can open.
class LinkOutbox extends ChangeNotifier implements DeviceChannel {
  LinkOutbox({
    required this.senders,
    String? file,
    DateTime Function()? clock,
    this.persist = true,
  }) : _file = File(file ?? p.join(AppPaths.config, 'outbox.json')),
       _clock = clock ?? DateTime.now;

  /// The names of the Share Inbox's senders as they are now. A device whose
  /// sender has been removed is no longer offered.
  final Iterable<String> Function() senders;

  /// Off keeps everything in memory only — for tests.
  final bool persist;

  final File _file;
  final DateTime Function() _clock;

  /// A link not collected in this time is dropped.
  static const keepFor = Duration(days: 7);

  /// A device not heard from in this time is no longer offered, and after
  /// [forgetAfter] it is forgotten.
  static const offerFor = Duration(days: 30);
  static const forgetAfter = Duration(days: 60);

  /// At most this many links wait for one device; the oldest go first.
  static const maxWaiting = 50;

  /// At most this many devices for one sender — a token could otherwise list
  /// them without end. The one longest unheard from goes first.
  static const maxPerSender = 8;

  final Map<String, OutboxDevice> _devices = {};
  final Map<String, List<OutboxItem>> _waiting = {};
  final Map<String, List<Completer<void>>> _listeners = {};
  int _lastId = 0;

  /// Told when something says it talks to devices: the panel's [PanelLink].
  void Function(String who)? onUse;

  @override
  void use(String who) => onUse?.call(who);

  /// The devices to offer, the most recently heard from first.
  @override
  List<OutboxDevice> get devices {
    final allowed = senders().toSet();
    final since = _clock().subtract(offerFor);
    return [
      for (final d in _devices.values)
        if (allowed.contains(d.sender) && d.seen.isAfter(since)) d,
    ]..sort((a, b) => b.seen.compareTo(a.seen));
  }

  Future<void> load() async {
    try {
      if (!await _file.exists()) return;
      final j = jsonDecode(await _file.readAsString());
      if (j is! Map<String, dynamic>) return;
      for (final d in (j['devices'] as List? ?? const [])) {
        final device = OutboxDevice.fromJson(d);
        if (device != null) _devices[device.kid] = device;
      }
      final waiting = j['waiting'];
      if (waiting is Map<String, dynamic>) {
        waiting.forEach((kid, items) {
          if (items is! List) return;
          _waiting[kid] = [for (final i in items) ?OutboxItem.fromJson(i)];
        });
      }
      _lastId = _waiting.values
          .expand((l) => l)
          .fold(_lastId, (m, i) => max(m, i.id));
      _prune();
      notifyListeners();
    } catch (e) {
      debugPrint('Outbox: could not read ${_file.path}: $e');
    }
  }

  @override
  Future<void> configure(OutboxDevice device, String key, String? value) {
    final known = _devices[device.kid];
    if (known == null) return Future.value();
    final chosen = value?.trim() ?? '';
    if (chosen.isEmpty) {
      known.settings.remove(key);
    } else {
      known.settings[key] = chosen;
    }
    notifyListeners();
    return _save();
  }

  /// Seals [url] to [device] and leaves it for it to collect.
  @override
  Future<void> send(
    OutboxDevice device, {
    required String url,
    String? title,
    String? from,
  }) async {
    await _queue(device, {'url': url, 'title': ?title, 'from': ?from});
    debugPrint('Outbox: a link for ${device.name} (${device.kid})');
  }

  /// Seals [command] to [device] — `{"do": "power", "state": "off"}` — for
  /// it to carry out as it collects it. Only a computer's receiver knows
  /// any; a phone, or an older receiver, sees no web page in it and opens
  /// nothing. Stamped with the time, so one collected late — the computer
  /// off, and back days after — is known for stale and not done.
  @override
  Future<void> command(
    OutboxDevice device,
    Map<String, Object?> command,
  ) async {
    await _queue(device, command);
    debugPrint('Outbox: ${command['do']} for ${device.name} (${device.kid})');
  }

  Future<void> _queue(OutboxDevice device, Map<String, Object?> body) async {
    final now = _clock();
    final sealed = await sealLink(
      publicKey: device.publicKey,
      kid: device.kid,
      plaintext: utf8.encode(
        jsonEncode({...body, 'at': now.toUtc().toIso8601String()}),
      ),
    );
    final list = _waiting.putIfAbsent(device.kid, () => []);
    list.add(OutboxItem(id: _nextId(now), at: now, sealed: sealed));
    if (list.length > maxWaiting) list.removeRange(0, list.length - maxWaiting);
    _wake(device.kid);
    unawaited(_save());
  }

  /// The time by the outbox's own clock.
  @override
  DateTime get now => _clock();

  /// Whether [device] is asking now: a request held open, or one made a
  /// moment ago — a receiver asks again as soon as one ends. Off, asleep or
  /// not running, it is not.
  @override
  bool isHere(OutboxDevice device) =>
      (_listeners[device.kid]?.isNotEmpty ?? false) ||
      _clock().difference(device.seen) < hereFor;

  /// How recently a device must have asked to count as here: a little over
  /// the time a request is held open.
  static const hereFor = Duration(seconds: 70);

  /// Waits, up to [within], for [device] to ask after [since]; whether it
  /// did. For a computer just sent the Wake-on-LAN packet.
  @override
  Future<bool> heardFrom(
    OutboxDevice device, {
    required DateTime since,
    required Duration within,
    Duration every = const Duration(seconds: 2),
  }) async {
    final until = _clock().add(within);
    while (true) {
      if (_devices[device.kid]?.seen.isAfter(since) ?? false) return true;
      if (!_clock().isBefore(until)) return false;
      await Future<void>.delayed(every);
    }
  }

  /// The links waiting for the device holding [publicKey] that are newer
  /// than [after], once there are any or [wait] has passed.
  ///
  /// [after] is the newest id the device has already handled: what it has
  /// is dropped here, so a reply lost on the way is sent again rather than
  /// lost with it.
  ///
  /// [address] is where it asked from, kept only when it is on the home
  /// network; [wakeMac] the hardware address it says it wakes on; [can]
  /// what it says it can do, as of now.
  Future<OutboxPoll> poll({
    required String sender,
    required List<int> publicKey,
    required String name,
    required String kind,
    int after = 0,
    Duration wait = Duration.zero,
    InternetAddress? address,
    String? wakeMac,
    Set<String> can = const {},
  }) async {
    final device = _register(sender, publicKey, name, kind);
    _noteWhere(device, address, wakeMac);
    // Taken as said each time: put back to an older receiver, a computer
    // must not still be asked to sleep.
    if (!setEquals(can, device.can)) {
      device.can = can;
      notifyListeners();
      unawaited(_save());
    }
    final list = _waiting[device.kid];
    if (list != null && after > 0) {
      final before = list.length;
      list.removeWhere((i) => i.id <= after);
      if (list.length != before) unawaited(_save());
    }
    var ready = _newer(device.kid, after);
    if (ready.isEmpty && wait > Duration.zero) {
      final heard = Completer<void>();
      _listeners.putIfAbsent(device.kid, () => []).add(heard);
      await heard.future.timeout(wait, onTimeout: () {});
      _listeners[device.kid]?.remove(heard);
      ready = _newer(device.kid, after);
    }
    // Heard from as it takes these, however long it waited for them: what it
    // then does — a notice half a minute long — keeps it from asking again,
    // and it is still on meanwhile.
    if (ready.isNotEmpty) device.seen = _clock();
    return OutboxPoll(kid: device.kid, items: ready);
  }

  void _noteWhere(OutboxDevice device, InternetAddress? at, String? mac) {
    final home = at != null && isHomeAddress(at) ? at.address : null;
    final wakes = mac != null && macPattern.hasMatch(mac)
        ? mac.toLowerCase()
        : null;
    var changed = false;
    if (home != null && home != device.address) {
      device.address = home;
      changed = true;
    }
    if (wakes != null && wakes != device.wakeMac) {
      device.wakeMac = wakes;
      changed = true;
    }
    if (changed) unawaited(_save());
  }

  /// "00:00:5e:00:53:01".
  static final macPattern = RegExp(r'^[0-9a-fA-F]{2}(:[0-9a-fA-F]{2}){5}$');

  /// Whether [a] is on a home network — 10/8, 172.16/12 or 192.168/16 —
  /// and so somewhere a Wake-on-LAN packet could be sent. The port this
  /// answers on may also be reachable from outside, through a proxy or the
  /// router; an address from there is nobody's machine to wake.
  static bool isHomeAddress(InternetAddress a) {
    if (a.type != InternetAddressType.IPv4) return false;
    final b = a.rawAddress;
    return b[0] == 10 ||
        (b[0] == 172 && b[1] >= 16 && b[1] < 32) ||
        (b[0] == 192 && b[1] == 168);
  }

  /// Stops offering [kid] and drops what was waiting for it.
  void forget(String kid) {
    if (_devices.remove(kid) == null) return;
    _waiting.remove(kid);
    notifyListeners();
    unawaited(_save());
  }

  OutboxDevice _register(
    String sender,
    List<int> publicKey,
    String name,
    String kind,
  ) {
    final kid = keyId(publicKey);
    final now = _clock();
    final known = _devices[kid];
    if (known != null) {
      // Written down at most hourly: a device asks every minute, and an SD
      // card is not worth wearing out over when it was last seen.
      final stale = now.difference(known.seen) > const Duration(hours: 1);
      known.seen = now;
      if (stale) unawaited(_save());
      return known;
    }
    // A device is its key, never its name: two phones on one token may both
    // be called "Phone". The same phone with a new key — the app reinstalled
    // — is a new device; the old entry, no longer asking, stops being
    // offered after [offerFor] and is forgotten after [forgetAfter], or
    // sooner from Settings.
    final theirs = _devices.values.where((d) => d.sender == sender).toList()
      ..sort((a, b) => a.seen.compareTo(b.seen));
    final replaced = [
      for (final d in theirs.take(max(0, theirs.length - maxPerSender + 1)))
        d.kid,
    ];
    for (final old in replaced) {
      _devices.remove(old);
      _waiting.remove(old);
    }
    final device = OutboxDevice(
      kid: kid,
      publicKey: List.unmodifiable(publicKey),
      name: name,
      kind: kind,
      sender: sender,
      seen: now,
    );
    _devices[kid] = device;
    debugPrint('Outbox: $sender\'s $name ($kid) collects links');
    notifyListeners();
    unawaited(_save());
    return device;
  }

  List<OutboxItem> _newer(String kid, int after) => [
    for (final i in _waiting[kid] ?? const <OutboxItem>[])
      if (i.id > after) i,
  ];

  void _wake(String kid) {
    for (final l in _listeners.remove(kid) ?? const <Completer<void>>[]) {
      if (!l.isCompleted) l.complete();
    }
  }

  /// Ids are microseconds since the epoch, always increasing: a device's
  /// "after" then still means the same thing if this file is lost.
  int _nextId(DateTime now) =>
      _lastId = max(_lastId + 1, now.microsecondsSinceEpoch);

  void _prune() {
    final now = _clock();
    _devices.removeWhere((_, d) => now.difference(d.seen) > forgetAfter);
    _waiting.removeWhere((kid, list) {
      list.removeWhere((i) => now.difference(i.at) > keepFor);
      return list.isEmpty || !_devices.containsKey(kid);
    });
  }

  Future<void> _saving = Future.value();

  /// Resolves once everything asked for so far is on disk.
  Future<void> get saved => _saving;

  Future<void> _save() =>
      persist ? _saving = _saving.then((_) => _write()) : _saving;

  Future<void> _write() async {
    _prune();
    try {
      await writePrivateFile(
        _file.path,
        jsonEncode({
          'devices': [for (final d in _devices.values) d.toJson()],
          'waiting': {
            for (final e in _waiting.entries)
              e.key: [for (final i in e.value) i.toJson()],
          },
        }),
      );
    } catch (e) {
      debugPrint('Outbox: could not save ${_file.path}: $e');
    }
  }

  /// [keyId] for a device's public key.
  static String keyId(List<int> publicKey) => link.keyId(publicKey);

  /// Bound into the key and the seal: see `package:homecanvas_link`.
  static const String label = link.linkLabel;

  /// [plaintext] sealed to the device with [publicKey] — see
  /// `package:homecanvas_link`, which the computer's helper opens it with;
  /// the companion app's `link_receiver.dart` opens it too.
  static Future<Map<String, dynamic>> sealLink({
    required List<int> publicKey,
    required String kid,
    required List<int> plaintext,
  }) => link.seal(publicKey: publicKey, kid: kid, plaintext: plaintext);

  /// Opens what [sealLink] made — what a device does, here for the tests.
  @visibleForTesting
  static Future<List<int>> openLink(
    SimpleKeyPair device,
    Map<String, dynamic> sealed,
  ) => link.open(device, sealed);
}

/// One link, sealed, waiting to be collected.
class OutboxItem {
  OutboxItem({required this.id, required this.at, required this.sealed});

  final int id;
  final DateTime at;
  final Map<String, dynamic> sealed;

  static OutboxItem? fromJson(Object? j) {
    if (j is! Map<String, dynamic>) return null;
    final id = j['id'], sealed = j['sealed'];
    final at = DateTime.tryParse('${j['at']}');
    if (id is! int || sealed is! Map<String, dynamic> || at == null) {
      return null;
    }
    return OutboxItem(id: id, at: at, sealed: sealed);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'at': at.toIso8601String(),
    'sealed': sealed,
  };
}

/// What a device is answered with: its key id, which it can show to be
/// compared with the panel's list, and the links.
class OutboxPoll {
  OutboxPoll({required this.kid, required this.items});

  final String kid;
  final List<OutboxItem> items;

  Map<String, dynamic> toJson() => {
    'kid': kid,
    'items': [
      for (final i in items) {'id': i.id, 'sealed': i.sealed},
    ],
  };
}
