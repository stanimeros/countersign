// Phosphor icons (phosphor.app, MIT), drawn from the phosphor_flutter package's fonts.
// We use only its font files: its Dart classes extend IconData, which is a final class
// since Flutter 3.50, so importing them breaks the build. Light by default, *Fill for emphasis.
// To add one, look up its code point in phosphor_flutter's lib/src/phosphor_icons_<style>.dart.

import 'package:flutter/widgets.dart';

abstract final class Ph {
  static const appleLogoFill = IconData(0xe516, fontFamily: 'PhosphorFill', fontPackage: 'phosphor_flutter');
  static const arrowRight = IconData(0xe06c, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const broadcast = IconData(0xe0f2, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const caretLeft = IconData(0xe138, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const caretRight = IconData(0xe13a, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const check = IconData(0xe182, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const clockCounterClockwise = IconData(0xe1a0, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const cloudSlash = IconData(0xe1b6, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const copy = IconData(0xe1ca, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const cpu = IconData(0xe610, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const deviceMobile = IconData(0xe1e0, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const dotsThree = IconData(0xe1fe, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const fadersFill = IconData(0xe228, fontFamily: 'PhosphorFill', fontPackage: 'phosphor_flutter');
  static const faders = IconData(0xe228, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const fingerprint = IconData(0xe23e, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const key = IconData(0xe2d6, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const lightning = IconData(0xe2de, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const linkFill = IconData(0xe2e2, fontFamily: 'PhosphorFill', fontPackage: 'phosphor_flutter');
  static const link = IconData(0xe2e2, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const linkBreak = IconData(0xe2e4, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const lockSimple = IconData(0xe308, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const plugsConnected = IconData(0xeb5a, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const plus = IconData(0xe3d4, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const prohibit = IconData(0xe3de, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const scanSmiley = IconData(0xebb4, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const sealCheckFill = IconData(0xe606, fontFamily: 'PhosphorFill', fontPackage: 'phosphor_flutter');
  static const sealCheck = IconData(0xe606, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const shieldWarning = IconData(0xe412, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const signOut = IconData(0xe42a, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const trash = IconData(0xe4a6, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const trayFill = IconData(0xe4aa, fontFamily: 'PhosphorFill', fontPackage: 'phosphor_flutter');
  static const tray = IconData(0xe4aa, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const warning = IconData(0xe4e0, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const warningCircle = IconData(0xe4e2, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
  static const x = IconData(0xe4f6, fontFamily: 'PhosphorLight', fontPackage: 'phosphor_flutter');
}
