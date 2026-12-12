import 'package:flutter/material.dart';
import '../../theme/neumorphic_theme.dart';
import '../kit/glass_face.dart';

class NeuTextField extends StatelessWidget {
  final TextEditingController? controller;
  final String? hintText;
  final String? labelText;
  final IconData? prefixIcon;
  final IconData? suffixIcon;
  final VoidCallback? onSuffixTap;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool obscureText;
  final TextInputType? keyboardType;
  final int maxLines;

  /// Grows from this many lines up to [maxLines] (fixed at [maxLines] when
  /// null).
  final int? minLines;
  final TextCapitalization textCapitalization;
  final TextInputAction? textInputAction;
  final bool autofocus;
  final FocusNode? focusNode;
  final double borderRadius;

  const NeuTextField({
    super.key,
    this.controller,
    this.hintText,
    this.labelText,
    this.prefixIcon,
    this.suffixIcon,
    this.onSuffixTap,
    this.onChanged,
    this.onSubmitted,
    this.obscureText = false,
    this.keyboardType,
    this.maxLines = 1,
    this.minLines,
    this.textCapitalization = TextCapitalization.none,
    this.textInputAction,
    this.autofocus = false,
    this.focusNode,
    this.borderRadius = NeuTheme.radiusMd,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? NeuTheme.darkOnSurface : NeuTheme.lightOnSurface;
    final hintColor = isDark
        ? NeuTheme.darkOnSurfaceVariant
        : NeuTheme.lightOnSurfaceVariant;

    final shadows = isDark ? NeuTheme.darkInset() : NeuTheme.lightInset();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (labelText != null) ...[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              labelText!,
              style: TextStyle(
                fontFamily: NeuTheme.fontFamilyBody,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ),
        ],
        Container(
          decoration: GlassScope.of(context)
              ? GlassFace.well(context, radius: borderRadius)
              : BoxDecoration(
                  color: isDark
                      ? NeuTheme.darkSurface.withAlpha((0.8 * 255).round())
                      : NeuTheme.lightSurfaceVariant,
                  borderRadius: BorderRadius.circular(borderRadius),
                  boxShadow: shadows,
                ),
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            obscureText: obscureText,
            keyboardType: keyboardType,
            maxLines: maxLines,
            minLines: minLines,
            textCapitalization: textCapitalization,
            textInputAction: textInputAction,
            autofocus: autofocus,
            style: TextStyle(
              fontFamily: NeuTheme.fontFamilyBody,
              fontSize: 15,
              fontWeight: FontWeight.w400,
              color: textColor,
            ),
            cursorColor: NeuTheme.accentColor(context),
            decoration: InputDecoration(
              hintText: hintText,
              hintStyle: TextStyle(
                fontFamily: NeuTheme.fontFamilyBody,
                fontSize: 15,
                fontWeight: FontWeight.w400,
                color: hintColor.withAlpha((0.6 * 255).round()),
              ),
              prefixIcon: prefixIcon != null
                  ? Icon(prefixIcon, color: hintColor, size: 20)
                  : null,
              suffixIcon: suffixIcon != null
                  ? GestureDetector(
                      onTap: onSuffixTap,
                      child: Icon(suffixIcon, color: hintColor, size: 20),
                    )
                  : null,
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
