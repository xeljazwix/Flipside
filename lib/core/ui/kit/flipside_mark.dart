import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/neumorphic_theme.dart';

/// The Flipside mark, "Side A": a cassette whose shell takes the accent
/// color. The window is the shell tinted 68% toward white and the reels
/// stay ink, per the brand guide (brand/README.md). Drawn from the master SVG
/// geometry (256 x 256 viewBox).
class FlipsideMark extends StatelessWidget {
  final double size;

  final Color? color;

  final Duration duration;

  final bool spinning;

  /// Reel rotation in radians, driven from outside (overrides [spinning]).
  final double? reelAngle;

  /// Side B: the tape has wound over, so the right reel is the full one.
  final bool sideB;

  /// Lifts the cassette off this surface with neumorphic shadows (the
  /// molded look of the launcher and splash icon); 0..1 strength.
  final Color? shadowOn;
  final double shadow;

  /// Window and reel colors, when they differ from the brand rendering (the
  /// shell tinted toward white, ink reels): app icon variants use them.
  final Color? windowColor;
  final Color? inkColor;

  const FlipsideMark({
    super.key,
    this.size = 48,
    this.color,
    this.duration = const Duration(milliseconds: 700),
    this.spinning = false,
    this.reelAngle,
    this.sideB = false,
    this.shadowOn,
    this.shadow = 1,
    this.windowColor,
    this.inkColor,
  });

  @override
  Widget build(BuildContext context) {
    final shell = color ?? NeuTheme.accentColor(context);
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: shell),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, c, _) => _MarkBody(
        size: size,
        shell: c ?? shell,
        spinning: spinning,
        reelAngle: reelAngle,
        sideB: sideB,
        shadowOn: shadowOn,
        shadow: shadow,
        windowColor: windowColor,
        inkColor: inkColor,
      ),
    );
  }
}

class _MarkBody extends StatefulWidget {
  final double size;
  final Color shell;
  final bool spinning;
  final double? reelAngle;
  final bool sideB;
  final Color? shadowOn;
  final double shadow;
  final Color? windowColor;
  final Color? inkColor;
  const _MarkBody({
    required this.size,
    required this.shell,
    required this.spinning,
    required this.reelAngle,
    required this.sideB,
    required this.shadowOn,
    required this.shadow,
    this.windowColor,
    this.inkColor,
  });

  @override
  State<_MarkBody> createState() => _MarkBodyState();
}

class _MarkBodyState extends State<_MarkBody> with SingleTickerProviderStateMixin {
  late final AnimationController _spin =
      AnimationController(vsync: this, duration: const Duration(seconds: 3));

  @override
  void initState() {
    super.initState();
    if (widget.spinning) _spin.repeat();
  }

  @override
  void didUpdateWidget(covariant _MarkBody old) {
    super.didUpdateWidget(old);
    if (widget.spinning && !_spin.isAnimating) _spin.repeat();
    if (!widget.spinning && _spin.isAnimating) _spin.stop();
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _MarkPainter(
          shell: widget.shell,
          spin: _spin,
          reelAngle: widget.reelAngle,
          sideB: widget.sideB,
          shadowOn: widget.shadowOn,
          shadow: widget.shadow,
          windowColor: widget.windowColor,
          inkColor: widget.inkColor,
        ),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  final Color shell;
  final Animation<double> spin;
  final double? reelAngle;
  final bool sideB;
  final Color? shadowOn;
  final double shadow;
  final Color? windowColor;
  final Color? inkColor;

  _MarkPainter({
    required this.shell,
    required this.spin,
    this.reelAngle,
    this.sideB = false,
    this.shadowOn,
    this.shadow = 1,
    this.windowColor,
    this.inkColor,
  }) : super(repaint: spin);

  Color get _windowColor => windowColor ?? Color.lerp(shell, Colors.white, 0.68)!;

  static Path get _shell => FlipsideGeometry.shell;
  static Path get _window => FlipsideGeometry.window;

  static const _ink = Color(0xFF232733);
  static const _leftReel = FlipsideGeometry.leftReel;
  static const _rightReel = FlipsideGeometry.rightReel;

@override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 256, size.height / 256);

