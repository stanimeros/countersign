import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../api.dart';
import '../crypto.dart';
import '../device.dart';
import '../errors.dart';
import '../motion.dart';
import '../theme.dart';
import '../ui.dart';
import 'flow.dart';

class IntegrationsScreen extends StatefulWidget {
  const IntegrationsScreen({super.key});
  @override
  State<IntegrationsScreen> createState() => _IntegrationsScreenState();
}

class _IntegrationsScreenState extends State<IntegrationsScreen> {
  // Created once, so coming back here doesn't restart it empty (and flash the loader).
  late final _integrations = FirebaseFirestore.instance
      .collection('integrations')
      .where('uid', isEqualTo: DeviceStore.instance.device!.uid)
      .orderBy('createdAt', descending: true)
      .snapshots();

  Device get _device => DeviceStore.instance.device!;

  void _revoke(BuildContext context, String id, String name) => go(
        context,
        ConfirmScreen(
          label: 'revoke · $name',
          title: 'Cut $name off?',
          body: "Its connection string stops working at once. Anything using it can't ask you again. This can't be undone.",
          holdLabel: 'Hold to revoke',
          icon: PhosphorIconsLight.linkBreak,
          action: () => Api.revokeIntegration(id),
          done: ResultScreen(label: 'revoked', title: '$name is disconnected.', body: 'Its key is dead. Add a new integration whenever you want it back.', icon: PhosphorIconsLight.linkBreak, color: C.deny),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: StreamBuilder(
          stream: _integrations,
          builder: (context, snap) {
            final docs = snap.data?.docs ?? const [];
            final active = docs.where((d) => d.data()['revokedAt'] == null).length;
            final Widget body;
            if (snap.hasError) {
              body = Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(friendlyError(snap.error!) ?? '', textAlign: TextAlign.center, style: const TextStyle(color: C.muted))));
            } else if (!snap.hasData) {
              body = const Center(child: Loader(size: 28));
            } else if (docs.isEmpty) {
              body = Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Reveal(child: PulseRings(size: 160, period: Duration(milliseconds: 3200), child: Icon(PhosphorIconsLight.plugsConnected, size: 30, color: C.signal))),
                    const SizedBox(height: 24),
                    const Reveal(index: 1, child: Text('No tools connected.', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: C.text))),
                    const SizedBox(height: 8),
                    const Reveal(
                      index: 3,
                      child: Text('An integration is one tool or agent that asks you first, like an email sender or a payments script.', textAlign: TextAlign.center, style: TextStyle(color: C.muted, height: 1.45)),
                    ),
                    const SizedBox(height: 28),
                    Reveal(index: 5, child: FxButton(label: 'Connect a tool', icon: PhosphorIconsLight.plus, onPressed: () => go(context, const AddIntegrationFlow()))),
                  ]),
                ),
              );
            } else {
              body = ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: cascade([
                  for (final d in docs) KeyedSubtree(key: ValueKey(d.id), child: _tile(context, d.id, d.data())),
                  const SizedBox(key: ValueKey('gap'), height: 8),
                  FxButton(
                    key: const ValueKey('add'),label: 'Connect a tool', icon: PhosphorIconsLight.plus, tone: FxTone.ghost, onPressed: () => go(context, const AddIntegrationFlow())),
                ]),
              );
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TabHeader('Integrations', caption: snap.hasData ? 'links · $active active' : 'links'),
              Expanded(child: AnimatedSwitcher(duration: fxMedium, child: KeyedSubtree(key: ValueKey(docs.isEmpty), child: body))),
            ]);
          },
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, String id, Map<String, dynamic> d) {
    final name = (d['name'] as String?) ?? id;
    final revoked = d['revokedAt'] != null;
    final created = (d['createdAt'] as Timestamp?)?.toDate();
    final pinsThis = ((d['deviceIds'] as List?) ?? const []).contains(_device.id);
    final status = revoked ? 'revoked' : (pinsThis ? 'linked' : 'other device');
    final color = revoked ? C.muted : (pinsThis ? C.signal : C.muted);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        borderColor: revoked ? C.line : C.signal.withValues(alpha: 0.25),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color.withValues(alpha: 0.6)), color: color.withValues(alpha: 0.06)),
            child: Icon(revoked ? PhosphorIconsLight.linkBreak : PhosphorIconsLight.link, size: 19, color: color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: revoked ? C.muted : C.text)),
              const SizedBox(height: 4),
              Row(children: [
                SignalDot(color: color, size: 5, pulse: !revoked && pinsThis),
                const SizedBox(width: 6),
                Text([status, if (created != null) dateLabel(created)].join(' · ').toUpperCase(), style: monoStyle(size: 9.5, color: color, spacing: 1.2)),
              ]),
            ]),
          ),
          if (!revoked) IconButton(icon: const Icon(PhosphorIconsLight.dotsThree, color: C.muted), tooltip: 'Revoke', onPressed: () => _revoke(context, id, name)),
        ]),
      ),
    );
  }
}

