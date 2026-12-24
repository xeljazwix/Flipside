import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/library/providers/library_provider.dart';
import '../../../features/spotify/spotify_providers.dart';
import '../../api/spotify_matcher.dart';
import '../../api/spotify_service.dart';
import '../../api/youtube_music_service.dart';
import '../../models/music_models.dart';
import '../../theme/neumorphic_theme.dart';
import '../kit/artwork.dart';
import '../kit/common.dart';
import '../kit/glass.dart';
import '../kit/skeleton.dart';
import 'neu_text_field.dart';

/// [context] must be under a Navigator (use `AppRouter.navigatorContext`
/// from the player overlay).
Future<void> showAddToPlaylistSheet(BuildContext context, FlipTrack track) =>
    _show(context, _Source(track: track, label: track.title));

Future<void> showAddCollectionSheet(
  BuildContext context, {
  required String sourcePlaylistId,
  required String title,
}) =>
    _show(context, _Source(playlistId: sourcePlaylistId, label: title));

class _Source {
  final FlipTrack? track;
  final String? playlistId;
  final String label;
  const _Source({this.track, this.playlistId, required this.label});
}

Future<void> _show(BuildContext context, _Source source) {
  return showModalBottomSheet(
    context: context,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: Glass(radius: 30, opacity: 0.88, child: _AddToPlaylistSheet(source: source)),
    ),
  );
}

class _AddToPlaylistSheet extends ConsumerStatefulWidget {
  final _Source source;
  const _AddToPlaylistSheet({required this.source});

  @override
  ConsumerState<_AddToPlaylistSheet> createState() => _AddToPlaylistSheetState();
}

class _AddToPlaylistSheetState extends ConsumerState<_AddToPlaylistSheet> {
  bool _busy = false;

  Future<bool> _addTo(String playlistId) {
    final s = widget.source;
    final yt = YouTubeMusicService.instance;
    if (s.track != null) return yt.addToPlaylist(playlistId, [s.track!.id]);
    return yt.addPlaylistToPlaylist(playlistId, s.playlistId!);
  }

  Future<void> _pick(FlipPlaylist p) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await _addTo(p.id);
    if (!mounted) return;
    Navigator.pop(context);
    showToast(context, ok ? 'Added to ${p.title}' : "Couldn't add to ${p.title}",
        icon: ok ? Icons.playlist_add_check_rounded : Icons.error_outline);
  }

  Future<void> _pickSpotify(FlipPlaylist p) async {
    if (_busy) return;
    setState(() => _busy = true);
    String message;
    var ok = false;
    try {
      final id = await SpotifyMatcher.instance.spotifyIdFor(widget.source.track!);
      if (id == null) {
        message = "Couldn't find this song on Spotify";
      } else {
        await SpotifyService.instance.addToPlaylist(p.id, [id]);
        ok = true;
        message = 'Added to ${p.title} on Spotify';
      }
    } catch (e) {
      debugPrint('[Playlists] Spotify add failed: $e');
      message = "Couldn't add to ${p.title}";
    }
    if (!mounted) return;
    Navigator.pop(context);
    showToast(context, message,
        icon: ok ? Icons.playlist_add_check_rounded : Icons.error_outline, error: ok ? null : true);
  }

  Future<void> _createNew() async {
    final controller = TextEditingController(
        text: widget.source.track == null ? widget.source.label : '');
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NeuTheme.background(ctx),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Text('New playlist', style: NeuTheme.display(ctx, size: 17)),
        content: NeuTextField(
          controller: controller,
          hintText: 'Playlist name',
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.isEmpty || !mounted) return;

    setState(() => _busy = true);
    final yt = YouTubeMusicService.instance;
    final s = widget.source;
    final id = await yt.createPlaylist(title,
        videoIds: s.track != null ? [s.track!.id] : const []);
    if (id != null && s.playlistId != null) {
      await yt.addPlaylistToPlaylist(id, s.playlistId!);
    }
    if (!mounted) return;
    ref.invalidate(libraryPlaylistsProvider);
    Navigator.pop(context);
    showToast(context, id != null ? 'Created "$title"' : "Couldn't create the playlist",
        icon: id != null ? Icons.playlist_add_check_rounded : Icons.error_outline);
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 6),
        child: Text(title, style: NeuTheme.label(context)),
      );

  List<Widget> _rows(
    AsyncValue<List<FlipPlaylist>> playlists,
    bool Function(FlipPlaylist) takes,
    void Function(FlipPlaylist) onPick,
  ) =>
      playlists.when(
        loading: () => const [SkeletonTrackList(count: 4)],
        error: (e, _) => const [
          MessageState(icon: Icons.cloud_off_rounded, title: "Couldn't load your playlists"),
        ],
        data: (list) => [
          for (final p in list.where(takes))
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: Artwork.square(p.thumbnailUrl,
                  size: 46, radius: 12, placeholderIcon: Icons.queue_music_rounded),
              title: Text(p.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NeuTheme.body(context, size: 15, weight: FontWeight.w500)),
              subtitle: p.author == null
                  ? null
                  : Text(p.author!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.caption(context)),
              onTap: _busy ? null : () => onPick(p),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    // Only single songs go to Spotify; whole YouTube playlists stay there.
    final onSpotify = widget.source.track != null && ref.watch(spotifyConnectedProvider);
    final signedIn = YouTubeMusicService.instance.isAuthenticated;
    final playlists = ref.watch(libraryPlaylistsProvider);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.72),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 42,
            height: 5,
            decoration: BoxDecoration(
              color: NeuTheme.onSurfaceVariant(context).withAlpha(90),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('ADD TO PLAYLIST', style: NeuTheme.label(context)),
                      const SizedBox(height: 4),
                      Text(widget.source.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.caption(context, size: 13)),
                    ],
                  ),
                ),
                if (_busy)
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: NeuTheme.accentColor(context)),
                  ),
              ],
            ),
          ),
          if (!signedIn && !onSpotify)
            const MessageState(
              icon: Icons.lock_outline_rounded,
              title: 'Sign in to use playlists',
              message: 'Connect your account from the Library tab.',
            )
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  if (signedIn) ...[
                    if (onSpotify) _section('YOUTUBE MUSIC'),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                      leading: Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: NeuTheme.accentColor(context).withAlpha(40),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.add_rounded, color: NeuTheme.accentColor(context)),
                      ),
                      title: Text('New playlist',
                          style: NeuTheme.body(context, size: 15, weight: FontWeight.w600)),
                      onTap: _busy ? null : _createNew,
                    ),
                    ..._rows(
                      playlists,
                      // Liked Music, mixes and Episodes can't take manual adds.
                      (p) =>
                          p.id != 'LM' &&
                          p.id != 'SE' &&
                          !p.id.startsWith('RD') &&
                          p.id != widget.source.playlistId,
                      _pick,
                    ),
                  ],
                  if (onSpotify) ...[
                    _section('SPOTIFY'),
                    ..._rows(ref.watch(spotifyEditablePlaylistsProvider), (_) => true, _pickSpotify),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
