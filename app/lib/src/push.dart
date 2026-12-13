// Push: the server sends "<integration>: <hint>" with data {requestId}. A tap opens
// that request; the request itself is fetched from Firestore and decrypted here.

import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'device.dart';

class Push {
  static final _opened = StreamController<String>.broadcast();
  static String? _pending;
  static bool _listening = false;

  /// Request ids from tapped notifications.
  static Stream<String> get opened => _opened.stream;

  /// A request id from the notification that launched the app, taken once.
  static String? takeLaunchRequest() {
    final id = _pending;
    _pending = null;
    return id;
  }

  static Future<void> init() async {
    final m = FirebaseMessaging.instance;
    await m.setForegroundNotificationPresentationOptions(alert: true, sound: true, badge: true);
    final initial = await m.getInitialMessage();
    _pending = initial?.data['requestId'] as String?;
    FirebaseMessaging.onMessageOpenedApp.listen((msg) {
      final id = msg.data['requestId'];
      if (id is String) _opened.add(id);
    });
  }

  /// Asks for permission and returns the FCM token, or null when there's none
  /// (permission refused, simulator without APNs).
  static Future<String?> token() async {
    final m = FirebaseMessaging.instance;
    final settings = await m.requestPermission(alert: true, sound: true, badge: true);
    if (settings.authorizationStatus == AuthorizationStatus.denied) return null;
    try {
      // The FCM token needs the APNs token first; it can lag behind registration.
      for (var i = 0; i < 10 && await m.getAPNSToken() == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      // The server sends to FCM registration tokens (sendEachForMulticast), not installation
      // ids, so this stays on getToken/onTokenRefresh rather than register/onRegistered.
      // ignore: deprecated_member_use
      return await m.getToken();
    } catch (e) {
      debugPrint('no push token: $e');
      return null;
    }
  }

  /// Keeps the server's copy of this device's push token current.
  static Future<void> syncToken() async {
    try {
      await DeviceStore.instance.syncPushToken(await token());
    } catch (e) {
      debugPrint('push token sync failed: $e');
    }
    if (_listening) return;
    _listening = true;
    // ignore: deprecated_member_use
    FirebaseMessaging.instance.onTokenRefresh.listen((t) {
      DeviceStore.instance.syncPushToken(t).catchError((Object e) => debugPrint('push token sync failed: $e'));
    });
  }
}
