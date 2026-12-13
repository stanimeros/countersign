// Small shared UI bits.

import 'package:material_ui/material_ui.dart';

import 'errors.dart';
import 'theme.dart';

String ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  if (d.inDays < 7) return '${d.inDays} d ago';
  return dateLabel(t);
}

String until(DateTime t) {
  final d = t.difference(DateTime.now());
  if (d.isNegative) return 'expired';
  if (d.inMinutes < 1) return 'expires in under a minute';
  if (d.inMinutes < 60) return 'expires in ${d.inMinutes} min';
  if (d.inHours < 48) return 'expires in ${d.inHours} h';
  return 'expires in ${d.inDays} days';
}

String dateLabel(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      'pending' => ('awaiting', C.signal),
      'approved' => ('signed', C.approve),
      'denied' => ('declined', C.deny),
      _ => ('expired', C.muted),
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SignalDot(color: color, pulse: status == 'pending', size: 6),
      const SizedBox(width: 7),
      Text(label.toUpperCase(), style: monoStyle(size: 10, color: color, spacing: 1.6)),
    ]);
  }
}

void toast(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));

/// Shows [error] in plain words; says nothing when the user simply cancelled.
void showError(BuildContext context, Object error) {
  final message = friendlyError(error);
  if (message != null && context.mounted) toast(context, message);
}

Future<bool> confirm(BuildContext context, {required String title, required String body, required String action, bool destructive = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            style: destructive ? TextButton.styleFrom(foregroundColor: Theme.of(c).colorScheme.error) : null,
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
