// Motion: everything moves the same way. Screens arrive out of a blur with a scan
// line, text decodes into place, content cascades in, and the background drifts.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'icons.dart';

const fxFast = Duration(milliseconds: 260);
const fxMedium = Duration(milliseconds: 520);
const fxCurve = Curves.easeOutCubic;

// ---------------------------------------------------------------------------
// Page transitions: fade + rise + de-blur, with a scan line sweeping down.
// ---------------------------------------------------------------------------

class FxPageTransitions extends PageTransitionsBuilder {
  const FxPageTransitions();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 560);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 380);

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final inA = CurvedAnimation(parent: animation, curve: fxCurve, reverseCurve: Curves.easeInCubic);
    final outA = CurvedAnimation(parent: secondaryAnimation, curve: fxCurve, reverseCurve: Curves.easeInCubic);
    return AnimatedBuilder(
      animation: Listenable.merge([inA, outA]),
      child: child,
      builder: (context, child) {
        // One motion per thing: the incoming screen only fades (its content
        // cascades in by itself, see Reveal); the outgoing one blurs and recedes.
        final t = inA.value;
        final o = outA.value;
        final blur = o * 8;
        Widget w = Opacity(
          opacity: (t * (1 - o * 0.7)).clamp(0.0, 1.0),
          child: o > 0 ? Transform.scale(scale: 1 - 0.04 * o, child: child) : child,
        );
        if (blur > 0.3) w = ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: w);
        final scanning = animation.status == AnimationStatus.forward && t < 0.98;
        return Stack(fit: StackFit.passthrough, children: [
          w,
          if (scanning) Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _ScanPainter(t)))),
        ]);
      },
    );
  }
}

class _ScanPainter extends CustomPainter {
  _ScanPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * t;
    final a = math.sin(math.pi * t);
    final glow = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [C.signal.withValues(alpha: 0), C.signal.withValues(alpha: 0.10 * a), C.signal.withValues(alpha: 0)],
      ).createShader(Rect.fromLTWH(0, y - 80, size.width, 100));
    canvas.drawRect(Rect.fromLTWH(0, y - 80, size.width, 100), glow);
    canvas.drawLine(Offset(0, y), Offset(size.width, y), Paint()..color = C.signal.withValues(alpha: 0.55 * a)..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(_ScanPainter old) => old.t != t;
}

/// Pushes [screen] with the app's transition.
Future<T?> go<T>(BuildContext context, Widget screen) => Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => screen));

/// Replaces the current screen with [screen].
Future<T?> swap<T>(BuildContext context, Widget screen) =>
    Navigator.of(context).pushReplacement<T, void>(MaterialPageRoute(builder: (_) => screen));

// ---------------------------------------------------------------------------
// Reveal: fade + rise + de-blur, staggered by [index].
// ---------------------------------------------------------------------------

class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child, this.index = 0, this.delay = Duration.zero, this.distance = 10});
  final Widget child;
  final int index;
  final Duration delay;
  final double distance;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final _a = CurvedAnimation(parent: _c, curve: fxCurve);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final wait = widget.delay + Duration(milliseconds: 45 * math.min(widget.index, 8));
    _timer = Timer(wait, () => mounted ? _c.forward() : null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _a,
        child: widget.child,
        builder: (context, child) {
          final t = _a.value;
          if (t >= 1) return child!;
          return Opacity(opacity: t, child: Transform.translate(offset: Offset(0, (1 - t) * widget.distance), child: child));
        },
      );
}

/// Wraps each widget in a [Reveal], staggered in order.
/// A child with a key keeps its Reveal across rebuilds, so list updates don't replay.
List<Widget> cascade(List<Widget> children, {int from = 0}) => [for (var i = 0; i < children.length; i++) Reveal(key: children[i].key, index: from + i, child: children[i])];

// ---------------------------------------------------------------------------
// DecodeText: characters scramble in signal colour, then settle left to right.
// ---------------------------------------------------------------------------

