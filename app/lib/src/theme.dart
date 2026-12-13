// The look: a quiet console from 2050. Near-black, one ice-cyan signal colour, hairlines
// instead of shadows, monospace for anything a machine wrote (ids, hashes, times).

import 'package:material_ui/material_ui.dart';

import 'motion.dart';

abstract final class C {
  static const bg = Color(0xFF05070A);
  static const surface = Color(0xFF0B0E13);
  static const raised = Color(0xFF11151C);
  static const line = Color(0xFF1B212B);
  static const text = Color(0xFFE6EBF2);
  static const muted = Color(0xFF6E7887);
  static const signal = Color(0xFF7DF3FF); // the one accent
  static const approve = Color(0xFF6CFFB8);
  static const deny = Color(0xFFFF6B7A);
}

const mono = 'Menlo';

TextStyle monoStyle({double size = 11, Color color = C.muted, double spacing = 1.2, FontWeight weight = FontWeight.w500}) =>
    TextStyle(fontFamily: mono, fontSize: size, color: color, letterSpacing: spacing, fontWeight: weight);

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    surface: C.bg,
    onSurface: C.text,
    onSurfaceVariant: C.muted,
    surfaceContainerHighest: C.raised,
    surfaceContainer: C.surface,
    primary: C.signal,
    onPrimary: C.bg,
    primaryContainer: Color(0xFF0E2A30),
    onPrimaryContainer: C.signal,
    secondary: C.signal,
    error: C.deny,
    errorContainer: Color(0xFF2A0F14),
    onErrorContainer: C.deny,
    outline: C.muted,
    outlineVariant: C.line,
  );
  final border = OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: C.line));
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: C.bg,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.white.withValues(alpha: 0.03),
    dividerColor: C.line,
    appBarTheme: const AppBarTheme(
      backgroundColor: C.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 28, fontWeight: FontWeight.w600, color: C.text, letterSpacing: -0.6),
    ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(fontSize: 40, fontWeight: FontWeight.w600, letterSpacing: -1.4, color: C.text),
      headlineSmall: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, letterSpacing: -0.6, height: 1.2, color: C.text),
      bodyMedium: TextStyle(fontSize: 15, height: 1.45, color: C.text),
      bodySmall: TextStyle(fontSize: 13, color: C.muted),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: C.signal)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.surface,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: const BorderSide(color: C.signal)),
      labelStyle: monoStyle(size: 12),
      floatingLabelStyle: monoStyle(size: 12, color: C.signal),
      counterStyle: monoStyle(size: 10),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.iOS: FxPageTransitions(),
      TargetPlatform.android: FxPageTransitions(),
      TargetPlatform.macOS: FxPageTransitions(),
    }),
  );
}

/// A panel: surface fill, hairline border, no shadow.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.borderColor = C.line, this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final Color borderColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: borderColor, width: 0.8)),
      child: child,
    );
    return onTap == null ? box : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: box);
  }
}

/// An uppercase monospace label, e.g. `// WAITING`.
class Label extends StatelessWidget {
  const Label(this.text, {super.key, this.color = C.muted});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(), style: monoStyle(size: 10.5, color: color, spacing: 1.8));
}

/// A small glowing dot; it breathes while [pulse] is on.
class SignalDot extends StatefulWidget {
  const SignalDot({super.key, this.color = C.signal, this.pulse = false, this.size = 7});
  final Color color;
  final bool pulse;
  final double size;
  @override
  State<SignalDot> createState() => _SignalDotState();
}

class _SignalDotState extends State<SignalDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void initState() {
    super.initState();
    if (widget.pulse) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(SignalDot old) {
    super.didUpdateWidget(old);
    // A request that stops being pending keeps its dot; without this the ticker runs forever.
    if (widget.pulse && !_c.isAnimating) _c.repeat(reverse: true);
    if (!widget.pulse && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final glow = widget.pulse ? 0.35 + 0.65 * _c.value : 0.5;
            return Container(
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                color: widget.color,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.6 * glow), blurRadius: 10 * glow, spreadRadius: 1.5 * glow)],
              ),
            );
          },
        ),
      );
}
