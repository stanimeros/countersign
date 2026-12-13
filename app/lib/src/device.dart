// This phone as a Countersign device: its two keys and its registration.
//   signing key     P-256 in the Secure Enclave (enclave.dart), Face ID to use
//   encryption key  X25519, private half in the Keychain (this device only)

import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';
import 'crypto.dart';
import 'enclave.dart';

class Device {
  Device({required this.uid, required this.id, required this.name, required this.signingKey, required this.encryption, this.fcmToken});

  final String uid;
  final String id;
  final String name;

  /// b64url of the 65-byte public point.
  final String signingKey;
  final EncryptionKey encryption;
  final String? fcmToken;

  String get encryptionKey => b64url(encryption.publicKey);
  PinnedDevice get pinned => PinnedDevice(id: id, signingKey: signingKey, encryptionKey: encryptionKey);

  Map<String, dynamic> _toJson() => {
        'uid': uid,
        'id': id,
        'name': name,
        'signingKey': signingKey,
        'encryptionPrivate': b64url(encryption.privateKey),
        'fcmToken': fcmToken,
      };

  Device _withToken(String? token) =>
      Device(uid: uid, id: id, name: name, signingKey: signingKey, encryption: encryption, fcmToken: token);
}

class DeviceStore extends ChangeNotifier {
  DeviceStore._();
  static final instance = DeviceStore._();

  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device, synchronizable: false),
  );
  static const _key = 'countersign.device.v1';

  Device? _device;
  bool _loaded = false;

  Device? get device => _device;
  bool get loaded => _loaded;

  /// Loads the device saved for the signed-in user. A device made under another account,
  /// or whose enclave key is gone (e.g. restored to a new phone), doesn't count.
  Future<void> load() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    Device? found;
    try {
      final raw = await _storage.read(key: _key);
      if (raw != null && uid != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        final enclavePub = await Enclave.publicKey();
        if (j['uid'] == uid && enclavePub != null && b64url(enclavePub) == j['signingKey']) {
          found = Device(
            uid: uid,
            id: j['id'] as String,
            name: j['name'] as String,
            signingKey: j['signingKey'] as String,
            encryption: await EncryptionKey.fromPrivate(fromB64url(j['encryptionPrivate'] as String)),
            fcmToken: j['fcmToken'] as String?,
          );
        }
      }
    } catch (e) {
      debugPrint('device load failed: $e');
    }
    _device = found;
    _loaded = true;
    notifyListeners();
  }

  /// Makes fresh keys and registers them as a new device, reporting each stage
  /// (0 signing key, 1 encryption key, 2 registration). The device is saved but
  /// not active until [activate], so a setup screen can show its finish first.
  Future<Device> setUp({required String name, String? fcmToken, void Function(int stage)? onStage}) async {
    final uid = FirebaseAuth.instance.currentUser!.uid;
    onStage?.call(0);
    final signingKey = b64url(await Enclave.create());
    onStage?.call(1);
    final encryption = await EncryptionKey.generate();
    onStage?.call(2);
    final id = await Api.registerDevice(name: name, signingKey: signingKey, encryptionKey: b64url(encryption.publicKey), fcmToken: fcmToken);
    final device = Device(uid: uid, id: id, name: name, signingKey: signingKey, encryption: encryption, fcmToken: fcmToken);
    await _storage.write(key: _key, value: jsonEncode(device._toJson()));
    return device;
  }

  /// Makes a device from [setUp] the active one.
  void activate(Device device) {
    _device = device;
    notifyListeners();
  }

  /// Tells the server this device's current push token, if it changed.
  Future<void> syncPushToken(String? token) async {
    final d = _device;
    if (d == null || token == null || token == d.fcmToken) return;
    await Api.updateDevice(d.id, fcmToken: token);
    _device = d._withToken(token);
    await _storage.write(key: _key, value: jsonEncode(_device!._toJson()));
  }

  /// Forgets this device's keys. Integrations pinned to it stop working; the user
  /// sets the phone up again as a new device.
  Future<void> reset() async {
    await Enclave.delete();
    await _storage.delete(key: _key);
    _device = null;
    notifyListeners();
  }

  /// Signs a decision with the enclave key (Face ID) and returns the signature, b64url.
  Future<String> signDecision({required String requestId, required String contentHash, required String decision, required String decidedAt, required String reason}) async {
    final d = _device!;
    final statement = decisionStatement(requestId: requestId, contentHash: contentHash, decision: decision, decidedAt: decidedAt, deviceId: d.id);
    return b64url(await Enclave.sign(statement, reason: reason));
  }
}
