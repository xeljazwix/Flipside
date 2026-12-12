import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/widgets/neu_container.dart';

// Mixer hardware for the equalizer screen: channel faders in recessed
// slots, knurled rotary knobs with LED rings, rubber preset pads and a
// backlit response display. Everything is shaded from the surface color, so
// it stays part of the neumorphic design in light and dark mode.

class DjFader extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final String label;
  final bool active;
  final double height;
  final ValueChanged<double> onChanged;

  const DjFader({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
    this.min = -12,
    this.max = 12,
    this.active = true,
    this.height = 196,
  });

  @override
  State<DjFader> createState() => _DjFaderState();
}

class _DjFaderState extends State<DjFader> {
  static const _capH = 26.0;
  double? _drag;

  double get _range => widget.max - widget.min;

  void _set(double v) {
    final snapped = (v.clamp(widget.min, widget.max) * 2).round() / 2;
    final old = _drag ?? widget.value;
    if (snapped == old) return;
    // Detents: a click at center and on every 3 dB mark.
    if (snapped == 0 || (snapped % 3 == 0 && snapped.truncate() != old.truncate())) {
      HapticFeedback.selectionClick();
    }
    setState(() => _drag = snapped);
    widget.onChanged(snapped);
  }

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final v = _drag ?? widget.value;
    final t = (v - widget.min) / _range;
    final lit = widget.active && v != 0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 16,
          child: FittedBox(
            child: Text(
              v == 0 ? '0' : '${v > 0 ? '+' : ''}${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1)}',
              style: NeuTheme.body(context,
                  size: 11,
                  weight: FontWeight.w700,
                  color: lit ? accent : NeuTheme.onSurfaceVariant(context)),
            ),
          ),
        ),
        const SizedBox(height: 6),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (_) => setState(() => _drag = widget.value),
          onVerticalDragUpdate: (d) =>
              _set((_drag ?? widget.value) - d.delta.dy / (widget.height - _capH) * _range),
          onVerticalDragEnd: (_) => setState(() => _drag = null),
          onVerticalDragCancel: () => setState(() => _drag = null),
          onDoubleTap: () {
            HapticFeedback.mediumImpact();
            widget.onChanged(0);
          },
          child: SizedBox(
            height: widget.height,
            child: LayoutBuilder(builder: (context, box) {
              final capW = math.min(34.0, box.maxWidth - 2);
              return CustomPaint(
                painter: _FaderSlotPainter(
                  t: t,
                  zero: -widget.min / _range,
                  surface: NeuTheme.surface(context),
                  accent: accent,
                  dark: NeuTheme.isDark(context),
                  active: widget.active,
                  tick: NeuTheme.onSurfaceVariant(context),
                  capH: _capH,
                ),
                child: Stack(
                  children: [
                    Positioned(
                      top: (1 - t) * (widget.height - _capH),
                      left: (box.maxWidth - capW) / 2,
                      child: _FaderCap(width: capW, height: _capH, lit: widget.active),
                    ),
                  ],
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 8),
        Text(widget.label,
            style: NeuTheme.label(context).copyWith(
              fontSize: 8.5,
              letterSpacing: 0.5,
              color: NeuTheme.onSurfaceVariant(context),
            )),
      ],
    );
  }
}

class _FaderSlotPainter extends CustomPainter {
  final double t;
  final double zero;
  final Color surface;
  final Color accent;
  final Color tick;
  final bool dark;
  final bool active;
  final double capH;

