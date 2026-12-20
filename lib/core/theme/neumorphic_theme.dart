import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// Neumorphic design system, inspired by uiverse.io/FColombati/fast-puma-20.
/// Elements share the background color; a pair of shadows (dark away from the light,
/// a highlight towards it) gives them shape. Shadows are derived from the surface
/// color, so accent elements get tinted glows ([raisedOn]). On dark bases the light edge
/// must be clearly lighter (about +16% at 60% opacity) or everything looks flat.
///
/// Box shadows cannot be drawn inside a box, so [insetDecoration] fakes wells with
/// an inner gradient. [depth] scales every shadow (Appearance settings).
class NeuTheme {
  NeuTheme._();

  // Bases are set by [applyPalette] (Appearance settings: background tint
  // and AMOLED black) before the themes are built.
  static Color lightBase = const Color(0xFFE0E5EC);
  static Color get lightBackground => lightBase;
  static Color get lightSurface => lightBase;
  static Color lightSurfaceVariant = const Color(0xFFCBD2DC);
  static const Color lightOnSurface = Color(0xFF232733);
  // Dark enough to stay readable on light frosted glass over artwork.
  static const Color lightOnSurfaceVariant = Color(0xFF4B5261);

  static Color darkBase = const Color(0xFF141822);
  static Color get darkBackground => darkBase;
  static Color get darkSurface => darkBase;
  static Color darkSurfaceVariant = const Color(0xFF1A1C21);
  static const Color darkOnSurface = Color(0xFFEDEEF1);
  static const Color darkOnSurfaceVariant = Color(0xFFA2A7B2);

  /// Background tint presets: name, light base, dark base (first = default).
  /// Light bases stay low in saturation so shading reads; dark bases are deep (about
  /// 10% lightness) and more saturated so the tint still shows.
  static const List<(String, Color, Color)> tints = [
    ('Mist', Color(0xFFE0E5EC), Color(0xFF141822)),
    ('Sand', Color(0xFFECE6DD), Color(0xFF221C14)),
    ('Sage', Color(0xFFDFE8E1), Color(0xFF152119)),
    ('Lilac', Color(0xFFE6E1EE), Color(0xFF171322)),
    ('Ocean', Color(0xFFDCE5EE), Color(0xFF121A23)),
    ('Blush', Color(0xFFEEE1E4), Color(0xFF211419)),
    ('Graphite', Color(0xFFE3E3E3), Color(0xFF1B1B1B)),
  ];

  /// [amoled] makes the dark base pure black (shapes then come from the highlight
  /// edge alone).
  static void applyPalette({required int tint, required bool amoled, Color? artwork}) {
    final (light, dark) = tint == artworkTint && artwork != null
        ? artworkBases(artwork)
        : (tints[tint.clamp(0, tints.length - 1)].$2, tints[tint.clamp(0, tints.length - 1)].$3);
    lightBase = light;
    lightSurfaceVariant = darken(light, 0.09);
    darkBase = amoled ? const Color(0xFF000000) : dark;
    darkSurfaceVariant = amoled ? const Color(0xFF141416) : darken(dark, 0.2);
  }

  /// The tint setting's value for "follow the artwork", after the presets.
  static int get artworkTint => tints.length;

  /// Light and dark bases in the hue of [c], as soft as the presets: light
  /// bases about 90% lightness and lightly saturated, dark bases about 10%.
  static (Color, Color) artworkBases(Color c) {
    final h = HSLColor.fromColor(c);
    return (
      HSLColor.fromAHSL(1, h.hue, (h.saturation * 0.35).clamp(0.10, 0.28), 0.90).toColor(),
      HSLColor.fromAHSL(1, h.hue, (h.saturation * 0.45).clamp(0.12, 0.32), 0.10).toColor(),
    );
  }

  static Color accentColor(BuildContext context) =>
      Theme.of(context).colorScheme.primary;

  static Color onAccentColor(BuildContext context) =>
      Theme.of(context).colorScheme.onPrimary;

  static const Color accentAlt = Color(0xFFDDB7FF);
  static const Color accentWarm = Color(0xFFFFB783);
  static const Color error = Color(0xFFFF6B6B);
  static const Color success = Color(0xFF6BCB77);

