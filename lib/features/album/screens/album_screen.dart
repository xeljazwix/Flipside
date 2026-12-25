import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/youtube_music_service.dart';
import '../../../core/library/library_actions.dart';
import '../../../core/models/music_models.dart';
import '../../../core/networking/app_router.dart';
import '../../../core/player/player_provider.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/common.dart';
import '../../../core/ui/kit/detail_scaffold.dart';
import '../../../core/ui/kit/lossless_icon.dart';
import '../../../core/ui/kit/media_card.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/sheets.dart';
import '../../../core/ui/kit/skeleton.dart';
import '../../../core/ui/kit/track_tile.dart';
import '../../../core/ui/widgets/neu_icon_button.dart';
import '../../../core/ui/widgets/add_to_playlist_sheet.dart';
import '../../settings/providers/download_provider.dart';

class AlbumScreen extends ConsumerStatefulWidget {
  final String albumId;
  const AlbumScreen({super.key, required this.albumId});

  @override
  ConsumerState<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends ConsumerState<AlbumScreen> {
  FlipAlbum? _album;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final a = await YouTubeMusicService.instance.getAlbum(widget.albumId);
    if (!mounted) return;
    setState(() {
      _album = a;
      _loading = false;
    });
  }

  void _play({int start = 0, bool shuffle = false}) {
    final a = _album;
    if (a == null || a.tracks.isEmpty) return;
    ref
        .read(playerProvider.notifier)
        .playCollection(a.tracks, startIndex: start, shuffle: shuffle);
  }

  void _more() {
    final a = _album;
    if (a == null) return;
    showNeuSheet((ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            SheetAction(
              icon: Icons.playlist_play_rounded,
              label: 'Play album next',
              onTap: () {
                Navigator.pop(ctx);
                ref.read(playerProvider.notifier).playNextAll(a.tracks);
                showToast(context, 'Album plays next', icon: Icons.playlist_play_rounded);
              },
            ),
            SheetAction(
              icon: Icons.queue_music_rounded,
              label: 'Add album to queue',
              onTap: () {
                Navigator.pop(ctx);
                for (final t in a.tracks) {
                  ref.read(playerProvider.notifier).addToQueue(t);
                }
                showToast(context, 'Album added to queue');
              },
            ),
            if (a.playlistId != null && YouTubeMusicService.instance.isAuthenticated)
              SheetAction(
                icon: Icons.playlist_add_rounded,
                label: 'Add album to a playlist',
                onTap: () {
                  Navigator.pop(ctx);
                  final nav = AppRouter.navigatorContext;
                  if (nav != null) {
                    showAddCollectionSheet(nav,
                        sourcePlaylistId: a.playlistId!, title: a.title);
                  }
                },
              ),
            SheetAction(
              icon: Icons.download_rounded,
              label: 'Download album',
              onTap: () {
                Navigator.pop(ctx);
                ref.read(downloadProvider.notifier).downloadAlbum(a);
                showToast(context, 'Downloading ${a.tracks.length} songs',
                    icon: Icons.download_rounded);
              },
            ),
            if (a.artistId != null)
              SheetAction(
                icon: Icons.person_rounded,
                label: 'Go to artist',
                onTap: () {
                  Navigator.pop(ctx);
                  AppRouter.router.push('/artist/${a.artistId}');
                },
              ),
            SheetAction(
              icon: Icons.link_rounded,
              label: 'Copy link',
              onTap: () {
                Navigator.pop(ctx);
                Clipboard.setData(ClipboardData(
                    text: 'https://music.youtube.com/browse/${a.id}'));
                showToast(context, 'Link copied', icon: Icons.link_rounded);
              },
            ),
            const SizedBox(height: 8),
          ],
        ));
  }

  @override
  Widget build(BuildContext context) {
    final a = _album;

    if (_loading) {
      return const DetailScaffold(title: '', slivers: [
        SliverToBoxAdapter(child: SkeletonDetailHeader()),
        SliverToBoxAdapter(child: SkeletonTrackList(numbered: true)),
      ]);
    }
    if (a == null) {
      return DetailScaffold(title: '', slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: MessageState.error(onAction: () {
            setState(() => _loading = true);
            _load();
          }),
        ),
      ]);
    }

    final meta = [
      if (a.type != null) a.type!,
      if (a.year != null) a.year!,
      if (a.trackCountText != null) a.trackCountText!,
      if (a.durationText != null) a.durationText!,
    ].join(' • ');

    return DetailScaffold(
      title: a.title,
      onRefresh: _load,
      actions: [
        NeuIconButton(icon: Icons.more_horiz_rounded, size: 42, onPressed: _more),
      ],
      slivers: [
        SliverToBoxAdapter(
          child: CollectionHero(
            imageUrl: a.thumbnailUrl,
            title: a.title,
            meta: [
              ArtistLinks(artists: a.artists, fallback: a.artistName),
              Text(meta,
                  textAlign: TextAlign.center,
                  style: NeuTheme.caption(context, size: 13)),
              AlbumLosslessBadge(albumKey: 'yt:${a.id}', tracks: a.tracks),
            ],
            description: a.description,
            actions: CollectionActions(
              onPlay: () => _play(),
              onShuffle: () => _play(shuffle: true),
              leading: _SaveAlbumButton(album: a),
              trailing: [_DownloadAllButton(tracks: a.tracks)],
            ),
          ),
        ),
        SliverList.builder(
          itemCount: a.tracks.length,
          itemBuilder: (context, i) => FadeSlideIn(
            index: i,
            child: TrackTile(
              track: a.tracks[i],
              number: i + 1,
              showAlbum: false,
              onTap: () => _play(start: i),
            ),
          ),
        ),
        if (a.otherVersions.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SizedBox(height: 28)),
          const SliverToBoxAdapter(child: SectionHeader(title: 'More like this')),
          SliverToBoxAdapter(child: MediaCardRow(items: a.otherVersions)),
        ],
      ],
    );
  }
}