  _FaderSlotPainter({
    required this.t,
    required this.zero,
    required this.surface,
    required this.accent,
    required this.tick,
    required this.dark,
    required this.active,
    required this.capH,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final top = capH / 2;
    final bottom = size.height - capH / 2;
    double y(double f) => bottom - f * (bottom - top);

    // Tick marks every 3 dB (9 marks for ±12), longer at 0 dB.
    for (var i = 0; i <= 8; i++) {
      final f = i / 8;
      final center = i == 4;
      final len = center ? 7.0 : 4.0;
      final p = Paint()
        ..color = center && active ? accent.withAlpha(200) : tick.withAlpha(center ? 150 : 80)
        ..strokeWidth = center ? 1.6 : 1;
      canvas.drawLine(Offset(cx - 9 - len, y(f)), Offset(cx - 9, y(f)), p);
      canvas.drawLine(Offset(cx + 9, y(f)), Offset(cx + 9 + len, y(f)), p);
    }

    final slot = RRect.fromRectAndRadius(
      Rect.fromLTRB(cx - 3.5, top - 6, cx + 3.5, bottom + 6),
      const Radius.circular(4),
    );
    canvas.drawRRect(
      slot.shift(const Offset(0.8, 0.8)),
      Paint()..color = NeuTheme.lighten(surface, dark ? 0.08 : 0.7).withAlpha(dark ? 120 : 220),
    );
    canvas.drawRRect(
      slot,
      Paint()..color = NeuTheme.darken(surface, dark ? 0.55 : 0.2),
    );
    canvas.drawRRect(
      slot.deflate(1.2),
      Paint()..color = NeuTheme.darken(surface, dark ? 0.75 : 0.32),
    );

    if (active && (t - zero).abs() > 0.004) {
      final a = Offset(cx, y(zero));
      final b = Offset(cx, y(t));
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = accent.withAlpha(150)
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = NeuTheme.lighten(accent, 0.25)
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_FaderSlotPainter o) =>
      o.t != t ||
      o.active != active ||
      o.accent != accent ||
      o.surface != surface ||
      o.dark != dark;
}

class _FaderCap extends StatelessWidget {
  final double width;
  final double height;
  final bool lit;
  const _FaderCap({required this.width, required this.height, required this.lit});

  @override
  Widget build(BuildContext context) {
    final surface = NeuTheme.surface(context);
    final dark = NeuTheme.isDark(context);
    final accent = NeuTheme.accentColor(context);
    final groove = NeuTheme.darken(surface, dark ? 0.45 : 0.16);
    final ridge = NeuTheme.lighten(surface, dark ? 0.12 : 0.6);
    Widget rib() => Container(
          height: 2,
          margin: const EdgeInsets.symmetric(horizontal: 5),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: groove, width: 1),
              bottom: BorderSide(color: ridge, width: 1),
            ),
          ),
        );
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(6),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            NeuTheme.lighten(surface, dark ? 0.1 : 0.5),
            surface,
            NeuTheme.darken(surface, dark ? 0.25 : 0.08),
          ],
        ),
        boxShadow: NeuTheme.raisedOn(surface, distance: 3, intensity: 1.1),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          rib(),
          Container(
            height: 2.4,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              color: lit ? accent : NeuTheme.onSurfaceVariant(context).withAlpha(140),
              borderRadius: BorderRadius.circular(2),
              boxShadow: lit
                  ? [BoxShadow(color: accent.withAlpha(170), blurRadius: 6)]
                  : null,
            ),
          ),
          rib(),
        ],
      ),
    );
  }
}

class DjKnob extends StatefulWidget {
  final double value;
  final String label;
  final String valueText;
  final double size;
  final ValueChanged<double> onChanged;

  const DjKnob({
    super.key,
    required this.value,
    required this.label,
    required this.valueText,
    required this.onChanged,
    this.size = 118,
  });

  @override
  State<DjKnob> createState() => _DjKnobState();
}

class _DjKnobState extends State<DjKnob> {
  double? _drag;

  // Double-tap is detected by hand: the eager drag recognizer wins every
  // touch, so a DoubleTapGestureRecognizer would never get one.
  DateTime? _lastTap;
  double _moved = 0;

  void _onStart() {
    _moved = 0;
    setState(() => _drag = widget.value);
  }

  void _onEnd() {
    setState(() => _drag = null);
    if (_moved > 6) return;
    final now = DateTime.now();
    if (_lastTap != null && now.difference(_lastTap!) < const Duration(milliseconds: 320)) {
      _lastTap = null;
      HapticFeedback.mediumImpact();
      widget.onChanged(0);
    } else {
      _lastTap = now;
    }
  }

