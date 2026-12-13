import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../device.dart';
import '../errors.dart';
import '../history.dart';
import '../motion.dart';
import '../requests.dart';
import '../theme.dart';
import '../ui.dart';
import 'flow.dart';
import 'request.dart';

class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key});
  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  // Created once: a stream made in build() restarts empty on every rebuild,
  // which flashed the loader each time you came back to this screen.
  late final Stream<List<RequestDoc>> _requests = watchRequests(DeviceStore.instance.device!.uid);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: StreamBuilder<List<RequestDoc>>(
          stream: _requests,
          builder: (context, snap) => ListenableBuilder(
            listenable: History.instance,
            builder: (context, _) {
              final items = snap.hasData ? InboxItem.merge(snap.data!, History.instance) : const <InboxItem>[];
              final waiting = items.where((i) => i.status == 'pending').toList();
              final done = items.where((i) => i.status != 'pending').toList();
              final Widget body;
              if (snap.hasError && !snap.hasData) {
                body = _Empty(icon: PhosphorIconsLight.cloudSlash, title: 'Signal lost.', text: friendlyError(snap.error!) ?? '', color: C.deny);
              } else if (!snap.hasData) {
                body = const Center(child: Loader(size: 28));
              } else if (items.isEmpty) {
                body = const _Empty(
                  icon: PhosphorIconsLight.broadcast,
                  title: 'Listening.',
                  text: 'Nothing to sign yet. Add an integration, put its connection string in your tool, and its requests land here.',
                );
              } else {
                body = ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  children: cascade([
                    if (waiting.isNotEmpty) ...[
                      _Header('Awaiting you · ${waiting.length}', key: const ValueKey('h-waiting'), live: true),
                      for (final i in waiting) _Tile(i, key: ValueKey(i.id)),
                    ],
                    if (done.isNotEmpty) ...[
                      const _Header('Log', key: ValueKey('h-log')),
                      for (final i in done) _Tile(i, key: ValueKey(i.id)),
                    ],
                  ]),
                );
              }
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TabHeader('Requests', caption: waiting.isEmpty ? 'inbox · clear' : 'inbox · ${waiting.length} awaiting'),
                Expanded(child: AnimatedSwitcher(duration: fxMedium, child: KeyedSubtree(key: ValueKey(body.runtimeType), child: body))),
              ]);
            },
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text, {super.key, this.live = false});
  final String text;
  final bool live;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
        child: Row(children: [
          if (live) ...[const SignalDot(pulse: true, size: 6), const SizedBox(width: 8)],
          Label(text, color: live ? C.signal : C.muted),
        ]),
      );
}

class _Tile extends StatelessWidget {
  const _Tile(this.item, {super.key});
  final InboxItem item;

  @override
  Widget build(BuildContext context) {
    final pending = item.status == 'pending';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        borderColor: pending ? C.signal.withValues(alpha: 0.4) : C.line,
        onTap: () => go(context, RequestScreen(requestId: item.id)),
        child: Row(children: [
          Expanded(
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
          const SizedBox(width: 10),
          Icon(PhosphorIconsLight.caretRight, color: pending ? C.signal : C.line),
        ]),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, required this.text, this.color = C.signal});
  final IconData icon;
  final String title;
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Reveal(child: PulseRings(size: 150, color: color, period: const Duration(milliseconds: 3600), child: Icon(icon, size: 28, color: color))),
            const SizedBox(height: 24),
            Reveal(index: 1, child: Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: C.text))),
            const SizedBox(height: 8),
            Reveal(index: 3, child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: C.muted, height: 1.45))),
          ]),
        ),
      );
}
