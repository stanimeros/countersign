import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../device.dart';
import '../push.dart';
import '../ui.dart';

/// First run on this phone (or after a reset): make the keys and register the device.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _name = TextEditingController(text: 'iPhone');
  bool _busy = false;

  Future<void> _create() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    setState(() => _busy = true);
    try {
      await DeviceStore.instance.setUp(name: name, fcmToken: await Push.token());
      await Push.syncToken();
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
      appBar: AppBar(
        title: const Text('Set up this phone'),
        actions: [TextButton(onPressed: _busy ? null : FirebaseAuth.instance.signOut, child: const Text('Sign out'))],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text('This phone gets two keys:', style: t.titleMedium),
            const SizedBox(height: 16),
            const _KeyRow(
              icon: Icons.fingerprint,
              title: 'A signing key',
              body: 'Made inside the Secure Enclave. It never leaves this phone, and it signs only after Face ID.',
            ),
            const _KeyRow(
              icon: Icons.lock_outline,
              title: 'An encryption key',
              body: "Tools encrypt their requests to it. The server relays them but can't read them.",
            ),
            const SizedBox(height: 12),
            Text('Then we turn on notifications, so a request reaches you right away.', style: t.bodyMedium),
            const SizedBox(height: 24),
            TextField(
              controller: _name,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Device name', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: _busy ? null : _create,
                child: _busy ? const CircularProgressIndicator() : const Text('Create keys', style: TextStyle(fontSize: 17)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KeyRow extends StatelessWidget {
  const _KeyRow({required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(body),
                ],
              ),
            ),
          ],
        ),
      );
}