  void _set(double v) {
    final snapped = (v.clamp(0.0, 1.0) * 40).round() / 40;
    final old = _drag ?? widget.value;
    if (snapped == old) return;
    if ((snapped * 10).floor() != (old * 10).floor() || snapped == 0 || snapped == 1) {
      HapticFeedback.selectionClick();
    }
    setState(() => _drag = snapped);
    widget.onChanged(snapped);
  }

  @override
  Widget build(BuildContext context) {
    final v = _drag ?? widget.value;
    final surface = NeuTheme.surface(context);
    final accent = NeuTheme.accentColor(context);
    final dark = NeuTheme.isDark(context);
    final s = widget.size;
    final body = s * 0.66;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Claims the touch at once, so turning the knob never scrolls the
        // page (a plain pan loses to the scroll view's vertical drag).
        RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            _EagerPanRecognizer: GestureRecognizerFactoryWithHandlers<_EagerPanRecognizer>(
              () => _EagerPanRecognizer(debugOwner: this),
              (r) {
                r
                  ..dragStartBehavior = DragStartBehavior.down
                  ..onStart = (_) {
                    _onStart();
                  }
                  ..onUpdate = (d) {
                    _moved += d.delta.distance;
                    // Up or right turns it up; a full sweep is ~200 px.
                    _set((_drag ?? widget.value) + (d.delta.dx - d.delta.dy) / 200);
                  }
                  ..onEnd = (_) {
                    _onEnd();
                  }
                  ..onCancel = () {
                    setState(() => _drag = null);
                  };
              },
            ),
          },
          child: SizedBox(
            width: s,
            height: s,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: Size(s, s),
                  painter: _LedRingPainter(value: v, accent: accent, surface: surface, dark: dark),
                ),
                Container(
                  width: body,
                  height: body,
                  decoration: BoxDecoration(
                    color: surface,
                    shape: BoxShape.circle,
                    gradient: NeuTheme.convexOn(surface),
                    boxShadow: NeuTheme.raisedOn(surface, distance: 6, intensity: 1.1),
                  ),
                ),
                Transform.rotate(
                  angle: _angle(v),
                  child: CustomPaint(
                    size: Size(body, body),
                    painter: _KnobFacePainter(surface: surface, accent: accent, dark: dark),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(widget.label, style: NeuTheme.label(context).copyWith(fontSize: 10)),
        const SizedBox(height: 3),
        Text(widget.valueText,
            style: NeuTheme.body(context,
                size: 12,
                weight: FontWeight.w700,
                color: v > 0 ? accent : NeuTheme.onSurfaceVariant(context))),
      ],
    );
  }

  /// Pointer angle: 270° of travel, from bottom-left to bottom-right.
  static double _angle(double v) => (-135 + 270 * v) * math.pi / 180;
}

/// A pan recognizer that wins the gesture arena on touch-down, ahead of
/// any enclosing scroll view.
class _EagerPanRecognizer extends PanGestureRecognizer {
  _EagerPanRecognizer({super.debugOwner});

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _LedRingPainter extends CustomPainter {
  final double value;
  final Color accent;
  final Color surface;
  final bool dark;
  _LedRingPainter({required this.value, required this.accent, required this.surface, required this.dark});

  static const _count = 21;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 5;
    final off = NeuTheme.darken(surface, dark ? 0.45 : 0.18);
    final glow = Paint()
      ..color = accent.withAlpha(150)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5);
    for (var i = 0; i < _count; i++) {
      final f = i / (_count - 1);
      final a = (-225 + 270 * f) * math.pi / 180;
      final p = c + Offset(math.cos(a), math.sin(a)) * r;
      final on = value > 0 && f <= value + 0.001;
      if (on) canvas.drawCircle(p, 4.2, glow);
      canvas.drawCircle(p, 2.4, Paint()..color = on ? NeuTheme.lighten(accent, 0.2) : off);
    }
  }

  @override
  bool shouldRepaint(_LedRingPainter o) =>
      o.value != value || o.accent != accent || o.surface != surface || o.dark != dark;
}