  static const List<Color> accentPresets = [
    Color(0xFF8C8EFF),
    Color(0xFFFF7A90),
    Color(0xFFFFA351),
    Color(0xFF3CC9A6),
    Color(0xFF4FA8FF),
    Color(0xFFC77DFF),
    Color(0xFFE6C34A),
  ];

  /// Keep an accent readable on the neumorphic base: artwork colors can be
  /// near-black or near-white, which vanish on dark/light backgrounds.
  static Color tuneAccent(Color c, Brightness b) {
    final hsl = HSLColor.fromColor(c);
    var s = hsl.saturation;
    var l = hsl.lightness;
    if (s < 0.25) s = (s + 0.25).clamp(0.0, 0.6); // greys get a little color
    if (b == Brightness.dark) {
      l = l.clamp(0.62, 0.78);
      s = s.clamp(0.0, 0.78);
    } else {
      // Deep enough for white icons on it and for accent text on light
      // glass.
      l = l.clamp(0.36, 0.46);
      s = s.clamp(0.0, 0.66);
    }
    return hsl.withSaturation(s).withLightness(l).toColor();
  }

  /// Icon and text color on [accent]: white, except on really light
  /// accents (pale yellow, mint, light pink), which get near-black.
  /// Flutter's brightness estimate gave saturated mid-tones a black icon.
  static Color onAccent(Color accent) =>
      accent.computeLuminance() > 0.45 ? const Color(0xFF161821) : Colors.white;

  static const String fontFamilyDisplay = 'AkiraExpanded';
  static const String fontFamilyBody = 'Inter';

  static const double radiusXs = 4.0;
  static const double radiusSm = 8.0;
  static const double radiusMd = 12.0;
  static const double radiusLg = 16.0;
  static const double radiusXl = 24.0;
  static const double radiusFull = 96.0;

  static const double spaceXs = 4.0;
  static const double spaceSm = 8.0;
  static const double spaceMd = 16.0;
  static const double spaceLg = 24.0;
  static const double spaceXl = 32.0;
  static const double space2xl = 48.0;

  static const Duration animFast = Duration(milliseconds: 160);
  static const Duration animDuration = Duration(milliseconds: 300);
  static const Duration animSlow = Duration(milliseconds: 520);
  static const Curve animCurve = Cubic(0.23, 1, 0.32, 1); // easeOutQuint-ish
  static const Curve springCurve = Cubic(0.34, 1.56, 0.64, 1); // overshoot

  // Page transitions (see PageMotion): opening decelerates hard into place,
  // closing accelerates away so the page never lingers.
  static const Duration animPageIn = Duration(milliseconds: 480);
  static const Duration animPageOut = Duration(milliseconds: 360);
  static const Duration animTab = Duration(milliseconds: 300);
  static const Curve pageEnterCurve = Cubic(0.2, 0.85, 0.25, 1);
  static const Curve pageExitCurve = Cubic(0.4, 0, 0.75, 0.2);

  /// Global shadow strength, 0.4 to 1.6 (Appearance settings).
  static double depth = 1.0;

  static Color lighten(Color c, double amount) =>
      Color.lerp(c, Colors.white, amount)!;
  static Color darken(Color c, double amount) =>
      Color.lerp(c, Colors.black, amount)!;

  static bool _isLightColor(Color c) =>
      ThemeData.estimateBrightnessForColor(c) == Brightness.light;

  /// Pure or near-pure black (the AMOLED background). Shadows vanish on
  /// it and a soft highlight reads as a grey smudge, so shapes there come
  /// from a faintly lifted face and a tight rim of light instead.
  static bool isBlack(Color c) => c.computeLuminance() < 0.002;

  static int _a(double v) => (v * depth).round().clamp(0, 255);

