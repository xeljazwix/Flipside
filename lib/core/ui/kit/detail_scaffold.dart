import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/music_models.dart';
import '../../theme/neumorphic_theme.dart';
import '../widgets/neu_container.dart';
import '../screen_shape.dart';
import '../widgets/neu_icon_button.dart';
import 'artwork.dart';
import 'blurred_artwork.dart';
import 'glass.dart';
import 'liquid.dart';
import 'motion.dart';

class DetailScaffold extends StatefulWidget {
  final String title;
  final List<Widget> slivers;
  final List<Widget> actions;
  final Future<void> Function()? onRefresh;

  const DetailScaffold({
    super.key,
    required this.title,
    required this.slivers,
    this.actions = const [],
    this.onRefresh,
  });

  @override
  State<DetailScaffold> createState() => _DetailScaffoldState();
}

class _DetailScaffoldState extends State<DetailScaffold> {
  final _scroll = ScrollController();
  final _t = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final v = ((_scroll.offset - 40) / 120).clamp(0.0, 1.0);
      if (v != _t.value) _t.value = v;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    Widget scroll = CustomScrollView(
      controller: _scroll,
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        ...widget.slivers,
        const SliverToBoxAdapter(child: SizedBox(height: 200)),
      ],
    );
    if (widget.onRefresh != null) {
      scroll = RefreshIndicator(
        color: NeuTheme.accentColor(context),
        onRefresh: widget.onRefresh!,
        edgeOffset: top + 60,
        child: scroll,
      );
    }

    return Scaffold(
      backgroundColor: NeuTheme.background(context),
      body: Stack(
        children: [
          scroll,
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: ValueListenableBuilder<double>(
              valueListenable: _t,
              builder: (context, t, _) {
                final bar = Padding(
                  padding: EdgeInsets.fromLTRB(12, top + 8, 12, 10),
                  child: LiquidScope(
                    target: LiquidTarget.pageButtons,
                    child: Row(
                      children: [
                        NeuIconButton(
                          icon: Icons.arrow_back_rounded,
                          size: 42,
                          onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Opacity(
                            opacity: t,
                            child: Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NeuTheme.body(context, size: 16, weight: FontWeight.w700),
                            ),
                          ),
                        ),
                        ...widget.actions,
                      ],
                    ),
                  ),
                );
                if (t <= 0.01) return bar;
                return Consumer(
                  builder: (context, ref, frosted) {
                    if (!ref.watch(liquidTargetProvider(LiquidTarget.topBars))) return frosted!;
                    // Liquid glass: its top corners follow the screen's own
                    // corners, so the rim runs along the display edge instead
                    // of being cut off by it; the bottom edge stays straight.
                    // Fades in with the scroll.
                    final r = ScreenShape.cornerRadius > 0 ? ScreenShape.cornerRadius : 28.0;
                    return LiquidPanel(
                      radius: r,
                      bottomRadius: 0,
                      // Light pages: denser and more frosted, so the list scrolling
                      // under the bar does not show through as dark text.
                      tint: (NeuTheme.isDark(context) ? 0.28 : 0.5) * t,
                      blur: NeuTheme.isDark(context) ? 3 : 5,
                      visibility: t,
                      child: bar,
                    );
                  },
                  child: Glass(
                    radius: 0,
                    border: false,
                    opacity: 0.8 * t,
                    sigma: 16 * t,
                    child: bar,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class CollectionHero extends StatelessWidget {
  final String? imageUrl;
  final String title;
  final bool circle;
  final List<Widget> meta;
  final String? description;
  final Widget? actions;
  final bool breathing;

  const CollectionHero({
    super.key,
    required this.imageUrl,
    required this.title,
    this.circle = false,
    this.meta = const [],
    this.description,
    this.actions,
    this.breathing = false,
  });

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final bg = NeuTheme.background(context);

    return Stack(
      children: [
        // Blurred wash of the artwork behind the header.
        // Pre-blurred (see BlurredArtwork): a live blur here was re-run on
        // every scroll frame. The gradient below fades it into the page.
        if (imageUrl != null)
          Positioned.fill(
            child: BlurredArtwork(
              url: imageUrl!,
              blur: 0.09,
              opacity: NeuTheme.isDark(context) ? 0.55 : 0.45,
            ),
          ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [bg.withAlpha(30), bg.withAlpha(150), bg, bg],
                stops: const [0.2, 0.5, 0.8, 1],
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(24, top + 72, 24, 8),
          child: Column(
            children: [
              FadeSlideIn(
                child: Breathing(
                  active: breathing,
                  child: NeuContainer(
                    width: 232,
                    height: 232,
                    padding: const EdgeInsets.all(8),
                    borderRadius: circle ? 116 : 30,
                    distance: 10,
                    child: Artwork(
                      url: imageUrl,
                      width: 216,
                      height: 216,
                      radius: 23,
                      circle: circle,
                      placeholderIcon: circle ? Icons.person_rounded : Icons.album_rounded,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 26),
              FadeSlideIn(
                index: 1,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: NeuTheme.display(context, size: 22, letterSpacing: 0.8),
                ),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < meta.length; i++)
                FadeSlideIn(
                  index: 2 + i,
                  child: Padding(padding: const EdgeInsets.only(top: 4), child: meta[i]),
                ),
              if (description != null && description!.trim().isNotEmpty)
                FadeSlideIn(
                  index: 4,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: ExpandableText(description!),
                  ),
                ),
              if (actions != null) ...[
                const SizedBox(height: 22),
                FadeSlideIn(index: 5, child: actions!),
              ],
              const SizedBox(height: 14),
            ],
          ),
        ),
      ],
    );
  }
}

class ExpandableText extends StatefulWidget {
  final String text;
  final int lines;
  const ExpandableText(this.text, {super.key, this.lines = 3});

  @override
  State<ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<ExpandableText> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => setState(() => _open = !_open),
      child: AnimatedSize(
        duration: NeuTheme.animDuration,
        curve: NeuTheme.animCurve,
        alignment: Alignment.topCenter,
        child: Text(
          widget.text,
          textAlign: TextAlign.center,
          maxLines: _open ? null : widget.lines,
          overflow: _open ? TextOverflow.visible : TextOverflow.ellipsis,
          style: NeuTheme.caption(context, size: 13.5).copyWith(height: 1.5),
        ),
      ),
    );
  }
}

class ArtistLinks extends StatelessWidget {
  final List<FlipArtistRef> artists;
  final String fallback;
  final TextAlign align;

  const ArtistLinks({
    super.key,
    required this.artists,
    required this.fallback,
    this.align = TextAlign.center,
  });

  @override
  Widget build(BuildContext context) {
    final style = NeuTheme.body(
      context,
      size: 15,
      weight: FontWeight.w600,
      color: NeuTheme.accentColor(context),
    );
    if (artists.isEmpty) return Text(fallback, textAlign: align, style: style);
    return Wrap(
      alignment: WrapAlignment.center,
      children: [
        for (var i = 0; i < artists.length; i++)
          GestureDetector(
            onTap: artists[i].id == null
                ? null
                : () => GoRouter.of(context).push('/artist/${artists[i].id}'),
            child: Text(artists[i].name + (i < artists.length - 1 ? ', ' : ''), style: style),
          ),
      ],
    );
  }
}

/// Play / shuffle / extra buttons under a collection header. The play
/// button is always centered: [leading] sits left of shuffle, [trailing]
/// on the right.
class CollectionActions extends StatelessWidget {
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;
  final Widget? leading;
  final List<Widget> trailing;

  const CollectionActions({
    super.key,
    this.onPlay,
    this.onShuffle,
    this.leading,
    this.trailing = const [],
  });

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    return LiquidScope(
      target: LiquidTarget.pageButtons,
      child: Row(
        children: [
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 14)],
                NeuIconButton(
                  icon: Icons.shuffle_rounded,
                  size: 50,
                  iconColor: accent,
                  onPressed: onShuffle,
                  tooltip: 'Shuffle',
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          NeuIconButton(
            icon: Icons.play_arrow_rounded,
            size: 70,
            isAccent: true,
            iconScale: 0.55,
            onPressed: onPlay,
            tooltip: 'Play',
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Row(
              children: [
                for (var i = 0; i < trailing.length; i++) ...[
                  if (i > 0) const SizedBox(width: 14),
                  trailing[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