class DecodeText extends StatefulWidget {
  const DecodeText(this.text, {super.key, this.style, this.delay = Duration.zero, this.duration, this.textAlign, this.maxLines});
  final String text;
  final TextStyle? style;
  final Duration delay;
  final Duration? duration;
  final TextAlign? textAlign;
  final int? maxLines;

  @override
  State<DecodeText> createState() => _DecodeTextState();
}

class _DecodeTextState extends State<DecodeText> with SingleTickerProviderStateMixin {
  static const _glyphs = 'ABCDEFGHJKLMNPQRSTUVWXYZ0123456789/<>_#%&*+=';
  late final AnimationController _c = AnimationController(vsync: this);
  final _rand = math.Random();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(DecodeText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _start();
  }

  void _start() {
    _timer?.cancel();
    _c.value = 0;
    _c.duration = widget.duration ?? Duration(milliseconds: (380 + widget.text.length * 18).clamp(420, 1100));
    _timer = Timer(widget.delay, () => mounted ? _c.forward() : null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final chars = widget.text.characters.toList();
        if (_c.value >= 1) return Text(widget.text, style: style, textAlign: widget.textAlign, maxLines: widget.maxLines, overflow: widget.maxLines == null ? null : TextOverflow.ellipsis);
        // The text always holds the real characters (the band and the rest kept
        // invisible), so line breaks are final from the first frame. The scramble is
        // painted on top, one random glyph inside each band character's own box.
        const trail = 6;
        final head = _c.value * (chars.length + trail);
        final done = StringBuffer(), band = StringBuffer(), hidden = StringBuffer();
        for (var i = 0; i < chars.length; i++) {
          (i < head - trail ? done : (i < head ? band : hidden)).write(chars[i]);
        }
        const clear = TextStyle(color: Colors.transparent);
        final span = TextSpan(style: style, children: [
          TextSpan(text: done.toString()),
          TextSpan(text: band.toString(), style: clear),
          TextSpan(text: hidden.toString(), style: clear),
        ]);
        final bandChars = band.toString().characters.toList();
        return CustomPaint(
          foregroundPainter: _ScramblePainter(
            span: span,
            style: style,
            from: done.length,
            band: bandChars,
            glyphs: [for (final ch in bandChars) ch.trim().isEmpty ? ch : _glyphs[_rand.nextInt(_glyphs.length)]],
            textAlign: widget.textAlign ?? TextAlign.start,
            maxLines: widget.maxLines,
            textScaler: MediaQuery.textScalerOf(context),
            direction: Directionality.of(context),
          ),
          child: Text.rich(span, textAlign: widget.textAlign, maxLines: widget.maxLines),
        );
      },
    );
  }
}

/// Paints a random glyph over each scrambling character, inside that character's box.
class _ScramblePainter extends CustomPainter {
  _ScramblePainter({
    required this.span,
    required this.style,
    required this.from,
    required this.band,
    required this.glyphs,
    required this.textAlign,
    required this.maxLines,
    required this.textScaler,
    required this.direction,
  });
  final TextSpan span;
  final TextStyle style;
  final int from; // UTF-16 offset where the band starts
  final List<String> band;
  final List<String> glyphs;
  final TextAlign textAlign;
  final int? maxLines;
  final TextScaler textScaler;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    if (band.isEmpty) return;
    final layout = TextPainter(text: span, textAlign: textAlign, textDirection: direction, maxLines: maxLines, textScaler: textScaler)..layout(maxWidth: size.width);
    var offset = from;
    for (var i = 0; i < band.length; i++) {
      final ch = band[i];
      final end = offset + ch.length;
      if (ch.trim().isNotEmpty) {
        final boxes = layout.getBoxesForSelection(TextSelection(baseOffset: offset, extentOffset: end));
        if (boxes.isNotEmpty) {
          final box = boxes.first.toRect();
          final glyph = TextPainter(
            text: TextSpan(text: glyphs[i], style: style.copyWith(color: C.signal)),
            textDirection: direction,
            textScaler: textScaler,
          )..layout();
          final squeeze = glyph.width > box.width && glyph.width > 0 ? box.width / glyph.width : 1.0;
          canvas.save();
          canvas.translate(box.left + (box.width - glyph.width * squeeze) / 2, box.top);
          canvas.scale(squeeze, 1);
          glyph.paint(canvas, Offset.zero);
          canvas.restore();
        }
      }
      offset = end;
    }
  }

  @override
  bool shouldRepaint(_ScramblePainter old) => true;
}