  static List<BoxShadow> raisedOn(Color base,
      {double intensity = 1.0, double distance = 5}) {
    final d = distance;
    if (_isLightColor(base)) {
      return [
        BoxShadow(
          color: darken(base, 0.24).withAlpha(_a(120 * intensity)),
          offset: Offset(d, d),
          blurRadius: d * 2.6,
        ),
        BoxShadow(
          color: lighten(base, 0.85).withAlpha(_a(230 * intensity)),
          offset: Offset(-d, -d),
          blurRadius: d * 2.6,
        ),
      ];
    }
    if (isBlack(base)) {
      // AMOLED: no dark shadow (nothing is darker than black), only a thin,
      // tight catch-light along the top-left edge.
      return [
        BoxShadow(
          color: Colors.white.withAlpha(_a(30 * intensity)),
          offset: Offset(-d * 0.25, -d * 0.25),
          blurRadius: d * 0.9,
          spreadRadius: -d * 0.1,
        ),
      ];
    }
    return [
      BoxShadow(
        color: darken(base, 0.62).withAlpha(_a(220 * intensity)),
        offset: Offset(d, d),
        blurRadius: d * 2.8,
      ),
      BoxShadow(
        color: lighten(base, 0.16).withAlpha(_a(150 * intensity)),
        offset: Offset(-d * 0.9, -d * 0.9),
        blurRadius: d * 2.4,
      ),
    ];
  }

  /// Light and dark come from the surface, not the accent (deriving them from the accent
  /// made a bright halo around play/subscribe buttons); a tight contact shadow in the
  /// accent's hue grounds it.
  static List<BoxShadow> accentShadows(Color surface, Color accent, double size) => [
        ...raisedOn(surface, distance: (size / 12).clamp(2.0, 6.0)),
        BoxShadow(
          color: darken(accent, 0.45).withAlpha(_a(80)),
          blurRadius: size * 0.2,
          offset: Offset(0, size * 0.07),
          spreadRadius: -size * 0.05,
        ),
      ];

