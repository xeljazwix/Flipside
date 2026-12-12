import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/music_models.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/common.dart';
import '../../core/ui/kit/detail_scaffold.dart';
import '../../core/ui/kit/media_card.dart';
import '../../core/ui/kit/motion.dart';
import '../../core/ui/kit/skeleton.dart';
import '../../core/ui/kit/source_badge.dart';
import '../../core/ui/widgets/neu_icon_button.dart';
import 'spotify_providers.dart';

enum SpotifyLibrarySection {
  playlists,
  artists,
  albums;

  static SpotifyLibrarySection parse(String? s) => switch (s) {
        'artists' => artists,
        'albums' => albums,
        _ => playlists,
      };
}

class SpotifyLibraryListScreen extends ConsumerStatefulWidget {
  final SpotifyLibrarySection section;

  const SpotifyLibraryListScreen({super.key, required this.section});

  @override
  ConsumerState<SpotifyLibraryListScreen> createState() =>
      _SpotifyLibraryListScreenState();
}

class _SpotifyLibraryListScreenState
    extends ConsumerState<SpotifyLibraryListScreen> {
  bool _az = false;

  String get _title => switch (widget.section) {
        SpotifyLibrarySection.playlists => 'Saved playlists',
        SpotifyLibrarySection.artists => 'Spotify artists',
        SpotifyLibrarySection.albums => 'Saved albums',
      };

  Future<void> _refresh() async {
    switch (widget.section) {
      case SpotifyLibrarySection.playlists:
        ref.invalidate(spotifyPlaylistsProvider);
        await ref
            .read(spotifyPlaylistsProvider.future)
            .catchError((_) => <FlipPlaylist>[]);
      case SpotifyLibrarySection.artists:
        ref.invalidate(spotifyFollowedArtistsProvider);
        await ref
            .read(spotifyFollowedArtistsProvider.future)
            .catchError((_) => <FlipArtist>[]);
      case SpotifyLibrarySection.albums:
        ref.invalidate(spotifySavedAlbumsProvider);
        await ref
            .read(spotifySavedAlbumsProvider.future)
            .catchError((_) => <FlipAlbum>[]);
    }
  }

  String _itemTitle(Object o) => switch (o) {
        FlipPlaylist p => p.title,
        FlipArtist a => a.name,
        FlipAlbum a => a.title,
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final async = switch (widget.section) {
      SpotifyLibrarySection.playlists =>
        ref.watch(spotifyPlaylistsProvider).whenData((l) => l.cast<Object>()),
      SpotifyLibrarySection.artists => ref
          .watch(spotifyFollowedArtistsProvider)
          .whenData((l) => l.cast<Object>()),
      SpotifyLibrarySection.albums =>
        ref.watch(spotifySavedAlbumsProvider).whenData((l) => l.cast<Object>()),
    };

    final header = SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, top + 70, 20, 18),
        child: FadeSlideIn(
          child: Row(
            children: [
              const ServiceLogo(source: FlipSource.spotify, size: 26),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _title.toUpperCase(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NeuTheme.display(context, size: 22),
                ),
              ),
              const SizedBox(width: 10),
              NeuIconButton(
                icon: _az ? Icons.sort_by_alpha_rounded : Icons.schedule_rounded,
                size: 42,
                tooltip: _az ? 'A–Z' : 'Recent',
                onPressed: () => setState(() => _az = !_az),
              ),
            ],
          ),
        ),
      ),
    );

    final isArtists = widget.section == SpotifyLibrarySection.artists;
    final body = async.when(
      loading: () => SliverSkeletonGrid(
        maxExtent: isArtists ? 140 : 200,
        aspectRatio: isArtists ? 0.64 : 0.68,
        circle: isArtists,
      ),
      error: (_, _) => SliverToBoxAdapter(
        child: MessageState.error(onAction: _refresh),
      ),
      data: (list) {
        if (list.isEmpty) {
          return SliverToBoxAdapter(
            child: MessageState(
              icon: isArtists
                  ? Icons.person_rounded
                  : widget.section == SpotifyLibrarySection.albums
                      ? Icons.album_rounded
                      : Icons.queue_music_rounded,
              title: 'Nothing here yet',
              message: 'Your Spotify ${switch (widget.section) {
                SpotifyLibrarySection.playlists => 'saved playlists',
                SpotifyLibrarySection.artists => 'followed artists',
                SpotifyLibrarySection.albums => 'saved albums',
              }} show up here.',
            ),
          );
        }
        final items = [...list];
        if (_az) {
          items.sort((a, b) =>
              _itemTitle(a).toLowerCase().compareTo(_itemTitle(b).toLowerCase()));
        }
        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: isArtists ? 140 : 200,
              mainAxisSpacing: 22,
              crossAxisSpacing: 18,
              childAspectRatio: isArtists ? 0.64 : 0.68,
            ),
            itemCount: items.length,
            itemBuilder: (c, i) => FadeSlideIn(
              index: i < 12 ? i : 0,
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
        );
      },
    );

    return DetailScaffold(
      title: _title,
      onRefresh: _refresh,
      slivers: [header, body],
    );
  }
}
