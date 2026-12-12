import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/neumorphic_theme.dart';
import '../kit/glass_face.dart';
import '../kit/liquid.dart';

/// [glass] makes it a translucent, frosted neumorphic disc for buttons that
/// float over artwork or a tinted backdrop, where a solid surface-colored disc
/// reads as a hole.
class NeuIconButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final Color? color;
  final Color? iconColor;
  final bool isAccent;
  final bool isHeld;
  final String? tooltip;

  final double iconScale;

  final bool glass;

  /// Live blur behind a [glass] button (0 = tint only). Worth it only over
  /// sharp content; over an already blurred backdrop it adds nothing.
  final double glassBlur;

  const NeuIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.size = 48,
    this.color,
    this.iconColor,
    this.isAccent = false,
    this.isHeld = false,
    this.tooltip,
    this.iconScale = 0.46,
    this.glass = false,
    this.glassBlur = 0,
  });

  @override
  State<NeuIconButton> createState() => _NeuIconButtonState();
}

class _NeuIconButtonState extends State<NeuIconButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final base = widget.color ?? (widget.isAccent ? accent : NeuTheme.surface(context));
    final icColor =
        widget.iconColor ??
        (widget.isAccent
            ? NeuTheme.onAccent(base)
            : widget.isHeld
            ? accent
            : NeuTheme.onSurface(context));
    final pressed = _down || widget.isHeld;
    final enabled = widget.onPressed != null;

    final surface = NeuTheme.surface(context);
    final BoxDecoration? deco;
    if (GlassScope.of(context)) {
      deco = widget.isAccent
          ? GlassFace.accent(base, pressed: pressed ? 1 : 0, shape: BoxShape.circle)
          : GlassFace.raised(context, pressed: pressed ? 1 : 0, shape: BoxShape.circle);
    } else if (widget.glass && !widget.isAccent) {
      deco = null; // painted by _GlassDiscPainter
    } else if (widget.isAccent) {
      // Shaded from the surface it sits on (see NeuTheme.accentShadows).
      deco = pressed
          ? NeuTheme.accentInset(surface, base)
          : BoxDecoration(
              color: base,
              shape: BoxShape.circle,
              gradient: NeuTheme.accentConvex(base),
              // Same border width as the inset state so the switch is smooth.
              border: Border.all(color: Colors.transparent, width: 1),
              boxShadow: NeuTheme.accentShadows(surface, base, widget.size),
            );
    } else {
      deco = pressed
          ? NeuTheme.insetDecoration(base, radius: widget.size).copyWith(
              boxShadow: NeuTheme.raisedOn(base, intensity: 0.2, distance: 1.5),
              borderRadius: BorderRadius.circular(widget.size),
            )
          : BoxDecoration(
              color: base,
              gradient: NeuTheme.convexOn(base),
              shape: BoxShape.circle,
              boxShadow: NeuTheme.raisedOn(base, distance: widget.size / 11),
            );
    }

    Widget iconIn(Color c) => AnimatedSwitcher(
          duration: NeuTheme.animFast,
          transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
          child: Icon(
            widget.icon,
            key: ValueKey(widget.icon),
            // Pushed-in buttons read a touch smaller, like a key that sits
            // lower in its well.
            size: widget.size * widget.iconScale * (pressed ? 0.94 : 1),
            color: enabled ? c : c.withAlpha(90),
          ),
        );
    final icon = iconIn(icColor);
    // On a liquid accent disc the icon sits on the see-through tint, not on
    // the solid accent.
    final liquidIcon = widget.isAccent && widget.iconColor == null
        ? iconIn(NeuTheme.onAccent(LiquidDisc.accentFace(context)))
        : icon;

    Widget button = GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapUp: enabled ? (_) => setState(() => _down = false) : null,
      onTapCancel: enabled ? () => setState(() => _down = false) : null,
      onTap: enabled
          ? () {
              HapticFeedback.selectionClick();
              widget.onPressed!();
            }
          : null,
      child: AnimatedScale(
        scale: _down ? 0.92 : 1,
        duration: NeuTheme.animFast,
        curve: Curves.easeOut,
        child: _liquidOr(
          context,
          pressed,
          liquidIcon,
          deco == null
              ? _glassDisc(context, pressed, icon)
              : AnimatedContainer(
                  duration: NeuTheme.animFast,
                  width: widget.size,
                  height: widget.size,
                  decoration: deco,
                  child: Center(child: icon),
                ),
        ),
      ),
    );

    if (widget.tooltip != null) {
      button = Tooltip(message: widget.tooltip!, child: button);
    }
    return button;
  }

  /// Inside a [LiquidScope] whose part is switched on, a liquid glass disc
  /// instead of [normal].
  Widget _liquidOr(BuildContext context, bool pressed, Widget icon, Widget normal) {
    final target = LiquidScope.of(context);
    if (target == null) return normal;
    return Consumer(
      builder: (context, ref, normal) => ref.watch(liquidTargetProvider(target))
          ? AnimatedScale(
              // Toggles that are on sit a touch lower, like the pressed-in disc.
              scale: pressed && !widget.isAccent ? 0.96 : 1,
              duration: NeuTheme.animFast,
              child: LiquidDisc(
                size: widget.size,
                icon: icon,
                accent: widget.isAccent,
                held: widget.isHeld && !widget.isAccent,
              ),
            )
          : normal!,
      child: normal,
    );
  }

  Widget _glassDisc(BuildContext context, bool pressed, Widget icon) {
    Widget face = SizedBox(
      width: widget.size,
      height: widget.size,
      child: Center(child: icon),
    );
    final dark = NeuTheme.isDark(context);
    final tint = NeuTheme.background(context);
    if (widget.glassBlur > 0) {
      // Blurs what is behind together with the disc's own tint (painted just
      // before), which gives the frosted look. Grouped, so glass buttons
      // under one BackdropGroup share a single backdrop capture.
      face = ClipOval(
        child: BackdropFilter.grouped(filter: NeuTheme.glassBlur(widget.glassBlur), child: face),
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(end: pressed ? 1 : 0),
      duration: NeuTheme.animFast,
      curve: Curves.easeOut,
      builder: (context, t, child) => CustomPaint(
        painter: _GlassDiscPainter(dark: dark, tint: tint, pressed: t),
        foregroundPainter: _GlassDiscPainter(dark: dark, tint: tint, pressed: t, front: true),
        child: child,
      ),
      child: face,
    );
  }
}

