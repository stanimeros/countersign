import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../api.dart';
import '../crypto.dart';
import '../device.dart';
import '../errors.dart';
import '../history.dart';
import '../motion.dart';
import '../requests.dart';
import '../theme.dart';
import '../ui.dart';
import 'flow.dart';

/// One request: decrypt it, check it against its content hash, show it, and sign a decision.
class RequestScreen extends StatefulWidget {
  const RequestScreen({super.key, required this.requestId});
  final String requestId;

  @override
  State<RequestScreen> createState() => _RequestScreenState();
}

class _RequestScreenState extends State<RequestScreen> {
  late final _stream = requestsCol.doc(widget.requestId).snapshots();
  Future<HistoryEntry>? _opening;
  String? _openedHash;
  String? _busy; // the decision being signed

  Device get _device => DeviceStore.instance.device!;

  /// Decrypts once per content hash and keeps the result in local history.
  Future<HistoryEntry> _open(RequestDoc doc) {
    if (_opening != null && _openedHash == doc.contentHash) return _opening!;
    _openedHash = doc.contentHash;
    return _opening = () async {
      final p = await openRequest(payload: doc.payload!, keyBox: doc.keyBoxFor(_device.id)!, contentHash: doc.contentHash, me: _device.encryption);
      final entry = HistoryEntry(
        id: doc.id,
        integrationName: doc.integrationName,
        title: p.title,
        description: p.description,
        createdAt: doc.createdAt,
        expiresAt: doc.expiresAt,
      );
      await History.instance.put(entry);
      return entry;
    }();
  }

  Future<void> _decide(RequestDoc doc, HistoryEntry entry, String decision) async {
    setState(() => _busy = decision);
    final approve = decision == 'approve';
    try {
      final decidedAt = isoNow();
      final title = entry.title.length > 80 ? '${entry.title.substring(0, 80)}…' : entry.title;
      final signature = await DeviceStore.instance.signDecision(
        requestId: doc.id,
        contentHash: doc.contentHash,
        decision: decision,
        decidedAt: decidedAt,
        reason: '${approve ? 'Approve' : 'Decline'}: $title',
      );
      final status = await Api.decide(doc.id, deviceId: _device.id, decision: decision, decidedAt: decidedAt, signature: signature);
      await History.instance.put(entry.decided(status, DateTime.parse(decidedAt)));
      if (!mounted) return;
      swap(
        context,
        approve
            ? ResultScreen(
                label: 'countersigned',
                title: '${doc.integrationName} can go ahead.',
                body: 'Signed in the Secure Enclave and sent. ${doc.integrationName} checks the signature against your pinned key before it acts.',
                icon: PhosphorIconsFill.sealCheck,
                detail: 'SIG  ${signature.substring(0, 24)}…\nSHA256  ${doc.contentHash.substring(0, 24)}…',
              )
            : ResultScreen(
                label: 'declined',
                title: "It won't happen.",
                body: '${doc.integrationName} gets your signed no and stops.',
                icon: PhosphorIconsLight.prohibit,
                color: C.deny,
              ),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Label('incoming request'), leading: IconButton(icon: const Icon(PhosphorIconsLight.caretLeft, size: 18, color: C.muted), onPressed: () => Navigator.pop(context))),
      body: StreamBuilder(
        stream: _stream,
        builder: (context, snap) {
          final saved = History.instance[widget.requestId];
          if (snap.hasError && saved == null) return _Message(friendlyError(snap.error!) ?? '');
          if (!snap.hasData && !snap.hasError) return const Center(child: Loader(size: 28));
          final data = snap.data?.data();
          if (data == null) {
            // Gone from the server (deleted 30 days after expiry): show what this phone kept.
            return saved == null
                ? const _Message('This request no longer exists.')
                : _Body(integrationName: saved.integrationName, status: saved.status ?? 'expired', entry: saved, expiresAt: saved.expiresAt);
          }
          final doc = RequestDoc(snap.data!.id, data);
          final status = doc.effectiveStatus;
          final canOpen = doc.payload != null && doc.keyBoxFor(_device.id) != null;

          if (status != 'pending' || !canOpen) {
            final note = switch ((status, saved)) {
              ('pending', _) => 'This request was sent to another of your devices.',
              (_, null) => doc.decidedBy != null && doc.decidedBy != _device.id
                  ? 'Decided on another device. Its contents were deleted from the server once it was decided.'
                  : 'Its contents were deleted from the server once it closed.',
              _ => null,
            };
            return _Body(integrationName: doc.integrationName, status: status, entry: saved, expiresAt: doc.expiresAt, note: note, hint: doc.hint, requestId: doc.id, contentHash: doc.contentHash);
          }

          return FutureBuilder<HistoryEntry>(
            future: _open(doc),
            builder: (context, opened) {
              if (opened.hasError) {
                return _Body(
                  integrationName: doc.integrationName,
                  status: status,
                  expiresAt: doc.expiresAt,
                  hint: doc.hint,
                  requestId: doc.id,
                  contentHash: doc.contentHash,
                  warning: _trustProblem(opened.error!),
                );
              }
              if (!opened.hasData) return const SizedBox.shrink();
              final entry = opened.data!;
              return _Body(
                integrationName: doc.integrationName,
                status: status,
                entry: entry,
                expiresAt: doc.expiresAt,
                requestId: doc.id,
                contentHash: doc.contentHash,
                verified: true,
                actions: _Actions(busy: _busy, onDecide: (d) => _decide(doc, entry, d)),
              );
            },
          );
        },
      ),
    );
  }
}

