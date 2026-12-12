import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/spotify_matcher.dart';
import '../../models/music_models.dart';
import '../../player/playback_settings.dart';
import '../../player/player_provider.dart';
import '../../theme/neumorphic_theme.dart';
import '../widgets/download_indicator.dart';
import 'artwork.dart';
import 'common.dart';
import 'motion.dart';
import 'sheets.dart';

class TrackTile extends ConsumerWidget {
  final FlipTrack track;
  final VoidCallback? onTap;

  final int? number;

  /// Editable playlist this row belongs to (enables "Remove").
  final String? playlistId;
  final VoidCallback? onRemoved;

  final bool showAlbum;

  const TrackTile({
    super.key,
    required this.track,
    this.onTap,
    this.number,
    this.playlistId,
    this.onRemoved,
    this.showAlbum = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The Hide explicit songs playback setting.
    if (track.isExplicit &&
        ref.watch(playbackSettingsProvider.select((s) => s.hideExplicit))) {
      return const SizedBox.shrink();
    }
    // A Spotify track plays as its YouTube match: compare with that id.
    final playId = track.isSpotify
        ? (SpotifyMatcher.instance.cachedYoutubeId(track.id) ?? track.id)
        : track.id;
    final isCurrent =
        ref.watch(playerProvider.select((s) => s.currentTrack?.id == playId));
    final isPlaying =
        isCurrent && ref.watch(playerProvider.select((s) => s.isPlaying));
    final accent = NeuTheme.accentColor(context);

    final subtitle = [
      track.artistName,
      if (showAlbum && track.albumName != null && !track.isMusicVideo) track.albumName!,
      if (track.isMusicVideo && track.playsText != null) track.playsText!,
    ].join(' • ');

    Widget leading;
    if (number != null) {
      leading = SizedBox(
        width: 30,
        child: Center(
          child: isCurrent
              ? EqualizerBars(playing: isPlaying, size: 16)
              : Text('$number',
                  style: NeuTheme.body(context,
                      size: 14,
                      weight: FontWeight.w600,
                      color: NeuTheme.onSurfaceVariant(context))),
        ),
      );
    } else {
      leading = SizedBox(
        width: 52,
        height: 52,
        child: Stack(
          children: [
            Artwork.square(track.thumbnailUrl, size: 52, radius: 12),
            if (isCurrent)
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(110),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: EqualizerBars(
                        playing: isPlaying, size: 18, color: Colors.white),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Pressable(
      pressedScale: 0.98,
      onTap: onTap,
      onLongPress: () => showTrackOptions(track,
          playlistId: playlistId, onRemoved: onRemoved),
      child: AnimatedContainer(
        duration: NeuTheme.animDuration,
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        padding: const EdgeInsets.fromLTRB(8, 7, 0, 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: isCurrent ? accent.withAlpha(22) : Colors.transparent,
        ),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.body(context,
                        size: 15,
                        weight: FontWeight.w600,
                        color: isCurrent ? accent : null),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (track.isExplicit) const ExplicitBadge(),
                      Expanded(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.caption(context, size: 12.5),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            DownloadIndicator(videoId: playId, size: 16),
            if (track.duration != null)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(formatDuration(track.duration),
                    style: NeuTheme.caption(context, size: 12)),
              ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.more_vert_rounded,
                  size: 20, color: NeuTheme.onSurfaceVariant(context)),
              onPressed: () => showTrackOptions(track,
                  playlistId: playlistId, onRemoved: onRemoved),
            ),
          ],
        ),
      ),
    );
  }
}
