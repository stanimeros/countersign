import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../crypto.dart';
import '../device.dart';
import '../errors.dart';
import '../motion.dart';
import '../push.dart';
import '../theme.dart';
import 'flow.dart';

/// First run on this phone (or after a reset): explain, name, forge the keys, enter.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

enum _Stage { waiting, working, done, failed }

class _SetupScreenState extends State<SetupScreen> {
  static const _total = 6;
  static const _forgeSteps = [
    ('Opening a channel', 'notifications'),
    ('Forging the signing key', 'p-256 · secure enclave'),
    ('Generating the encryption key', 'x25519 · keychain'),
    ('Registering this device', 'countersign network'),
  ];

  final _name = TextEditingController(text: 'iPhone');
  int _step = 0;
  int _forging = -1; // index into _forgeSteps being worked on
  String? _error;
  Device? _made;
  String? _fingerprint;

  void _next() => setState(() => _step++);
  void _back() => setState(() => _step--);

  Future<void> _forge() async {
    if (_name.text.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _step = 4;
      _forging = 0;
      _error = null;
    });
    try {
      final token = await Push.token();
      final device = await DeviceStore.instance.setUp(
        name: _name.text.trim(),
        fcmToken: token,
        onStage: (s) {
          if (mounted) setState(() => _forging = s + 1);
          HapticFeedback.selectionClick();
        },
      );
      final fp = await sha256Hex(fromB64url(device.signingKey));
      if (!mounted) return;
      setState(() => _forging = _forgeSteps.length);
      HapticFeedback.mediumImpact();
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (!mounted) return;
      setState(() {
        _made = device;
        _fingerprint = [for (var i = 0; i < 16; i += 4) fp.substring(i, i + 4)].join(' ');
        _step = 5;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e) ?? 'Setup was cancelled.');
    }
  }

  void _enter() {
    Push.syncToken();
    DeviceStore.instance.activate(_made!);
  }

  @override
  Widget build(BuildContext context) {
    final busy = _step == 4 && _error == null;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: Backdrop(
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
              child: StepBar(
                step: _step,
                total: _total,
                onBack: _step > 0 && _step < 4 ? _back : null,
                trailing: _step == 0
                    ? Padding(padding: const EdgeInsets.only(left: 16), child: GestureDetector(onTap: FirebaseAuth.instance.signOut, child: Text('SIGN OUT', style: monoStyle(size: 10, color: C.signal))))
                    : null,
              ),
            ),
            Expanded(child: StepSwitcher(child: KeyedSubtree(key: ValueKey('$_step${_error != null}'), child: _page(busy)))),
          ]),
        ),
      ),
    );
  }

  Widget _page(bool busy) => switch (_step) {
        0 => StepBody(
            visual: const StepGlyph(PhosphorIconsLight.fingerprint, size: 190),
            label: 'step 01 · you',
            title: 'This phone becomes your signature.',
            body: "Your agents will ask before they act. You'll see exactly what they want to do, and only your face on this phone can say yes.",
            actions: [FxButton(label: 'Begin', onPressed: _next)],
          ),
        1 => StepBody(
            visual: const StepGlyph(PhosphorIconsLight.cpu),
            label: 'step 02 · signing key',
            title: 'A key that never leaves the chip.',
            body: 'It is forged inside the Secure Enclave and unlocks only with Face ID. Every approval is signed with it, so nobody, not even our server, can fake your yes.',
            actions: [FxButton(label: 'Next', onPressed: _next)],
          ),
        2 => StepBody(
            visual: const StepGlyph(PhosphorIconsLight.lockSimple),
            label: 'step 03 · encryption key',
            title: 'Requests are sealed to this phone.',
            body: 'Tools encrypt what they want to do to this key. The server only relays ciphertext. It never sees the email, the amount or the recipient.',
            actions: [FxButton(label: 'Next', onPressed: _next)],
          ),
        3 => StepBody(
            visual: const StepGlyph(PhosphorIconsLight.deviceMobile, size: 150),
            label: 'step 04 · identity',
            title: 'Name this device.',
            body: "Tools see this name. Next, iOS will ask to allow notifications, so a request reaches you the moment it's sent.",
            extra: TextField(
              controller: _name,
              maxLength: 60,
              autofocus: false,
              style: const TextStyle(fontSize: 18, color: C.text),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _forge(),
              decoration: const InputDecoration(labelText: 'DEVICE NAME'),
            ),
            actions: [FxButton(label: 'Forge my keys', icon: PhosphorIconsLight.lightning, onPressed: _forge)],
          ),
        4 => _forge4(busy),
        _ => StepBody(
            visual: const Burst(color: C.approve, child: Icon(PhosphorIconsFill.sealCheck, size: 58, color: C.approve, shadows: [Shadow(color: C.approve, blurRadius: 24)])),
            label: 'online',
            labelColor: C.approve,
            title: 'You are the signature now.',
            body: 'Add an integration, put its connection string in your tool, and its requests arrive here.',
            extra: _fingerprint == null ? null : Text('KEY  $_fingerprint', style: monoStyle(size: 11, color: C.muted, spacing: 1.4)),
            actions: [FxButton(label: 'Enter', icon: PhosphorIconsLight.arrowRight, onPressed: _enter)],
          ),
      };

  Widget _forge4(bool busy) {
    final failed = _error != null;
    return StepBody(
      visual: failed ? const StepGlyph(PhosphorIconsLight.warningCircle, color: C.deny, size: 150) : const PulseRings(size: 170, child: Icon(PhosphorIconsLight.key, size: 34, color: C.signal)),
      label: failed ? 'interrupted' : 'step 05 · forging',
      labelColor: failed ? C.deny : C.signal,
      title: failed ? "Setup didn't finish." : 'Forging your keys…',
      body: failed ? _error : null,
      extra: Column(children: [
        for (var i = 0; i < _forgeSteps.length; i++)
          _ForgeRow(
            title: _forgeSteps[i].$1,
            detail: _forgeSteps[i].$2,
            stage: failed && i == _forging
                ? _Stage.failed
                : i < _forging
                    ? _Stage.done
                    : i == _forging
                        ? _Stage.working
                        : _Stage.waiting,
          ),
      ]),
      actions: failed
          ? [
              FxButton(label: 'Try again', onPressed: _forge),
              const SizedBox(height: 6),
              FxTextButton('Back', onPressed: () => setState(() {
                _error = null;
                _step = 3;
              })),
            ]
          : [const SizedBox(height: 58)],
    );
  }
}

