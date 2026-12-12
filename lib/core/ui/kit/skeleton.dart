import 'package:flutter/material.dart';

import '../../theme/neumorphic_theme.dart';

class Shimmer extends StatefulWidget {
  final Widget child;
  const Shimmer({super.key, required this.child});

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = NeuTheme.shimmer(context);
    final hi = NeuTheme.shimmerHighlight(context);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = _c.value * 3 - 1; // -1 .. 2
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment(-1 + t * 1.2, -0.3),
            end: Alignment(t * 1.2, 0.3),
            colors: [base, hi, base],
            stops: const [0.25, 0.5, 0.75],
          ).createShader(rect),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

/// The fill of every skeleton shape.
Color skeletonColor(BuildContext context) =>
    NeuTheme.isDark(context) ? Colors.white.withAlpha(16) : Colors.black.withAlpha(14);

class SkeletonBox extends StatelessWidget {
  final double? width;
  final double height;
  final double radius;
  final bool circle;

  const SkeletonBox({
    super.key,
    this.width,
    this.height = 14,
    this.radius = NeuTheme.radiusSm,
    this.circle = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: skeletonColor(context),
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
      ),
    );
  }
}

// The skeletons below copy the measurements of the widgets they stand in
// for (TrackTile, MediaCard, MediaCardRow, SectionHeader, CollectionHero and
// the artist header), so nothing shifts when the real content arrives. When
// one of those widgets changes size, change its skeleton too.

/// A placeholder line of text: [height] is the line box the real text takes,
/// [bar] the visible bar inside it.
class _Line extends StatelessWidget {
  final double width;
  final double height;
  final double bar;
  final Alignment align;
  const _Line({
    required this.width,
    required this.height,
    required this.bar,
    this.align = Alignment.centerLeft,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: Align(alignment: align, child: SkeletonBox(width: width, height: bar)),
      );
}

/// Rows shaped like [TrackTile]: cover (or track number), title and artist,
/// length and the menu button.
class SkeletonTrackList extends StatelessWidget {
  final int count;
  final bool numbered;
  const SkeletonTrackList({super.key, this.count = 8, this.numbered = false});

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: Column(
        children: List.generate(count, (i) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 9, 12, 9),
            child: SizedBox(
              height: numbered ? 40 : 52,
              child: Row(
                children: [
                  if (numbered)
                    const SizedBox(
                      width: 30,
                      child: Center(child: SkeletonBox(width: 12, height: 12)),
                    )
                  else
                    const SkeletonBox(width: 52, height: 52, radius: 12),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Line(width: 120.0 + (i * 37) % 90, height: 18, bar: 13),
                        const SizedBox(height: 3),
                        _Line(width: 70.0 + (i * 23) % 60, height: 16, bar: 10),
                      ],
                    ),
                  ),
                  const SkeletonBox(width: 28, height: 10),
                  const SizedBox(
                    width: 40,
                    child: Center(child: SkeletonBox(width: 4, height: 16, radius: 2)),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// One card shaped like [MediaCard]: square (or round) art, then the title
/// and subtitle.
class SkeletonCard extends StatelessWidget {
  final double width;
  final bool circle;
  const SkeletonCard({super.key, this.width = 150, this.circle = false});

  @override
  Widget build(BuildContext context) {
    final align = circle ? Alignment.center : Alignment.centerLeft;
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: circle ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          SkeletonBox(width: width, height: width, radius: 20, circle: circle),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: _Line(width: width * (circle ? 0.6 : 0.78), height: 17, bar: 12, align: align),
          ),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: _Line(width: width * 0.45, height: 15, bar: 10, align: align),
          ),
        ],
      ),
    );
  }
}

/// A row of cards with the size and spacing of [MediaCardRow].
class SkeletonCardRow extends StatelessWidget {
  final double cardWidth;
  final bool circle;
  final int count;
  const SkeletonCardRow({
    super.key,
    this.cardWidth = 150,
    this.circle = false,
    this.count = 4,
  });

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: SizedBox(
        height: cardWidth + (circle ? 62 : 80) + 14,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
          itemCount: count,
          separatorBuilder: (_, _) => const SizedBox(width: 18),
          itemBuilder: (_, _) => SkeletonCard(width: cardWidth, circle: circle),
        ),
      ),
    );
  }
}

