import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../theme/appearance_provider.dart';
import '../../theme/neumorphic_theme.dart';

/// Geometry of the bottom chrome (nav pill + mini player) for a screen.
///
/// Every mini player style is described by rects here; the shapes for a
/// given moment of an animation are built by [chromeShape] and
/// [playerWindow], then painted as one path (so glass needs one blur).
class ChromeLayout {
  final Size size;
  final EdgeInsets padding;

  /// 0 = full nav, 1 = the slim, icon-only nav shown while scrolling down.
  /// The mini player then folds into a small pill on the nav's row: the
  /// row is split 70 % nav, 30 % mini player, the same for every style.
  final double compact;

  /// 0 = nav shown, 1 = nav gone (settings pages); the mini player then
  /// rests where the nav was.
  final double hide;

  /// How far the mini player is shown (0–1): the compact nav moves aside
  /// for it, or stays centered when nothing plays.
  final double presence;

  /// How far the Sonar orb is shown (0–1): a round button detached to the
  /// right of the nav, on the same row. The nav makes room for it.
  final double sonar;

  const ChromeLayout(
    this.size,
    this.padding, {
    this.compact = 0,
    this.hide = 0,
    this.presence = 1,
    this.sonar = 0,
  });

  /// The same chrome without the compact fold: where the mini player's
  /// content is laid out at its own size.
  ChromeLayout get unfolded =>
      ChromeLayout(size, padding, hide: hide, presence: presence, sonar: sonar);

  static const navHeight = 66.0;
  static const navRadius = 33.0;
  static const compactNavHeight = 52.0;
  static const _inlineGap = 10.0;

  static const orbGap = 10.0;

  /// Share of the compact row the nav takes (with the orb); the folded
  /// mini player gets the rest.
  static const _navShare = 0.7;

  /// The compact nav's width, the orb included.
  double get _compactNavW => (size.width - 40 - _inlineGap) * _navShare;

  double get _orb => sonar.clamp(0.0, 1.0);

  /// The compact fold actually applied: none while the nav is hidden, where
  /// the mini player already rests at the bottom.
  double get c => compact * (1 - hide);

  /// Height the nav grows by in the inside-nav style.
  static const insideExtra = 62.0;

  Rect get full => Offset.zero & size;

  double get bottomLine => size.height - padding.bottom - 12;

  double get navH => lerpDouble(navHeight, compactNavHeight, c)!;

  double get navR => navH / 2;

  /// The nav pill and the Sonar orb together. While hidden they sink below
  /// the screen edge.
  Rect get _navRow {
    final fullW = size.width - 40;
    final w = lerpDouble(fullW, _compactNavW, c)!;
    final drop = hide * (navH + 12 + padding.bottom + 24);
    // Compact with a mini player: the nav moves to the left edge, making
    // room for the folded mini player beside it.
    final left = lerpDouble((size.width - w) / 2, 20, c * presence.clamp(0.0, 1.0))!;
    return Rect.fromLTWH(left, bottomLine - navH + drop, w, navH);
  }

  Rect get nav {
    final row = _navRow;
    return Rect.fromLTRB(row.left, row.top, row.right - (navH + orbGap) * _orb, row.bottom);
  }

  /// The Sonar orb: a circle at the right end of the nav's row, as tall as
  /// the nav. It grows out of its center as it is shown.
  Rect get orb {
    final row = _navRow;
    final d = navH * _orb;
    final center = Offset(row.right - navH / 2, row.center.dy);
    return Rect.fromCenter(center: center, width: d, height: d);
  }

  /// The folded mini player: a small pill on the nav's row, right of the
  /// compact nav.
  Rect get inline => Rect.fromLTRB(
        20 + _compactNavW + _inlineGap,
        bottomLine - compactNavHeight,
        size.width - 20,
        bottomLine,
      );

  /// The line the mini player rests on: the nav's top edge, or the bottom
  /// of the screen once the nav is hidden.
  double get dock => lerpDouble(bottomLine - navH, bottomLine, hide)!;

  /// Inside-nav style: the nav's own bar below the mini player. It folds
  /// away (zero height) while the nav is hidden.
  Rect get insideBar => Rect.fromLTRB(nav.left, dock, nav.right, dock + navH * (1 - hide));

  /// Where the mini player sits at rest, folded toward [inline] while
  /// compact.
  Rect rest(MiniPlayerStyle s) {
    final r = _rest(s);
    return c <= 0 ? r : Rect.lerp(r, inline, c)!;
  }

