import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../motion.dart';
import '../theme.dart';
import '../ui.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});
  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  bool _busy = false;

  Future<void> _signIn() async {
    setState(() => _busy = true);
    try {
      await FirebaseAuth.instance.signInWithProvider(AppleAuthProvider()..addScope('email'));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: Backdrop(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Reveal(child: Row(children: [SignalDot(pulse: true), SizedBox(width: 10), Label('countersign · v1', color: C.signal)])),
                const Spacer(),
                const Reveal(index: 1, child: Center(child: PulseRings(size: 200, child: Icon(PhosphorIconsLight.sealCheck, size: 40, color: C.signal, shadows: [Shadow(color: C.signal, blurRadius: 20)])))),
                const Spacer(),
                DecodeText('Agents propose.\nYou countersign.', style: t.headlineLarge, delay: const Duration(milliseconds: 250)),
                const SizedBox(height: 18),
                Reveal(
                  index: 4,
                  child: Text(
                    'Every action that matters waits here for you. '
                    'Signed by your face, inside this phone. Nobody else can say yes.',
                    style: t.bodyMedium?.copyWith(color: C.muted),
                  ),
                ),
                const SizedBox(height: 36),
                Reveal(index: 6, child: FxButton(label: 'Sign in with Apple', icon: PhosphorIconsFill.appleLogo, tone: FxTone.light, busy: _busy, onPressed: _signIn)),
                const SizedBox(height: 14),
                const Reveal(index: 7, child: Center(child: Label('end-to-end encrypted · open source'))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
