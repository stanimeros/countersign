// Full-screen building blocks that replace dialogs and sheets: a step layout,
// a hold-to-confirm screen and a result screen.

import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../motion.dart';
import '../theme.dart';
import '../ui.dart';

/// One explained step: a visual, a label, a decoding title, a body, then actions at the bottom.
class StepBody extends StatelessWidget {
  const StepBody({super.key, this.visual, required this.label, required this.title, this.body, this.extra, required this.actions, this.labelColor = C.signal});
  final Widget? visual;
  final String label;
  final String title;
  final String? body;
  final Widget? extra;
  final List<Widget> actions;
  final Color labelColor;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight - 16),
          child: IntrinsicHeight(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Spacer(),
              if (visual != null) ...[Reveal(child: Center(child: visual!)), const SizedBox(height: 36)],
              Reveal(index: 1, child: Label(label, color: labelColor)),
              const SizedBox(height: 12),
              DecodeText(title, style: t.headlineSmall?.copyWith(fontSize: 30, letterSpacing: -0.8, height: 1.15), delay: const Duration(milliseconds: 120)),
              if (body != null) ...[
                const SizedBox(height: 14),
                Reveal(index: 3, child: Text(body!, style: t.bodyMedium?.copyWith(color: C.muted))),
              ],
              if (extra != null) ...[const SizedBox(height: 22), Reveal(index: 4, child: extra!)],
              const Spacer(flex: 2),
              const SizedBox(height: 24),
              for (var i = 0; i < actions.length; i++) Reveal(index: 5 + i, child: actions[i]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A glowing icon in pulsing rings: the default step visual.
class StepGlyph extends StatelessWidget {
  const StepGlyph(this.icon, {super.key, this.color = C.signal, this.size = 170});
  final IconData icon;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => PulseRings(size: size, color: color, child: Icon(icon, size: size * 0.2, color: color, shadows: [Shadow(color: color, blurRadius: 18)]));
}

/// A destructive action, as its own screen: explain it, then press and hold.
/// Runs [action]; on success shows [done] (or pops to the root when [toRoot]).
class ConfirmScreen extends StatefulWidget {
  const ConfirmScreen({
    super.key,
    required this.label,
    required this.title,
    required this.body,
    required this.holdLabel,
    required this.action,
    this.icon = PhosphorIconsLight.warning,
    this.color = C.deny,
    this.done,
    this.toRoot = false,
  });
  final String label;
  final String title;
  final String body;
  final String holdLabel;
  final Future<void> Function() action;
  final IconData icon;
  final Color color;
  final ResultScreen? done;
  final bool toRoot;

  @override
  State<ConfirmScreen> createState() => _ConfirmScreenState();
}

class _ConfirmScreenState extends State<ConfirmScreen> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    final nav = Navigator.of(context);
    try {
      if (widget.toRoot) nav.popUntil((r) => r.isFirst);
      await widget.action();
      if (!mounted || widget.toRoot) return;
      if (widget.done != null) {
        swap(context, widget.done!);
      } else {
        nav.pop(true);
      }
    } catch (e) {
      if (mounted) {
        showError(context, e);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Backdrop(
          intensity: 0.6,
          child: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(children: [
                  IconButton(onPressed: _busy ? null : () => Navigator.pop(context, false), icon: const Icon(PhosphorIconsLight.x, color: C.muted)),
                ]),
              ),
              Expanded(
                child: StepBody(
                  visual: StepGlyph(widget.icon, color: widget.color, size: 150),
                  label: widget.label,
                  labelColor: widget.color,
                  title: widget.title,
                  body: widget.body,
                  actions: [
                    HoldButton(label: widget.holdLabel, color: widget.color, busy: _busy, onConfirmed: _run),
                    const SizedBox(height: 6),
                    FxTextButton('Cancel', onPressed: _busy ? null : () => Navigator.pop(context, false)),
                  ],
                ),
              ),
            ]),
          ),
        ),
      );
}

/// The outcome of something that just happened: a burst, a decoded headline, and on.
class ResultScreen extends StatelessWidget {
  const ResultScreen({super.key, required this.label, required this.title, this.body, this.icon = PhosphorIconsLight.check, this.color = C.approve, this.detail, this.button = 'Done', this.onDone});
  final String label;
  final String title;
  final String? body;
  final IconData icon;
  final Color color;
  final String? detail;
  final String button;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Backdrop(
          intensity: 0.7,
          child: SafeArea(
            child: StepBody(
              visual: Burst(color: color, child: Icon(icon, size: 54, color: color, shadows: [Shadow(color: color, blurRadius: 24)])),
              label: label,
              labelColor: color,
              title: title,
              body: body,
              extra: detail == null ? null : Text(detail!, style: monoStyle(size: 10.5, color: C.muted.withValues(alpha: 0.8), spacing: 0.6)),
              actions: [FxButton(label: button, onPressed: onDone ?? () => Navigator.pop(context))],
            ),
          ),
        ),
      );
}

/// The top of a tab: a decoding title and a mono caption.
class TabHeader extends StatelessWidget {
  const TabHeader(this.title, {super.key, this.caption, this.trailing});
  final String title;
  final String? caption;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (caption != null) ...[Reveal(child: Label(caption!)), const SizedBox(height: 6)],
              Text(title, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w600, letterSpacing: -0.9, color: C.text)),
            ]),
          ),
          ?trailing,
        ]),
      );
}
