import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/spotify_service.dart';
import '../../core/api/youtube_music_service.dart';
import '../../core/auth/spotify_auth_notifier.dart';
import '../../core/models/music_models.dart';

// Spotify library and Home data. Every provider depends only on the
// connected flag, so profile refreshes do not refetch everything.

final spotifyConnectedProvider =
    Provider<bool>((ref) => ref.watch(spotifyAuthProvider.select((s) => s.isAuthenticated)));

SpotifyService get _sp => SpotifyService.instance;

final spotifyPlaylistsProvider = FutureProvider<List<FlipPlaylist>>((ref) async {
  if (!ref.watch(spotifyConnectedProvider)) return [];
  return _sp.getMyPlaylists();
});

final spotifySavedTracksProvider = FutureProvider<List<FlipTrack>>((ref) async {
  if (!ref.watch(spotifyConnectedProvider)) return [];
  return _sp.getSavedTracks();
});

final spotifySavedAlbumsProvider = FutureProvider<List<FlipAlbum>>((ref) async {
  if (!ref.watch(spotifyConnectedProvider)) return [];
  return _sp.getSavedAlbums();
});

final spotifyFollowedArtistsProvider = FutureProvider<List<FlipArtist>>((ref) async {
  if (!ref.watch(spotifyConnectedProvider)) return [];
  return _sp.getFollowedArtists();
});

FlipPlaylist spotifyLikedPlaylist({int? count}) => FlipPlaylist(
      id: 'me',
      title: 'Liked Songs',
      author: 'Spotify',
      trackCount: count,
      source: FlipSource.spotify,
    );

final spotifyHomeProvider = FutureProvider<List<FlipShelf>>((ref) async {
  if (!ref.watch(spotifyConnectedProvider)) return [];

  Future<T> safe<T>(Future<T> f, T empty, String what) async {
    try {
      return await f;
    } on SpotifyException catch (e) {
      if (e.kind == SpotifyErrorKind.rejected) rethrow;
      debugPrint('[SpotifyHome] $what: $e');
      return empty;
    }
  }

  final results = await Future.wait([
    safe(_sp.getMyPlaylists(max: 50), <FlipPlaylist>[], 'playlists'),
    safe(_sp.getHomeShelves(sectionItemsLimit: 10), <FlipShelf>[], 'home'),
  ]);
  final playlists = results[0] as List<FlipPlaylist>;
  final homeShelves = results[1] as List<FlipShelf>;

  // A failure on every call is a failure of Home.
  if (playlists.isEmpty && homeShelves.isEmpty) {
    await _sp.getMe();
  }

  return [
    if (playlists.isNotEmpty)
      FlipShelf(
        title: 'Your playlists',
        strapline: 'From Spotify',
        items: [spotifyLikedPlaylist(), ...playlists],
      ),
    ...homeShelves,
  ];
});

final spotifyEditablePlaylistsProvider = FutureProvider.autoDispose<List<FlipPlaylist>>((ref) async {
  if (!ref.watch(spotifyConnectedProvider)) return [];
  return _sp.getEditablePlaylists();
});

/// Twelve of the newest 300 liked songs, others every day.
List<FlipTrack> dailyLiked(List<FlipTrack> liked, DateTime day) {
  final pool = liked.take(300).toList();
  final first = DateTime.utc(day.year);
  final yearDay = DateTime.utc(day.year, day.month, day.day).difference(first).inDays;
  pool.shuffle(math.Random(yearDay + day.year * 400));
  return pool.take(12).toList();
}

