import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/player/widgets/sleep_timer_sheet.dart';
import '../../../features/settings/providers/download_provider.dart';
import '../../api/spotify_matcher.dart';
import '../../api/youtube_music_service.dart';
import '../../models/music_models.dart';
import '../../networking/app_router.dart';
import '../../player/player_provider.dart';
import '../../theme/neumorphic_theme.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/neu_button.dart';
import 'artwork.dart';
import 'common.dart';
import 'glass.dart';
import 'like_button.dart';
import 'motion.dart';

/// Open a bottom sheet from anywhere (also from the player overlay, which
/// has no Navigator of its own).
Future<T?> showNeuSheet<T>(
  WidgetBuilder builder, {
  bool scrollControlled = true,
}) {
  final ctx = AppRouter.navigatorContext;
  if (ctx == null) return Future.value(null);
  return showModalBottomSheet<T>(
    context: ctx,
    useSafeArea: true,
    isScrollControlled: scrollControlled,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withAlpha(110),
    builder: (c) => Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: Glass(
        radius: 30,
        opacity: 0.86,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 5,
                decoration: BoxDecoration(
                  color: NeuTheme.onSurfaceVariant(c).withAlpha(90),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              Flexible(child: builder(c)),
            ],
          ),
        ),
      ),
    ),
  );
}

class SheetAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;

  const SheetAction({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? NeuTheme.onSurface(context);
    return InkWell(
      onTap: onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onTap!();
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        child: Row(
          children: [
            Icon(
              icon,
              size: 22,
              color: color ?? NeuTheme.onSurfaceVariant(context),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Text(
                label,
                style: NeuTheme.body(
                  context,
                  size: 15,
                  weight: FontWeight.w500,
                  color: c,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum QueueSpot { playing, upNext, queued, none }

/// Where track [id] stands in the queue: the song playing now, the next
/// one, further down the queue ([index] is its position), or not coming up
/// at all (already played entries count as not coming up).
@visibleForTesting
({QueueSpot spot, int index}) queueSpotOf(
  List<String> queueIds,
  int queueIndex, {
  required String? currentId,
  required String id,
}) {
  if (id == currentId) return (spot: QueueSpot.playing, index: queueIndex);
  for (var i = queueIndex + 1; i < queueIds.length; i++) {
    if (queueIds[i] == id) {
      return (
        spot: i == queueIndex + 1 ? QueueSpot.upNext : QueueSpot.queued,
        index: i,
      );
    }
  }
  return (spot: QueueSpot.none, index: -1);
}

/// Everything you can do with a track, picked for where the track stands:
/// the song playing now gets player tools (sleep timer, equalizer) instead
/// of queue actions, and a song already coming up says so instead of
/// offering to queue it again.
///
/// [playlistId] + [onRemoved]: the track is shown inside that editable
/// playlist and can be removed from it.
/// [onClosePlayer] (from the player) adds "Close player" at the end.
/// [onNavigate] opens a page instead of a plain push (the player passes
/// one that collapses itself first).
Future<void> showTrackOptions(
  FlipTrack track, {
  String? playlistId,
  VoidCallback? onRemoved,
  VoidCallback? onClosePlayer,
  void Function(String route)? onNavigate,
}) async {
  // Spotify tracks act through their YouTube Music match (like, download,
  // add to playlist, go to album or artist).
  final spotifyId = track.isSpotify ? track.id : null;
  if (track.isSpotify) {
    final resolved = await SpotifyMatcher.instance.resolve(track);
    if (resolved == null) {
      final ctx = AppRouter.navigatorContext;
      if (ctx != null && ctx.mounted) {
        showToast(ctx, "Couldn't find this song on YouTube Music", error: true);
      }
      return;
    }
    track = resolved;
  }
  return showNeuSheet(
    (ctx) => _TrackOptions(
      track: track,
      spotifyId: spotifyId,
      playlistId: playlistId,
      onRemoved: onRemoved,
      onClosePlayer: onClosePlayer,
      onNavigate: onNavigate,
    ),
  );
}

class _TrackOptions extends ConsumerWidget {
  final FlipTrack track;

  /// Set when the song was opened from Spotify, whose link it then shares.
  final String? spotifyId;
  final String? playlistId;
  final VoidCallback? onRemoved;
  final VoidCallback? onClosePlayer;
  final void Function(String route)? onNavigate;

  const _TrackOptions({
    required this.track,
    this.spotifyId,
    this.playlistId,
    this.onRemoved,
    this.onClosePlayer,
    this.onNavigate,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.read(downloadProvider.notifier).checkStatus(track.id);
    final dl =
        ref.watch(downloadProvider.select((m) => m[track.id])) ??
        const DownloadState();
    final spot = ref.watch(
      playerProvider.select(
        (s) => queueSpotOf(
          [for (final t in s.queue) t.id],
          s.queueIndex,
          currentId: s.currentTrack?.id,
          id: track.id,
        ),
      ),
    );
    final player = ref.read(playerProvider.notifier);
    final accent = NeuTheme.accentColor(context);
    final playing = spot.spot == QueueSpot.playing;

    void close() => Navigator.of(context).pop();
    // Toasts outlive the sheet, so they go to the app's navigator.
    void toast(String text, IconData icon) {
      final ctx = AppRouter.navigatorContext ?? context;
      if (ctx.mounted) showToast(ctx, text, icon: icon);
    }

    void go(String route) {
      close();
      (onNavigate ?? AppRouter.router.push)(route);
    }

    final actions = <_OptionTile>[
      if (spot.spot == QueueSpot.queued)
        _OptionTile(
          icon: Icons.playlist_play_rounded,
          label: 'Play next',
          onTap: () {
            close();
            // Already in the queue: move it up instead of adding a copy.
            player.moveQueueItem(
              spot.index,
              ref.read(playerProvider).queueIndex + 1,
            );
            toast('Moved up to play next', Icons.playlist_play_rounded);
          },
        )
      else if (spot.spot == QueueSpot.none)
        _OptionTile(
          icon: Icons.playlist_play_rounded,
          label: 'Play next',
          onTap: () {
            close();
            player.playNext(track);
            toast('Playing next', Icons.playlist_play_rounded);
          },
        ),
      if (spot.spot == QueueSpot.none)
        _OptionTile(
          icon: Icons.queue_music_rounded,
          label: 'Add to queue',
          onTap: () {
            close();
            player.addToQueue(track);
            toast('Added to queue', Icons.queue_music_rounded);
          },
        ),
      _OptionTile(
        icon: Icons.radio_rounded,
        label: 'Start radio',
        onTap: () async {
          close();
          if (!playing) {
            player.playTrack(track);
            return;
          }
          // The playing song keeps playing; what follows becomes its radio.
          final ok = await player.startRadioFromCurrent();
          toast(ok ? 'Radio up next' : "Couldn't start a radio", Icons.radio_rounded);
        },
      ),
      _OptionTile(
        icon: Icons.playlist_add_rounded,
        label: 'Add to playlist',
        onTap: () {
          close();
          final ctx = AppRouter.navigatorContext;
          if (ctx != null) showAddToPlaylistSheet(ctx, track);
        },
      ),
      _OptionTile(
        icon: dl.isDownloaded
            ? Icons.download_done_rounded
            : dl.isDownloading
            ? Icons.downloading_rounded
            : Icons.download_rounded,
        label: dl.isDownloaded
            ? 'Downloaded'
            : dl.isDownloading
            ? '${(dl.progress * 100).round()}%'
            : 'Download',
        active: dl.isDownloaded,
        onTap: dl.isDownloading
            ? null
            : () {
                close();
                ref.read(downloadProvider.notifier).toggleDownload(track);
                if (dl.isDownloaded) {
                  toast('Download removed', Icons.download_rounded);
                }
              },
      ),
      _OptionTile(
        icon: Icons.link_rounded,
        label: 'Copy link',
        onTap: () {
          close();
          Clipboard.setData(
            ClipboardData(
              text: spotifyId != null
                  ? 'https://open.spotify.com/track/$spotifyId'
                  : 'https://music.youtube.com/watch?v=${track.id}',
            ),
          );
          toast('Link copied', Icons.link_rounded);
        },
      ),
      if (playing) ...[
        _OptionTile(
          icon: Icons.bedtime_outlined,
          label: 'Sleep timer',
          onTap: () {
            close();
            showSleepTimer();
          },
        ),
        _OptionTile(
          icon: Icons.graphic_eq_rounded,
          label: 'Equalizer',
          onTap: () => go(AppRouter.equalizer),
        ),
      ],
    ];

    final artists = [
      for (final a in track.artists.where((a) => a.id != null).take(3))
        (name: a.name, id: a.id!),
      if (track.artists.every((a) => a.id == null) && track.artistId != null)
        (name: track.artistName, id: track.artistId!),
    ];
    final links = <Widget>[
      if (track.albumId != null)
        _GoToPill(
          icon: Icons.album_rounded,
          label: track.albumName ?? 'Album',
          onTap: () => go('/album/${track.albumId}'),
        ),
      for (final a in artists)
        _GoToPill(
          icon: Icons.person_rounded,
          label: a.name,
          onTap: () => go('/artist/${a.id}'),
        ),
    ];

    final canRemove = playlistId != null && track.setVideoId != null;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(track: track, spot: spot.spot, accent: accent),
          const SizedBox(height: 18),
          _TileGrid(tiles: actions),
          if (links.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('GO TO', style: NeuTheme.label(context)),
            const SizedBox(height: 10),
            Wrap(spacing: 10, runSpacing: 10, children: links),
          ],
          if (canRemove || onClosePlayer != null) ...[
            const SizedBox(height: 14),
            Divider(color: NeuTheme.divider(context), height: 1),
            const SizedBox(height: 4),
            if (canRemove)
              _QuietAction(
                icon: Icons.remove_circle_outline_rounded,
                label: 'Remove from this playlist',
                onTap: () async {
                  close();
                  final ok = await YouTubeMusicService.instance
                      .removeFromPlaylist(playlistId!, [track]);
                  if (ok) onRemoved?.call();
                  toast(
                    ok ? 'Removed from playlist' : "Couldn't remove it",
                    Icons.remove_circle_outline_rounded,
                  );
                },
              ),
            if (onClosePlayer != null)
              _QuietAction(
                icon: Icons.close_rounded,
                label: 'Close player',
                onTap: () {
                  close();
                  onClosePlayer!();
                },
              ),
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final FlipTrack track;
  final QueueSpot spot;
  final Color accent;
  const _Header({
    required this.track,
    required this.spot,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final badge = switch (spot) {
      QueueSpot.playing => 'NOW PLAYING',
      QueueSpot.upNext => 'UP NEXT',
      QueueSpot.queued => 'IN YOUR QUEUE',
      QueueSpot.none => null,
    };
    return Row(
      children: [
        Artwork.square(track.thumbnailUrl, size: 64, radius: 14),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (badge != null) ...[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (spot == QueueSpot.playing) ...[
                      EqualizerBars(color: accent, size: 11),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        badge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NeuTheme.label(context).copyWith(color: accent),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
              ],
              Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NeuTheme.body(
                  context,
                  size: 16,
                  weight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                track.artistName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NeuTheme.caption(context, size: 13),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        LikeButton(track: track, size: 50, raised: true),
      ],
    );
  }
}

class _OptionTile {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;
  const _OptionTile({
    required this.icon,
    required this.label,
    this.onTap,
    this.active = false,
  });
}

class _TileGrid extends StatelessWidget {
  final List<_OptionTile> tiles;
  const _TileGrid({required this.tiles});

  static const _perRow = 3;
  static const _gap = 12.0;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += _perRow) {
      final row = tiles.sublist(i, (i + _perRow).clamp(0, tiles.length));
      if (rows.isNotEmpty) rows.add(const SizedBox(height: _gap));
      rows.add(
        Row(
          children: [
            for (var j = 0; j < _perRow; j++) ...[
              if (j > 0) const SizedBox(width: _gap),
              Expanded(
                child: j < row.length
                    ? _Tile(tile: row[j])
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }
}

class _Tile extends StatelessWidget {
  final _OptionTile tile;
  const _Tile({required this.tile});

  @override
  Widget build(BuildContext context) {
    final color = tile.active
        ? NeuTheme.accentColor(context)
        : NeuTheme.onSurfaceVariant(context);
    return NeuButton(
      onPressed: tile.onTap,
      height: 82,
      borderRadius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(tile.icon, size: 24, color: color),
          const SizedBox(height: 8),
          Text(
            tile.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: NeuTheme.body(
              context,
              size: 12.5,
              weight: FontWeight.w600,
              color: tile.active ? color : NeuTheme.onSurface(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _GoToPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _GoToPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 220),
      child: NeuButton(
        onPressed: onTap,
        height: 40,
        borderRadius: 20,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: NeuTheme.onSurfaceVariant(context)),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NeuTheme.body(
                  context,
                  size: 13.5,
                  weight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A plain text row for the actions that remove or close something, kept
/// apart from the tiles so they are not hit by accident.
class _QuietAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _QuietAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = NeuTheme.error;
    return Pressable(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: c),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NeuTheme.body(
                  context,
                  size: 14.5,
                  weight: FontWeight.w600,
                  color: c,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
