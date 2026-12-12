import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/music_models.dart';
import '../../sources/music_source_provider.dart';
import '../../theme/neumorphic_theme.dart';
import 'source_badge.dart';

class SourceSwitch extends StatelessWidget {
  final FlipSource value;
  final ValueChanged<FlipSource> onChanged;
  final EdgeInsetsGeometry padding;
  final double height;

  const SourceSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.padding = const EdgeInsets.fromLTRB(20, 0, 20, 14),
    this.height = 50,
  });

  static const _sources = [FlipSource.youtube, FlipSource.spotify];

  @override
  Widget build(BuildContext context) {
    final index = _sources.indexOf(value);
    return _PillTrack(
      count: _sources.length,
      selectedIndex: index < 0 ? 0 : index,
      padding: padding,
      height: height,
      onTap: (i) {
        final s = _sources[i];
        if (s != value) onChanged(s);
      },
      itemBuilder: (context, i, selected) {
        final s = _sources[i];
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ServiceLogo(source: s, size: height * 0.42, muted: !selected),
            const SizedBox(width: 9),
            Flexible(
              child: AnimatedDefaultTextStyle(
                duration: NeuTheme.animFast,
                style: NeuTheme.body(
                  context,
                  size: 13.5,
                  weight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? NeuTheme.onSurface(context)
                      : NeuTheme.onSurfaceVariant(context),
                ),
                child: Text(
                  sourceName(s),
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class HomeSourceSwitch extends StatelessWidget {
  final HomeSource value;
  final ValueChanged<HomeSource> onChanged;
  final EdgeInsetsGeometry padding;
  final double height;

  const HomeSourceSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.padding = const EdgeInsets.fromLTRB(20, 0, 20, 14),
    this.height = 48,
  });

  static const _sources = [
    HomeSource.meshed,
    HomeSource.youtube,
    HomeSource.spotify,
  ];

  @override
  Widget build(BuildContext context) {
    final index = _sources.indexOf(value);
    return _PillTrack(
      count: _sources.length,
      selectedIndex: index < 0 ? 0 : index,
      padding: padding,
      height: height,
      onTap: (i) {
        final s = _sources[i];
        if (s != value) onChanged(s);
      },
      itemBuilder: (context, i, selected) {
        final s = _sources[i];
        final Widget icon = switch (s) {
          HomeSource.meshed => SizedBox(
              width: 26,
              height: 18,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  ServiceLogo(
                    source: FlipSource.youtube,
                    size: 17,
                    muted: !selected,
                  ),
                  Positioned(
                    left: 9,
                    child: ServiceLogo(
                      source: FlipSource.spotify,
                      size: 17,
                      muted: !selected,
                    ),
                  ),
                ],
              ),
            ),
          HomeSource.youtube => ServiceLogo(
              source: FlipSource.youtube,
              size: 18,
              muted: !selected,
            ),
          HomeSource.spotify => ServiceLogo(
              source: FlipSource.spotify,
              size: 18,
              muted: !selected,
            ),
        };
        final label = switch (s) {
          HomeSource.meshed => 'Both',
          HomeSource.youtube => 'YT Music',
          HomeSource.spotify => 'Spotify',
        };
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            icon,
            const SizedBox(width: 6),
            Flexible(
              child: AnimatedDefaultTextStyle(
                duration: NeuTheme.animFast,
                style: NeuTheme.body(
                  context,
                  size: 12.5,
                  weight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? NeuTheme.onSurface(context)
                      : NeuTheme.onSurfaceVariant(context),
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PillTrack extends StatelessWidget {
  final int count;
  final int selectedIndex;
  final EdgeInsetsGeometry padding;
  final double height;
  final ValueChanged<int> onTap;
  final Widget Function(BuildContext context, int index, bool selected)
      itemBuilder;

  const _PillTrack({
    required this.count,
    required this.selectedIndex,
    required this.padding,
    required this.height,
    required this.onTap,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final base = NeuTheme.surface(context);
    return Padding(
      padding: padding,
      child: Container(
        height: height,
        padding: const EdgeInsets.all(5),
        decoration: NeuTheme.insetDecoration(base, radius: height / 2),
        child: LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth / count;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: NeuTheme.animDuration,
                  curve: NeuTheme.animCurve,
                  left: w * selectedIndex,
                  top: 0,
                  bottom: 0,
                  width: w,
                  child: Container(
                    decoration: BoxDecoration(
                      color: base,
                      gradient: NeuTheme.convexOn(base),
                      borderRadius: BorderRadius.circular(height / 2 - 5),
                      boxShadow:
                          NeuTheme.raisedOn(base, intensity: 0.8, distance: 3),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < count; i++)
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (i == selectedIndex) return;
                            HapticFeedback.selectionClick();
                            onTap(i);
                          },
                          child: Center(
                            child: itemBuilder(context, i, i == selectedIndex),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
