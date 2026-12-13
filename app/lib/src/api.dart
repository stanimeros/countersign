// The app's side of the HTTP API (spec/protocol.md), authenticated with the Firebase ID token.

import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

/// The `api` function's URL. It also travels inside every connection string.
const apiBase = 'https://europe-west1-countersign-stanimeros.cloudfunctions.net/api';

class ApiError implements Exception {
  ApiError(this.status, this.code, this.message);
  final int status;
  final String code;
  final String message;
  @override
  String toString() => message;
}

class Api {
  static Future<Map<String, dynamic>> _send(String method, String path, [Map<String, dynamic>? body]) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw ApiError(401, 'unauthorized', 'Not signed in');
    final token = await user.getIdToken();
    final req = http.Request(method, Uri.parse('$apiBase$path'))
      ..headers['authorization'] = 'Bearer $token'
      ..headers['content-type'] = 'application/json';
    if (body != null) req.body = jsonEncode(body);
    final http.Response res;
    try {
      res = await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 30)));
    } catch (_) {
      throw ApiError(0, 'network', "Couldn't reach Countersign. Check your connection.");
    }
    Object? json;
    try {
      json = jsonDecode(res.body);
    } catch (_) {}
    if (res.statusCode >= 200 && res.statusCode < 300 && json is Map<String, dynamic>) return json;
    final err = json is Map && json['error'] is Map ? json['error'] as Map : const {};
    throw ApiError(res.statusCode, '${err['code'] ?? 'http_${res.statusCode}'}', '${err['message'] ?? 'Server error (${res.statusCode})'}');
  }

  static Future<String> registerDevice({required String name, required String signingKey, required String encryptionKey, String? fcmToken}) async =>
      (await _send('POST', '/v1/devices', {
        'name': name,
        'signingKey': signingKey,
        'encryptionKey': encryptionKey,
        'fcmToken': ?fcmToken,
      }))['id'] as String;

  static Future<void> updateDevice(String id, {String? name, String? fcmToken}) =>
      _send('PATCH', '/v1/devices/$id', {'name': ?name, 'fcmToken': ?fcmToken});

  /// Returns `(id, secret)`. The secret is shown once and never stored by the app.
  static Future<(String, String)> createIntegration({required String name, required String deviceId}) async {
    final r = await _send('POST', '/v1/integrations', {'name': name, 'deviceId': deviceId});
    return (r['id'] as String, r['secret'] as String);
  }

  static Future<void> revokeIntegration(String id) => _send('DELETE', '/v1/integrations/$id');

  /// Returns the request's new status (`approved` or `denied`).
  static Future<String> decide(String requestId, {required String deviceId, required String decision, required String decidedAt, required String signature}) async =>
      (await _send('POST', '/v1/requests/$requestId/decision', {
        'deviceId': deviceId,
        'decision': decision,
        'decidedAt': decidedAt,
        'signature': signature,
      }))['status'] as String;
}