/// A frosted neumorphic disc.
///
/// Behind the content ([front] false): soft outer shadows (dark at the
/// bottom-right, light at the top-left) clipped to outside the disc so they
/// never muddy the translucent face, then a convex tinted sheen. In front:
/// inner shadows while pressed and a light-catching rim. [pressed] (0..1)
/// moves it from raised to pushed in.
class _GlassDiscPainter extends CustomPainter {
  final bool dark;
  final Color tint;
  final double pressed;
  final bool front;

  const _GlassDiscPainter({
    required this.dark,
    required this.tint,
    required this.pressed,
    this.front = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = size.shortestSide / 2;
    final center = rect.center;
    final circle = Path()..addOval(Rect.fromCircle(center: center, radius: r));
    final raised = 1 - pressed;
    final d = (r / 6).clamp(2.0, 6.0);

    if (!front) {
      if (raised > 0) {
        canvas.save();
        canvas.clipPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(rect.inflate(d * 4))
            ..addPath(circle, Offset.zero),
        );
        canvas.drawPath(
          circle.shift(Offset(d, d)),
          Paint()
            ..color = Colors.black.withAlpha(((dark ? 120 : 46) * raised).round())
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, d * 1.3),
        );
        canvas.drawPath(
          circle.shift(Offset(-d * 0.8, -d * 0.8)),
          Paint()
            ..color = Colors.white.withAlpha(((dark ? 14 : 150) * raised).round())
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, d * 1.3),
        );
        canvas.restore();
      }
      // Face: a convex sheen when raised (light at the top-left), flipped
      // and a touch deeper when pressed.
      final hi = NeuTheme.lighten(tint, dark ? 0.24 : 0.65);
      final lo = NeuTheme.darken(tint, dark ? 0.0 : 0.04);
      final from = Color.lerp(
        hi.withAlpha(dark ? 92 : 170),
        NeuTheme.darken(tint, dark ? 0.0 : 0.12).withAlpha(dark ? 165 : 125),
        pressed,
      )!;
      final to = Color.lerp(
        lo.withAlpha(dark ? 120 : 100),
        hi.withAlpha(dark ? 70 : 150),
        pressed,
      )!;
      canvas.drawPath(
        circle,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [from, to],
          ).createShader(rect),
      );
      return;
    }

    // Inner shadows while pressed: blurred rings offset inside the disc.
    if (pressed > 0) {
      canvas.save();
      canvas.clipPath(circle);
      Path ring(Offset o) => Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(rect.inflate(d * 3))
        ..addPath(circle, o);
      canvas.drawPath(
        ring(Offset(d * 0.7, d * 0.7)),
        Paint()
          ..color = Colors.black.withAlpha(((dark ? 150 : 60) * pressed).round())
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, d),
      );
      canvas.drawPath(
        ring(Offset(-d * 0.6, -d * 0.6)),
        Paint()
          ..color = Colors.white.withAlpha(((dark ? 18 : 170) * pressed).round())
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, d),
      );
      canvas.restore();
    }

    // Rim: catches light at the top-left when raised, the bottom-right when
    // pressed.
    final bright = Colors.white.withAlpha(dark ? 70 : 210);
    final faint = Colors.white.withAlpha(dark ? 6 : 40);
    final shade = Colors.black.withAlpha(dark ? 70 : 26);
    canvas.drawCircle(
      center,
      r - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(bright, shade, pressed)!,
            Color.lerp(faint, bright.withAlpha(dark ? 40 : 150), pressed)!,
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_GlassDiscPainter old) =>
      old.pressed != pressed || old.dark != dark || old.tint != tint || old.front != front;
}
