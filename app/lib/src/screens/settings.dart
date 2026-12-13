import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../crypto.dart';
import '../device.dart';
import '../history.dart';
import '../motion.dart';
import '../theme.dart';
import 'flow.dart';
import '../icons.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static final _fingerprints = <String, Future<String>>{};

  @override
  Widget build(BuildContext context) {
    final d = DeviceStore.instance.device!;
    final user = FirebaseAuth.instance.currentUser;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const TabHeader('Settings', caption: 'this device'),
            ...cascade([
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.signal.withValues(alpha: 0.5)), color: C.signal.withValues(alpha: 0.06)),
                        child: const Icon(Ph.deviceMobile, size: 18, color: C.signal),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(d.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: C.text)),
                          const SizedBox(height: 3),
                          Text(user?.email ?? 'Signed in with Apple', style: const TextStyle(color: C.muted, fontSize: 13)),
                        ]),
                      ),
                    ]),
                    const SizedBox(height: 16),
                    _Kv('device', d.id),
                    FutureBuilder(
                      // Cached: a future made in build re-hashes and flashes '…' on every rebuild.
                      future: _fingerprints.putIfAbsent(d.signingKey, () => sha256Hex(fromB64url(d.signingKey))),
                      builder: (context, snap) => _Kv('key', snap.hasData ? [for (var i = 0; i < 16; i += 4) snap.data!.substring(i, i + 4)].join(' ') : '…'),
                    ),
                    const _Kv('enclave', 'p-256 · face id'),
                  ]),
                ),
              ),
              const Padding(padding: EdgeInsets.fromLTRB(20, 26, 20, 10), child: Label('actions')),
              _Action(
                icon: Ph.clockCounterClockwise,
                title: 'Clear history',
                caption: 'titles kept on this phone',
                onTap: () => go(
                  context,
                  ConfirmScreen(
                    label: 'history',
                    title: 'Forget what you signed?',
                    body: "This removes the titles and descriptions kept on this phone. The server already deleted them, so they can't come back.",
                    holdLabel: 'Hold to clear',
                    icon: Ph.clockCounterClockwise,
                    action: History.instance.clear,
                    done: const ResultScreen(label: 'cleared', title: 'History wiped.', icon: Ph.trash, color: C.signal),
                  ),
                ),
              ),
              _Action(
                icon: Ph.trash,
                title: 'Reset this device',
                caption: 'new keys · re-add integrations',
                color: C.deny,
                onTap: () => go(
                  context,
                  ConfirmScreen(
                    label: 'reset',
                    title: 'Destroy this phone\'s keys?',
                    body: 'The signing and encryption keys are deleted. Every integration pinned to this phone stops working until you connect it again. Do this if Face ID changed.',
                    holdLabel: 'Hold to destroy keys',
                    icon: Ph.trash,
                    toRoot: true,
                    action: DeviceStore.instance.reset,
                  ),
                ),
              ),
              _Action(
                icon: Ph.signOut,
                title: 'Sign out',
                caption: 'keys stay on this phone',
                onTap: () => go(
                  context,
                  ConfirmScreen(
                    label: 'sign out',
                    title: 'Step away?',
                    body: "This phone's keys stay put, so signing back in picks up where you left off.",
                    holdLabel: 'Hold to sign out',
                    icon: Ph.signOut,
                    color: C.signal,
                    toRoot: true,
                    action: FirebaseAuth.instance.signOut,
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 24, 20, 0),
                child: Text(
                  'Countersign is open source (AGPL-3.0). Approvals are signed on this phone; the server only relays ciphertext.',
                  style: TextStyle(color: C.muted, fontSize: 12.5, height: 1.45),
                ),
              ),
            ], from: 1),
          ],
        ),
      ),
    );
  }
}

class _Kv extends StatelessWidget {
  const _Kv(this.k, this.v);
  final String k;
  final String v;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          SizedBox(width: 72, child: Text(k.toUpperCase(), style: monoStyle(size: 10, spacing: 1.6))),
          Expanded(child: Text(v, style: monoStyle(size: 11, color: C.text.withValues(alpha: 0.65), spacing: 0.6), overflow: TextOverflow.ellipsis)),
        ]),
      );
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.title, required this.caption, required this.onTap, this.color = C.text});
  final IconData icon;
  final String title;
  final String caption;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Panel(
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(children: [
            Icon(icon, size: 20, color: color == C.text ? C.muted : color),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: color)),
                const SizedBox(height: 2),
                Text(caption.toUpperCase(), style: monoStyle(size: 9.5, spacing: 1.2)),
              ]),
            ),
            const Icon(Ph.caretRight, color: C.line),
          ]),
        ),
      );
}
