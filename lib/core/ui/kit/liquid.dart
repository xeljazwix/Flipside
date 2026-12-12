import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import '../../theme/appearance_provider.dart';
import '../../theme/neumorphic_theme.dart';

export '../../theme/appearance_provider.dart' show LiquidTarget;

/// Liquid glass is on in Settings and usable: it builds on frosted glass, so
/// it needs Glass navigation on too (the switch is greyed out without it).
/// Neumorphic surfaces are never affected.
final liquidGlassProvider = Provider<bool>(
  (ref) => ref.watch(appearanceProvider.select((a) => a.liquidGlass && a.glassChrome)),
);

final liquidTargetProvider = Provider.family<bool, LiquidTarget>(
  (ref, t) =>
      ref.watch(liquidGlassProvider) &&
      ref.watch(appearanceProvider.select((a) => a.liquidTargets.contains(t))),
);

/// Marks a group of buttons (album actions, player controls) as one
/// [LiquidTarget]: every `NeuIconButton` inside turns into a liquid glass
/// disc while that part is switched on.
class LiquidScope extends InheritedWidget {
  final LiquidTarget target;
  const LiquidScope({super.key, required this.target, required super.child});

  static LiquidTarget? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LiquidScope>()?.target;

  @override
  bool updateShouldNotify(LiquidScope old) => old.target != target;
}

/// The full refraction pipeline (bent, magnified edges, specular rim,
/// dispersion). The package's default "standard" tier is a flat 2D
/// approximation that reads as plain glass; premium falls back to it by
/// itself on renderers that cannot run it.
const liquidQuality = lg.GlassQuality.premium;

/// Flipside's liquid glass material. Mostly clear, so what is behind shows
/// through and bends at the rim, with a light frost and a faint tint of the
/// page color. [tint] (0–1) raises the tint where text must stay readable
/// over anything (toasts, sheets); [color] replaces the page-color tint.
lg.LiquidGlassSettings liquidSettings(
  BuildContext context, {
  double tint = 0.2,
  double blur = 2.5,
  double thickness = 32,
  Color? color,
  double visibility = 1,
}) {
  final dark = NeuTheme.isDark(context);
  return lg.LiquidGlassSettings(
    visibility: visibility.clamp(0.0, 1.0),
    glassColor: color ?? NeuTheme.glassTint(context, opacity: tint.clamp(0.0, 0.9)),
    blur: blur,
    thickness: thickness,
    // Strong bend toward the rim: the "liquid" lens at the edges.
    refractiveIndex: 1.45,
    lensModel: lg.GlassLensModel.spherical,
    chromaticAberration: 0.25,
    // Light pages: less boost and glare, which otherwise bleach what is
    // behind the glass and wash out text and accents.
    saturation: dark ? 1.6 : 1.3,
    lightIntensity: dark ? 0.7 : 0.6,
    ambientStrength: dark ? 0.06 : 0.04,
    ambientRim: 0.25,
    fresnelStrength: 1.0,
    rimLight: 0.35,
    rimShade: dark ? 0.15 : 0.25,
    specularSharpness: lg.GlassSpecularSharpness.medium,
    // Neumorphic shadows already lift the chrome; keep the glass's own soft.
    shadowElevation: 0.4,
  );
}

class LiquidPanel extends StatelessWidget {
  final Widget child;
  final double radius;
  final double tint;
  final double blur;
  final double thickness;
  final EdgeInsetsGeometry? padding;

  final Color? color;

  /// 0–1: fades the glass in (scales its thickness, light and tint).
  final double visibility;

  final bool oval;

  /// Bottom corners' radius when it differs from the top ones ([radius]),
  /// e.g. a bar whose top follows the screen corners and whose bottom is
  /// straight.
  final double? bottomRadius;

  const LiquidPanel({
    super.key,
    required this.child,
    this.radius = 24,
    this.tint = 0.2,
    this.blur = 2.5,
    this.thickness = 32,
    this.padding,
    this.color,
    this.visibility = 1,
    this.oval = false,
    this.bottomRadius,
  });