  static Gradient accentConvex(Color accent) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [lighten(accent, 0.14), darken(accent, 0.12)],
      );

  static Gradient accentPressed(Color accent) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0, 0.45, 1],
        colors: [darken(accent, 0.30), darken(accent, 0.08), lighten(accent, 0.12)],
      );

  /// An accent element pushed into [surface] (pressed, or held "on"): an inset well
  /// in the accent's color, shaded dark at the top-left, light at the bottom-right.
  static BoxDecoration accentInset(
    Color surface,
    Color accent, {
    BoxShape shape = BoxShape.circle,
    double radius = 0,
  }) =>
      BoxDecoration(
        color: accent,
        shape: shape,
        borderRadius: shape == BoxShape.rectangle ? BorderRadius.circular(radius) : null,
        gradient: accentPressed(accent),
        border: Border.all(color: darken(accent, 0.38).withAlpha(_a(110)), width: 1),
        boxShadow: raisedOn(surface, intensity: 0.22, distance: 1.2),
      );

  static BoxDecoration accentCircle(BuildContext context, Color accent, double size,
          {bool pressed = false}) =>
      pressed
          ? accentInset(surface(context), accent)
          : BoxDecoration(
              color: accent,
              shape: BoxShape.circle,
              gradient: accentConvex(accent),
              border: Border.all(color: Colors.transparent, width: 1),
              boxShadow: accentShadows(surface(context), accent, size),
            );

  static List<BoxShadow> buttonOn(Color base) =>
      raisedOn(base, intensity: 1.15, distance: 6);

  static Gradient convexOn(Color base) {
    if (isBlack(base)) {
      // AMOLED: a face lifted just off the black, lit from the top-left.
      return const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1C1C20), Color(0xFF0A0A0C)],
      );
    }
    final light = _isLightColor(base);
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        lighten(base, light ? 0.18 : 0.05),
        darken(base, light ? 0.04 : 0.10),
      ],
    );
  }

  static BoxDecoration insetDecoration(Color base, {double radius = radiusMd}) {
    if (isBlack(base)) {
      // AMOLED: a well darker than any face, with its lit lower edge.
      return BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: [0.0, 0.6, 1.0],
          colors: [Color(0xFF000000), Color(0xFF050506), Color(0xFF17171A)],
        ),
        border: Border.all(color: Colors.white.withAlpha(_a(14)), width: 1),
      );
    }
    final light = _isLightColor(base);
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0.0, 0.5, 1.0],
        colors: [
          light ? darken(base, 0.13) : darken(base, 0.42),
          light ? darken(base, 0.03) : darken(base, 0.20),
          light ? lighten(base, 0.35) : lighten(base, 0.05),
        ],
      ),
    );
  }

  static BoxDecoration pressedDecoration(Color base, {double radius = radiusMd}) =>
      insetDecoration(base, radius: radius);

  static List<BoxShadow> lightRaised({double intensity = 1.0}) =>
      raisedOn(lightSurface, intensity: intensity);
  static List<BoxShadow> lightButton() => buttonOn(lightSurface);
  static List<BoxShadow> lightPressed() =>
      raisedOn(lightSurface, intensity: 0.35, distance: 2);
  static List<BoxShadow> lightInset() => lightPressed();

  static List<BoxShadow> darkRaised({double intensity = 1.0}) =>
      raisedOn(darkSurface, intensity: intensity);
  static List<BoxShadow> darkButton() => buttonOn(darkSurface);
  static List<BoxShadow> darkPressed() =>
      raisedOn(darkSurface, intensity: 0.35, distance: 2);
  static List<BoxShadow> darkInset() => darkPressed();

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static List<BoxShadow> raised(BuildContext context,
          {double intensity = 1.0, double distance = 5}) =>
      raisedOn(surface(context), intensity: intensity, distance: distance);

  static List<BoxShadow> button(BuildContext context) =>
      buttonOn(surface(context));

  static List<BoxShadow> pressed(BuildContext context) =>
      isDark(context) ? darkPressed() : lightPressed();

  static List<BoxShadow> inset(BuildContext context) => pressed(context);

  static BoxDecoration insetFor(BuildContext context,
          {Color? color, double radius = radiusMd}) =>
      insetDecoration(color ?? surface(context), radius: radius);

  static Color surface(BuildContext context) =>
      isDark(context) ? darkSurface : lightSurface;
  static Color background(BuildContext context) =>
      isDark(context) ? darkBackground : lightBackground;
  static Color onSurface(BuildContext context) =>
      isDark(context) ? darkOnSurface : lightOnSurface;
  static Color onSurfaceVariant(BuildContext context) =>
      isDark(context) ? darkOnSurfaceVariant : lightOnSurfaceVariant;
  static Color surfaceVariant(BuildContext context) =>
      isDark(context) ? darkSurfaceVariant : lightSurfaceVariant;

  static Color divider(BuildContext context) => isDark(context)
      ? Colors.white.withAlpha(18)
      : Colors.black.withAlpha(22);

  static Color shimmer(BuildContext context) =>
      isDark(context) ? Colors.white.withAlpha(14) : Colors.black.withAlpha(10);
  static Color shimmerHighlight(BuildContext context) =>
      isDark(context) ? Colors.white.withAlpha(34) : Colors.white.withAlpha(160);

  /// On light pages the tint is denser: a thin frost over colorful artwork lets the
  /// colors bleed through and wash out the text.
  static Color glassTint(BuildContext context, {double opacity = 0.55}) =>
      background(context).withValues(
        alpha: isDark(context) ? opacity : (opacity * 1.12 + 0.03).clamp(0.0, 0.96),
      );

  static Border glassBorder(BuildContext context) => Border.all(
        color: (isDark(context) ? Colors.white : Colors.white)
            .withAlpha(isDark(context) ? 26 : 120),
        width: 1,
      );

  static ImageFilter glassBlur([double sigma = 24]) =>
      ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);

  static TextStyle display(BuildContext context,
          {double size = 22, Color? color, double letterSpacing = 1}) =>
      TextStyle(
        fontFamily: fontFamilyDisplay,
        fontSize: size,
        fontWeight: FontWeight.w800,
        height: 1.15,
        letterSpacing: letterSpacing,
        color: color ?? onSurface(context),
      );

  static TextStyle body(BuildContext context,
          {double size = 14,
          FontWeight weight = FontWeight.w400,
          Color? color,
          double height = 1.35}) =>
      TextStyle(
        fontFamily: fontFamilyBody,
        fontSize: size,
        fontWeight: weight,
        height: height,
        color: color ?? onSurface(context),
      );

  static TextStyle caption(BuildContext context, {double size = 12, Color? color}) =>
      body(context, size: size, color: color ?? onSurfaceVariant(context));

  static TextStyle label(BuildContext context, {Color? color}) => TextStyle(
        fontFamily: fontFamilyDisplay,
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 2,
        color: color ?? accentColor(context),
      );
}
