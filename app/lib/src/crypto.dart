// The app's half of spec/protocol.md: open key boxes and data boxes, hash payloads,
// build decision statements and connection strings. Signing happens in the Secure
// Enclave (enclave.dart); everything here is pure Dart so the spec vectors can test it.

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

class CryptoError implements Exception {
  CryptoError(this.message);
  final String message;
  @override
  String toString() => message;
}

String b64url(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

Uint8List fromB64url(String text) {
  if (!RegExp(r'^[A-Za-z0-9_-]*$').hasMatch(text)) throw CryptoError('not b64url');
  return base64Url.decode(text.padRight((text.length + 3) ~/ 4 * 4, '='));
}

String hex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Future<String> sha256Hex(List<int> bytes) async => hex((await Sha256().hash(bytes)).bytes);

final _x25519 = X25519();
final _aes = AesGcm.with256bits();
final _payloadLabel = utf8.encode('countersign/v1/payload');
final _dekLabel = utf8.encode('countersign/v1/dek');

/// A device's X25519 encryption key pair, as raw 32-byte halves.
class EncryptionKey {
  EncryptionKey(this.privateKey, this.publicKey);
  final Uint8List privateKey;
  final Uint8List publicKey;

  static Future<EncryptionKey> generate() async => fromPrivate(Uint8List.fromList(SecretKeyData.random(length: 32).bytes));

  static Future<EncryptionKey> fromPrivate(Uint8List privateKey) async {
    final pair = await _x25519.newKeyPairFromSeed(privateKey);
    return EncryptionKey(privateKey, Uint8List.fromList((await pair.extractPublicKey()).bytes));
  }
}

SecretBox _gcmBox(Uint8List bytes, int nonceAt) {
  if (bytes.length < nonceAt + 12 + 16) throw CryptoError('box too short');
  final nonce = bytes.sublist(nonceAt, nonceAt + 12);
  final rest = bytes.sublist(nonceAt + 12);
  return SecretBox(rest.sublist(0, rest.length - 16), nonce: nonce, mac: Mac(rest.sublist(rest.length - 16)));
}

/// Opens this device's key box: returns the request's 32-byte DEK.
Future<Uint8List> openKeyBox(String box, EncryptionKey me) async {
  final raw = fromB64url(box);
  if (raw.length != 93 || raw[0] != 1) throw CryptoError('not a v1 key box');
  final eph = raw.sublist(1, 33);
  final pair = SimpleKeyPairData(me.privateKey, publicKey: SimplePublicKey(me.publicKey, type: KeyPairType.x25519), type: KeyPairType.x25519);
  final shared = await _x25519.sharedSecretKey(keyPair: pair, remotePublicKey: SimplePublicKey(eph, type: KeyPairType.x25519));
  final k = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(secretKey: shared, nonce: [...eph, ...me.publicKey], info: _dekLabel);
  try {
    return Uint8List.fromList(await _aes.decrypt(_gcmBox(raw, 33), secretKey: k, aad: _dekLabel));
  } on SecretBoxAuthenticationError {
    throw CryptoError('key box does not open with this device key');
  }
}

/// Opens the payload's data box with the DEK: returns the exact plaintext bytes.
Future<Uint8List> openDataBox(String box, Uint8List dek) async {
  final raw = fromB64url(box);
  if (raw.isEmpty || raw[0] != 1) throw CryptoError('not a v1 data box');
  try {
    return Uint8List.fromList(await _aes.decrypt(_gcmBox(raw, 1), secretKey: SecretKey(dek), aad: _payloadLabel));
  } on SecretBoxAuthenticationError {
    throw CryptoError('payload does not decrypt');
  }
}

class Payload {
  Payload({required this.title, required this.description});
  final String title;
  final String description;
}

/// Decrypts a request for this device and checks it against the content hash the
/// tool committed to. The hash is what gets signed, so a mismatch is fatal.
Future<Payload> openRequest({required String payload, required String keyBox, required String contentHash, required EncryptionKey me}) async {
  final bytes = await openDataBox(payload, await openKeyBox(keyBox, me));
  if (await sha256Hex(bytes) != contentHash) throw CryptoError('payload does not match its content hash');
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    throw CryptoError('payload is not JSON');
  }
  if (json is! Map || json['v'] != 1 || json['title'] is! String) throw CryptoError('payload is not a v1 request');
  final description = json['description'];
  return Payload(title: json['title'] as String, description: description is String ? description : '');
}

/// The exact text the Secure Enclave signs for a decision.
String decisionStatement({
  required String requestId,
  required String contentHash,
  required String decision,
  required String decidedAt,
  required String deviceId,
}) =>
    [
      'countersign/v1/decision',
      'requestId=$requestId',
      'contentHash=$contentHash',
      'decision=$decision',
      'decidedAt=$decidedAt',
      'deviceId=$deviceId',
    ].join('\n');

/// ISO 8601 UTC with milliseconds and a Z, as the spec wants.
String isoNow([DateTime? at]) => (at ?? DateTime.now()).toUtc().toIso8601String().replaceFirstMapped(
      RegExp(r'\.(\d{3})\d*Z$'),
      (m) => '.${m[1]}Z',
    );

class PinnedDevice {
  PinnedDevice({required this.id, required this.signingKey, required this.encryptionKey});
  final String id;
  final String signingKey;
  final String encryptionKey;
}

/// `cs1.<b64url(apiBase)>.<integrationId>.<secret>.<b64url(JSON devices)>`, built from the
/// app's own keys so the server never chooses who a tool trusts.
String formatConnection({required String apiBase, required String integrationId, required String secret, required List<PinnedDevice> devices}) {
  if (devices.isEmpty) throw CryptoError('no devices to pin');
  final pinned = [for (final d in devices) {'id': d.id, 'sk': d.signingKey, 'ek': d.encryptionKey}];
  return ['cs1', b64url(utf8.encode(apiBase)), integrationId, secret, b64url(utf8.encode(jsonEncode(pinned)))].join('.');
}
