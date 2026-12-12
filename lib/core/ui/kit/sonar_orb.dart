import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../theme/neumorphic_theme.dart';

enum OrbMood {
  /// Waiting: slow, faint sonar pings.
  idle,

  /// Reasoning: quick, bright pings and a restless surface.
  thinking,

  /// Writing an answer: a gentle pulse.
  speaking,

  /// Hearing the microphone: swells, ripples and pings with [SonarOrb.level].
  listening,
}

/// Sonar's mark: a glossy accent sphere sending out sonar rings, its
/// surface rippling with what it is doing.
///
/// Draws one still frame when [animate] is off, so the orb in the nav costs
/// nothing while Sonar is idle.
class SonarOrb extends StatefulWidget {
  final double size;
  final OrbMood mood;
  final bool animate;

  /// 0 = quiet (smaller, faint rings, as an unselected tab), 1 = lit.
  final double glow;

  /// The sphere's color; the accent by default.
  final Color? color;

  final ValueListenable<double>? level;

  const SonarOrb({
    super.key,
    required this.size,
    this.mood = OrbMood.idle,
    this.animate = true,
    this.glow = 1,
    this.color,
    this.level,
  });

  @override
  State<SonarOrb> createState() => _SonarOrbState();
}

class _SonarOrbState extends State<SonarOrb> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _time = ValueNotifier<double>(1.3);
  final _loud = ValueNotifier<double>(0);
  Duration _last = Duration.zero;
  double _speed = 1;

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    // Moods change their pace smoothly instead of jumping.
    // The loudness eases in, so the orb breathes with the sound instead of
    // jittering with every chunk.
    final heard = widget.mood == OrbMood.listening ? widget.level?.value ?? 0 : 0.0;
    _loud.value += (heard - _loud.value) * math.min(1, dt * 10);
    final target = switch (widget.mood) {
      OrbMood.idle => 1.0,
      OrbMood.thinking => 2.3,
      OrbMood.speaking => 1.5,
      OrbMood.listening => 1.1 + 2.6 * _loud.value,
    };
    _speed += (target - _speed) * math.min(1, dt * 3);
    _time.value += dt * _speed;
  }

  void _sync() {
    if (widget.animate && TickerMode.valuesOf(context).enabled) {
      if (!_ticker.isActive) {
        _last = Duration.zero;
        _ticker.start();
      }
    } else if (_ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SonarOrb old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    _loud.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? NeuTheme.accentColor(context);
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: widget.glow.clamp(0.0, 1.0)),
        duration: NeuTheme.animDuration,
        curve: NeuTheme.animCurve,
        builder: (context, glow, _) => CustomPaint(
          size: Size.square(widget.size),
          painter: _OrbPainter(
            time: _time,
            loud: _loud,
            mood: widget.mood,
            color: color,
            glow: glow,
            dark: NeuTheme.isDark(context),
          ),
        ),
      ),
    );
  }
}

class _OrbPainter extends CustomPainter {
  final ValueNotifier<double> time;
  final ValueNotifier<double> loud;
  final OrbMood mood;
  final Color color;
  final double glow;
  final bool dark;

  _OrbPainter({
    required this.time,
    required this.loud,
    required this.mood,
    required this.color,
    required this.glow,
    required this.dark,
  }) : super(repaint: time);

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    final c = size.center(Offset.zero);
    final half = size.shortestSide / 2;
    final speaking = mood == OrbMood.speaking;
    final listening = mood == OrbMood.listening;
    final l = listening ? loud.value : 0.0;
    final pulse = speaking
        ? 1 + 0.035 * math.sin(t * 7)
        : listening
            ? 0.9 + 0.2 * l + 0.02 * math.sin(t * 5)
            : 1.0;
    final r = half * (0.5 + 0.08 * glow) * pulse;

    // Sonar rings, travelling outward and fading.
    final (period, ringAlpha) = switch (mood) {
      OrbMood.idle => (3.6, 0.32),
      OrbMood.thinking => (1.5, 0.7),
      OrbMood.speaking => (2.4, 0.45),
      OrbMood.listening => (2.2, 0.3 + 0.6 * l),
    };
    final ring = Paint()..style = PaintingStyle.stroke;
    for (var i = 0; i < 3; i++) {
      final ph = ((t / period) + i / 3) % 1.0;
      final rr = r * (1.02 + (half / r - 1.02) * ph);
      final a = math.pow(1 - ph, 2) * ringAlpha * (0.35 + 0.65 * glow);
      ring
        ..strokeWidth = 0.8 + 1.4 * (1 - ph)
        ..color = color.withValues(alpha: a.toDouble());
      canvas.drawCircle(c, rr, ring);
    }

    final wobble = switch (mood) {
      OrbMood.idle => 0.022,
      OrbMood.thinking => 0.06,
      OrbMood.speaking => 0.04,
      OrbMood.listening => 0.02 + 0.11 * l,
    };
    final path = Path();
    const n = 72;
    for (var i = 0; i <= n; i++) {
      final a = i / n * math.pi * 2;
      final k = 1 +
          wobble *
              (0.6 * math.sin(3 * a + t * 1.3) +
                  0.4 * math.sin(5 * a - t * 0.9) +
                  0.25 * math.sin(2 * a + t * 2.1));
      final p = c + Offset(math.cos(a), math.sin(a)) * (r * k);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: (dark ? 0.55 : 0.4) * glow)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.45),
    );

    final hsl = HSLColor.fromColor(color);
    Color shade(double dl, [double ds = 0]) => hsl
        .withLightness((hsl.lightness + dl).clamp(0.0, 1.0))
        .withSaturation((hsl.saturation + ds).clamp(0.0, 1.0))
        .toColor();
    final bounds = Rect.fromCircle(center: c, radius: r * 1.1);
    // The light source drifts a little, so the surface looks alive.
    final lx = -0.35 + 0.08 * math.sin(t * 0.7);
    final ly = -0.42 + 0.06 * math.cos(t * 0.5);
    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(lx, ly),
          radius: 1.05,
          colors: [shade(0.28, -0.05), color, shade(-0.22, 0.05)],
          stops: const [0, 0.5, 1],
        ).createShader(bounds),
    );

    // An inner current turning inside the sphere.
    canvas.save();
    canvas.clipPath(path);
    final swirl = Offset(math.cos(t * 0.8), math.sin(t * 0.8)) * (r * 0.35);
    canvas.drawCircle(
      c + swirl,
      r * 0.75,
      Paint()
        ..color = shade(0.18).withValues(alpha: 0.35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.35),
    );
    canvas.restore();

    final hl = c + Offset(-r * 0.32, -r * 0.4);
    canvas.drawOval(
      Rect.fromCenter(center: hl, width: r * 0.62, height: r * 0.38),
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFFFFFF).withValues(alpha: 0.55),
            const Color(0xFFFFFFFF).withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: hl, radius: r * 0.34)),
    );
  }

  @override
  bool shouldRepaint(_OrbPainter old) =>
      old.mood != mood || old.color != color || old.glow != glow || old.dark != dark;
}