  Rect _rest(MiniPlayerStyle s) => switch (s) {
    MiniPlayerStyle.floating => Rect.fromLTRB(14, dock - 14 - 70, size.width - 14, dock - 14),
    MiniPlayerStyle.capsule => Rect.fromLTRB(size.width - 20 - 132, dock - 12 - 62, size.width - 20, dock - 12),
    MiniPlayerStyle.island => Rect.fromLTRB(
      size.width / 2 - 132,
      dock - 12 - 56,
      size.width / 2 + 132,
      dock - 12,
    ),
    MiniPlayerStyle.insideNav => Rect.fromLTRB(nav.left, dock - insideExtra, nav.right, dock + 2),
  };

  /// The island opened into its controls card.
  Rect get islandCard {
    final r = Rect.fromLTRB(14, dock - 12 - 176, size.width - 14, dock - 12);
    return c <= 0 ? r : Rect.lerp(r, inline, c)!;
  }

  /// The island at [t] between pill (0) and card (1).
  RRect island(double t) {
    final rect = Rect.lerp(rest(MiniPlayerStyle.island), islandCard, t)!;
    return RRect.fromRectAndRadius(
      rect,
      Radius.circular(lerpDouble(lerpDouble(28, 34, t)!, rect.height / 2, c)!),
    );
  }

  double restRadius(MiniPlayerStyle s) => lerpDouble(
        switch (s) {
          MiniPlayerStyle.floating => 22,
          MiniPlayerStyle.capsule => 31,
          MiniPlayerStyle.island => 28,
          MiniPlayerStyle.insideNav => navRadius,
        },
        compactNavHeight / 2,
        c,
      )!;
}

/// The chrome at one moment: the nav pill, the Sonar orb and the mini
/// player's own shape (absent for inside-nav, where the nav itself grows).
/// [nav] and [orb] are null while the nav is fully hidden.
class ChromeShape {
  final RRect? nav;
  final RRect? mini;
  final RRect? orb;

  const ChromeShape({this.nav, this.mini, this.orb});

  ChromeShape withOrb(RRect? orb) => ChromeShape(nav: nav, mini: mini, orb: orb);

  /// Every part, for painters that draw them one by one.
  List<RRect> get parts => [?nav, ?orb, ?mini];

  Path toPath() {
    final path = Path();
    for (final r in parts) {
      path.addRRect(r);
    }
    return path;
  }
}

ChromeShape chromeShape(ChromeLayout l, MiniPlayerStyle style, double p, {double island = 0}) {
  final o = l.orb;
  final orb = l.hide >= 0.999 || o.width < 1
      ? null
      : RRect.fromRectAndRadius(o, Radius.circular(o.width / 2));
  return _shape(l, style, p, island).withOrb(orb);
}

ChromeShape _shape(ChromeLayout l, MiniPlayerStyle style, double p, double island) {
  final navR = Radius.circular(l.navR);
  final RRect? nav = l.hide >= 0.999 ? null : RRect.fromRectAndRadius(l.nav, navR);

  if (style == MiniPlayerStyle.insideNav) {
    final b = l.insideBar;
    // Compact: the mini player leaves the bar and becomes its own pill
    // beside it, like the other styles.
    final grown = Rect.fromLTRB(
      b.left,
      b.top - ChromeLayout.insideExtra * math.max(p, 0) * (1 - l.c),
      b.right,
      b.bottom,
    );
    final pill = l.inline;
    final k = (l.c * p).clamp(0.0, 1.0);
    final mini = k <= 0.001
        ? null
        : RRect.fromRectAndRadius(
            Rect.fromLTRB(pill.right - pill.width * k, pill.top, pill.right, pill.bottom),
            Radius.circular(pill.height / 2),
          );
    if (grown.height < 1) return ChromeShape(mini: mini);
    return ChromeShape(
      nav: RRect.fromRectAndRadius(grown, Radius.circular(math.min(l.navR, grown.height / 2))),
      mini: mini,
    );
  }
  if (p <= 0.001) return ChromeShape(nav: nav);

  switch (style) {
    case MiniPlayerStyle.insideNav:
      throw StateError('handled above');

    case MiniPlayerStyle.island:
      // Pops up from the nav like the capsule, scaling about its bottom.
      final r = l.island(island);
      final rect = Rect.fromLTRB(
        r.center.dx - r.width * p / 2,
        r.bottom - r.height * p,
        r.center.dx + r.width * p / 2,
        r.bottom,
      );
      return ChromeShape(
        nav: nav,
        mini: RRect.fromRectAndRadius(rect, Radius.circular(math.min(r.tlRadiusX, rect.height / 2))),
      );

    case MiniPlayerStyle.capsule:
      final rest = l.rest(style);
      final rect = Rect.fromCenter(center: rest.center, width: rest.width * p, height: rest.height * p);
      return ChromeShape(
        nav: nav,
        mini: RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)),
      );

    case MiniPlayerStyle.floating:
      final rest = l.rest(style);
      final rect = Rect.fromCenter(
        center: rest.center.translate(0, (1 - p) * 26),
        width: rest.width * (0.7 + 0.3 * p),
        height: rest.height * p,
      );
      return ChromeShape(
        nav: nav,
        mini: RRect.fromRectAndRadius(rect, Radius.circular(math.min(l.restRadius(style), rect.height / 2))),
      );
  }
}

