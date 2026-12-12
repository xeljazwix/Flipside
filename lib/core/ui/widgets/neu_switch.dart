import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/neumorphic_theme.dart';
import '../kit/glass_face.dart';

class NeuSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  const NeuSwitch({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final base = NeuTheme.surface(context);
    final accent = NeuTheme.accentColor(context);
    final onGlass = GlassScope.of(context);
    final dark = NeuTheme.isDark(context);
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onChanged(!value);
      },
      child: AnimatedContainer(
        duration: NeuTheme.animDuration,
        width: 54,
        height: 30,
        padding: const EdgeInsets.all(3),
        decoration: onGlass
            ? (value
                  ? GlassFace.accent(
                      accent,
                      radius: 15,
                    ).copyWith(boxShadow: const [])
                  : GlassFace.well(context, radius: 15))
            : NeuTheme.insetDecoration(base, radius: 15).copyWith(
                gradient: value
                    ? LinearGradient(colors: [accent.withAlpha(150), accent])
                    : null,
              ),
        child: AnimatedAlign(
          duration: NeuTheme.animDuration,
          curve: NeuTheme.springCurve,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 24,
            height: 24,
            decoration: onGlass
                // A bright glass bead.
                ? BoxDecoration(
                    shape: BoxShape.circle,
                    color: dark
                        ? NeuTheme.onSurface(context)
                        : NeuTheme.surface(context),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(dark ? 90 : 40),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  )
                : BoxDecoration(
                    color: base,
                    gradient: NeuTheme.convexOn(base),
                    shape: BoxShape.circle,
                    boxShadow: NeuTheme.raisedOn(
                      base,
                      intensity: 0.8,
                      distance: 2,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