  @override
  Widget build(BuildContext context) {
    return lg.GlassContainer(
      useOwnLayer: true,
      quality: liquidQuality,
      shape: oval
          ? const lg.LiquidOval()
          : bottomRadius != null && bottomRadius != radius
              ? lg.LiquidVerticalRoundedSuperellipse(
                  topRadius: radius,
                  bottomRadius: bottomRadius!,
                )
              : (radius <= 0
                  ? const lg.LiquidRoundedRectangle(borderRadius: 0)
                  : lg.LiquidRoundedSuperellipse(borderRadius: radius)),
      settings: liquidSettings(
        context,
        tint: tint,
        blur: blur,
        thickness: thickness,
        color: color,
        visibility: visibility,
      ),
      padding: padding,
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// The selected-tab lens of the liquid glass navigation: a clear, thick glass
/// capsule that magnifies what is under it.
class LiquidLens extends StatelessWidget {
  final double radius;
  final Color? tint;
  const LiquidLens({super.key, this.radius = 26, this.tint});

  @override
  Widget build(BuildContext context) {
    final accent = tint ?? NeuTheme.accentColor(context);
    return lg.GlassContainer(
      useOwnLayer: true,
      quality: liquidQuality,
      shape: lg.LiquidRoundedSuperellipse(borderRadius: radius),
      settings: liquidSettings(context, tint: 0, blur: 0, thickness: 26).copyWith(
        glassColor: accent.withAlpha(NeuTheme.isDark(context) ? 40 : 30),
        refractiveIndex: 1.6,
        lightIntensity: 1.1,
        rimLight: 0.6,
      ),
      clipBehavior: Clip.antiAlias,
      child: const SizedBox.expand(),
    );
  }
}

/// The seek bar's handle as liquid glass: a small circle at rest that squishes
/// into a clear capsule magnifying the track while pressed, and wobbles back
/// into a circle on release.
class LiquidThumb extends StatelessWidget {
  final bool pressed;
  const LiquidThumb({super.key, required this.pressed});

  static const circle = 22.0;
  static const capsule = Size(48, 30);

  /// Room for the largest overshoot, so the handle never shifts while it
  /// wobbles (it stays centered on the playhead).
  static const box = Size(60, 36);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: box.width,
      height: box.height,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: pressed ? 1 : 0),
        duration: const Duration(milliseconds: 620),
        curve: Curves.elasticOut,
        builder: (context, t, child) {
          // Past either end (the spring's overshoot) it stretches one way
          // and flattens the other, keeping its volume: the squish.
          final over = t - t.clamp(0.0, 1.0);
          final p = t.clamp(0.0, 1.0);
          final width = circle + (capsule.width - circle) * p + 34 * over;
          final height = circle + (capsule.height - circle) * p - 22 * over;
          return Center(
            child: SizedBox(
              width: width.clamp(12.0, box.width),
              height: height.clamp(12.0, box.height),
              child: child,
            ),
          );
        },
        child: lg.GlassContainer(
          useOwnLayer: true,
          quality: liquidQuality,
          shape: const lg.LiquidOval(),
          settings: liquidSettings(context, tint: 0, blur: 0, thickness: 14).copyWith(
            glassColor: Colors.white.withAlpha(NeuTheme.isDark(context) ? 22 : 48),
            refractiveIndex: 1.7,
            lightIntensity: 1.2,
            rimLight: 0.7,
            shadowElevation: 1.0,
          ),
          clipBehavior: Clip.antiAlias,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// A round liquid glass button face (see [LiquidScope]). [accent] fills it
/// with a strong accent tint, for the primary play button; [held] tints it
/// lightly, for toggles that are on.
class LiquidDisc extends StatelessWidget {
  final double size;
  final Widget icon;
  final bool accent;
  final bool held;
  const LiquidDisc({
    super.key,
    required this.size,
    required this.icon,
    this.accent = false,
    this.held = false,
  });

  /// The tint of an accent disc. On light pages the glass's own light
  /// bleaches it, so it is deeper and denser there.
  static Color accentTint(BuildContext context) {
    final a = NeuTheme.accentColor(context);
    return NeuTheme.isDark(context) ? a.withAlpha(200) : NeuTheme.darken(a, 0.12).withAlpha(240);
  }

  static Color accentFace(BuildContext context) =>
      Color.alphaBlend(accentTint(context), NeuTheme.background(context));

  @override
  Widget build(BuildContext context) {
    final a = NeuTheme.accentColor(context);
    return SizedBox.square(
      dimension: size,
      child: LiquidPanel(
        oval: true,
        blur: 1.5,
        thickness: size > 64 ? 34 : 26,
        color: accent
            ? accentTint(context)
            : held
            ? a.withAlpha(NeuTheme.isDark(context) ? 60 : 46)
            : null,
        tint: 0.1,
        child: Center(child: icon),
      ),
    );
  }
}