class _KnobFacePainter extends CustomPainter {
  final Color surface;
  final Color accent;
  final bool dark;
  _KnobFacePainter({required this.surface, required this.accent, required this.dark});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;

    final light = Paint()
      ..color = NeuTheme.lighten(surface, dark ? 0.14 : 0.7).withAlpha(dark ? 120 : 200)
      ..strokeWidth = 1.2;
    final shade = Paint()
      ..color = NeuTheme.darken(surface, dark ? 0.5 : 0.18)
      ..strokeWidth = 1.2;
    const ridges = 44;
    for (var i = 0; i < ridges; i++) {
      final a = i / ridges * 2 * math.pi;
      final dir = Offset(math.cos(a), math.sin(a));
      final p1 = c + dir * (r - 7);
      final p2 = c + dir * (r - 1.5);
      canvas.drawLine(p1, p2, i.isEven ? shade : light);
    }

    final cap = r * 0.62;
    canvas.drawCircle(
      c,
      cap,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            NeuTheme.darken(surface, dark ? 0.35 : 0.1),
            NeuTheme.lighten(surface, dark ? 0.06 : 0.45),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: cap)),
    );

    final from = c + Offset(0, -cap * 0.25);
    final to = c + Offset(0, -r + 9);
    canvas.drawLine(
      from,
      to,
      Paint()
        ..color = accent.withAlpha(160)
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawLine(
      from,
      to,
      Paint()
        ..color = NeuTheme.lighten(accent, 0.15)
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_KnobFacePainter o) =>
      o.surface != surface || o.accent != accent || o.dark != dark;
}

class DjPad extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const DjPad({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final surface = NeuTheme.surface(context);
    return NeuContainer(
      isPressed: active,
      height: 50,
      borderRadius: 12,
      distance: 4,
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      onLongPress: onLongPress == null
          ? null
          : () {
              HapticFeedback.mediumImpact();
              onLongPress!();
            },
      padding: const EdgeInsets.fromLTRB(8, 7, 8, 8),
      child: Stack(
        children: [
          Align(
            alignment: Alignment.topRight,
            child: AnimatedContainer(
              duration: NeuTheme.animFast,
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? NeuTheme.lighten(accent, 0.2) : NeuTheme.darken(surface, 0.3),
                boxShadow: active ? [BoxShadow(color: accent, blurRadius: 7)] : null,
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomLeft,
              child: Text(label.toUpperCase(),
                  maxLines: 1,
                  style: NeuTheme.label(context).copyWith(
                    fontSize: 8.5,
                    color: active ? accent : NeuTheme.onSurface(context),
                  )),
            ),
          ),
        ],
      ),
    );
  }
}

class EqDisplay extends StatelessWidget {
  final List<int> bands;
  final List<double> gains;
  final double bassDb;
  final bool enabled;
  final String title;
  final String status;

