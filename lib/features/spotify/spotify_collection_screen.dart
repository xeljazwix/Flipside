import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/music_models.dart';
import '../../core/player/player_provider.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/common.dart';
import '../../core/ui/kit/detail_scaffold.dart';
import '../../core/ui/kit/lossless_icon.dart';
import '../../core/ui/kit/motion.dart';
import '../../core/ui/kit/sheets.dart';
import '../../core/ui/kit/skeleton.dart';
import '../../core/ui/kit/source_badge.dart';
import '../../core/ui/kit/track_tile.dart';
import '../../core/ui/widgets/neu_icon_button.dart';
import '../settings/providers/download_provider.dart';
import 'spotify_providers.dart';

export 'spotify_providers.dart' show SpotifyCollectionKind;

/// A Spotify playlist, album or Liked Songs. Tracks play through their
/// YouTube Music matches (resolved by the player as they come up).
class SpotifyCollectionScreen extends ConsumerWidget {
  final SpotifyCollectionKind kind;
  final String id;

  const SpotifyCollectionScreen({super.key, required this.kind, required this.id});

  String get _link => switch (kind) {
        SpotifyCollectionKind.liked => 'https://open.spotify.com/collection/tracks',
        _ => 'https://open.spotify.com/${kind.name}/$id',
      };

  void _more(BuildContext context, WidgetRef ref, SpotifyCollection c) {
    showNeuSheet((ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            if (c.tracks.isNotEmpty) ...[
              SheetAction(
                icon: Icons.queue_music_rounded,
                label: 'Add to queue',
                onTap: () {
                  Navigator.pop(ctx);
                  ref.read(playerProvider.notifier).addAllToQueue(c.tracks);
                  showToast(context, 'Added to queue', icon: Icons.queue_music_rounded);
                },
              ),
              SheetAction(
                icon: Icons.download_rounded,
                label: 'Download all',
                onTap: () async {
                  Navigator.pop(ctx);
                  showToast(context, 'Finding ${c.tracks.length} songs on YouTube Music',
                      icon: Icons.download_rounded);
                  final missing =
                      await ref.read(downloadProvider.notifier).downloadMatched(c.tracks);
                  if (missing > 0 && context.mounted) {
                    showToast(context,
                        "Couldn't find $missing ${missing == 1 ? 'song' : 'songs'} on YouTube Music");
                  }
                },
              ),
            ],
            SheetAction(
              icon: Icons.open_in_new_rounded,
              label: 'Open in Spotify',
              onTap: () {
                Navigator.pop(ctx);
                launchUrl(Uri.parse(_link), mode: LaunchMode.externalApplication);
              },
            ),
            SheetAction(
              icon: Icons.link_rounded,
              label: 'Copy link',
              onTap: () {
                Navigator.pop(ctx);
                Clipboard.setData(ClipboardData(text: _link));
                showToast(context, 'Link copied', icon: Icons.link_rounded);
              },
            ),
            const SizedBox(height: 8),
          ],
        ));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (kind: kind, id: id);
    final async = ref.watch(spotifyCollectionProvider(key));
    Future<void> refresh() async {
      if (kind == SpotifyCollectionKind.liked) ref.invalidate(spotifySavedTracksProvider);
      ref.invalidate(spotifyCollectionProvider(key));
      await ref.read(spotifyCollectionProvider(key).future).catchError((_) =>
          const SpotifyCollection(title: ''));
    }

    return async.when(
      loading: () => const DetailScaffold(title: '', slivers: [
        SliverToBoxAdapter(child: SkeletonDetailHeader()),
        SliverToBoxAdapter(child: SkeletonTrackList()),
      ]),
      error: (e, _) => DetailScaffold(title: '', slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: MessageState.error(onAction: () => ref.invalidate(spotifyCollectionProvider(key))),
        ),
      ]),
      data: (c) {
        final player = ref.read(playerProvider.notifier);
        void play({int start = 0, bool shuffle = false}) {
          if (c.tracks.isEmpty) return;
          player.playCollection(c.tracks, startIndex: start, shuffle: shuffle);
        }

        return DetailScaffold(
          title: c.title,
          onRefresh: refresh,
          actions: [
            NeuIconButton(
              icon: Icons.more_horiz_rounded,
              size: 42,
              onPressed: () => _more(context, ref, c),
            ),
          ],
          slivers: [
            SliverToBoxAdapter(
              child: CollectionHero(
                imageUrl: c.imageUrl,
                title: c.title,
                meta: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const ServiceLogo(source: FlipSource.spotify, size: 16),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(c.subtitle ?? 'Spotify',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NeuTheme.body(context, size: 14, weight: FontWeight.w600)),
                      ),
                    ],
                  ),
                  if (c.meta != null)
                    Text(c.meta!,
                        textAlign: TextAlign.center,
                        style: NeuTheme.caption(context, size: 13)),
                  if (kind == SpotifyCollectionKind.album)
                    AlbumLosslessBadge(albumKey: 'sp:$id', tracks: c.tracks),
                ],
                description: c.description,
                actions: c.tracks.isEmpty
                    ? null
                    : CollectionActions(
                        onPlay: () => play(),
                        onShuffle: () => play(shuffle: true),
                      ),
              ),
            ),
            if (c.note != null)
              SliverToBoxAdapter(
                child: MessageState(
                  icon: Icons.lock_outline_rounded,
                  title: 'Songs not available',
                  message: c.note,
                ),
              )
            else if (c.tracks.isEmpty)
              const SliverToBoxAdapter(
                child: MessageState(icon: Icons.queue_music_rounded, title: 'No songs here yet'),
              )
            else
              SliverList.builder(
                itemCount: c.tracks.length,
                itemBuilder: (context, i) => FadeSlideIn(
                  index: i < 12 ? i : 0,
                  child: TrackTile(
                    track: c.tracks[i],
                    number: kind == SpotifyCollectionKind.album ? i + 1 : null,
                    showAlbum: kind != SpotifyCollectionKind.album,
                    onTap: () => play(start: i),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