// ---------------------------------------------------------------------------
// Backdrop: a slowly drifting dot grid with a wandering glow.
// ---------------------------------------------------------------------------

class Backdrop extends StatefulWidget {
  const Backdrop({super.key, required this.child, this.intensity = 1});
  final Widget child;
  final double intensity;

  @override
  State<Backdrop> createState() => _BackdropState();
}

class _BackdropState extends State<Backdrop> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 24))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        RepaintBoundary(child: CustomPaint(painter: _BackdropPainter(_c, widget.intensity))),
        widget.child,
      ]);
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.anim, this.intensity) : super(repaint: anim);
  final Animation<double> anim;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value * 2 * math.pi;
    // wandering glow
    final center = Offset(size.width * (0.5 + 0.32 * math.sin(t)), size.height * (0.32 + 0.18 * math.cos(t * 0.7)));
    final r = size.width * 0.9;
    canvas.drawCircle(
      center,
      r,
      Paint()..shader = RadialGradient(colors: [C.signal.withValues(alpha: 0.05 * intensity), C.signal.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: center, radius: r)),
    );
    // drifting dot grid, brighter near the glow
    const gap = 26.0;
    final drift = (anim.value * gap * 4) % gap;
    final dot = Paint();
    for (var y = -gap + drift; y < size.height + gap; y += gap) {
      for (var x = gap / 2; x < size.width; x += gap) {
        final d = (Offset(x, y) - center).distance / r;
        final a = (0.035 + 0.07 * (1 - d).clamp(0.0, 1.0)) * intensity;
        dot.color = C.signal.withValues(alpha: a);
        canvas.drawCircle(Offset(x, y), 0.9, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => false;
}

// ---------------------------------------------------------------------------
// PulseRings: rings expanding from a centre; the "working / listening" signal.
// ---------------------------------------------------------------------------

class PulseRings extends StatefulWidget {
  const PulseRings({super.key, this.size = 180, this.color = C.signal, this.child, this.rings = 3, this.period = const Duration(milliseconds: 2400)});
  final double size;
  final Color color;
  final Widget? child;
  final int rings;
  final Duration period;

  @override
  State<PulseRings> createState() => _PulseRingsState();
}

class _PulseRingsState extends State<PulseRings> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: widget.period)..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: widget.size,
        // Repaints every frame forever: keep that to its own layer.
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _RingsPainter(_c, widget.color, widget.rings),
            child: Center(child: widget.child),
          ),
        ),
      );
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.anim, this.color, this.rings) : super(repaint: anim);
  final Animation<double> anim;
  final Color color;
  final int rings;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final maxR = size.shortestSide / 2;
    for (var k = 0; k < rings; k++) {
      final p = (anim.value + k / rings) % 1;
      final r = maxR * (0.28 + 0.72 * Curves.easeOut.transform(p));
      canvas.drawCircle(c, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = color.withValues(alpha: 0.55 * (1 - p)));
    }
    // core glow
    canvas.drawCircle(c, maxR * 0.3, Paint()..shader = RadialGradient(colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: maxR * 0.3)));
    canvas.drawCircle(c, maxR * 0.26, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = color.withValues(alpha: 0.9));
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.color != color;
}

/// A one-shot burst: rings fly out once; for results.
class Burst extends StatefulWidget {
  const Burst({super.key, required this.color, required this.child, this.size = 220});
  final Color color;
  final Widget child;
  final double size;

  @override
  State<Burst> createState() => _BurstState();
}