/// Connect a tool: name it, forge the link, take the connection string. Three screens.
class AddIntegrationFlow extends StatefulWidget {
  const AddIntegrationFlow({super.key});
  @override
  State<AddIntegrationFlow> createState() => _AddIntegrationFlowState();
}

class _AddIntegrationFlowState extends State<AddIntegrationFlow> {
  final _name = TextEditingController();
  int _step = 0;
  String? _connection;
  String? _error;
  bool _copied = false;

  Device get _device => DeviceStore.instance.device!;

  Future<void> _create() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _step = 1;
      _error = null;
    });
    try {
      final started = DateTime.now();
      final (id, secret) = await Api.createIntegration(name: name, deviceId: _device.id);
      // Built here, from this phone's own keys: the server never chooses who the tool trusts.
      final connection = formatConnection(apiBase: apiBase, integrationId: id, secret: secret, devices: [_device.pinned]);
      // Let the forging read as a step, even when the server is quick.
      final wait = const Duration(milliseconds: 1400) - DateTime.now().difference(started);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _connection = connection;
        _step = 2;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e) ?? "Couldn't create it.");
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _connection!));
    HapticFeedback.lightImpact();
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _step != 1 || _error != null,
        child: Scaffold(
          body: Backdrop(
            intensity: 0.8,
            child: SafeArea(
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
                  child: StepBar(step: _step, total: 3, onBack: _step == 1 && _error == null ? null : () => Navigator.pop(context)),
                ),
                Expanded(child: StepSwitcher(child: KeyedSubtree(key: ValueKey('$_step${_error != null}'), child: _page()))),
              ]),
            ),
          ),
        ),
      );

  Widget _page() => switch (_step) {
        0 => StepBody(
            visual: const StepGlyph(PhosphorIconsLight.plugsConnected, size: 150),
            label: 'new link · 01',
            title: 'What should ask you first?',
            body: 'Name the tool or agent. It gets its own key, and you can cut it off any time.',
            extra: TextField(
              controller: _name,
              autofocus: true,
              maxLength: 60,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(fontSize: 18, color: C.text),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _create(),
              decoration: const InputDecoration(labelText: 'NAME', hintText: 'e.g. Email assistant'),
            ),
            actions: [ListenableBuilder(listenable: _name, builder: (context, _) => FxButton(label: 'Forge the link', icon: PhosphorIconsLight.lightning, onPressed: _name.text.trim().isEmpty ? null : _create))],
          ),
        1 => _error != null
            ? StepBody(
                visual: const StepGlyph(PhosphorIconsLight.warningCircle, color: C.deny, size: 150),
                label: 'interrupted',
                labelColor: C.deny,
                title: "The link wasn't made.",
                body: _error,
                actions: [FxButton(label: 'Try again', onPressed: _create), const SizedBox(height: 6), FxTextButton('Back', onPressed: () => setState(() => _step = 0))],
              )
            : StepBody(
                visual: const PulseRings(size: 180, child: Icon(PhosphorIconsLight.link, size: 34, color: C.signal)),
                label: 'new link · 02',
                title: 'Forging the link…',
                body: "Minting a secret for ${_name.text.trim()} and pinning this phone's public keys into it.",
                actions: const [SizedBox(height: 58)],
              ),
        _ => StepBody(
            visual: Burst(color: C.approve, size: 170, child: Icon(_copied ? PhosphorIconsLight.check : PhosphorIconsLight.key, size: 44, color: C.approve, shadows: const [Shadow(color: C.approve, blurRadius: 20)])),
            label: 'new link · 03 · shown once',
            labelColor: C.approve,
            title: 'Give this to ${_name.text.trim()}.',
            body: "Put it in the tool's secrets, e.g. COUNTERSIGN_KEY. It holds the secret, so it's shown only now. Lose it, and you revoke and connect again.",
            extra: Panel(
              borderColor: C.approve.withValues(alpha: 0.35),
              child: SelectableText(_connection!, style: monoStyle(size: 11, color: C.text.withValues(alpha: 0.85), spacing: 0.3)),
            ),
            actions: [
              FxButton(label: _copied ? 'Copied' : 'Copy connection string', icon: _copied ? PhosphorIconsLight.check : PhosphorIconsLight.copy, tone: _copied ? FxTone.ghost : FxTone.signal, onPressed: _copy),
              const SizedBox(height: 6),
              FxTextButton('Done', color: _copied ? C.signal : C.muted, onPressed: () => Navigator.pop(context)),
            ],
          ),
      };
}