/// The title bar of a [SectionHeader].
class SkeletonSectionHeader extends StatelessWidget {
  final double width;
  const SkeletonSectionHeader({super.key, this.width = 170});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 12, 14),
        child: Shimmer(child: _Line(width: width, height: 22, bar: 17)),
      );
}

/// A shelf as Home and Browse draw it: a section header over a card row.
/// Artist shelves use smaller round cards.
class SkeletonShelf extends StatelessWidget {
  final bool circle;
  const SkeletonShelf({super.key, this.circle = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SkeletonSectionHeader(),
          SkeletonCardRow(circle: circle, cardWidth: circle ? 124 : 150),
        ],
      ),
    );
  }
}

/// A sliver grid of cards with the same layout as the library grids
/// (`SliverGridDelegateWithMaxCrossAxisExtent`, 20 side padding).
class SliverSkeletonGrid extends StatelessWidget {
  final double maxExtent;
  final double aspectRatio;
  final bool circle;
  final int count;
  const SliverSkeletonGrid({
    super.key,
    this.maxExtent = 200,
    this.aspectRatio = 0.7,
    this.circle = false,
    this.count = 6,
  });

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: maxExtent,
          mainAxisSpacing: 22,
          crossAxisSpacing: 18,
          childAspectRatio: aspectRatio,
        ),
        itemCount: count,
        itemBuilder: (_, _) => Shimmer(
          child: LayoutBuilder(
            builder: (_, box) => SkeletonCard(width: box.maxWidth, circle: circle),
          ),
        ),
      ),
    );
  }
}

/// The header of album and playlist pages, laid out like [CollectionHero]
/// with [CollectionActions] under it.
class SkeletonDetailHeader extends StatelessWidget {
  final bool circle;
  const SkeletonDetailHeader({super.key, this.circle = false});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    const c = Alignment.center;
    return Shimmer(
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, top + 72, 24, 8),
        child: Column(
          children: [
            SkeletonBox(width: 232, height: 232, radius: 30, circle: circle),
            const SizedBox(height: 26),
            const _Line(width: 220, height: 27, bar: 20, align: c),
            const SizedBox(height: 10),
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: _Line(width: 130, height: 19, bar: 13, align: c),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: _Line(width: 180, height: 16, bar: 11, align: c),
            ),
            const SizedBox(height: 22),
            const Row(
              children: [
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      SkeletonBox(width: 50, height: 50, circle: true),
                      SizedBox(width: 14),
                      SkeletonBox(width: 50, height: 50, circle: true),
                    ],
                  ),
                ),
                SizedBox(width: 18),
                SkeletonBox(width: 70, height: 70, circle: true),
                SizedBox(width: 18),
                Expanded(
                  child: Row(
                    children: [SkeletonBox(width: 50, height: 50, circle: true)],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
          ],
        ),
      ),
    );
  }
}

/// The artist page's header: the full-width photo fading into the page,
/// the name and audience over its bottom, the subscribe, shuffle and radio
/// buttons, and the "Top songs" header.
class SkeletonArtistHeader extends StatelessWidget {
  const SkeletonArtistHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final fill = skeletonColor(context);
    return Shimmer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 400,
            child: Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [fill, fill, fill.withAlpha(0)],
                      stops: const [0, 0.55, 0.92],
                    ),
                  ),
                ),
                const Positioned(
                  left: 24,
                  right: 24,
                  bottom: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Line(width: 220, height: 36, bar: 28),
                      SizedBox(height: 8),
                      _Line(width: 160, height: 17, bar: 12),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Row(
              children: [
                Expanded(child: SkeletonBox(height: 54, radius: 27)),
                SizedBox(width: 14),
                SkeletonBox(width: 54, height: 54, circle: true),
                SizedBox(width: 14),
                SkeletonBox(width: 54, height: 54, circle: true),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 20),
            child: SkeletonSectionHeader(width: 130),
          ),
        ],
      ),
    );
  }
}
