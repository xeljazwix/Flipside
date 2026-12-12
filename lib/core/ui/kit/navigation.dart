import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/youtube_music_service.dart';
import '../../models/music_models.dart';
import '../../networking/app_router.dart';
import '../../player/player_provider.dart';
import 'toast.dart';

/// Open any media item the way YouTube Music does:
///  - a track plays; inside a list of tracks that list becomes the queue,
///    a lone track starts a radio
///  - albums, playlists and artists open their page
void openItem(WidgetRef ref, Object item, {List<Object>? siblings}) {
  if (item is FlipTrack) {
    final tracks = (siblings ?? const []).whereType<FlipTrack>().toList();
    final index = tracks.indexWhere((t) => t.id == item.id);
    if (tracks.length > 1 && index >= 0) {
      ref.read(playerProvider.notifier).playTrack(item, queue: tracks, queueIndex: index);
    } else {
      ref.read(playerProvider.notifier).playTrack(item);
    }
  } else if (item is FlipAlbum) {
    AppRouter.router.push(item.source == FlipSource.spotify
        ? '/spotify/album/${item.id}'
        : '/album/${item.id}');
  } else if (item is FlipPlaylist) {
    if (item.source == FlipSource.spotify) {
      AppRouter.router.push(item.id == 'me' ? '/spotify/liked/me' : '/spotify/playlist/${item.id}');
    } else {
      AppRouter.router.push('/playlist/${item.id}');
    }
  } else if (item is FlipArtist) {
    if (item.source == FlipSource.spotify) {
      unawaited(openArtistByName(item.name));
    } else {
      AppRouter.router.push('/artist/${item.id}');
    }
  }
}

/// Opens the YouTube Music page of the artist called [name] (Spotify
/// artists have no page of their own here). Shows a toast when none is
/// found.
Future<void> openArtistByName(String name) async {
  try {
    final want = name.trim().toLowerCase();
    final found = await YouTubeMusicService.instance.searchArtists(name, limit: 5);
    final match = found.where((a) => a.name.trim().toLowerCase() == want).firstOrNull ??
        found.firstOrNull;
    if (match != null) {
      AppRouter.router.push('/artist/${match.id}');
      return;
    }
  } catch (e) {
    debugPrint('[openArtistByName] $e');
  }
  final ctx = AppRouter.navigatorContext;
  if (ctx != null && ctx.mounted) {
    showToast(ctx, "Couldn't find $name on YouTube Music", error: true);
  }
}

String itemTitle(Object item) => switch (item) {
      FlipTrack t => t.title,
      FlipAlbum a => a.title,
      FlipPlaylist p => p.title,
      FlipArtist r => r.name,
      _ => '',
    };

String itemSubtitle(Object item) => switch (item) {
      FlipTrack t => [
          t.artistName,
          if (t.isMusicVideo && t.playsText != null) t.playsText!,
          if (!t.isMusicVideo && t.albumName != null) t.albumName!,
        ].join(' • '),
      FlipAlbum a => [
          if (a.type != null) a.type!,
          a.artistName,
          if (a.year != null) a.year!,
        ].join(' • '),
      FlipPlaylist p => p.trackCount != null && p.source == FlipSource.spotify
          ? '${p.author ?? 'Playlist'} • ${p.trackCount} songs'
          : (p.author ?? 'Playlist'),
      FlipArtist r => r.subscribers ?? 'Artist',
      _ => '',
    };

String? itemThumb(Object item) => switch (item) {
      FlipTrack t => t.thumbnailUrl,
      FlipAlbum a => a.thumbnailUrl,
      FlipPlaylist p => p.thumbnailUrl,
      FlipArtist r => r.thumbnailUrl,
      _ => null,
    };