class _BurstState extends State<Burst> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final pop = Curves.elasticOut.transform((_c.value * 1.6).clamp(0.0, 1.0));
            return CustomPaint(
              painter: _BurstPainter(_c.value, widget.color),
              child: Center(child: Transform.scale(scale: 0.4 + 0.6 * pop, child: Opacity(opacity: (_c.value * 4).clamp(0.0, 1.0), child: widget.child))),
            );
          },
        ),
      );
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final maxR = size.shortestSide / 2;
    for (var k = 0; k < 3; k++) {
      final p = ((t - k * 0.12) / 0.8).clamp(0.0, 1.0);
      if (p <= 0 || p >= 1) continue;
      canvas.drawCircle(c, maxR * (0.3 + 0.7 * Curves.easeOutCubic.transform(p)), Paint()..style = PaintingStyle.stroke..strokeWidth = 2 * (1 - p) + 0.5..color = color.withValues(alpha: 0.7 * (1 - p)));
    }
    // ticks around the ring, like a seal
    final settle = Curves.easeOutCubic.transform((t * 1.4).clamp(0.0, 1.0));
    final tick = Paint()..color = color.withValues(alpha: 0.5 * settle)..strokeWidth = 1.2;
    for (var i = 0; i < 48; i++) {
      final a = i / 48 * 2 * math.pi + (1 - settle) * 0.6;
      final r1 = maxR * 0.4, r2 = maxR * (i % 4 == 0 ? 0.46 : 0.43);
      canvas.drawLine(c + Offset(math.cos(a), math.sin(a)) * r1, c + Offset(math.cos(a), math.sin(a)) * r2, tick);
    }
    canvas.drawCircle(c, maxR * 0.34, Paint()..shader = RadialGradient(colors: [color.withValues(alpha: 0.25 * settle), color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: maxR * 0.34)));
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t;
}

// ---------------------------------------------------------------------------
// Loader: a rotating arc on a faint ring.
// ---------------------------------------------------------------------------

class Loader extends StatefulWidget {
  const Loader({super.key, this.size = 22, this.color = C.signal});
  final double size;
  final Color color;

  @override
  State<Loader> createState() => _LoaderState();
}

class _LoaderState extends State<Loader> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(dimension: widget.size, child: RepaintBoundary(child: CustomPaint(painter: _ArcPainter(_c, widget.color))));
}

class _ArcPainter extends CustomPainter {
  _ArcPainter(this.anim, this.color) : super(repaint: anim);
  final Animation<double> anim;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final stroke = size.width / 11;
    final r = rect.deflate(stroke);
    canvas.drawArc(r, 0, 2 * math.pi, false, Paint()..style = PaintingStyle.stroke..strokeWidth = stroke..color = color.withValues(alpha: 0.15));
    final sweep = 0.6 + 0.9 * (0.5 + 0.5 * math.sin(anim.value * 2 * math.pi));
    canvas.drawArc(r, anim.value * 2 * math.pi, sweep, false, Paint()..style = PaintingStyle.stroke..strokeWidth = stroke..strokeCap = StrokeCap.round..color = color);
  }

  @override
  bool shouldRepaint(_ArcPainter old) => false;
}

/// A full-screen "working" state.
class FxSplash extends StatelessWidget {
  const FxSplash({super.key, this.label = 'countersign'});
  final String label;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Backdrop(
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const PulseRings(size: 140),
              const SizedBox(height: 18),
              DecodeText(label.toUpperCase(), style: monoStyle(size: 11, color: C.signal, spacing: 3)),
            ]),
          ),
        ),
      );
}

// ---------------------------------------------------------------------------
// Buttons
// ---------------------------------------------------------------------------

enum FxTone { signal, danger, ghost, light }

/// The primary action: a pill with a light sweep, a press squash and a busy state.
class FxButton extends StatefulWidget {
  const FxButton({super.key, required this.label, this.onPressed, this.icon, this.busy = false, this.tone = FxTone.signal, this.glow = true});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;
  final FxTone tone;
  final bool glow;

  @override
  State<FxButton> createState() => _FxButtonState();
}

