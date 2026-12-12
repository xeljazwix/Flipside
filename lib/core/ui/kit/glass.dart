import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/neumorphic_theme.dart';
import 'glass_face.dart';
import 'liquid.dart';

/// Frosted glass panel: blurs what is behind it and tints it with the
/// surface color, with a hairline light border. With liquid glass on, it is a
/// refracting liquid glass panel instead.
class Glass extends ConsumerWidget {
  final Widget child;
  final double radius;
  final double sigma;
  final double opacity;
  final EdgeInsetsGeometry? padding;
  final bool border;
  final BorderRadius? borderRadius;

  final LiquidTarget liquid;

  const Glass({
    super.key,
    required this.child,
    this.radius = NeuTheme.radiusXl,
    this.sigma = 26,
    this.opacity = 0.62,
    this.padding,
    this.border = true,
    this.borderRadius,
    this.liquid = LiquidTarget.sheets,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final br = borderRadius ?? BorderRadius.circular(radius);
    // Liquid glass needs something behind it to refract: panels that pass
    // sigma 0 sit on an already blurred or static background and stay
    // tint-only.
    if (sigma > 0 && ref.watch(liquidTargetProvider(liquid))) {
      // Frosted panels need a dense tint; liquid glass stays mostly clear.
      // On light pages dark text behind the glass shows through a clear
      // pane and fights the panel's own text (sheets with lists, the
      // message bar), so light glass is denser and more frosted.
      final light = !NeuTheme.isDark(context);
      return LiquidPanel(
        radius: br.topLeft.x,
        tint: opacity * (light ? 0.75 : 0.35),
        blur: light ? (sigma / 4).clamp(3.0, 7.0) : (sigma / 8).clamp(1.5, 5.0),
        padding: padding,
        child: GlassScope(child: child),
      );
    }
    final panel = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: br,
        color: NeuTheme.glassTint(context, opacity: opacity),
        border: border ? NeuTheme.glassBorder(context) : null,
      ),
      // Controls on this panel draw as glass too.
      child: GlassScope(child: child),
    );
    // A live backdrop blur is re-rendered on every frame in which anything
    // behind it changes. Panels that sit on an already blurred or static
    // background pass sigma 0 and get the tint only.
    if (sigma <= 0) return panel;
    return ClipRRect(
      borderRadius: br,
      // Grouped: panels under one BackdropGroup (the app shell) share a
      // single backdrop capture instead of one each.
      child: BackdropFilter.grouped(
        filter: NeuTheme.glassBlur(sigma),
        child: panel,
      ),
    );
  }
}
