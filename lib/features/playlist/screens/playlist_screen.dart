import 'dart:async';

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
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/sheets.dart';
import '../../../core/ui/kit/skeleton.dart';
import '../../../core/ui/kit/track_tile.dart';
import '../../../core/ui/widgets/add_to_playlist_sheet.dart';
import '../../../core/ui/widgets/neu_icon_button.dart';
import '../../../core/ui/widgets/neu_text_field.dart';
import '../../library/providers/library_provider.dart';
import '../../settings/providers/download_provider.dart';

class PlaylistScreen extends ConsumerStatefulWidget {
  final String playlistId;
  const PlaylistScreen({super.key, required this.playlistId});

  @override
  ConsumerState<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends ConsumerState<PlaylistScreen> {
  FlipPlaylist? _p;
  List<FlipTrack> _tracks = [];
  bool _loading = true;

  bool get _isLiked => widget.playlistId == 'LM';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await YouTubeMusicService.instance.getPlaylist(widget.playlistId);
    if (!mounted) return;
    setState(() {
      _p = p;
      _tracks = p?.tracks ?? [];
      _loading = false;
    });
    if (p != null && !p.isEditable && !_isLiked) unawaited(_showSongVersions());
  }

  Timer? _versionsFlush;

  /// Playlists made by YouTube are often music videos. Show each as its
  /// song (album artwork, title, album), the version that plays anyway.
  /// Only for playlists you can't edit: editing needs the original ids.
  Future<void> _showSongVersions() async {
    final source = List<FlipTrack>.from(_tracks);
    final found = <int, FlipTrack>{};
    void flush() {
      if (!mounted || found.isEmpty) return;
      final next = List<FlipTrack>.from(_tracks);
      for (final e in found.entries) {
        if (e.key < next.length && next[e.key].id == source[e.key].id) {
          next[e.key] = e.value.copyWith(setVideoId: source[e.key].setVideoId);
        }
      }
      found.clear();
      setState(() => _tracks = next);
    }

    await YouTubeMusicService.instance.resolveSongVersions(
      source,
      cancelled: () => !mounted,
      onFound: (i, song) {
        found[i] = song;
        _versionsFlush ??= Timer(const Duration(milliseconds: 350), () {
          _versionsFlush = null;
          flush();
        });
      },
    );
    _versionsFlush?.cancel();
    _versionsFlush = null;
    flush();
  }

  @override
  void dispose() {
    _versionsFlush?.cancel();
    super.dispose();
  }

  void _play({int start = 0, bool shuffle = false}) {
    if (_tracks.isEmpty) return;
    ref
        .read(playerProvider.notifier)
        .playCollection(_tracks, startIndex: start, shuffle: shuffle);
  }