class _ForgeRow extends StatelessWidget {
  const _ForgeRow({required this.title, required this.detail, required this.stage});
  final String title;
  final String detail;
  final _Stage stage;

  @override
  Widget build(BuildContext context) {
    final color = switch (stage) {
      _Stage.done => C.approve,
      _Stage.working => C.signal,
      _Stage.failed => C.deny,
      _Stage.waiting => C.muted.withValues(alpha: 0.5),
    };
    return AnimatedOpacity(
      duration: fxMedium,
      opacity: stage == _Stage.waiting ? 0.45 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(children: [
          SizedBox.square(
            dimension: 22,
            child: AnimatedSwitcher(
              duration: fxFast,
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: switch (stage) {
                _Stage.working => const Loader(key: ValueKey('w'), size: 18),
                _Stage.done => const Icon(PhosphorIconsLight.check, key: ValueKey('d'), size: 20, color: C.approve),
                _Stage.failed => const Icon(PhosphorIconsLight.x, key: ValueKey('f'), size: 20, color: C.deny),
                _Stage.waiting => Center(key: const ValueKey('x'), child: SignalDot(color: color, size: 5)),
              },
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              stage == _Stage.working
                  ? DecodeText(title, style: const TextStyle(fontSize: 15.5, color: C.text, fontWeight: FontWeight.w500))
                  : Text(title, style: TextStyle(fontSize: 15.5, color: stage == _Stage.waiting ? C.muted : C.text, fontWeight: FontWeight.w500)),
              const SizedBox(height: 2),
              Text(detail.toUpperCase(), style: monoStyle(size: 9.5, color: color, spacing: 1.4)),
            ]),
          ),
        ]),
      ),
    );
  }
}
