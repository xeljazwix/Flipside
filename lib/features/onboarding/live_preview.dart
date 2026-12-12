import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/appearance_provider.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/glass.dart';
import '../../core/ui/widgets/neu_container.dart';

/// A small Home screen drawn with the real kit pieces and the current
/// theme, so it changes the moment a look setting does: theme, tint,
/// AMOLED, accent, depth and glass navigation.
///
/// The screen is laid out at phone size (360 x 600) and scaled down to fit,
/// so shadows, glass and type look the way they will in the app.
class LivePreview extends StatelessWidget {
  final double height;
  const LivePreview({super.key, this.height = 300});

  static const _screen = Size(360, 600);

  @override
  Widget build(BuildContext context) {
    final width = height * _screen.width / _screen.height;
    return NeuContainer(
      width: width + 12,
      height: height + 12,
      borderRadius: 30,
      distance: 8,
      padding: const EdgeInsets.all(6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: FittedBox(
          child: SizedBox.fromSize(size: _screen, child: const _MockHome()),
        ),
      ),
    );
  }
}

class _MockHome extends ConsumerWidget {
  const _MockHome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = ref.watch(appearanceProvider.select((a) => a.glassChrome));
    final accent = NeuTheme.accentColor(context);
    final bg = NeuTheme.background(context);

    return AnimatedContainer(
      duration: NeuTheme.animDuration,
      curve: NeuTheme.animCurve,
      color: bg,
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 34, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('HOME', style: NeuTheme.display(context, size: 28)),
                    ),
                    NeuContainer(
                      width: 40,
                      height: 40,
                      borderRadius: 20,
                      distance: 4,
                      child: Icon(Icons.person_rounded,
                          size: 20, color: NeuTheme.onSurfaceVariant(context)),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    for (final (i, label) in const ['Relax', 'Energize', 'Focus'].indexed) ...[
                      if (i > 0) const SizedBox(width: 10),
                      NeuContainer(
                        borderRadius: 18,
                        distance: 4,
                        isPressed: i == 0,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                        child: Text(label,
                            style: NeuTheme.body(context,
                                size: 13,
                                weight: FontWeight.w600,
                                color: i == 0 ? accent : null)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 24),
                Text('Quick picks', style: NeuTheme.display(context, size: 17)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (final (i, title) in const ['Night Drive', 'Soft Focus', 'Sunday'].indexed) ...[
                      if (i > 0) const SizedBox(width: 14),
                      _MockCard(title: title, hueShift: i * 48.0),
                    ],
                  ],
                ),
                const SizedBox(height: 18),
                for (final (i, t) in const [
                  ('Paper Planes', 'The Weekend Club', '3:24'),
                  ('Afterglow', 'Lumen', '4:02'),
                ].indexed)
                  _MockTrack(title: t.$1, artist: t.$2, length: t.$3, hueShift: 150.0 + i * 60),
              ],
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 18,
            child: Column(
              children: [
                _Chrome(
                  glass: glass,
                  radius: 24,
                  child: Row(
                    children: [
                      const _Art(size: 36, radius: 10, hueShift: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Paper Planes',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NeuTheme.body(context, size: 13, weight: FontWeight.w700)),
                            Text('The Weekend Club',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NeuTheme.caption(context, size: 11)),
                          ],
                        ),
                      ),
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                        child: Icon(Icons.play_arrow_rounded,
                            size: 22, color: NeuTheme.onAccentColor(context)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _Chrome(
                        glass: glass,
                        radius: 28,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                              decoration: BoxDecoration(
                                color: accent.withAlpha(40),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.home_rounded, size: 20, color: accent),
                                  const SizedBox(width: 6),
                                  Text('Home',
                                      style: NeuTheme.body(context,
                                          size: 12, weight: FontWeight.w700, color: accent)),
                                ],
                              ),
                            ),
                            Icon(Icons.search_rounded,
                                size: 22, color: NeuTheme.onSurfaceVariant(context)),
                            Icon(Icons.library_music_rounded,
                                size: 22, color: NeuTheme.onSurfaceVariant(context)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _Chrome(
                      glass: glass,
                      radius: 26,
                      padding: const EdgeInsets.all(9),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            center: const Alignment(-0.3, -0.4),
                            colors: [_lighter(accent), accent],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Color _lighter(Color c) {
  final hsl = HSLColor.fromColor(c);
  return hsl.withLightness((hsl.lightness + 0.25).clamp(0.0, 0.9)).toColor();
}

/// The nav and mini player: glass when glass navigation is on, raised
/// neumorphic otherwise, as in the app.
class _Chrome extends StatelessWidget {
  final bool glass;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Widget child;
  const _Chrome({
    required this.glass,
    required this.radius,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(8, 8, 8, 8),
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: NeuTheme.animDuration,
      child: glass
          ? Glass(
              key: const ValueKey('glass'),
              radius: radius,
              sigma: 18,
              liquid: LiquidTarget.navigation,
              padding: padding,
              child: child,
            )
          : NeuContainer(
              key: const ValueKey('neu'),
              borderRadius: radius,
              distance: 6,
              padding: padding,
              child: child,
            ),
    );
  }
}

/// Placeholder artwork in shades of the accent, so it follows the chosen
/// color too.
class _Art extends StatelessWidget {
  final double size;
  final double radius;
  final double hueShift;
  const _Art({required this.size, required this.radius, required this.hueShift});

  @override
  Widget build(BuildContext context) {
    final hsl = HSLColor.fromColor(NeuTheme.accentColor(context));
    Color shade(double shift, double light) => hsl
        .withHue((hsl.hue + hueShift + shift) % 360)
        .withLightness(light)
        .toColor();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [shade(0, 0.72), shade(36, 0.48)],
        ),
      ),
    );
  }
}

class _MockCard extends StatelessWidget {
  final String title;
  final double hueShift;
  const _MockCard({required this.title, required this.hueShift});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 96,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NeuContainer(
            width: 96,
            height: 96,
            borderRadius: 18,
            distance: 5,
            padding: const EdgeInsets.all(5),
            child: _Art(size: 86, radius: 13, hueShift: hueShift),
          ),
          const SizedBox(height: 9),
          Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NeuTheme.body(context, size: 12.5, weight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _MockTrack extends StatelessWidget {
  final String title;
  final String artist;
  final String length;
  final double hueShift;
  const _MockTrack({
    required this.title,
    required this.artist,
    required this.length,
    required this.hueShift,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          _Art(size: 46, radius: 11, hueShift: hueShift),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: NeuTheme.body(context, size: 14, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(artist, style: NeuTheme.caption(context, size: 12)),
              ],
            ),
          ),
          Text(length, style: NeuTheme.caption(context, size: 12)),
        ],
      ),
    );
  }
}