  Future<String?> _prompt(String title, String initial, {int lines = 1}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NeuTheme.background(ctx),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Text(title, style: NeuTheme.display(ctx, size: 17)),
        content: NeuTextField(controller: c, autofocus: true, maxLines: lines),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Save')),
        ],
      ),
    ).whenComplete(c.dispose);
  }

  Future<void> _rename() async {
    final p = _p!;
    final v = await _prompt('Rename playlist', p.title);
    if (v == null || v.isEmpty || v == p.title) return;
    final ok = await YouTubeMusicService.instance.renamePlaylist(p.id, v);
    if (!mounted) return;
    showToast(context, ok ? 'Renamed' : "Couldn't rename");
    if (ok) {
      ref.invalidate(libraryPlaylistsProvider);
      _load();
    }
  }

  Future<void> _editDescription() async {
    final p = _p!;
    final v = await _prompt('Description', p.description ?? '', lines: 4);
    if (v == null) return;
    final ok = await YouTubeMusicService.instance.setPlaylistDescription(p.id, v);
    if (!mounted) return;
    showToast(context, ok ? 'Description updated' : "Couldn't update");
    if (ok) _load();
  }

  Future<void> _delete() async {
    final p = _p!;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NeuTheme.background(ctx),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Text('Delete playlist?', style: NeuTheme.display(ctx, size: 17)),
        content: Text('"${p.title}" will be permanently deleted from your account.',
            style: NeuTheme.body(ctx)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Delete', style: TextStyle(color: NeuTheme.error)),
          ),
        ],
      ),
    );
    if (yes != true) return;
    final ok = await YouTubeMusicService.instance.deletePlaylist(p.id);
    if (!mounted) return;
    showToast(context, ok ? 'Playlist deleted' : "Couldn't delete it");
    if (ok) {
      ref.invalidate(libraryPlaylistsProvider);
      AppRouter.router.pop();
    }
  }

  void _more() {
    final p = _p;
    if (p == null) return;
    showNeuSheet((ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            SheetAction(
              icon: Icons.queue_music_rounded,
              label: 'Add to queue',
              onTap: () {
                Navigator.pop(ctx);
                for (final t in _tracks) {
                  ref.read(playerProvider.notifier).addToQueue(t);
                }
                showToast(context, 'Added ${_tracks.length} songs to queue');
              },
            ),
            if (YouTubeMusicService.instance.isAuthenticated)
              SheetAction(
                icon: Icons.playlist_add_rounded,
                label: 'Add all to a playlist',
                onTap: () {
                  Navigator.pop(ctx);
                  final nav = AppRouter.navigatorContext;
                  if (nav != null) {
                    showAddCollectionSheet(nav, sourcePlaylistId: p.id, title: p.title);
                  }
                },
              ),
            SheetAction(
              icon: Icons.download_rounded,
              label: 'Download all',
              onTap: () {
                Navigator.pop(ctx);
                ref.read(downloadProvider.notifier).downloadTracks(_tracks);
                showToast(context, 'Downloading ${_tracks.length} songs');
              },
            ),
            if (p.isEditable && !_isLiked) ...[
              SheetAction(icon: Icons.edit_rounded, label: 'Rename', onTap: () {
                Navigator.pop(ctx);
                _rename();
              }),
              SheetAction(icon: Icons.notes_rounded, label: 'Edit description', onTap: () {
                Navigator.pop(ctx);
                _editDescription();
              }),
              SheetAction(
                icon: Icons.delete_outline_rounded,
                label: 'Delete playlist',
                color: NeuTheme.error,
                onTap: () {
                  Navigator.pop(ctx);
                  _delete();
                },
              ),
            ],
            SheetAction(
              icon: Icons.link_rounded,
              label: 'Copy link',
              onTap: () {
                Navigator.pop(ctx);
                Clipboard.setData(ClipboardData(
                    text: 'https://music.youtube.com/playlist?list=${p.id}'));
                showToast(context, 'Link copied', icon: Icons.link_rounded);
              },
            ),
            const SizedBox(height: 8),
          ],
        ));
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    if (_loading) {
      return const DetailScaffold(title: '', slivers: [
        SliverToBoxAdapter(child: SkeletonDetailHeader()),
        SliverToBoxAdapter(child: SkeletonTrackList()),
      ]);
    }
    if (p == null) {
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

    final stats = [
      if (p.year != null) p.year!,
      if (p.viewsText != null) p.viewsText!,
      '${p.trackCount ?? _tracks.length} songs',
      if (p.durationText != null) p.durationText!,
    ].join(' • ');

    return DetailScaffold(
      title: p.title,
      onRefresh: _load,
      actions: [NeuIconButton(icon: Icons.more_horiz_rounded, size: 42, onPressed: _more)],
      slivers: [
        SliverToBoxAdapter(
          child: CollectionHero(
            imageUrl: p.thumbnailUrl,
            title: _isLiked ? 'Liked Music' : p.title,
            meta: [
              if (p.author != null)
                ArtistLinks(
                  artists: [FlipArtistRef(name: p.author!, id: p.authorId)],
                  fallback: p.author!,
                ),
              Text(stats,
                  textAlign: TextAlign.center,
                  style: NeuTheme.caption(context, size: 13)),
            ],
            description: p.description,
            actions: CollectionActions(
              onPlay: () => _play(),
              onShuffle: () => _play(shuffle: true),
              leading: _isLiked
                  ? null
                  : !p.isEditable
                      ? _SavePlaylistButton(playlist: p)
                      : NeuIconButton(
                          icon: Icons.edit_rounded,
                          size: 50,
                          tooltip: 'Rename',
                          onPressed: _rename,
                        ),
              trailing: [_DownloadAll(tracks: _tracks)],
            ),
          ),
        ),
        if (_tracks.isEmpty)
          const SliverToBoxAdapter(
            child: MessageState(
              icon: Icons.queue_music_rounded,
              title: 'No songs yet',
              message: 'Add songs from any track menu.',
            ),
          ),
        SliverList.builder(
          itemCount: _tracks.length,
          itemBuilder: (context, i) {
            final t = _tracks[i];
            return FadeSlideIn(
              index: i,
              child: TrackTile(
                track: t,
                playlistId: p.isEditable ? p.id : null,
                onRemoved: () => setState(() => _tracks = _tracks
                    .where((x) => !(x.id == t.id && x.setVideoId == t.setVideoId))
                    .toList()),
                onTap: () => _play(start: i),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _SavePlaylistButton extends ConsumerWidget {
  final FlipPlaylist playlist;
  const _SavePlaylistButton({required this.playlist});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(
        isPlaylistSavedProvider((id: playlist.id, fromPage: playlist.inLibrary)));
    return NeuIconButton(
      icon: saved ? Icons.library_add_check_rounded : Icons.library_add_rounded,
      size: 50,
      isHeld: saved,
      tooltip: saved ? 'Remove from library' : 'Save to library',
      onPressed: () async {
        if (!YouTubeMusicService.instance.isAuthenticated) {
          showAnchoredToast(context, 'Sign in from Library to save playlists');
          return;
        }
        final r = await ref
            .read(libraryActionsProvider.notifier)
            .togglePlaylistSaved(playlist.id, currentlySaved: saved);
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

class _DownloadAll extends ConsumerWidget {
  final List<FlipTrack> tracks;
  const _DownloadAll({required this.tracks});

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
      onPressed: all || busy || tracks.isEmpty
          ? null
          : () {
              ref.read(downloadProvider.notifier).downloadTracks(tracks);
              showAnchoredToast(context, 'Downloading ${tracks.length} songs',
                  icon: Icons.downloading_rounded, emphasis: true);
            },
    );
  }
}