/// Outline of the full player while it opens ([v] 0 = collapsed, 1 = full
/// screen). It starts exactly on the mini player's shape.
Path playerWindow(ChromeLayout l, MiniPlayerStyle style, double v, {double island = 0}) =>
    Path()..addRRect(playerWindowRRect(l, style, v, island: island));

/// The opening player window as a rounded rect (every style grows one), so
/// the liquid glass window can take its exact shape.
RRect playerWindowRRect(ChromeLayout l, MiniPlayerStyle style, double v, {double island = 0}) {
  final full = l.full;
  switch (style) {
    case MiniPlayerStyle.capsule:
      // Circular reveal from the capsule.
      final c = l.rest(style).center;
      final far = [
        full.topLeft,
        full.topRight,
        full.bottomLeft,
        full.bottomRight,
      ].map((o) => (o - c).distance).reduce(math.max);
      final start = l.rest(style).height / 2;
      final r = lerpDouble(start, far, Curves.easeIn.transform(v))!;
      if (v >= 1) return RRect.fromRectAndRadius(full, Radius.zero);
      // Stretch horizontally at first so it starts as the capsule pill.
      final w = lerpDouble(l.rest(style).width / 2, r, v.clamp(0.0, 0.25) * 4)!;
      return RRect.fromRectAndRadius(
        Rect.fromCenter(center: c, width: math.max(w, r) * 2, height: r * 2),
        Radius.circular(r),
      );

    case MiniPlayerStyle.island:
      // Grows from wherever the island is (pill or card), with a spring-y
      // rounder radius on the way.
      final from = l.island(island);
      final rect = Rect.lerp(from.outerRect, full, Curves.easeInOutCubic.transform(v))!;
      final radius = lerpDouble(from.tlRadiusX, 0, v)! + math.sin(v * math.pi) * 12;
      return RRect.fromRectAndRadius(rect, Radius.circular(radius));

    case MiniPlayerStyle.insideNav:
      final b = l.insideBar;
      final bar = Rect.fromLTRB(b.left, b.top - ChromeLayout.insideExtra, b.right, b.bottom);
      // Compact: it opens from the folded pill instead.
      final from = Rect.lerp(bar, l.inline, l.c)!;
      final rect = Rect.lerp(from, full, v)!;
      return RRect.fromRectAndRadius(rect, Radius.circular(math.min(l.navR, from.height / 2) * (1 - v)));

    case MiniPlayerStyle.floating:
      final rect = Rect.lerp(l.rest(style), full, v)!;
      return RRect.fromRectAndRadius(rect, Radius.circular(l.restRadius(style) * (1 - v)));
  }
}

class ChromeShadowPainter extends CustomPainter {
  final Path Function() shape;

  final bool glass;
  final bool dark;
  final Color base;

  ChromeShadowPainter({
    required Listenable repaint,
    required this.shape,
    required this.glass,
    required this.dark,
    required this.base,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final path = shape();
    if (glass) {
      canvas.drawPath(
        path.shift(const Offset(0, 10)),
        Paint()
          ..color = Colors.black.withAlpha(dark ? 110 : 40)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, Shadow.convertRadiusToSigma(24)),
      );
      return;
    }
    for (final s in NeuTheme.raisedOn(base, distance: 6)) {
      canvas.drawPath(path.shift(s.offset), s.toPaint());
    }
    canvas.drawPath(path, Paint()..shader = NeuTheme.convexOn(base).createShader(path.getBounds()));
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(ChromeShadowPainter old) => old.glass != glass || old.dark != dark || old.base != base;
}

class ChromeTintPainter extends CustomPainter {
  final Path Function() shape;
  final Color tint;

  final Color? border;

  ChromeTintPainter({required Listenable repaint, required this.shape, required this.tint, required this.border})
    : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final path = shape();
    canvas.drawPath(path, Paint()..color = tint);
    final b = border;
    if (b == null) return;
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = b,
    );
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(ChromeTintPainter old) => old.tint != tint || old.border != border;
}

class AnimatedPathClipper extends CustomClipper<Path> {
  final Path Function() shape;
  AnimatedPathClipper({required Listenable reclip, required this.shape}) : super(reclip: reclip);

  @override
  Path getClip(Size size) => shape();

  @override
  bool shouldReclip(AnimatedPathClipper old) => true;
}
