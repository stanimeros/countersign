import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../crypto.dart';
import '../device.dart';
import '../history.dart';
import '../ui.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _reset(BuildContext context) async {
    final ok = await confirm(
      context,
      title: 'Reset this device?',
      body: 'This deletes its signing and encryption keys. Integrations pinned to this phone stop working: '
          'add them again after you set the phone up as a new device. Do this if Face ID changed.',
      action: 'Reset',
      destructive: true,
    );
    if (ok) await DeviceStore.instance.reset();
  }

  Future<void> _clearHistory(BuildContext context) async {
    final ok = await confirm(
      context,
      title: 'Clear history?',
      body: 'Removes the titles and descriptions this phone kept. Decided requests are already deleted from the server, '
          "so they can't be shown again.",
      action: 'Clear',
      destructive: true,
    );
    if (ok) await History.instance.clear();
  }

  @override
  Widget build(BuildContext context) {
    final d = DeviceStore.instance.device!;
    final user = FirebaseAuth.instance.currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          ListTile(leading: const Icon(Icons.person_outline), title: const Text('Account'), subtitle: Text(user?.email ?? 'Signed in with Apple')),
          ListTile(leading: const Icon(Icons.phone_iphone), title: Text(d.name), subtitle: Text(d.id)),
          FutureBuilder(
            future: sha256Hex(fromB64url(d.signingKey)),
            builder: (context, snap) => ListTile(
              leading: const Icon(Icons.fingerprint),
              title: const Text('Signing key fingerprint'),
              subtitle: Text(snap.hasData ? _groups(snap.data!.substring(0, 16)) : '…', style: const TextStyle(fontFamily: 'Menlo')),
            ),
          ),
          const Divider(),
          ListTile(leading: const Icon(Icons.history), title: const Text('Clear history'), onTap: () => _clearHistory(context)),
          ListTile(leading: const Icon(Icons.key_off_outlined), title: const Text('Reset this device'), onTap: () => _reset(context)),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: () async {
              if (await confirm(context, title: 'Sign out?', body: "This phone's keys stay, so signing back in picks up where you left off.", action: 'Sign out')) {
                await FirebaseAuth.instance.signOut();
              }
            },
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Countersign is open source (AGPL-3.0). Approvals are signed on this phone; the server only relays ciphertext.'),
          ),
        ],
      ),
    );
  }

  static String _groups(String hex) => [for (var i = 0; i < hex.length; i += 4) hex.substring(i, i + 4)].join(' ');
}
