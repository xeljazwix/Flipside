import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../theme/neumorphic_theme.dart';
import '../widgets/neu_container.dart';
import 'artwork.dart';
import 'motion.dart';
import 'navigation.dart';
import 'sheets.dart';
import 'source_badge.dart';

class MediaCard extends ConsumerWidget {
  final Object item;
  final double width;
  final List<Object>? siblings;

  /// Keep [width] even for 16:9 video cards (grids).
  final bool exactWidth;

  const MediaCard({
    super.key,
    required this.item,
    this.width = 150,
    this.siblings,
    this.exactWidth = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final circle = item is FlipArtist;
    final wide = item is FlipTrack && (item as FlipTrack).isMusicVideo;
    final w = wide && !exactWidth ? width * 1.55 : width;
    final h = wide ? w * 9 / 16 : width;
    const pad = 6.0;

    return SizedBox(
      width: w,
      child: Pressable(
        onTap: () => openItem(ref, item, siblings: siblings),
        onLongPress: item is FlipTrack
            ? () => showTrackOptions(item as FlipTrack)
            : null,
        child: Column(
          crossAxisAlignment:
              circle ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            NeuContainer(
              width: w,
              height: h,
              padding: const EdgeInsets.all(pad),
              borderRadius: circle ? w : 20,
              distance: 6,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Artwork(
                    url: itemThumb(item),
                    width: w - pad * 2,
                    height: h - pad * 2,
                    radius: 15,
                    circle: circle,
                    placeholderIcon: switch (item) {
                      FlipArtist _ => Icons.person_rounded,
                      FlipPlaylist _ => Icons.queue_music_rounded,
                      FlipAlbum _ => Icons.album_rounded,
                      _ => Icons.music_note_rounded,
                    },
                  ),
                  if (sourceOf(item) == FlipSource.spotify)
                    Positioned(
                      right: circle ? w * 0.08 : 6,
                      bottom: circle ? w * 0.08 : 6,
                      child: SourceBadge(source: FlipSource.spotify, size: w > 120 ? 20 : 16),
                    ),
                  if (wide)
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.black.withAlpha(90),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.play_arrow_rounded,
                            color: Colors.white, size: 26),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                itemTitle(item),
                maxLines: circle ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                textAlign: circle ? TextAlign.center : TextAlign.start,
                style: NeuTheme.body(context, size: 13.5, weight: FontWeight.w600, height: 1.25),
              ),
            ),
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                itemSubtitle(item),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: circle ? TextAlign.center : TextAlign.start,
                style: NeuTheme.caption(context, size: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MediaCardRow extends StatelessWidget {
  final List<Object> items;
  final double cardWidth;

  const MediaCardRow({super.key, required this.items, this.cardWidth = 150});

  @override
  Widget build(BuildContext context) {
    final hasWide = items.any((i) => i is FlipTrack && i.isMusicVideo);
    final hasCircle = items.any((i) => i is FlipArtist);
    final artH = hasWide ? cardWidth * 1.55 * 9 / 16 : cardWidth;
    final height = artH + (hasCircle ? 62 : 80) + 14;
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 18),
        itemBuilder: (context, i) => FadeSlideIn(
          index: i,
          child: MediaCard(item: items[i], width: cardWidth, siblings: items),
        ),
      ),
    );
  }
}
