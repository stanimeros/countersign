import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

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
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 20, 28, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(children: [SignalDot(pulse: true), SizedBox(width: 10), Label('countersign · v1', color: C.signal)]),
              const Spacer(),
              Text('Agents propose.\nYou countersign.', style: t.headlineLarge),
              const SizedBox(height: 18),
              Text(
                'Every action that matters waits here for you. '
                'Signed by your face, inside this phone. Nobody else can say yes.',
                style: t.bodyMedium?.copyWith(color: C.muted),
              ),
              const Spacer(flex: 2),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: C.text, foregroundColor: C.bg),
                  onPressed: _busy ? null : _signIn,
                  icon: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.apple),
                  label: const Text('Sign in with Apple'),
                ),
              ),
              const SizedBox(height: 14),
              const Center(child: Label('end-to-end encrypted · open source')),
            ],
          ),
        ),
      ),
    );
  }
}
