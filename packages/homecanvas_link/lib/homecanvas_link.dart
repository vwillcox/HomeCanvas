/// The channel between a HomeCanvas panel and the computers and phones
/// paired with it.
///
/// A device cannot be reached from the panel, so it asks: `GET /outbox` on
/// the panel's port, held open until there is something for it, then asked
/// again. Everything sent to it is sealed to its own key ([seal]), so
/// nothing between — a router, a reverse proxy — can read it.
///
/// Sealing does not say who sealed: whatever can answer in the panel's place
/// and has seen a device's public key can send to it.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart' as hashes show sha256;
import 'package:cryptography/cryptography.dart';

/// Where a device asks for what has been sent to it.
const outboxPath = '/outbox';

/// A device's X25519 public key, base64.
const deviceKeyHeader = 'X-Device-Key';

/// What it calls itself, percent-encoded.
const deviceNameHeader = 'X-Device-Name';

/// `computer` or `phone`.
const deviceKindHeader = 'X-Device-Kind';

/// The hardware address a computer wakes on, for a Wake-on-LAN packet.
const deviceWakeHeader = 'X-Device-Wake';

/// What a computer can do when told to switch off, comma separated:
/// [canShutDown], [canSleep]. One that does not say — the receiver from
/// before 2.1 — shuts down whatever it is told, so it is never asked to
/// sleep.
const deviceCanHeader = 'X-Device-Can';

/// It can be shut down.
const canShutDown = 'shutdown';

/// It can be put to sleep.
const canSleep = 'sleep';

/// Bound into the key and the seal, so a link can never be taken for a
/// share going the other way, nor a share for a link.
const linkLabel = 'homecanvas/link/v1';

/// First eight bytes of SHA-256 over a device's public key, as hex: what it
/// is told apart by.
String keyId(List<int> publicKey) => hashes.sha256
    .convert(publicKey)
    .bytes
    .take(8)
    .map((b) => b.toRadixString(16).padLeft(2, '0'))
    .join();

final _x25519 = X25519();
final _aead = Chacha20.poly1305Aead();
final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

/// [plaintext] sealed to the device with [publicKey]:
///
/// `{"v":1,"kid":…,"epk":…,"salt":…,"box":…}` — the key from X25519 between
/// a one-message key pair and the device's key, through HKDF-SHA256 with
/// `salt` and `label|kid|epk`; the box ChaCha20-Poly1305 under that key with
/// a zero nonce (the key is never used again) and [linkLabel] as associated
/// data, ciphertext then tag.
Future<Map<String, dynamic>> seal({
  required List<int> publicKey,
  required List<int> plaintext,
  String? kid,
}) async {
  kid ??= keyId(publicKey);
  final ephemeral = await _x25519.newKeyPair();
  final epk = (await ephemeral.extractPublicKey()).bytes;
  final salt = SecretKeyData.random(length: 16).bytes;
  final key = await _sealingKey(
    ephemeral,
    publicKey,
    salt: salt,
    kid: kid,
    epk: base64Encode(epk),
  );
  final box = await _aead.encrypt(
    plaintext,
    secretKey: key,
    nonce: List.filled(12, 0),
    aad: utf8.encode(linkLabel),
  );
  return {
    'v': 1,
    'kid': kid,
    'epk': base64Encode(epk),
    'salt': base64Encode(salt),
    'box': base64Encode([...box.cipherText, ...box.mac.bytes]),
  };
}

/// Opens what [seal] made, with the device's own key pair. Throws when it
/// was not sealed to that key, or has been changed.
Future<List<int>> open(
  SimpleKeyPair device,
  Map<String, dynamic> sealed,
) async {
  if (sealed['v'] != 1) {
    throw FormatException('sealed with version ${sealed['v']}; this speaks 1');
  }
  final epk = base64Decode('${sealed['epk']}');
  final key = await _sealingKey(
    device,
    epk,
    salt: base64Decode('${sealed['salt']}'),
    kid: '${sealed['kid']}',
    epk: '${sealed['epk']}',
  );
  final box = base64Decode('${sealed['box']}');
  if (box.length < 16) throw const FormatException('too short to be sealed');
  return _aead.decrypt(
    SecretBox(
      box.sublist(0, box.length - 16),
      nonce: List.filled(12, 0),
      mac: Mac(box.sublist(box.length - 16)),
    ),
    secretKey: key,
    aad: utf8.encode(linkLabel),
  );
}

Future<SecretKey> _sealingKey(
  SimpleKeyPair ours,
  List<int> theirs, {
  required List<int> salt,
  required String kid,
  required String epk,
}) async {
  final shared = await _x25519.sharedSecretKey(
    keyPair: ours,
    remotePublicKey: SimplePublicKey(theirs, type: KeyPairType.x25519),
  );
  return _hkdf.deriveKey(
    secretKey: SecretKey(await shared.extractBytes()),
    nonce: salt,
    info: utf8.encode('$linkLabel|$kid|$epk'),
  );
}
