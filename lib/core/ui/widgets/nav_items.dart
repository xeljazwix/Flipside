import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../theme/neumorphic_theme.dart';
import '../kit/liquid.dart';

/// The bottom navigation tabs. The selected tab widens into a recessed pill
/// with its name beside the icon; the others shrink to just their icon.
///
/// While compact (1) the names fold away, the tabs share the width evenly and
/// the pill shrinks into a round lens around the selected icon.
///
/// Draws no background: the player chrome paints the nav (it can be fused
/// with the mini player into one shape).
class NavItems extends StatefulWidget {
  final int index;
  final ValueChanged<int> onTap;

  /// The chrome is frosted glass or artwork: the selected pill becomes a
  /// tinted lens, since neumorphic inset shadows need a solid surface.
  final bool glass;

  /// Liquid glass chrome: the selected pill is a clear liquid glass lens
  /// that wobbles into place, like Apple's liquid glass tab bars.
  final bool liquid;

  /// 0 = full nav, 1 = slim icon-only nav. Driven frame by frame by the
  /// chrome, so it is not animated again here.
  final double compact;

  const NavItems({
    super.key,
    required this.index,
    required this.onTap,
    this.glass = false,
    this.liquid = false,
    this.compact = 0,
  });

  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, 'Home'),
    (Icons.search_rounded, Icons.manage_search_rounded, 'Search'),
    (Icons.library_music_outlined, Icons.library_music_rounded, 'Library'),
  ];

  static const _duration = Duration(milliseconds: 420);
  static const _curve = NeuTheme.animCurve;

  @override
  State<NavItems> createState() => _NavItemsState();
}

class _NavItemsState extends State<NavItems> {
  /// The last selected tab, so the pill fades out in place on a pushed page
  /// (no tab selected) instead of sliding away.
  late int _last = widget.index < 0 ? 0 : widget.index;

  @override
  void didUpdateWidget(NavItems old) {
    super.didUpdateWidget(old);
    if (widget.index >= 0) _last = widget.index;
  }

  @override
  Widget build(BuildContext context) {
    final base = NeuTheme.surface(context);
    final accent = NeuTheme.accentColor(context);
    final dark = NeuTheme.isDark(context);
    const items = NavItems._items;
    final n = items.length;
    final selected = widget.index >= 0 && widget.index < n;
    final c = widget.compact.clamp(0.0, 1.0);

    final pill = widget.glass
        ? BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            color: accent.withAlpha(dark ? 46 : 36),
            border: Border.all(color: accent.withAlpha(dark ? 70 : 60)),
          )
        : NeuTheme.insetDecoration(base, radius: 26);

    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.all(7),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: _last.toDouble()),
          duration: NavItems._duration,
          curve: NavItems._curve,
          builder: (context, sel, _) => TweenAnimationBuilder<double>(
            tween: Tween(end: selected ? 1 : 0),
            duration: NavItems._duration,
            curve: NavItems._curve,
            builder: (context, on, _) => LayoutBuilder(builder: (context, box) {
              final w = box.maxWidth;
              final h = box.maxHeight;
              // How selected each tab is: 1 for the selected one, shared
              // between two neighbours while the selection moves.
              double s(int i) => on * (1 - (sel - i).abs()).clamp(0.0, 1.0);
              // The selected tab gets the room its label needs; the rest
              // share what is left. Compact: all equal.
              final wide = (w * 0.44).clamp(0.0, 190.0);
              final extra = (wide - w / n) * (1 - c);
              double width(int i) => w / n + extra * s(i) - extra / (n - 1) * (on - s(i));
              double left(int i) {
                var x = 0.0;
                for (var j = 0; j < i; j++) {
                  x += width(j);
                }
                return x;
              }

              // The pill follows the selection; compact, it is a round lens
              // around the icon.
              final lo = sel.floor().clamp(0, n - 1);
              final hi = sel.ceil().clamp(0, n - 1);
              final f = sel - lo;
              final centerX = lerpDouble(left(lo) + width(lo) / 2, left(hi) + width(hi) / 2, f)!;
              final pillW = lerpDouble(lerpDouble(width(lo), width(hi), f)! - 6, h, c)!;

              return Stack(
                children: [
                  Positioned(
                    left: centerX - pillW / 2,
                    top: 0,
                    bottom: 0,
                    width: pillW,
                    child: Opacity(
                      opacity: on.clamp(0.0, 1.0),
                      child: widget.liquid
                          ? _Jelly(key: ValueKey(_last), child: const LiquidLens())
                          : DecoratedBox(decoration: pill),
                    ),
                  ),
                  for (var i = 0; i < n; i++)
                    Positioned(
                      left: left(i),
                      top: 0,
                      bottom: 0,
                      width: width(i),
                      child: _NavTab(
                        icon: items[i].$1,
                        selectedIcon: items[i].$2,
                        label: items[i].$3,
                        selected: i == widget.index,
                        // Folds away in the first part of the change, before
                        // the tab gets too narrow for it.
                        labelShown: s(i) * (1 - c * 1.6).clamp(0.0, 1.0),
                        onTap: () => widget.onTap(i),
                      ),
                    ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }
}

/// Squashes and springs back once when the selection lands on a new tab:
/// wider and flatter, then a damped wobble into shape.
class _Jelly extends StatelessWidget {
  final Widget child;
  const _Jelly({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 750),
      curve: Curves.elasticOut,
      builder: (context, t, child) {
        final squash = 1 - t; // 1 at the start, overshoots around 0
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(1 + 0.14 * squash, 1 - 0.12 * squash, 1),
          child: child,
        );
      },
      child: child,
    );
  }
}

class _NavTab extends StatelessWidget {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;

  /// How far the name is slid out beside the icon (0 = hidden).
  final double labelShown;
  final VoidCallback onTap;

  const _NavTab({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.labelShown,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final idle = NeuTheme.onSurfaceVariant(context);
    final t = labelShown.clamp(0.0, 1.0);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          // Never overflows while a tab is still narrowing.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: selected ? 1 : 0),
              duration: NavItems._duration,
              curve: NavItems._curve,
              builder: (context, on, _) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Transform.scale(
                    scale: 1 + 0.06 * on,
                    child: AnimatedSwitcher(
                      duration: NeuTheme.animFast,
                      child: Icon(
                        selected ? selectedIcon : icon,
                        key: ValueKey(selected),
                        size: 24,
                        color: Color.lerp(idle, accent, on),
                      ),
                    ),
                  ),
                  // The name slides out to the right of the icon.
                  ClipRect(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      widthFactor: t,
                      child: Opacity(
                        opacity: Curves.easeIn.transform(t),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8, right: 2),
                          child: Text(
                            label,
                            maxLines: 1,
                            softWrap: false,
                            style: NeuTheme.body(context,
                                size: 13.5, weight: FontWeight.w700, color: accent),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