class _FxButtonState extends State<FxButton> with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  Timer? _sweepTimer;

  @override
  void initState() {
    super.initState();
    _sweepTimer = Timer(const Duration(milliseconds: 500), () => mounted ? _sweep.forward() : null);
  }
  bool _down = false;

  @override
  void dispose() {
    _sweepTimer?.cancel();
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.busy;
    final (bg, fg, border) = switch (widget.tone) {
      FxTone.signal => (C.signal, C.bg, C.signal),
      FxTone.danger => (C.deny, C.bg, C.deny),
      FxTone.light => (C.text, C.bg, C.text),
      FxTone.ghost => (Colors.transparent, C.text, C.line),
    };
    final solid = widget.tone != FxTone.ghost;
    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: () => setState(() => _down = false),
      onTapUp: enabled
          ? (_) {
              setState(() => _down = false);
              HapticFeedback.lightImpact();
              widget.onPressed!();
            }
          : null,
      child: AnimatedScale(
        scale: _down ? 0.97 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedOpacity(
          opacity: enabled || widget.busy ? 1 : 0.4,
          duration: fxFast,
          child: Container(
            height: 58,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border, width: solid ? 0 : 0.8),
              boxShadow: solid && widget.glow && enabled ? [BoxShadow(color: bg.withValues(alpha: 0.28), blurRadius: 26)] : null,
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(fit: StackFit.expand, children: [
              if (solid && enabled && !_sweep.isCompleted)
                AnimatedBuilder(
                  animation: _sweep,
                  builder: (context, _) => FractionalTranslation(
                    translation: Offset(-1.2 + 2.6 * Curves.easeInOut.transform(_sweep.value), 0),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.35), Colors.white.withValues(alpha: 0)]),
                      ),
                    ),
                  ),
                ),
              Center(
                child: AnimatedSwitcher(
                  duration: fxFast,
                  child: widget.busy
                      ? Loader(key: const ValueKey('busy'), size: 22, color: fg)
                      : Row(key: const ValueKey('label'), mainAxisSize: MainAxisSize.min, children: [
                          if (widget.icon != null) ...[Icon(widget.icon, color: fg, size: 20), const SizedBox(width: 10)],
                          Text(widget.label, style: TextStyle(color: fg, fontSize: 16.5, fontWeight: FontWeight.w600, letterSpacing: 0.2)),
                        ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A quiet text action under the main button.
class FxTextButton extends StatelessWidget {
  const FxTextButton(this.label, {super.key, this.onPressed, this.color = C.muted});
  final String label;
  final VoidCallback? onPressed;
  final Color color;
  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(foregroundColor: color, minimumSize: const Size.fromHeight(44)),
        child: Text(label.toUpperCase(), style: monoStyle(size: 11, color: color, spacing: 2)),
      );
}

/// Press and hold to confirm something that can't be undone. Fills, ticks, fires.
class HoldButton extends StatefulWidget {
  const HoldButton({super.key, required this.label, required this.onConfirmed, this.color = C.deny, this.busy = false, this.hold = const Duration(milliseconds: 1300)});
  final String label;
  final VoidCallback onConfirmed;
  final Color color;
  final bool busy;
  final Duration hold;

  @override
  State<HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<HoldButton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: widget.hold, reverseDuration: const Duration(milliseconds: 300));
  int _ticks = 0;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      final step = (_c.value * 4).floor();
      if (_c.status == AnimationStatus.forward && step > _ticks && step < 4) {
        _ticks = step;
        HapticFeedback.selectionClick();
      }
    });
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        HapticFeedback.heavyImpact();
        widget.onConfirmed();
      }
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _start() {
    if (widget.busy) return;
    _ticks = 0;
    _c.forward();
  }

  void _stop() {
    if (_c.status != AnimationStatus.completed) _c.reverse();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTapDown: (_) => _start(),
        onTapUp: (_) => _stop(),
        onTapCancel: _stop,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => Container(
            height: 58,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: widget.color.withValues(alpha: 0.5 + 0.5 * _c.value), width: 1),
              boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.35 * _c.value), blurRadius: 30)],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(fit: StackFit.expand, children: [
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: widget.busy ? 1 : _c.value,
                child: Container(color: widget.color.withValues(alpha: 0.9)),
              ),
              Center(
                child: widget.busy
                    ? const Loader(color: C.bg)
                    : Text(
                        _c.value > 0 ? 'KEEP HOLDING' : widget.label.toUpperCase(),
                        style: monoStyle(size: 12, color: Color.lerp(widget.color, C.bg, _c.value)!, spacing: 2.4, weight: FontWeight.w600),
                      ),
              ),
            ]),
          ),
        ),
      );
}