  const EqDisplay({
    super.key,
    required this.bands,
    required this.gains,
    required this.bassDb,
    required this.enabled,
    required this.title,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final surface = NeuTheme.surface(context);
    const glass = Color(0xFF0D1014);
    final lcd = NeuTheme.lighten(accent, 0.35);
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: NeuTheme.insetDecoration(surface, radius: 18),
      child: Container(
        height: 132,
        decoration: BoxDecoration(
          color: glass,
          borderRadius: BorderRadius.circular(13),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF151A21), glass],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _ResponsePainter(
                  bands: bands,
                  gains: gains,
                  bassDb: bassDb,
                  enabled: enabled,
                  accent: lcd,
                ),
              ),
            ),
            Positioned(
              left: 12,
              top: 9,
              child: Text(title.toUpperCase(),
                  style: NeuTheme.label(context).copyWith(
                    fontSize: 10,
                    letterSpacing: 2,
                    color: lcd,
                    shadows: [Shadow(color: accent.withAlpha(200), blurRadius: 8)],
                  )),
            ),
            Positioned(
              right: 12,
              top: 9,
              child: Text(status,
                  style: NeuTheme.label(context).copyWith(
                    fontSize: 9,
                    letterSpacing: 1.5,
                    color: enabled ? lcd : Colors.white38,
                  )),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResponsePainter extends CustomPainter {
  final List<int> bands;
  final List<double> gains;
  final double bassDb;
  final bool enabled;
  final Color accent;

  _ResponsePainter({
    required this.bands,
    required this.gains,
    required this.bassDb,
    required this.enabled,
    required this.accent,
  });

  static const _fs = 48000.0;
  static const _range = 15.0;

  /// Gain (dB) of an RBJ peaking filter at [f].
  static double _peakDb(double f, double f0, double g, double octaves) {
    if (g == 0) return 0;
    final a = math.pow(10, g / 40);
    final w0 = 2 * math.pi * f0 / _fs;
    final alpha = math.sin(w0) * _sinh(math.ln2 / 2 * octaves * w0 / math.sin(w0));
    final b0 = 1 + alpha * a, b1 = -2 * math.cos(w0), b2 = 1 - alpha * a;
    final a0 = 1 + alpha / a, a1 = -2 * math.cos(w0), a2 = 1 - alpha / a;
    final w = 2 * math.pi * f / _fs;
    double mag2(double c0, double c1, double c2) {
      final re = c0 + c1 * math.cos(w) + c2 * math.cos(2 * w);
      final im = -c1 * math.sin(w) - c2 * math.sin(2 * w);
      return re * re + im * im;
    }

    return 10 * math.log(mag2(b0, b1, b2) / mag2(a0, a1, a2)) / math.ln10;
  }

  static double _sinh(double x) => (math.exp(x) - math.exp(-x)) / 2;

  @override
  void paint(Canvas canvas, Size size) {
    const padL = 10.0, padR = 10.0, padT = 26.0, padB = 18.0;
    final w = size.width - padL - padR;
    final h = size.height - padT - padB;
    double x(double f) => padL + (math.log(f / 20) / math.log(1000)) * w;
    double y(double db) => padT + h / 2 - (db / _range) * (h / 2);

    final grid = Paint()
      ..color = accent.withAlpha(26)
      ..strokeWidth = 1;
    for (final f in [50.0, 100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0, 10000.0]) {
      canvas.drawLine(Offset(x(f), padT), Offset(x(f), padT + h), grid);
    }
    for (final db in [-12.0, -6.0, 6.0, 12.0]) {
      canvas.drawLine(Offset(padL, y(db)), Offset(padL + w, y(db)), grid);
    }
    canvas.drawLine(
      Offset(padL, y(0)),
      Offset(padL + w, y(0)),
      Paint()
        ..color = accent.withAlpha(60)
        ..strokeWidth = 1,
    );
    final labels = {100.0: '100', 1000.0: '1K', 10000.0: '10K'};
    for (final e in labels.entries) {
      final tp = TextPainter(
        text: TextSpan(
          text: e.value,
          style: TextStyle(color: accent.withAlpha(110), fontSize: 8.5, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x(e.key) - tp.width / 2, size.height - padB + 4));
    }

    final path = Path();
    const steps = 140;
    for (var i = 0; i <= steps; i++) {
      final f = 20 * math.pow(1000, i / steps).toDouble();
      var db = 0.0;
      if (enabled) {
        for (var b = 0; b < bands.length; b++) {
          db += _peakDb(f, bands[b].toDouble(), gains[b], 1);
        }
      }
      db += _peakDb(f, 70, bassDb, 1.8);
      final p = Offset(x(f), y(db.clamp(-_range, _range)));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    final fill = Path.from(path)
      ..lineTo(padL + w, y(0))
      ..lineTo(padL, y(0))
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [accent.withAlpha(70), accent.withAlpha(8), accent.withAlpha(70)],
        ).createShader(Rect.fromLTWH(0, padT, size.width, h)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = accent.withAlpha(140)
        ..strokeWidth = 5
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = accent
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_ResponsePainter o) =>
      o.bassDb != bassDb ||
      o.enabled != enabled ||
      o.accent != accent ||
      !_same(o.gains, gains);

  static bool _same(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
