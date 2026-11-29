import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:homecanvas_link/homecanvas_link.dart';

/// What the helper keeps: where the panel is, this computer's key, and how
/// far it has read. On Linux the files are those the Python helper kept, so
/// a computer set up with it stays paired.
class Store {
  Store(this.dir, {Future<void> Function(String mode, String path)? chmod})
    : _chmod = chmod ?? _systemChmod;

  final Directory dir;
  final Future<void> Function(String mode, String path) _chmod;

  /// The folder for this user on this system.
  static Directory defaultDir({Map<String, String>? environment, String? os}) {
    final env = environment ?? Platform.environment;
    final system = os ?? Platform.operatingSystem;
    String home(String name) {
      final value = env[name];
      if (value == null || value.isEmpty) {
        throw StateError('$name is not set, so there is nowhere to keep this');
      }
      return value;
    }

    final base = switch (system) {
      'windows' => home('APPDATA'),
      'macos' => '${home('HOME')}/Library/Application Support',
      _ when (env['XDG_CONFIG_HOME'] ?? '').isNotEmpty =>
        env['XDG_CONFIG_HOME']!,
      _ => '${home('HOME')}/.config',
    };
    return Directory('$base/homecanvas-links');
  }

  static Future<void> _systemChmod(String mode, String path) async {
    // Windows keeps a user's AppData to them already.
    if (Platform.isWindows) return;
    await Process.run('chmod', [mode, path]);
  }

  File get _config => File('${dir.path}/config.json');
  File get _key => File('${dir.path}/device_key');
  File get _state => File('${dir.path}/state.json');

  /// Readable by this user only, from before anything is in it.
  Future<void> _write(File file, List<int> data) async {
    await dir.create(recursive: true);
    await _chmod('700', dir.path);
    final part = File('${file.path}.part');
    if (await part.exists()) await part.delete();
    await part.create();
    await _chmod('600', part.path);
    await part.writeAsBytes(data, flush: true);
    await part.rename(file.path);
  }

  /// Where the panel is, or null when this is not set up.
  Future<Config?> config() async {
    if (!await _config.exists()) return null;
    final j = jsonDecode(await _config.readAsString()) as Map<String, dynamic>;
    return Config(
      address: j['address'] as String,
      token: j['token'] as String,
      name: j['name'] as String?,
    );
  }

  Future<void> saveConfig(Config config) => _write(
    _config,
    utf8.encode(const JsonEncoder.withIndent('  ').convert(config.toJson())),
  );

  /// This computer's key, made the first time.
  Future<SimpleKeyPair> deviceKey() async {
    final x25519 = X25519();
    if (await _key.exists()) {
      return x25519.newKeyPairFromSeed(await _key.readAsBytes());
    }
    final pair = await x25519.newKeyPair();
    await _write(_key, Uint8List.fromList(await pair.extractPrivateKeyBytes()));
    return pair;
  }

  /// What the panel lists this computer by, to compare.
  Future<String> deviceKeyId() async =>
      keyId((await (await deviceKey()).extractPublicKey()).bytes);

  /// The newest thing collected.
  Future<int> after() async {
    try {
      if (!await _state.exists()) return 0;
      final j = jsonDecode(await _state.readAsString()) as Map<String, dynamic>;
      return j['after'] as int? ?? 0;
    } on FormatException {
      return 0;
    }
  }

  Future<void> saveAfter(int after) =>
      _write(_state, utf8.encode(jsonEncode({'after': after})));
}

class Config {
  Config({required this.address, required this.token, this.name});

  /// As typed to `setup`: "192.168.1.40:8081" gets `http://`.
  factory Config.of(String address, String token, [String? name]) {
    var at = address.trim();
    while (at.endsWith('/')) {
      at = at.substring(0, at.length - 1);
    }
    if (!at.contains('://')) at = 'http://$at';
    return Config(address: at, token: token.trim(), name: name);
  }

  final String address;
  final String token;
  final String? name;

  Map<String, dynamic> toJson() => {
    'address': address,
    'token': token,
    if (name != null) 'name': name,
  };
}
