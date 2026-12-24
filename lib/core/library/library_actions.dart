import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/library/providers/library_provider.dart';
import '../../features/spotify/spotify_providers.dart';
import '../api/spotify_matcher.dart';
import '../api/spotify_service.dart';
import '../api/youtube_music_service.dart';
import '../auth/auth_service.dart';
import '../models/music_models.dart';

/// Optimistic library state: likes, saved albums/playlists, subscriptions.
///
/// The truth lives on YouTube. A toggle flips an override here immediately, sends the
/// request, and rolls back on failure.
class LibraryActionsState {
  /// Keys are `song:<id>`, `album:<id>`, `playlist:<id>` and `artist:<id>`; the value is the override.
  final Map<String, bool> overrides;

  /// Songs liked in this session (shown at the top of Liked Music until
  /// the list is refreshed).
  final List<FlipTrack> newlyLiked;

  const LibraryActionsState({
    this.overrides = const {},
    this.newlyLiked = const [],
  });
}

class LibraryActions extends StateNotifier<LibraryActionsState> {
  LibraryActions(this._ref) : super(const LibraryActionsState());
  final Ref _ref;

  YouTubeMusicService get _yt => YouTubeMusicService.instance;

  void _set(String key, bool v, {FlipTrack? liked}) {
    final o = Map<String, bool>.from(state.overrides)..[key] = v;
    var added = state.newlyLiked;
    if (liked != null) {
      added = [
        if (v) liked,
        ...added.where((t) => t.id != liked.id),
      ];
    }
    state = LibraryActionsState(overrides: o, newlyLiked: added);
  }

  Future<bool?> toggleSongLike(FlipTrack t, {required bool currentlyLiked}) async {
    final want = !currentlyLiked;
    if (!_yt.isAuthenticated) return _toggleSpotifyLike(t, want);
    _set('song:${t.id}', want, liked: t);
    final ok = await _yt.rateSong(t.id, want ? 'LIKE' : 'INDIFFERENT');
    if (!ok) {
      _set('song:${t.id}', currentlyLiked, liked: t);
      return null;
    }
    return want;
  }

  /// Without YouTube Music the heart is Spotify's Liked Songs.
  Future<bool?> _toggleSpotifyLike(FlipTrack t, bool want) async {
    if (!_ref.read(spotifyConnectedProvider)) return null;
    _set('song:${t.id}', want);
    try {
      final id = await SpotifyMatcher.instance.spotifyIdFor(t);
      if (id != null) {
        await SpotifyService.instance.setTracksLiked([id], want);
        _ref.invalidate(spotifySavedTracksProvider);
        return want;
      }
    } catch (e) {
      debugLibraryActions('Spotify like failed: $e');
    }
    _set('song:${t.id}', !want);
    return null;
  }

  Future<bool?> toggleAlbumSaved(FlipAlbum a, {required bool currentlySaved}) async {
    final want = !currentlySaved;
    _set('album:${a.id}', want);
    final ok = await _yt.setAlbumSaved(a, want);
    if (!ok) {
      _set('album:${a.id}', currentlySaved);
      return null;
    }
    _ref.invalidate(libraryAlbumsProvider);
    return want;
  }

  Future<bool?> togglePlaylistSaved(String playlistId,
      {required bool currentlySaved}) async {
    final want = !currentlySaved;
    _set('playlist:$playlistId', want);
    final ok = await _yt.setPlaylistSaved(playlistId, want);
    if (!ok) {
      _set('playlist:$playlistId', currentlySaved);
      return null;
    }
    _ref.invalidate(libraryPlaylistsProvider);
    return want;
  }

  Future<bool?> toggleSubscribed(FlipArtist a, {required bool currentlySubscribed}) async {
    final channel = a.subscribeChannelId ?? a.id;
    final want = !currentlySubscribed;
    _set('artist:${a.id}', want);
    final ok = await _yt.setSubscribed(channel, want);
    if (!ok) {
      _set('artist:${a.id}', currentlySubscribed);
      return null;
    }
    _ref.invalidate(libraryArtistsProvider);
    return want;
  }

