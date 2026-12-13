// Every error the app can show, in plain words. Raw errors go to the debug log only.

import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';
import 'crypto.dart';
import 'enclave.dart';

const _offline = "You seem to be offline. Check your connection and try again.";
const _generic = 'Something went wrong. Please try again.';

/// A friendly message for [error], or null when there's nothing to say (the user cancelled).
String? friendlyError(Object error) {
  debugPrint('error: $error');
  return switch (error) {
    EnclaveError e => _enclave(e),
    ApiError e => _api(e),
    FirebaseAuthException e => _auth(e),
    FirebaseException e => _firebase(e),
    CryptoError _ => "This request couldn't be opened safely on this phone.",
    SocketException _ || TimeoutException _ || HttpException _ => _offline,
    _ => _generic,
  };
}

String? _enclave(EnclaveError e) => switch (e.code) {
      'cancelled' => null,
      'no_biometrics' => 'Turn on Face ID and a passcode in iPhone Settings, then try again.',
      'locked_out' => 'Face ID is locked. Unlock your iPhone with your passcode, then try again.',
      'invalidated' => 'Face ID changed since this phone was set up, so its key is locked for good. Reset this device in Settings to continue.',
      'no_key' => "This phone's signing key is missing. Reset this device in Settings to continue.",
      _ => "Face ID couldn't sign that. Please try again.",
    };

String _api(ApiError e) {
  final m = e.message.toLowerCase();
  return switch (e.code) {
    'network' => _offline,
    'unauthorized' => 'Your session has expired. Sign out and sign back in.',
    'rate_limited' when m.contains('devices') => 'This account already has the maximum of 5 devices.',
    'rate_limited' when m.contains('integrations') => 'You have the maximum of 20 integrations. Revoke one you no longer use first.',
    'rate_limited' => "That's a lot at once. Wait a little and try again.",
    'not_pending' => 'This request was already answered.',
    'expired' => 'This request expired before you answered it.',
    'bad_signature' => "Your signature didn't check out. Reset this device in Settings, then add your integrations again.",
    'unknown_device' => "This phone isn't registered to your account any more. Reset this device in Settings.",
    'not_a_recipient' => 'This request was sent to another of your devices.',
    'not_found' => "It's no longer there. It may have been revoked or deleted.",
    'invalid' => "That didn't look right. Check it and try again.",
    _ when e.status >= 500 => 'Countersign is having trouble right now. Please try again in a minute.',
    _ => _generic,
  };
}

String? _auth(FirebaseAuthException e) => switch (e.code) {
      'canceled' || 'web-context-canceled' || 'user-cancelled' => null,
      'network-request-failed' => _offline,
      'user-disabled' => 'This account has been disabled.',
      _ => "Couldn't sign in with Apple. Please try again.",
    };

String _firebase(FirebaseException e) => switch (e.code) {
      'unavailable' || 'deadline-exceeded' => _offline,
      'permission-denied' || 'unauthenticated' => 'Your session has expired. Sign out and sign back in.',
      'failed-precondition' => 'Countersign is still getting ready. Please try again in a few minutes.',
      _ => "Couldn't load this right now. Please try again.",
    };