/// Why a request can't be shown, in words that tell the user what to do (nothing: let it expire).
String _trustProblem(Object error) {
  friendlyError(error); // logs it
  final m = '$error';
  final why = m.contains('content hash')
      ? "What arrived doesn't match what the tool signed up for, so it may have been tampered with."
      : m.contains('device key')
          ? "It wasn't encrypted for this phone's current key."
          : "It couldn't be decrypted on this phone.";
  return "$why Don't approve it. Left alone, it simply expires.";
}

class _Body extends StatelessWidget {
  const _Body({
    required this.integrationName,
    required this.status,
    required this.expiresAt,
    this.entry,
    this.note,
    this.hint,
    this.warning,
    this.actions,
    this.requestId,
    this.contentHash,
    this.verified = false,
  });
  final String integrationName;
  final String status;
  final DateTime expiresAt;
  final HistoryEntry? entry;
  final String? note;
  final String? hint;
  final String? warning;
  final Widget? actions;
  final String? requestId;
  final String? contentHash;

  /// Decrypted on this phone and matched to its content hash just now.
  final bool verified;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final e = entry;
    final id = requestId ?? e?.id;
    final meta = <(String, String)>[
      if (id != null) ('req', id),
      if (contentHash != null) ('sha256', '${contentHash!.substring(0, 12)}…${contentHash!.substring(contentHash!.length - 4)}'),
      if (e != null) ('received', dateLabel(e.createdAt)),
      if (status == 'pending') ('ttl', until(expiresAt).replaceFirst('expires in ', '')),
      if (e?.decidedAt != null) (e!.status == 'approved' ? 'signed' : 'declined', dateLabel(e.decidedAt!)),
    ];
    return SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              children: cascade([
                Row(children: [
                  Expanded(child: Label(integrationName, color: C.signal)),
                  StatusChip(status),
                ]),
                const SizedBox(height: 16),
                if (e != null) ...[
                  SelectableText(e.title, style: t.headlineSmall),
                  const SizedBox(height: 20),
                  if (e.description.isNotEmpty)
                    Panel(child: SelectableText(e.description, style: t.bodyMedium?.copyWith(color: C.text.withValues(alpha: 0.86)))),
                ] else if (hint != null)
                  Text(hint!, style: t.headlineSmall?.copyWith(color: C.muted)),
                if (verified) ...[
                  const SizedBox(height: 14),
                  Row(children: [
                    const Icon(PhosphorIconsLight.sealCheck, size: 14, color: C.approve),
                    const SizedBox(width: 8),
                    Label('decrypted on device · hash verified', color: C.approve.withValues(alpha: 0.9)),
                  ]),
                ],
                if (warning != null) ...[
                  const SizedBox(height: 16),
                  Panel(
                    borderColor: C.deny.withValues(alpha: 0.5),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Icon(PhosphorIconsLight.shieldWarning, color: C.deny, size: 20),
                      const SizedBox(width: 12),
                      Expanded(child: Text(warning!, style: const TextStyle(color: C.deny, height: 1.4))),
                    ]),
                  ),
                ],
                if (note != null) ...[
                  const SizedBox(height: 16),
                  Text(note!, style: t.bodySmall),
                ],
                const SizedBox(height: 28),
                for (final (k, v) in meta)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(children: [
                      SizedBox(width: 84, child: Text(k.toUpperCase(), style: monoStyle(size: 10, spacing: 1.6))),
                      Expanded(child: Text(v, style: monoStyle(size: 11, color: C.text.withValues(alpha: 0.6), spacing: 0.4))),
                    ]),
                  ),
              ]),
            ),
          ),
          if (actions != null) Reveal(index: 6, child: actions!),
        ],
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({required this.busy, required this.onDecide});
  final String? busy;
  final void Function(String decision) onDecide;

  @override
  Widget build(BuildContext context) {
    final idle = busy == null;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.line, width: 0.5))),
      child: Column(children: [
        SlideToConfirm(
          label: 'Slide to countersign',
          busy: busy == 'approve',
          enabled: idle || busy == 'approve',
          onConfirmed: () => onDecide('approve'),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: idle ? () => onDecide('deny') : null,
          style: TextButton.styleFrom(foregroundColor: C.muted),
          child: busy == 'deny'
              ? const Loader(size: 16)
              : const Text('Decline'),
        ),
      ]),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(text, textAlign: TextAlign.center)));
}