/// Slide to sign: drag the knob to the end of the track. Lets go early and it
/// springs back. Reaching the end fires [onConfirmed] (which then asks Face ID).
class SlideToConfirm extends StatefulWidget {
  const SlideToConfirm({super.key, required this.label, required this.onConfirmed, this.busy = false, this.enabled = true, this.color = C.signal, this.icon = Ph.arrowRight});
  final String label;
  final VoidCallback onConfirmed;
  final bool busy;
  final bool enabled;
  final Color color;
  final IconData icon;

  @override
  State<SlideToConfirm> createState() => _SlideToConfirmState();
}

class _SlideToConfirmState extends State<SlideToConfirm> with SingleTickerProviderStateMixin {
  static const _h = 62.0;
  late final _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));
  double _x = 0; // 0..1
  double _from = 0;
  bool _fired = false;

  @override
  void initState() {
    super.initState();
    _back.addListener(() => setState(() => _x = _from * (1 - Curves.easeOutBack.transform(_back.value))));
  }

  @override
  void didUpdateWidget(SlideToConfirm old) {
    super.didUpdateWidget(old);
    // Face ID cancelled or failed: slide back so it can be tried again.
    if (old.busy && !widget.busy && _fired) {
      _fired = false;
      _springBack();
    }
  }

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _springBack() {
    _from = _x;
    _back.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final travel = box.maxWidth - _h;
        final active = widget.enabled && !widget.busy && !_fired;
        return GestureDetector(
          onHorizontalDragUpdate: active
              ? (d) {
                  final before = _x;
                  setState(() => _x = (_x + d.delta.dx / travel).clamp(0.0, 1.0));
                  if ((before * 5).floor() != (_x * 5).floor()) HapticFeedback.selectionClick();
                }
              : null,
          onHorizontalDragEnd: active
              ? (_) {
                  if (_x > 0.92) {
                    setState(() {
                      _x = 1;
                      _fired = true;
                    });
                    HapticFeedback.heavyImpact();
                    widget.onConfirmed();
                  } else {
                    _springBack();
                  }
                }
              : null,
          child: Container(
            height: _h,
            decoration: BoxDecoration(
              color: C.surface,
              borderRadius: BorderRadius.circular(_h / 2),
              border: Border.all(color: widget.color.withValues(alpha: 0.35 + 0.5 * _x), width: 1),
              boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.12 + 0.25 * _x), blurRadius: 22)],
            ),
            child: Stack(children: [
              // the trail fills behind the knob
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: _h + travel * _x,
                child: Container(decoration: BoxDecoration(color: widget.color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(_h / 2))),
              ),
              Center(
                child: Opacity(
                  opacity: (1 - _x * 1.6).clamp(0.0, 1.0),
                  child: Padding(
                    padding: const EdgeInsets.only(left: _h * 0.6),
                    child: Text(widget.label.toUpperCase(), style: monoStyle(size: 12, color: widget.color, spacing: 2.4, weight: FontWeight.w600)),
                  ),
                ),
              ),
              Positioned(
                left: travel * _x,
                top: 0,
                bottom: 0,
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Container(
                    width: _h - 10,
                    decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle, boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.6), blurRadius: 16)]),
                    child: Center(
                      child: widget.busy
                          ? const Loader(size: 20, color: C.bg)
                          : Icon(_x >= 1 ? Ph.scanSmiley : widget.icon, color: C.bg, size: 24),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        );
      });
}

// ---------------------------------------------------------------------------
// Steps: segmented progress, and a switcher that morphs between steps.
// ---------------------------------------------------------------------------

