import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/neumorphic_theme.dart';
import '../kit/glass_face.dart';

class NeuContainer extends StatefulWidget {
  final Widget? child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final double borderRadius;
  final bool isPressed;
  final bool isInset;
  final double intensity;
  final Color? color;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  final double distance;

  final bool clip;

  const NeuContainer({
    super.key,
    this.child,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.borderRadius = NeuTheme.radiusMd,
    this.isPressed = false,
    this.isInset = false,
    this.intensity = 1.0,
    this.color,
    this.onTap,
    this.onLongPress,
    this.distance = 5,
    this.clip = false,
  });

  @override
  State<NeuContainer> createState() => _NeuContainerState();
}

class _NeuContainerState extends State<NeuContainer> {
  bool _down = false;

  bool get _interactive => widget.onTap != null || widget.onLongPress != null;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.color ?? NeuTheme.surface(context);
    final pressed = widget.isPressed || _down;
    final radius = BorderRadius.circular(widget.borderRadius);

    final BoxDecoration deco;
    if (GlassScope.of(context)) {
      deco = widget.isInset
          ? GlassFace.well(context, radius: widget.borderRadius)
          : GlassFace.raised(context, pressed: pressed ? 1 : 0, radius: widget.borderRadius);
    } else if (widget.isInset || pressed) {
      deco = NeuTheme.insetDecoration(base, radius: widget.borderRadius)
          .copyWith(
        boxShadow: pressed && !widget.isInset
            ? NeuTheme.raisedOn(base,
                intensity: 0.25 * widget.intensity, distance: 1.5)
            : const [],
      );
    } else {
      deco = BoxDecoration(
        color: base,
        gradient: NeuTheme.convexOn(base),
        borderRadius: radius,
        boxShadow: NeuTheme.raisedOn(base,
            intensity: widget.intensity, distance: widget.distance),
      );
    }

    Widget box = AnimatedContainer(
      duration: NeuTheme.animFast,
      curve: Curves.easeOut,
      width: widget.width,
      height: widget.height,
      margin: widget.margin,
      padding: widget.padding,
      decoration: deco,
      clipBehavior: widget.clip ? Clip.antiAlias : Clip.none,
      child: widget.child,
    );

    if (!_interactive) return box;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _set(false);
              HapticFeedback.mediumImpact();
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _down ? 0.97 : 1,
        duration: NeuTheme.animFast,
        curve: Curves.easeOut,
        child: box,
      ),
    );
  }
}
