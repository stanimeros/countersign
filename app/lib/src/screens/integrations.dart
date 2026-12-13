import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../crypto.dart';
import '../device.dart';
import '../errors.dart';
import '../ui.dart';

class IntegrationsScreen extends StatelessWidget {
  const IntegrationsScreen({super.key});

  Device get _device => DeviceStore.instance.device!;

  Future<void> _add(BuildContext context) async {
    final name = await showDialog<String>(context: context, builder: (_) => const _NameDialog());
    if (name == null || !context.mounted) return;
    try {
      final (id, secret) = await Api.createIntegration(name: name, deviceId: _device.id);
      // Built here, from this phone's own keys: the server never chooses who the tool trusts.
      final connection = formatConnection(apiBase: apiBase, integrationId: id, secret: secret, devices: [_device.pinned]);
      if (!context.mounted) return;
      await Navigator.push(context, MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => _ConnectionScreen(name: name, connection: connection)));
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _revoke(BuildContext context, String id, String name) async {
    final ok = await confirm(
      context,
      title: 'Revoke $name?',
      body: "Its connection string stops working right away. Tools using it can't send requests any more. This can't be undone.",
      action: 'Revoke',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await Api.revokeIntegration(id);
      if (context.mounted) toast(context, '$name revoked.');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = FirebaseFirestore.instance
        .collection('integrations')
        .where('uid', isEqualTo: _device.uid)
        .orderBy('createdAt', descending: true);
    return Scaffold(
      appBar: AppBar(title: const Text('Integrations')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(context),
        icon: const Icon(Icons.add),
        label: const Text('Add integration'),
      ),
      body: StreamBuilder(
        stream: query.snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(friendlyError(snap.error!) ?? '', textAlign: TextAlign.center)));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final docs = snap.data!.docs;
          if (docs.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'An integration is one tool or agent that asks you for approval, like an email sender or a payments script.\n\n'
                  'Add one to get its connection string.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              for (final d in docs) _tile(context, d.id, d.data()),
            ],
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext context, String id, Map<String, dynamic> d) {
    final name = (d['name'] as String?) ?? id;
    final revoked = d['revokedAt'] != null;
    final created = (d['createdAt'] as Timestamp?)?.toDate();
    final pinsThis = ((d['deviceIds'] as List?) ?? const []).contains(_device.id);
    final parts = [
      if (created != null) 'Added ${dateLabel(created)}',
      if (revoked) 'Revoked' else if (!pinsThis) 'Pinned to another device',
    ];
    return ListTile(
      leading: Icon(revoked ? Icons.link_off : Icons.link, color: revoked ? Theme.of(context).colorScheme.outline : null),
      title: Text(name, style: revoked ? TextStyle(color: Theme.of(context).colorScheme.outline) : null),
      subtitle: Text(parts.join(' · ')),
      trailing: revoked
          ? null
          : IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Revoke', onPressed: () => _revoke(context, id, name)),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog();
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _c = TextEditingController();

  void _submit() {
    final name = _c.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Add integration'),
        content: TextField(
          controller: _c,
          autofocus: true,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. HQ email'),
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: _submit, child: const Text('Create')),
        ],
      );
}

/// Shows a new integration's connection string, once. It holds the API secret.
class _ConnectionScreen extends StatelessWidget {
  const _ConnectionScreen({required this.name, required this.connection});
  final String name;
  final String connection;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(name), automaticallyImplyLeading: false),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Connection string', style: t.titleMedium),
            const SizedBox(height: 8),
            const Text(
              "Put this in your tool's secrets, for example as COUNTERSIGN_KEY. "
              "It's shown only now: Countersign doesn't keep the secret inside it. If you lose it, revoke this integration and add a new one.",
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
              child: SelectableText(connection, style: const TextStyle(fontFamily: 'Menlo', fontSize: 12, height: 1.4)),
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: connection));
                if (context.mounted) toast(context, 'Copied');
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy'),
            ),
            const SizedBox(height: 24),
            Text(
              "It also pins this phone's public keys, so the tool only trusts approvals signed on this phone.",
              style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SizedBox(height: 52, child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))),
        ),
      ),
    );
  }
}
