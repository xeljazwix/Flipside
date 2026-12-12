import 'package:flutter/material.dart';
import '../../theme/neumorphic_theme.dart';

class NeuListTile extends StatefulWidget {
  final Widget? leading;
  final Widget? title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final EdgeInsetsGeometry margin;

  const NeuListTile({
    super.key,
    this.leading,
    this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.padding = const EdgeInsets.all(12),
    this.borderRadius = NeuTheme.radiusMd,
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
  });

  @override
  State<NeuListTile> createState() => _NeuListTileState();
}

class _NeuListTileState extends State<NeuListTile> {
  bool _isPressed = false;

  void _handleTapDown(TapDownDetails _) {
    if (widget.onTap != null || widget.onLongPress != null) {
      setState(() => _isPressed = true);
    }
  }

  void _handleTapUp(TapUpDetails _) {
    setState(() => _isPressed = false);
    widget.onTap?.call();
  }

  void _handleTapCancel() {
    setState(() => _isPressed = false);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark ? NeuTheme.darkSurface : NeuTheme.lightSurface;

    final decoration = _isPressed
        ? NeuTheme.pressedDecoration(baseColor, radius: widget.borderRadius)
        : BoxDecoration(
            color: baseColor,
            borderRadius: BorderRadius.circular(widget.borderRadius),
            boxShadow: NeuTheme.raisedOn(baseColor, intensity: 0.7),
          );

    return GestureDetector(
      onTapDown: _handleTapDown,
      onTapUp: _handleTapUp,
      onTapCancel: _handleTapCancel,
      onLongPress: widget.onLongPress,
      child: AnimatedContainer(
        duration: NeuTheme.animDuration,
        curve: NeuTheme.animCurve,
        margin: widget.margin,
        padding: widget.padding,
        decoration: decoration,
        child: Row(
          children: [
            if (widget.leading != null) ...[
              widget.leading!,
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.title != null)
                    DefaultTextStyle(
                      style: TextStyle(
                        fontFamily: NeuTheme.fontFamilyBody,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? NeuTheme.darkOnSurface
                            : NeuTheme.lightOnSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      child: widget.title!,
                    ),
                  if (widget.subtitle != null) ...[
                    const SizedBox(height: 2),
                    DefaultTextStyle(
                      style: TextStyle(
                        fontFamily: NeuTheme.fontFamilyBody,
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: isDark
                            ? NeuTheme.darkOnSurfaceVariant
                            : NeuTheme.lightOnSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      child: widget.subtitle!,
                    ),
                  ],
                ],
              ),
            ),
            if (widget.trailing != null) ...[
              const SizedBox(width: 8),
              widget.trailing!,
            ],
          ],
        ),
      ),
    );
  }
}
