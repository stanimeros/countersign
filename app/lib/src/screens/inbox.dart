import 'package:material_ui/material_ui.dart';

import '../device.dart';
import '../errors.dart';
import '../history.dart';
import '../requests.dart';
import '../theme.dart';
import '../ui.dart';
import 'request.dart';

class InboxScreen extends StatelessWidget {
  const InboxScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = DeviceStore.instance.device!.uid;
    return Scaffold(
      appBar: AppBar(title: const Text('Requests')),
      body: StreamBuilder<List<RequestDoc>>(
        stream: watchRequests(uid),
        builder: (context, snap) => ListenableBuilder(
          listenable: History.instance,
          builder: (context, _) {
            if (snap.hasError && !snap.hasData) {
              return _Empty(icon: Icons.cloud_off, text: friendlyError(snap.error!) ?? '');
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final items = InboxItem.merge(snap.data!, History.instance);
            if (items.isEmpty) {
              return const _Empty(
                icon: Icons.inbox_outlined,
                text: 'No requests yet.\nAdd an integration, put its connection string in your tool, and its requests show up here.',
              );
            }
            final waiting = items.where((i) => i.status == 'pending').toList();
            final done = items.where((i) => i.status != 'pending').toList();
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                if (waiting.isNotEmpty) ...[
                  _Header('Awaiting you · ${waiting.length}', live: true),
                  for (final i in waiting) _Tile(i),
                ],
                if (done.isNotEmpty) ...[
                  const _Header('Log'),
                  for (final i in done) _Tile(i),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text, {this.live = false});
  final String text;
  final bool live;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Row(children: [
          if (live) ...[const SignalDot(pulse: true, size: 6), const SizedBox(width: 8)],
          Label(text, color: live ? C.signal : C.muted),
        ]),
      );
}

class _Tile extends StatelessWidget {
  const _Tile(this.item);
  final InboxItem item;

  @override
  Widget build(BuildContext context) {
    final pending = item.status == 'pending';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        borderColor: pending ? C.signal.withValues(alpha: 0.35) : C.line,
        onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RequestScreen(requestId: item.id))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Label(item.integrationName, color: pending ? C.signal : C.muted)),
            StatusChip(item.status),
          ]),
          const SizedBox(height: 10),
          Text(
            item.title ?? item.hint ?? 'Needs your approval',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: pending ? C.text : C.text.withValues(alpha: 0.7)),
          ),
          const SizedBox(height: 8),
          Text(ago(item.createdAt).toUpperCase(), style: monoStyle(size: 10)),
        ]),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
          ]),
        ),
      );
}