/// Home shelves made from the Spotify library: liked songs, and more from the
/// first artists followed there (looked up on YouTube Music).
final spotifyTasteProvider = FutureProvider<List<FlipShelf>>((ref) async {
  if (!ref.watch(spotifyConnectedProvider)) return [];
  Future<List<T>> safe<T>(Future<List<T>> f) => f.catchError((Object e) {
        debugPrint('[SpotifyTaste] $e');
        return <T>[];
      });
  final likedFuture = safe(ref.watch(spotifySavedTracksProvider.future));
  final followed = await safe(ref.watch(spotifyFollowedArtistsProvider.future));
  final liked = await likedFuture;

  Future<FlipArtist?> find(String name) async {
    try {
      final hits = await YouTubeMusicService.instance.searchArtists(name, limit: 5);
      final want = name.trim().toLowerCase();
      final match =
          hits.where((a) => a.name.trim().toLowerCase() == want).firstOrNull ?? hits.firstOrNull;
      return match == null ? null : await YouTubeMusicService.instance.getArtist(match.id);
    } catch (e) {
      debugPrint('[SpotifyTaste] $e');
      return null;
    }
  }

  final artists = [
    ...(await Future.wait([for (final a in followed.take(3)) find(a.name)])).nonNulls,
  ];
  return [
    if (liked.isNotEmpty)
      FlipShelf(
        title: 'From your liked songs',
        strapline: 'From Spotify',
        items: dailyLiked(liked, DateTime.now()),
      ),
    ...followedShelves(artists),
  ];
});

/// Shelves from the pages of the first [artists] followed on Spotify.
List<FlipShelf> followedShelves(List<FlipArtist> artists) {
  if (artists.isEmpty) return const [];
  final seen = <String>{};
  final fresh = [
    for (final a in artists)
      for (final r in [...a.singles, ...a.albums])
        if (seen.add(r.id)) r,
  ];
  int year(FlipAlbum a) => int.tryParse(a.year ?? '') ?? 0;
  final order = [for (var i = 0; i < fresh.length; i++) i]
    ..sort((a, b) {
      final y = year(fresh[b]) - year(fresh[a]);
      return y != 0 ? y : a - b;
    });
  return [
    if (artists.first.related.isNotEmpty)
      FlipShelf(
        title: 'More like ${artists.first.name}',
        strapline: 'Because you follow them on Spotify',
        items: artists.first.related,
      ),
    if (fresh.length >= 3)
      FlipShelf(
        title: 'New from artists you follow',
        strapline: 'From Spotify',
        items: [for (final i in order.take(14)) fresh[i]],
      ),
    if (artists.length > 1 && artists[1].topTracks.length >= 4)
      FlipShelf(
        title: '${artists[1].name} essentials',
        strapline: 'An artist you follow',
        items: artists[1].topTracks.take(12).toList(),
      ),
  ];
}

enum SpotifyCollectionKind {
  playlist,
  album,
  liked;

  static SpotifyCollectionKind parse(String? s) => switch (s) {
        'album' => album,
        'liked' => liked,
        _ => playlist,
      };
}

class SpotifyCollection {
  final String title;
  final String? imageUrl;
  final String? subtitle;
  final String? meta;
  final String? description;
  final List<FlipTrack> tracks;

  final String? note;

  const SpotifyCollection({
    required this.title,
    this.imageUrl,
    this.subtitle,
    this.meta,
    this.description,
    this.tracks = const [],
    this.note,
  });
}

final spotifyCollectionProvider = FutureProvider.autoDispose
    .family<SpotifyCollection, ({SpotifyCollectionKind kind, String id})>((ref, k) async {
  switch (k.kind) {
    case SpotifyCollectionKind.liked:
      final tracks = await ref.watch(spotifySavedTracksProvider.future);
      return SpotifyCollection(
        title: 'Liked Songs',
        subtitle: 'Spotify',
        meta: '${tracks.length} songs',
        tracks: tracks,
      );
    case SpotifyCollectionKind.album:
      final a = await _sp.getAlbum(k.id);
      if (a == null) throw StateError('Album not found');
      return SpotifyCollection(
        title: a.title,
        imageUrl: a.thumbnailUrl,
        subtitle: a.artistName,
        meta: [a.type, a.year, a.trackCountText, a.durationText].whereType<String>().join(' • '),
        tracks: a.tracks,
      );
    case SpotifyCollectionKind.playlist:
      final results = await Future.wait([
        _sp.getPlaylist(k.id),
        _sp.getPlaylistTracks(k.id),
      ]);
      final p = results[0] as FlipPlaylist?;
      final tracks = results[1] as List<FlipTrack>;
      if (p == null) throw StateError('Playlist not found');
      final count = p.trackCount ?? tracks.length;
      return SpotifyCollection(
        title: p.title,
        imageUrl: p.thumbnailUrl,
        subtitle: p.author,
        meta: '$count ${count == 1 ? 'song' : 'songs'}',
        description: p.description,
        tracks: tracks,
      );
  }
});
