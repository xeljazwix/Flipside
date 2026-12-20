import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../theme/neumorphic_theme.dart';
import '../kit/flipside_mark.dart';

/// Read in `main` while the (blank) system splash is on screen.
class LaunchBoot {
  /// Accent of the last song played: the cassette's color, as everywhere
  /// else in the app. Null: the brand periwinkle.
  final Color? lastAccent;

  const LaunchBoot({this.lastAccent});

  static const lastAccentKey = 'player.lastAccent';

  static Future<LaunchBoot> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final accent = prefs.getInt(lastAccentKey);
      return LaunchBoot(lastAccent: accent == null ? null : Color(accent));
    } catch (_) {
      return const LaunchBoot();
    }
  }
}

/// The launch: the cassette and the name are molded up out of the soft-UI
/// surface, slowly, then sink back as the app appears.
///
/// The system splash is the bare surface (no icon), so this is the only
/// logo on screen: it starts as part of the surface (same color, no
/// shadows), rises (shadows grow, edges catch the light, the window sinks
/// in as a well, the reels lift), takes its color, and the name follows
/// the same way. Cold starts only; a tap skips to the end.
class LaunchIntro extends StatefulWidget {
  final Widget child;
  const LaunchIntro({super.key, required this.child});

  static LaunchBoot boot = const LaunchBoot();

  @override
  State<LaunchIntro> createState() => _LaunchIntroState();
}

class _LaunchIntroState extends State<LaunchIntro>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2500),
  );
  bool _active = true;
  bool _skipping = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _c.addStatusListener(_onStatus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_active || _skipping) return;
      final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      _c.duration = Duration(milliseconds: reduce ? 350 : 2500);
      // With reduced motion, only the final fade plays.
      _c.forward(from: reduce ? _Timeline.exitStart : 0);
    });
  }

  @override
  Future<bool> didPopRoute() async {
    if (!_active) return false;
    _skip();
    return true;
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted && _active) {
      setState(() => _active = false);
    }
  }

  void _skip() {
    // Ignore repeated taps so double-tapping during launch never cancels the
    // exit animation or leaks taps onto unready screens underneath.
    if (!_active || _skipping) return;
    _skipping = true;
    if (_c.value >= 0.99) {
      setState(() => _active = false);
      return;
    }
    _c.animateTo(
      1,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c.removeStatusListener(_onStatus);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (_active)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _skip,
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) => _Molded(t: _c.value),
              ),
            ),
          ),
      ],
    );
  }
}

/// Phases of the 2.5 s launch, as fractions of it.
abstract final class _Timeline {
  /// Surface color handover from the system splash to the app theme.
  static const bg = (0.0, 0.22);

  /// The cassette rising out of the surface.
  static const rise = (0.04, 0.6);

  /// Its color flooding in.
  static const ink = (0.5, 0.78);

  /// The name rising, letter by letter (start, per-letter delay, length).
  static const word = (0.42, 0.03, 0.3);

  /// Sinking back while the app fades in.
  static const exitStart = 0.86;
}

const _riseCurve = Cubic(0.33, 0.0, 0.12, 1.0);

class _Molded extends StatelessWidget {
  final double t;
  const _Molded({required this.t});

  static const _periwinkle = Color(0xFF8C8EFF);
  static const _markSize = 176.0;

