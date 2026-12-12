import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/spotify_service.dart';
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
