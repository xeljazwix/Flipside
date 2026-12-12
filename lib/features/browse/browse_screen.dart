import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/youtube_music_service.dart';
import '../../core/models/music_models.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/common.dart';
import '../../core/ui/kit/detail_scaffold.dart';
import '../../core/ui/kit/media_card.dart';
import '../../core/ui/kit/motion.dart';
import '../../core/ui/kit/navigation.dart';
import '../../core/ui/kit/skeleton.dart';
import '../../core/ui/kit/track_tile.dart';

class BrowseScreen extends ConsumerStatefulWidget {
  final String browseId;
  final String? params;
  final String title;
  final String? artistName;
  final String? artistId;

  const BrowseScreen({
    super.key,
    required this.browseId,
    required this.title,
    this.params,
    this.artistName,
    this.artistId,
  });

  @override
  ConsumerState<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends ConsumerState<BrowseScreen> {
  List<Object>? _items;
  List<FlipShelf> _shelves = const [];
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final c = await YouTubeMusicService.instance.getBrowseContent(
        FlipBrowseLink(browseId: widget.browseId, params: widget.params),
        artistName: widget.artistName,
        artistId: widget.artistId,
      );
      if (mounted) {
        setState(() {
          _shelves = c.shelves;
          _items = c.items;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final top = MediaQuery.paddingOf(context).top;
    final header = SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, top + 70, 20, 18),
        child: FadeSlideIn(
          child: Text(widget.title, style: NeuTheme.display(context, size: 24)),
        ),
      ),
    );

    if (items == null) {
      return DetailScaffold(title: widget.title, slivers: [
        header,
        SliverToBoxAdapter(
          child: _failed
              ? MessageState.error(onAction: () {
                  setState(() => _failed = false);
                  _load();
                })
              : const Column(children: [SkeletonShelf(), SkeletonShelf()]),
        ),
      ]);
    }
    if (_shelves.isNotEmpty) {
      return DetailScaffold(
        title: widget.title,
        onRefresh: _load,
        slivers: [
          header,
          for (final sh in _shelves)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 26),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionHeader(title: sh.title, strapline: sh.strapline),
                    MediaCardRow(items: sh.items),
                  ],
                ),
              ),
            ),
        ],
      );
    }
    if (items.isEmpty) {
      return DetailScaffold(title: widget.title, slivers: [
        header,
        const SliverToBoxAdapter(
          child: MessageState(icon: Icons.inbox_rounded, title: 'Nothing here yet'),
        ),
      ]);
    }

    final tracksOnly = items.every((i) => i is FlipTrack && !i.isMusicVideo);
    return DetailScaffold(
      title: widget.title,
      onRefresh: _load,
      slivers: [
        header,
        if (tracksOnly)
          SliverList.builder(
            itemCount: items.length,
            itemBuilder: (c, i) => TrackTile(
              track: items[i] as FlipTrack,
              onTap: () => openItem(ref, items[i], siblings: items),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 190,
                mainAxisSpacing: 22,
                crossAxisSpacing: 18,
                childAspectRatio: 0.66,
              ),
              itemCount: items.length,
              itemBuilder: (c, i) => FadeSlideIn(
                index: i,
                child: LayoutBuilder(
                  builder: (c, box) => MediaCard(
                    item: items[i],
                    width: box.maxWidth,
                    exactWidth: true,
                    siblings: items,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
