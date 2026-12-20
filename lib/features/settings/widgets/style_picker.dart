import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/appearance_provider.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/widgets/liquid_chrome.dart';

class StylePicker<T> extends StatelessWidget {
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final CustomPainter Function(T value, Color accent, Color surface, Color ink) preview;
  final ValueChanged<T> onChanged;

  const StylePicker({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.preview,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final base = NeuTheme.surface(context);
    final ink = NeuTheme.onSurface(context);
    // Bleed over the block's 20 px side padding so cards scroll to the
    // section card's edges instead of being cut at the padding (or drawing
    // outside the card), and start aligned with the title.
    return LayoutBuilder(builder: (context, box) => SizedBox(
      height: 204,
      child: OverflowBox(
        maxWidth: box.maxWidth + 40,
        minWidth: box.maxWidth + 40,
        child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.hardEdge,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
        itemCount: values.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, i) {
          final v = values[i];
          final on = v == selected;
          return GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              onChanged(v);
            },
            child: Column(
              children: [
                AnimatedContainer(
                  duration: NeuTheme.animDuration,
                  curve: NeuTheme.animCurve,
                  width: 92,
                  height: 156,
                  padding: const EdgeInsets.all(5),
                  decoration: on
                      ? NeuTheme.insetDecoration(base, radius: 18).copyWith(
                          border: Border.all(color: accent.withAlpha(150), width: 1.5),
                        )
                      : BoxDecoration(
                          color: base,
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: NeuTheme.raisedOn(base, distance: 4),
                        ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(13),
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: preview(v, accent, NeuTheme.background(context), ink),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  label(v),
                  style: NeuTheme.body(context,
                      size: 12.5,
                      weight: on ? FontWeight.w700 : FontWeight.w500,
                      color: on ? accent : NeuTheme.onSurfaceVariant(context)),
                ),
              ],
            ),
          );
        },
      ),
      ),
    ));
  }
}

String miniStyleLabel(MiniPlayerStyle s) => switch (s) {
      MiniPlayerStyle.island => 'Island',
      MiniPlayerStyle.floating => 'Floating',
      MiniPlayerStyle.capsule => 'Capsule',
      MiniPlayerStyle.insideNav => 'Inside nav',
    };

String playerStyleLabel(PlayerStyle s) => switch (s) {
      PlayerStyle.classic => 'Classic',
      PlayerStyle.immersive => 'Immersive',
      PlayerStyle.vinyl => 'Vinyl',
      PlayerStyle.minimal => 'Minimal',
      PlayerStyle.lyricsStage => 'Lyrics',
      PlayerStyle.custom => 'Custom',
    };

class MiniStylePreview extends CustomPainter {
  final MiniPlayerStyle style;
  final Color accent;
  final Color bg;
  final Color ink;

  const MiniStylePreview(this.style, this.accent, this.bg, this.ink);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    final faint = Paint()..color = ink.withAlpha(22);
    for (var i = 0; i < 4; i++) {
      final y = 14.0 + i * 22;
      canvas.drawRRect(
          RRect.fromLTRBR(8, y, 22, y + 14, const Radius.circular(3)), faint);
      canvas.drawRRect(RRect.fromLTRBR(26, y + 3, size.width - 12, y + 8,
          const Radius.circular(2)), faint);
    }