class StepBar extends StatelessWidget {
  const StepBar({super.key, required this.step, required this.total, this.onBack, this.trailing});
  final int step; // 0-based
  final int total;
  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 48,
        child: Row(children: [
          SizedBox(
            width: 40,
            child: AnimatedOpacity(
              opacity: onBack == null ? 0 : 1,
              duration: fxFast,
              child: IconButton(onPressed: onBack, icon: const Icon(Ph.caretLeft, size: 18, color: C.muted), padding: EdgeInsets.zero),
            ),
          ),
          Expanded(
            child: Row(children: [
              for (var i = 0; i < total; i++)
                Expanded(
                  child: AnimatedContainer(
                    duration: fxMedium,
                    curve: fxCurve,
                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                    height: i == step ? 3 : 2,
                    decoration: BoxDecoration(
                      color: i <= step ? C.signal : C.line,
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: i == step ? [BoxShadow(color: C.signal.withValues(alpha: 0.7), blurRadius: 8)] : null,
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(width: 12),
          AnimatedSwitcher(
            duration: fxFast,
            child: Text('${(step + 1).toString().padLeft(2, '0')} / ${total.toString().padLeft(2, '0')}', key: ValueKey(step), style: monoStyle(size: 10, spacing: 1.6)),
          ),
          ?trailing,
        ]),
      );
}

/// Morphs between children keyed by step: out with blur and shrink, in with de-blur and rise.
class StepSwitcher extends StatelessWidget {
  const StepSwitcher({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 560),
        reverseDuration: const Duration(milliseconds: 320),
        switchInCurve: fxCurve,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
        transitionBuilder: (child, animation) => AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) {
            final t = animation.value;
            // Incoming: a plain fade, its content cascades in by itself. Outgoing: blur and recede.
            if (animation.status != AnimationStatus.reverse) return Opacity(opacity: t, child: child);
            final blur = (1 - t) * 10;
            return Opacity(
              opacity: t,
              child: Transform.scale(
                scale: 0.96 + 0.04 * t,
                child: blur > 0.3 ? ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: child) : child,
              ),
            );
          },
        ),
        child: child,
      );
}

// ---------------------------------------------------------------------------
// Toast: a status strip that drops in from the top. Not a sheet, not a dialog.
// ---------------------------------------------------------------------------

OverlayEntry? _toast;

void fxToast(BuildContext context, String message, {Color color = C.signal}) {
  _toast?.remove();
  final overlay = Overlay.of(context, rootOverlay: true);
  late final OverlayEntry entry;
  entry = OverlayEntry(builder: (_) => _ToastStrip(message: message, color: color, onDone: () {
        if (_toast == entry) _toast = null;
        entry.remove();
      }));
  _toast = entry;
  overlay.insert(entry);
}

class _ToastStrip extends StatefulWidget {
  const _ToastStrip({required this.message, required this.color, required this.onDone});
  final String message;
  final Color color;
  final VoidCallback onDone;
  @override
  State<_ToastStrip> createState() => _ToastStripState();
}

class _ToastStripState extends State<_ToastStrip> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), reverseDuration: const Duration(milliseconds: 260));
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _c.forward();
    _timer = Timer(Duration(milliseconds: 1800 + widget.message.length * 30), _close);
  }

  Future<void> _close() async {
    if (!mounted) return;
    await _c.reverse();
    widget.onDone();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: SafeArea(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, child) {
              final t = CurvedAnimation(parent: _c, curve: fxCurve).value;
              return Opacity(opacity: t, child: Transform.translate(offset: Offset(0, (t - 1) * 30), child: child));
            },
            child: GestureDetector(
              onTap: _close,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      color: C.raised.withValues(alpha: 0.96),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: widget.color.withValues(alpha: 0.45), width: 0.8),
                      boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.18), blurRadius: 24)],
                    ),
                    child: Row(children: [
                      SignalDot(color: widget.color, pulse: true, size: 6),
                      const SizedBox(width: 12),
                      Expanded(child: Text(widget.message, style: const TextStyle(color: C.text, fontSize: 14, height: 1.35))),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