class _SaveAlbumButton extends ConsumerWidget {
  final FlipAlbum album;
  const _SaveAlbumButton({required this.album});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved =
        ref.watch(isAlbumSavedProvider((id: album.id, fromPage: album.inLibrary)));
    return NeuIconButton(
      icon: saved ? Icons.library_add_check_rounded : Icons.library_add_rounded,
      size: 50,
      isHeld: saved,
      tooltip: saved ? 'Remove from library' : 'Save to library',
      onPressed: () async {
        if (!YouTubeMusicService.instance.isAuthenticated) {
          showAnchoredToast(context, 'Sign in from Library to save albums');
          return;
        }
        final r = await ref
            .read(libraryActionsProvider.notifier)
            .toggleAlbumSaved(album, currentlySaved: saved);
        if (!context.mounted) return;
        showAnchoredToast(
            context,
            r == null
                ? "Couldn't update your library"
                : r
                    ? 'Saved to your library'
                    : 'Removed from your library',
            icon: r == true ? Icons.library_add_check_rounded : null,
            emphasis: r == true);
      },
    );
  }
}

class _DownloadAllButton extends ConsumerWidget {
  final List<FlipTrack> tracks;
  const _DownloadAllButton({required this.tracks});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final states = ref.watch(downloadProvider);
    final done = tracks.where((t) => states[t.id]?.isDownloaded ?? false).length;
    final busy = tracks.any((t) => states[t.id]?.isDownloading ?? false);
    final all = tracks.isNotEmpty && done == tracks.length;
    return NeuIconButton(
      icon: all
          ? Icons.download_done_rounded
          : busy
              ? Icons.downloading_rounded
              : Icons.download_rounded,
      size: 50,
      isHeld: all,
      tooltip: 'Download',
      onPressed: all || busy
          ? null
          : () {
              ref.read(downloadProvider.notifier).downloadTracks(tracks);
              showAnchoredToast(context, 'Downloading ${tracks.length} songs',
                  icon: Icons.downloading_rounded, emphasis: true);
            },
    );
  }
}
