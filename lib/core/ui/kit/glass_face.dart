import 'package:flutter/widgets.dart';

import '../../theme/neumorphic_theme.dart';

/// Marks a glass surface: the kit's controls inside it ([NeuButton],
/// [NeuIconButton], [NeuContainer], [NeuTextField], [NeuSwitch]) drop their
/// neumorphic shadows and draw as glass, so a frosted panel never carries
/// solid neumorphic buttons. [Glass] adds it to its child, and the player
/// chrome adds it around the nav and mini player when they are glass.
class GlassScope extends InheritedWidget {
  final bool enabled;
  const GlassScope({super.key, this.enabled = true, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassScope>()?.enabled ?? false;

  @override
  bool updateShouldNotify(GlassScope old) => old.enabled != enabled;
}

/// The looks of controls on glass: no shadows of their own, a translucent
/// face that catches light at the top, and a hairline rim.
abstract final class GlassFace {
  static const _white = Color(0xFFFFFFFF);
  static const _black = Color(0xFF000000);

  /// A raised glass control (button, chip, card). [pressed] (0..1) sinks
  /// it: the sheen flips and the face darkens.
  static BoxDecoration raised(
    BuildContext context, {
    double pressed = 0,
    double radius = NeuTheme.radiusMd,
    BoxShape shape = BoxShape.rectangle,
  }) {
    final dark = NeuTheme.isDark(context);
    final top = _white.withValues(alpha: dark ? 0.16 : 0.62);
    final bottom = _white.withValues(alpha: dark ? 0.05 : 0.28);
    final sunk = _black.withValues(alpha: dark ? 0.20 : 0.07);
    return BoxDecoration(
      shape: shape,
      borderRadius: shape == BoxShape.circle ? null : BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(top, sunk, pressed)!,
          Color.lerp(bottom, top.withValues(alpha: top.a * 0.5), pressed)!,
        ],
      ),
      border: Border.all(
        color: _white.withValues(alpha: (dark ? 0.16 : 0.75) * (1 - pressed * 0.5)),
        width: 1,
      ),
    );
  }

  static BoxDecoration well(BuildContext context, {double radius = NeuTheme.radiusMd}) {
    final dark = NeuTheme.isDark(context);
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          _black.withValues(alpha: dark ? 0.28 : 0.08),
          _black.withValues(alpha: dark ? 0.16 : 0.03),
        ],
      ),
      border: Border.all(color: _white.withValues(alpha: dark ? 0.10 : 0.55), width: 1),
    );
  }

  /// An accent glass control: the accent seen through glass, with a light
  /// sheen at the top and a soft colored glow under it instead of
  /// neumorphic shadows.
  static BoxDecoration accent(
    Color accent, {
    double pressed = 0,
    double radius = NeuTheme.radiusMd,
    BoxShape shape = BoxShape.rectangle,
  }) {
    return BoxDecoration(
      shape: shape,
      borderRadius: shape == BoxShape.circle ? null : BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.lerp(NeuTheme.lighten(accent, 0.22), accent, pressed)!.withValues(alpha: 0.92),
          Color.lerp(accent, NeuTheme.darken(accent, 0.12), pressed)!.withValues(alpha: 0.86),
        ],
      ),
      border: Border.all(color: _white.withValues(alpha: 0.30 * (1 - pressed * 0.6)), width: 1),
      boxShadow: [
        BoxShadow(
          color: accent.withValues(alpha: 0.30 * (1 - pressed)),
          blurRadius: 16,
          offset: const Offset(0, 5),
        ),
      ],
    );
  }
}