    const phone = Size(390, 690);
    final s = size.width / phone.width;
    final l = ChromeLayout(phone, const EdgeInsets.only(bottom: 8));
    final shape = chromeShape(l, style, 1).toPath();
    canvas.save();
    canvas.translate(0, size.height - phone.height * s);
    canvas.scale(s);
    canvas.drawPath(
      shape.shift(const Offset(0, 8)),
      Paint()
        ..color = Colors.black.withAlpha(40)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.drawPath(shape, Paint()..color = Color.lerp(bg, Colors.white, 0.35)!);

    final rest = l.rest(style);
    final dot = Paint()..color = accent;
    final art = Paint()..color = accent.withAlpha(150);
    final line = Paint()..color = ink.withAlpha(90);
    switch (style) {
      case MiniPlayerStyle.capsule:
        canvas.drawCircle(Offset(rest.left + 32, rest.center.dy), 22, art);
        canvas.drawCircle(Offset(rest.right - 30, rest.center.dy), 22, dot);
      case MiniPlayerStyle.island:
        canvas.drawCircle(Offset(rest.left + 30, rest.center.dy), 19, art);
        for (var i = 0; i < 3; i++) {
          final x = rest.left + 62 + i * 9.0;
          canvas.drawRRect(
              RRect.fromLTRBR(x, rest.center.dy - 10 + i * 4, x + 5, rest.center.dy + 10,
                  const Radius.circular(2)),
              dot);
        }
        canvas.drawRRect(
            RRect.fromLTRBR(rest.left + 96, rest.center.dy - 5, rest.right - 56,
                rest.center.dy + 5, const Radius.circular(5)),
            line);
        canvas.drawCircle(Offset(rest.right - 28, rest.center.dy), 17, dot);
      default:
        final top = style == MiniPlayerStyle.insideNav ? rest.top + 6 : rest.top + 10;
        final h = style == MiniPlayerStyle.insideNav ? 44.0 : 50.0;
        canvas.drawRRect(
            RRect.fromLTRBR(rest.left + 12, top, rest.left + 12 + h, top + h,
                const Radius.circular(10)),
            art);
        canvas.drawRRect(
            RRect.fromLTRBR(rest.left + h + 26, top + 10, rest.left + h + 150, top + 20,
                const Radius.circular(5)),
            line);
        canvas.drawRRect(
            RRect.fromLTRBR(rest.left + h + 26, top + 28, rest.left + h + 110, top + 36,
                const Radius.circular(4)),
            line);
        canvas.drawCircle(Offset(rest.right - 40, top + h / 2), 20, dot);
    }
    final n = l.nav.deflate(7);
    final wide = n.width * 0.44;
    final narrow = (n.width - wide) / 2;
    canvas.drawRRect(
      RRect.fromLTRBR(n.left + 3, n.top, n.left + wide - 3, n.bottom, const Radius.circular(26)),
      Paint()..color = ink.withAlpha(18),
    );
    final c = Offset(n.left + wide / 2, n.center.dy);
    canvas.drawCircle(c.translate(-26, 0), 9, dot);
    canvas.drawRRect(
        RRect.fromLTRBR(c.dx - 10, c.dy - 5, c.dx + 38, c.dy + 5, const Radius.circular(5)),
        dot);
    for (var i = 0; i < 2; i++) {
      canvas.drawCircle(
          Offset(n.left + wide + narrow * (i + 0.5), n.center.dy), 9, line);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(MiniStylePreview old) =>
      old.style != style || old.accent != accent || old.bg != bg || old.ink != ink;
}

class PlayerStylePreview extends CustomPainter {
  final PlayerStyle style;
  final Color accent;
  final Color bg;
  final Color ink;

  const PlayerStylePreview(this.style, this.accent, this.bg, this.ink);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(Offset.zero & size,
        Paint()..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(bg, accent, 0.22)!, bg],
        ).createShader(Offset.zero & size));
    final art = Paint()..color = accent.withAlpha(170);
    final line = Paint()..color = ink.withAlpha(80);
    final strong = Paint()..color = ink.withAlpha(170);
    final dot = Paint()..color = accent;
    RRect r(double l, double t, double rr, double b, [double rad = 3]) =>
        RRect.fromLTRBR(l, t, rr, b, Radius.circular(rad));

    void controls(double y, {bool flat = false, int n = 5}) {
      for (var i = 0; i < n; i++) {
        final x = w * (i + 0.5) / n;
        final center = i == n ~/ 2;
        canvas.drawCircle(Offset(x, y), center ? 9 : 5, center ? dot : (flat ? line : strong));
      }
    }