    final surface = shadowOn;
    if (surface != null && shadow > 0) {
      final pair = NeuTheme.raisedOn(surface, distance: 9 * shadow);
      for (final s in pair) {
        canvas.drawPath(
          _shell.shift(s.offset),
          Paint()
            ..color = s.color.withValues(alpha: s.color.a * shadow.clamp(0.0, 1.0))
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, s.blurRadius * 0.5),
        );
      }
    }

    // Shell with the window cut out, then the window tinted toward white.
    final body = Path.combine(PathOperation.difference, _shell, _window);
    canvas.drawPath(body, Paint()..color = shell);
    canvas.drawPath(_window, Paint()..color = _windowColor);

    final ink = Paint()..color = inkColor ?? _ink;
    final t = reelAngle ?? spin.value * 2 * math.pi;
    // The fuller reel turns slower.
    _reel(canvas, _leftReel, sideB ? 13 : 26, t * (sideB ? 1.4 : 0.6), ink);
    _reel(canvas, _rightReel, sideB ? 26 : 13, t * (sideB ? 0.6 : 1.4), ink);
    canvas.restore();
  }

  void _reel(Canvas canvas, Offset c, double r, double angle, Paint ink) {
    canvas.drawCircle(c, r, ink);
    final hole = Paint()..color = _windowColor;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    canvas.drawCircle(Offset.zero, 7, hole);
    for (var i = 0; i < 6; i++) {
      canvas.save();
      canvas.rotate(i * math.pi / 3);
      canvas.drawRect(const Rect.fromLTWH(-1.3, -7.2, 2.6, 3.4), ink);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.shell != shell ||
      old.reelAngle != reelAngle ||
      old.sideB != sideB ||
      old.shadowOn != shadowOn ||
      old.shadow != shadow ||
      old.windowColor != windowColor ||
      old.inkColor != inkColor;
}

/// The mark's master geometry (256 × 256 viewBox), shared by the mark and
/// the launch intro.
abstract final class FlipsideGeometry {
  static final Path shell = _svgPath(
    'M46,55L210,55A30,30 0 0 1 240,85L240,171A30,30 0 0 1 210,201L188.14,201'
    'A6,6 0 0 1 183.21,198.43L170.79,180.57A6,6 0 0 0 165.86,178L90.14,178'
    'A6,6 0 0 0 85.21,180.57L72.79,198.43A6,6 0 0 1 67.86,201L46,201'
    'A30,30 0 0 1 16,171L16,85A30,30 0 0 1 46,55Z',
  );
  static final Path window = _svgPath(
    'M82,80H174A36,36 0 0 1 210,116V116A36,36 0 0 1 174,152H82A36,36 0 0 1 46,116'
    'V116A36,36 0 0 1 82,80Z',
  );

static const leftReel = Offset(82, 116);
  static const rightReel = Offset(174, 116);
  static const ink = Color(0xFF232733);
}

/// Minimal SVG path parser (absolute M L H V A Z), enough for the master
/// geometry.
Path _svgPath(String d) {
  final path = Path();
  final tokens = RegExp(r'[MLHVAZ]|-?\d*\.?\d+').allMatches(d).map((m) => m.group(0)!).toList();
  var i = 0;
  var x = 0.0, y = 0.0;
  var cmd = 'M';
  double n() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    if (RegExp(r'[MLHVAZ]').hasMatch(tokens[i])) cmd = tokens[i++];
    switch (cmd) {
      case 'M':
        x = n();
        y = n();
        path.moveTo(x, y);
        cmd = 'L';
      case 'L':
        x = n();
        y = n();
        path.lineTo(x, y);
      case 'H':
        x = n();
        path.lineTo(x, y);
      case 'V':
        y = n();
        path.lineTo(x, y);
      case 'A':
        final rx = n();
        final ry = n();
        n(); // x-axis rotation
        final large = n() != 0;
        final sweep = n() != 0;
        x = n();
        y = n();
        path.arcToPoint(
          Offset(x, y),
          radius: Radius.elliptical(rx, ry),
          largeArc: large,
          clockwise: sweep,
        );
      case 'Z':
        path.close();
    }
  }
  return path;
}

class FlipsideLogo extends StatelessWidget {
  final double markSize;
  final Color? color;
  const FlipsideLogo({super.key, this.markSize = 44, this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FlipsideMark(size: markSize, color: color),
        SizedBox(width: markSize * 0.3),
        // Ink on light, Paper on dark (brand guide); never accent-colored.
        Text(
          'FLIPSIDE',
          style: NeuTheme.display(
            context,
            size: markSize * 0.4,
            letterSpacing: markSize * 0.08,
            color: NeuTheme.isDark(context) ? const Color(0xFFEDEEF1) : const Color(0xFF232733),
          ),
        ),
      ],
    );
  }
}