  /// Forget local overrides (after a full library refresh).
  void reset() => state = const LibraryActionsState();
}

final libraryActionsProvider =
    StateNotifierProvider<LibraryActions, LibraryActionsState>(
        (ref) => LibraryActions(ref));

final likedSongIdsProvider = Provider<Set<String>>((ref) {
  final liked = ref.watch(likedSongsProvider).valueOrNull ?? const [];
  return liked.map((t) => t.id).toSet();
});

final savedAlbumIdsProvider = Provider<Set<String>>((ref) {
  final albums = ref.watch(libraryAlbumsProvider).valueOrNull ?? const [];
  return albums.map((a) => a.id).toSet();
});

final savedPlaylistIdsProvider = Provider<Set<String>>((ref) {
  final p = ref.watch(libraryPlaylistsProvider).valueOrNull ?? const [];
  return p.map((x) => x.id).toSet();
});

/// Is [videoId] liked (override first, then the Liked Music list)?
final isSongLikedProvider = Provider.family<bool, String>((ref, videoId) {
  final o = ref.watch(libraryActionsProvider.select((s) => s.overrides['song:$videoId']));
  if (o != null) return o;
  if (ref.watch(likesOnSpotifyProvider)) {
    return ref.watch(_spotifyLikedProvider(videoId)).valueOrNull ?? false;
  }
  return ref.watch(likedSongIdsProvider).contains(videoId);
});

/// Likes go to Spotify only while YouTube Music is not signed in.
final likesOnSpotifyProvider = Provider<bool>((ref) =>
    !ref.watch(authProvider.select((s) => s.isSignedIn)) && ref.watch(spotifyConnectedProvider));

final _spotifyLikedProvider = FutureProvider.family<bool, String>((ref, id) async {
  final known = SpotifyMatcher.instance.knownSpotifyId(id);
  if (known == null) return false;
  final saved = await ref.watch(spotifySavedTracksProvider.future);
  if (saved.any((t) => t.id == known)) return true;
  return (await SpotifyService.instance.areTracksLiked([known])).first;
});

final isAlbumSavedProvider =
    Provider.family<bool, ({String id, bool? fromPage})>((ref, k) {
  final o = ref.watch(libraryActionsProvider.select((s) => s.overrides['album:${k.id}']));
  if (o != null) return o;
  return k.fromPage ?? ref.watch(savedAlbumIdsProvider).contains(k.id);
});

final isPlaylistSavedProvider =
    Provider.family<bool, ({String id, bool? fromPage})>((ref, k) {
  final o =
      ref.watch(libraryActionsProvider.select((s) => s.overrides['playlist:${k.id}']));
  if (o != null) return o;
  return k.fromPage ?? ref.watch(savedPlaylistIdsProvider).contains(k.id);
});

final isSubscribedProvider =
    Provider.family<bool, ({String id, bool? fromPage})>((ref, k) {
  final o = ref.watch(libraryActionsProvider.select((s) => s.overrides['artist:${k.id}']));
  if (o != null) return o;
  return k.fromPage ?? false;
});

/// Liked Music as shown in the app: songs liked this session first, minus
/// songs unliked this session.
final effectiveLikedSongsProvider = Provider<AsyncValue<List<FlipTrack>>>((ref) {
  final base = ref.watch(likedSongsProvider);
  final s = ref.watch(libraryActionsProvider);
  return base.whenData((list) {
    final removed = {
      for (final e in s.overrides.entries)
        if (e.key.startsWith('song:') && !e.value) e.key.substring(5),
    };
    final ids = list.map((t) => t.id).toSet();
    return [
      ...s.newlyLiked.where((t) => !ids.contains(t.id) && !removed.contains(t.id)),
      ...list.where((t) => !removed.contains(t.id)),
    ];
  });
});

void debugLibraryActions(String msg) => debugPrint('[LibraryActions] $msg');
