// The Secure Enclave signing key, through the native channel in ios/Runner/AppDelegate.swift.

import 'dart:convert';

import 'package:flutter/services.dart';

class EnclaveError implements Exception {
  EnclaveError(this.code, this.message);
  final String code;
  final String message;
  bool get cancelled => code == 'cancelled';
  @override
  String toString() => message;
}

class Enclave {
  static const _channel = MethodChannel('countersign/enclave');

  static Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw EnclaveError(e.code, e.message ?? e.code);
    }
  }

  /// Makes a new key (replacing any old one); returns its 65-byte uncompressed public point.
  static Future<Uint8List> create() async => (await _call<Uint8List>('create'))!;

  static Future<Uint8List?> publicKey() => _call<Uint8List>('publicKey');

  /// Signs [text] (UTF-8) after Face ID, with [reason] shown in the prompt. Returns DER.
  static Future<Uint8List> sign(String text, {required String reason}) async =>
      (await _call<Uint8List>('sign', {'data': Uint8List.fromList(utf8.encode(text)), 'reason': reason}))!;

  static Future<void> delete() => _call<void>('delete');
}
