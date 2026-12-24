import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/neumorphic_theme.dart';
import 'motion_level.dart';

/// Fades and slides its child in once, staggered by [index].
///
/// Only content present when a page first appears animates. Items that a
/// list builds later, as they scroll into view, show at once: an entrance
/// animation per item while scrolling looked busy and stacked up dozens of
/// translucent layers per frame.
class FadeSlideIn extends StatefulWidget {
  final Widget child;
  final int index;
  final double offsetY;

  const FadeSlideIn({
    super.key,
    required this.child,
    this.index = 0,
    this.offsetY = 18,
  });

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> {
  late final bool _animate = _atRest();

  bool _atRest() {
    // Any enclosing scrollable (a horizontal shelf inside the page, then
    // the page itself) that has moved means this item was scrolled in.
    for (final axis in Axis.values) {
      final pos = Scrollable.maybeOf(context, axis: axis)?.position;
      if (pos != null && pos.hasPixels && pos.pixels.abs() > 1) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    final motion = MotionLevel.of(context);
    if (!_animate || motion == MotionLevel.off) return child;
    final index = widget.index;
    final offsetY = motion == MotionLevel.full ? widget.offsetY : 0.0;
    final delay = math.min(index, 10) * 45;
    final total = 420 + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: NeuTheme.animCurve),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * offsetY),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;

  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.96,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (mounted && _down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _set(false);
              HapticFeedback.mediumImpact();
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _down && MotionLevel.of(context) == MotionLevel.full ? widget.pressedScale : 1,
        duration: NeuTheme.animFast,
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

class EqualizerBars extends StatefulWidget {
  final bool playing;
  final double size;
  final Color? color;

  const EqualizerBars({super.key, this.playing = true, this.size = 16, this.color});

  @override
  State<EqualizerBars> createState() => _EqualizerBarsState();
}

class _EqualizerBarsState extends State<EqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.playing) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant EqualizerBars old) {
    super.didUpdateWidget(old);
    if (widget.playing && !_c.isAnimating) _c.repeat();
    if (!widget.playing && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? NeuTheme.accentColor(context);
    // Painted straight from the controller (no rebuild per frame) behind a
    // repaint boundary, so the bars never repaint the row around them.
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _EqualizerPainter(_c, color, widget.playing),
      ),
    );
  }
}

class _EqualizerPainter extends CustomPainter {
  final Animation<double> t;
  final Color color;
  final bool playing;
  _EqualizerPainter(this.t, this.color, this.playing) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final w = size.width / 4.5;
    final gap = (size.width - 3 * w) / 2;
    for (var i = 0; i < 3; i++) {
      final phase = t.value * 2 * math.pi + i * 2.1;
      final h = playing
          ? 0.3 + 0.7 * (0.5 + 0.5 * math.sin(phase * (1 + i * 0.35)))
          : 0.3;
      final x = i * (w + gap);
      canvas.drawRRect(
        RRect.fromLTRBR(x, size.height * (1 - h), x + w, size.height,
            const Radius.circular(2)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_EqualizerPainter old) =>
      old.color != color || old.playing != playing || old.t != t;
}

class Breathing extends StatefulWidget {
  final Widget child;
  final bool active;
  const Breathing({super.key, required this.child, this.active = true});

  @override
  State<Breathing> createState() => _BreathingState();
}

class _BreathingState extends State<Breathing> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );
  late final Animation<double> _scale = Tween(begin: 1.0, end: 1.025)
      .animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut));

  @override
  void initState() {
    super.initState();
    if (widget.active) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant Breathing old) {
    super.didUpdateWidget(old);
    if (widget.active && !_c.isAnimating) _c.repeat(reverse: true);
    if (!widget.active && _c.isAnimating) _c.animateTo(0, duration: NeuTheme.animDuration);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The child is painted once into its own layer and only re-composited
    // at a new scale each frame; the outer boundary keeps the animation
    // from repainting the surroundings.
    return RepaintBoundary(
      child: ScaleTransition(
        scale: _scale,
        child: RepaintBoundary(child: widget.child),
      ),
    );
  }
}
