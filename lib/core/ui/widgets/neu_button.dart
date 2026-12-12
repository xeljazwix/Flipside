import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/neumorphic_theme.dart';
import '../kit/glass_face.dart';

class NeuButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? textColor;
  final bool isAccent;

  final bool isHeld;
  final double? width;
  final double? height;
  final bool expanded;

  const NeuButton({
    super.key,
    required this.child,
    this.onPressed,
    this.borderRadius = NeuTheme.radiusMd,
    this.padding = const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
    this.color,
    this.textColor,
    this.isAccent = false,
    this.isHeld = false,
    this.width,
    this.height,
    this.expanded = false,
  });

  const NeuButton.accent({
    super.key,
    required this.child,
    this.onPressed,
    this.borderRadius = NeuTheme.radiusMd,
    this.padding = const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
    this.color,
    this.textColor,
    this.isHeld = false,
    this.width,
    this.height,
    this.expanded = false,
  }) : isAccent = true;

  @override
  State<NeuButton> createState() => _NeuButtonState();
}

class _NeuButtonState extends State<NeuButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final accent = NeuTheme.accentColor(context);
    final base = widget.color ?? (widget.isAccent ? accent : NeuTheme.surface(context));
    final fg = widget.textColor ??
        (widget.isAccent ? NeuTheme.onAccent(base) : NeuTheme.onSurface(context));

    final surface = NeuTheme.surface(context);
    final pressed = _down || widget.isHeld;
    final radius = widget.borderRadius;
    // Accent buttons take their light/shadow pair from the surface below
    // (see NeuTheme.accentShadows) instead of glowing in their own color;
    // pressed or held, every button sinks into a proper inset well.
    final BoxDecoration decoration;
    if (GlassScope.of(context)) {
      decoration = widget.isAccent
          ? GlassFace.accent(base, pressed: pressed ? 1 : 0, radius: radius)
          : GlassFace.raised(context, pressed: pressed ? 1 : 0, radius: radius);
    } else if (pressed) {
      decoration = widget.isAccent
          ? NeuTheme.accentInset(surface, base, shape: BoxShape.rectangle, radius: radius)
          : NeuTheme.insetDecoration(base, radius: radius).copyWith(
              color: base,
              border: Border.all(color: Colors.transparent, width: 1),
              boxShadow: NeuTheme.raisedOn(base, intensity: 0.22, distance: 1.2),
            );
    } else {
      decoration = BoxDecoration(
        color: base,
        gradient: widget.isAccent ? NeuTheme.accentConvex(base) : NeuTheme.convexOn(base),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: Colors.transparent, width: 1),
        boxShadow: !enabled
            ? NeuTheme.raisedOn(widget.isAccent ? surface : base, intensity: 0.3, distance: 1.5)
            : widget.isAccent
                ? NeuTheme.accentShadows(surface, base, widget.height ?? 52)
                : NeuTheme.buttonOn(base),
      );
    }

    Widget content = DefaultTextStyle.merge(
      style: TextStyle(
        color: fg,
        fontFamily: NeuTheme.fontFamilyBody,
        fontWeight: FontWeight.w700,
        fontSize: 15,
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: fg, size: 20),
        child: widget.child,
      ),
    );

    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapUp: enabled ? (_) => setState(() => _down = false) : null,
      onTapCancel: enabled ? () => setState(() => _down = false) : null,
      onTap: enabled
          ? () {
              HapticFeedback.lightImpact();
              widget.onPressed!();
            }
          : null,
      child: AnimatedScale(
        scale: _down ? 0.96 : 1,
        duration: NeuTheme.animFast,
        child: AnimatedOpacity(
          opacity: enabled ? 1 : 0.5,
          duration: NeuTheme.animFast,
          child: AnimatedContainer(
            duration: NeuTheme.animFast,
            width: widget.expanded ? double.infinity : widget.width,
            height: widget.height,
            padding: widget.padding,
            decoration: decoration,
            child: Center(widthFactor: 1, heightFactor: 1, child: content),
          ),
        ),
      ),
    );
  }
}