    switch (style) {
      case PlayerStyle.classic:
        canvas.drawRRect(r(14, 18, w - 14, 18 + w - 28, 10), art);
        canvas.drawRRect(r(12, w + 2, w * 0.7, w + 9), strong);
        canvas.drawRRect(r(12, w + 13, w * 0.45, w + 18), line);
        canvas.drawRRect(r(12, h - 40, w - 12, h - 36, 2), line);
        controls(h - 20);
      case PlayerStyle.immersive:
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h * 0.56), art);
        canvas.drawRect(
          Rect.fromLTWH(0, h * 0.36, w, h * 0.2),
          Paint()..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [bg.withAlpha(0), bg],
          ).createShader(Rect.fromLTWH(0, h * 0.36, w, h * 0.2)),
        );
        canvas.drawRRect(r(10, h * 0.6, w * 0.8, h * 0.6 + 9), strong);
        canvas.drawRRect(r(10, h * 0.6 + 13, w * 0.5, h * 0.6 + 18), line);
        canvas.drawRRect(r(10, h - 40, w - 10, h - 38, 1), line);
        controls(h - 20);
      case PlayerStyle.vinyl:
        final c = Offset(w / 2, 18 + (w - 28) / 2);
        canvas.drawCircle(c, (w - 28) / 2, Paint()..color = const Color(0xFF16171B));
        for (var rr = 14.0; rr < (w - 28) / 2; rr += 3.5) {
          canvas.drawCircle(c, rr,
              Paint()..style = PaintingStyle.stroke..strokeWidth = 0.5..color = Colors.white.withAlpha(18));
        }
        canvas.drawCircle(c, 12, art);
        canvas.drawLine(Offset(w - 14, 16), Offset(w - 26, c.dy + 6),
            Paint()..color = ink.withAlpha(150)..strokeWidth = 2.5..strokeCap = StrokeCap.round);
        canvas.drawRRect(r(12, w + 2, w * 0.7, w + 9), strong);
        canvas.drawRRect(r(12, w + 13, w * 0.45, w + 18), line);
        controls(h - 20);
      case PlayerStyle.minimal:
        canvas.drawRRect(r(12, h * 0.2, 42, h * 0.2 + 30, 6), art);
        canvas.drawRRect(r(12, h * 0.2 + 40, w - 14, h * 0.2 + 52, 3), strong);
        canvas.drawRRect(r(12, h * 0.2 + 56, w * 0.6, h * 0.2 + 68, 3), strong);
        canvas.drawRRect(r(12, h * 0.2 + 74, w * 0.4, h * 0.2 + 80), dot..color = accent);
        canvas.drawRect(Rect.fromLTRB(12, h - 40, w - 12, h - 39), line);
        controls(h - 20, flat: true);
      case PlayerStyle.lyricsStage:
        final widths = [0.7, 0.85, 0.6, 0.9, 0.75, 0.5];
        for (var i = 0; i < widths.length; i++) {
          final y = 16.0 + i * 13;
          canvas.drawRRect(r(10, y, 10 + (w - 20) * widths[i], y + (i == 2 ? 8 : 6)),
              i == 2 ? dot : line);
        }
        canvas.drawRRect(r(6, h - 50, w - 6, h - 6, 10), Paint()..color = ink.withAlpha(20));
        canvas.drawRRect(r(12, h - 44, 30, h - 26, 4), art);
        canvas.drawRRect(r(36, h - 42, w * 0.7, h - 37), strong);
        controls(h - 15, n: 3);
      case PlayerStyle.custom:
        final slot = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = accent.withAlpha(150);
        final card = Paint()..color = ink.withAlpha(18);
        canvas.drawRRect(r(10, 14, w - 10, 14 + (w - 28) * 0.78, 9), art);
        canvas.drawRRect(r(10, 14, w - 10, 14 + (w - 28) * 0.78, 9), slot);
        final blockTop = 22 + (w - 28) * 0.78;
        canvas.drawRRect(r(10, blockTop, w - 10, blockTop + 18, 6), card);
        canvas.drawRRect(r(15, blockTop + 5, w * 0.62, blockTop + 10, 2), strong);
        canvas.drawCircle(Offset(w - 17, blockTop + 9), 2.5, dot);
        final sliderY = blockTop + 26;
        canvas.drawRRect(r(10, sliderY, w - 10, sliderY + 14, 6), card);
        canvas.drawRRect(r(15, sliderY + 6, w - 15, sliderY + 8, 1), line);
        canvas.drawCircle(Offset(w * 0.44, sliderY + 7), 3, dot);
        controls(h - 18, n: 3);
    }
  }

  @override
  bool shouldRepaint(PlayerStylePreview old) =>
      old.style != style || old.accent != accent || old.bg != bg || old.ink != ink;
}