  double _seg((double, double) r, [Curve curve = Curves.linear]) =>
      curve.transform(((t - r.$1) / (r.$2 - r.$1)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    if (size.width <= 0 || size.height <= 0) return const SizedBox.shrink();
    final dark = NeuTheme.isDark(context);
    // The system splash's color (values/flipside_colors.xml), by the
    // system's own theme, handing over to the app's background.
    final splash = media.platformBrightness == Brightness.dark
        ? const Color(0xFF141822)
        : const Color(0xFFE0E5EC);
    final appBg = NeuTheme.background(context);
    final surface = Color.lerp(
      splash,
      appBg,
      _seg(_Timeline.bg, Curves.easeInOut),
    )!;

    final exit = _seg((_Timeline.exitStart, 1.0), Curves.easeInCubic);
    final rise = _seg(_Timeline.rise, _riseCurve) * (1 - exit);
    final ink = _seg(_Timeline.ink, Curves.easeInOutCubic);

    final last = LaunchIntro.boot.lastAccent;
    final accent = last == null
        ? _periwinkle
        : NeuTheme.tuneAccent(last, dark ? Brightness.dark : Brightness.light);
    final textInk = dark ? const Color(0xFFEDEEF1) : FlipsideGeometry.ink;

    // Cassette and name as one group, centered. The shell spans y 55..201
    // of the mark's 256 units.
    final k = _markSize / 256;
    final shellH = 146 * k;
    const gap = 34.0;
    const wordH = 30.0;
    final groupTop = (size.height - (shellH + gap + wordH)) / 2;
    final markTop = groupTop - 55 * k;
    final wordTop = groupTop + shellH + gap;

    // Above the navigator there is no Material: without one, text gets the
    // debug style (yellow underline).
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: ColoredBox(color: surface.withValues(alpha: 1 - exit)),
          ),
          Positioned(
            left: (size.width - _markSize) / 2,
            top: markTop,
            child: Opacity(
              opacity: (1 - exit).clamp(0.0, 1.0),
              child: Transform.scale(
                // Grows the last few percent as it comes up.
                scale: 0.965 + 0.035 * rise,
                child: CustomPaint(
                  size: const Size.square(_markSize),
                  painter: _MoldedCassette(
                    rise: rise,
                    ink: ink,
                    surface: surface,
                    accent: accent,
                    reel: t * 2.4,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: wordTop,
            child: Opacity(
              opacity: (1 - exit).clamp(0.0, 1.0),
              child: _MoldedWord(
                t: t,
                exit: exit,
                surface: surface,
                ink: textInk,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// FLIPSIDE in the display face, each letter raised out of the surface:
/// light and dark shadows grow, and the color moves from the surface's to
/// ink as it settles.
class _MoldedWord extends StatelessWidget {
  final double t;
  final double exit;
  final Color surface;
  final Color ink;

  const _MoldedWord({
    required this.t,
    required this.exit,
    required this.surface,
    required this.ink,
  });

  static const _word = 'FLIPSIDE';

  @override
  Widget build(BuildContext context) {
    final light =
        ThemeData.estimateBrightnessForColor(surface) == Brightness.light;
    final hi = NeuTheme.lighten(surface, light ? 0.9 : 0.14);
    final lo = NeuTheme.darken(surface, light ? 0.26 : 0.62);
    final (start, delay, length) = _Timeline.word;
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < _word.length; i++)
          Builder(
            builder: (context) {
              final a = start + i * delay;
              final p =
                  _riseCurve.transform(((t - a) / length).clamp(0.0, 1.0)) *
                  (1 - exit);
              // Color arrives in the second half of each letter's rise.
              final c = Curves.easeInOut.transform(
                ((p - 0.45) / 0.55).clamp(0.0, 1.0),
              );
              final d = 2.0 * p;
              return Text(
                _word[i],
                style: NeuTheme.display(context, size: 26, letterSpacing: 7)
                    .copyWith(
                      height: 1.15,
                      color: Color.lerp(surface, ink, 0.88 * c),
                      shadows: [
                        Shadow(
                          color: hi.withValues(alpha: hi.a * p),
                          offset: Offset(-d, -d),
                          blurRadius: 2 * d,
                        ),
                        Shadow(
                          color: lo.withValues(alpha: lo.a * p * 0.8),
                          offset: Offset(d, d),
                          blurRadius: 2.4 * d,
                        ),
                      ],
                    ),
              );
            },
          ),
      ],
    );
  }
}

/// The cassette as molded soft-UI plastic. [rise] (0..1) lifts it out of
/// [surface]; [ink] (0..1) floods it with [accent] (shell), a pale window
/// and ink reels, the mark's real colors.
class _MoldedCassette extends CustomPainter {
  final double rise;
  final double ink;
  final Color surface;
  final Color accent;
  final double reel;

  _MoldedCassette({
    required this.rise,
    required this.ink,
    required this.surface,
    required this.accent,
    required this.reel,
  });

  static Path? _shellCache, _windowCache, _bodyCache;
  static double _cachedFor = -1;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 256;
    if (!k.isFinite || k <= 0) return;
    if (_cachedFor != k || _bodyCache == null) {
      final m = Matrix4.diagonal3Values(k, k, 1).storage;
      _shellCache = FlipsideGeometry.shell.transform(m);
      _windowCache = FlipsideGeometry.window.transform(m);
      // Cache the boolean difference once per scale so it does not run twice every frame.
      _bodyCache = Path.combine(PathOperation.difference, _shellCache!, _windowCache!);
      _cachedFor = k;
    }
    final shell = _shellCache!;
    final window = _windowCache!;
    final body = _bodyCache!;
    final light =
        ThemeData.estimateBrightnessForColor(surface) == Brightness.light;
    final bounds = shell.getBounds();

    if (rise > 0.001) {
      for (final s in NeuTheme.raisedOn(
        surface,
        distance: 11 * rise,
        intensity: 1.05,
      )) {
        canvas.drawPath(
          shell.shift(s.offset),
          Paint()
            ..color = s.color.withValues(alpha: s.color.a * rise)
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              Shadow.convertRadiusToSigma(s.blurRadius),
            ),
        );
      }
    }

    _cassette(canvas, body, window, k, bounds, light, colored: false);

    // Its colors poured in from the bottom, like a mold filling: the
    // colored cassette, revealed through a soft front rising over it.
    if (ink > 0.001) {
      final layer = bounds.inflate(4);
      canvas.saveLayer(layer, Paint());
      _cassette(canvas, body, window, k, bounds, light, colored: true);
      const soft = 0.22;
      final front =
          1 + soft - ink * (1 + 2 * soft); // top of the fill, 0..1 from top
      canvas.drawRect(
        layer,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [
              Color(0x00000000),
              Color(0x00000000),
              Color(0xFF000000),
              Color(0xFF000000),
            ],
            stops: [
              0,
              front.clamp(0.0, 1.0),
              (front + soft).clamp(0.0, 1.0),
              1,
            ],
          ).createShader(layer),
      );
      canvas.restore();
    }

    canvas.drawPath(
      shell,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: (light ? 0.75 : 0.18) * rise),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(bounds),
    );
  }

  /// The cassette's body, window well and reels, either in the surface's
  /// plastic or ([colored]) in the mark's colors: accent shell, pale
  /// window, ink reels.
  void _cassette(
    Canvas canvas,
    Path body,
    Path window,
    double k,
    Rect bounds,
    bool light, {
    required bool colored,
  }) {
    final top = colored
        ? NeuTheme.lighten(accent, 0.16)
        : Color.lerp(
            surface,
            NeuTheme.lighten(surface, light ? 0.22 : 0.06),
            rise,
          )!;
    final bottom = colored
        ? NeuTheme.darken(accent, 0.14)
        : Color.lerp(
            surface,
            NeuTheme.darken(surface, light ? 0.05 : 0.12),
            rise,
          )!;
    canvas.drawPath(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bottom],
        ).createShader(bounds),
    );

    // The window: a well pressed into the shell.
    final pale = Color.lerp(accent, Colors.white, 0.68)!;
    final well = colored
        ? pale
        : Color.lerp(
            surface,
            NeuTheme.darken(surface, light ? 0.04 : 0.18),
            rise,
          )!;
    canvas.drawPath(window, Paint()..color = well);
    _innerShadows(canvas, window, light, 4.5 * rise, colored ? 0.6 : 1);

    // Reels lifting out of the well; the fuller one turns slower. Both
    // hubs are 7 units across, as in the mark.
    final disc = colored
        ? FlipsideGeometry.ink
        : Color.lerp(
            surface,
            NeuTheme.lighten(surface, light ? 0.12 : 0.03),
            rise,
          )!;
    final hub = colored
        ? pale
        : Color.lerp(
            surface,
            NeuTheme.lighten(surface, light ? 0.3 : 0.04),
            rise,
          )!;
    _reel(
      canvas,
      FlipsideGeometry.leftReel * k,
      26 * k,
      7 * k,
      reel * 0.6,
      disc,
      hub,
      light,
    );
    _reel(
      canvas,
      FlipsideGeometry.rightReel * k,
      13 * k,
      7 * k,
      reel * 1.4,
      disc,
      hub,
      light,
    );
  }

  /// Shadows inside [area]: dark along the top-left, light along the
  /// bottom-right, as on a pressed-in neumorphic well.
  void _innerShadows(
    Canvas canvas,
    Path area,
    bool light,
    double d, [
    double strength = 1,
  ]) {
    if (d < 0.05) return;
    canvas.save();
    canvas.clipPath(area);
    final big = area.getBounds().inflate(40);
    Path ring(Offset o) => Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(big)
      ..addPath(area, o);
    canvas.drawPath(
      ring(Offset(d, d)),
      Paint()
        ..color = NeuTheme.darken(
          surface,
          light ? 0.3 : 0.6,
        ).withValues(alpha: (light ? 0.55 : 0.8) * strength)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, d * 0.9),
    );
    canvas.drawPath(
      ring(Offset(-d * 0.8, -d * 0.8)),
      Paint()
        ..color = NeuTheme.lighten(
          surface,
          light ? 0.9 : 0.12,
        ).withValues(alpha: (light ? 0.8 : 0.35) * strength)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, d * 0.9),
    );
    canvas.restore();
  }

  void _reel(
    Canvas canvas,
    Offset c,
    double r,
    double hr,
    double angle,
    Color disc,
    Color hub,
    bool light,
  ) {
    final lift = 2.2 * rise;
    if (lift > 0.05) {
      canvas.drawCircle(
        c + Offset(lift, lift),
        r,
        Paint()
          ..color = NeuTheme.darken(
            surface,
            light ? 0.3 : 0.6,
          ).withValues(alpha: 0.5 * rise)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, lift * 1.2),
      );
    }
    canvas.drawCircle(c, r, Paint()..color = disc);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    canvas.drawCircle(Offset.zero, hr, Paint()..color = hub);
    final tooth = Paint()..color = disc;
    for (var i = 0; i < 6; i++) {
      canvas.save();
      canvas.rotate(i * math.pi / 3);
      canvas.drawRect(
        Rect.fromLTWH(-hr * 0.18, -hr * 1.03, hr * 0.36, hr * 0.48),
        tooth,
      );
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MoldedCassette o) =>
      o.rise != rise ||
      o.ink != ink ||
      o.surface != surface ||
      o.accent != accent ||
      o.reel != reel;
}
