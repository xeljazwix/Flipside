import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/api/youtube_music_service.dart';
import '../../../core/models/music_models.dart';
import '../../../core/auth/auth_service.dart';
import '../../spotify/spotify_providers.dart';

// Each provider depends only on the signed-in flag, so refreshing account
// details (name/avatar) does not refetch the whole library.

final libraryPlaylistsProvider = FutureProvider<List<FlipPlaylist>>((ref) async {
  final signedIn = ref.watch(authProvider.select((s) => s.isSignedIn));
  if (!signedIn) return [];
  return YouTubeMusicService.instance.getLibraryPlaylists();
});

final likedSongsProvider = FutureProvider<List<FlipTrack>>((ref) async {
  final signedIn = ref.watch(authProvider.select((s) => s.isSignedIn));
  if (!signedIn) return [];
  return YouTubeMusicService.instance.getLikedSongs();
});

/// What the user played lately on YouTube Music (for Sonar, so it doesn't
/// suggest songs they just heard).
final listenHistoryProvider = FutureProvider<List<FlipTrack>>((ref) async {
  final signedIn = ref.watch(authProvider.select((s) => s.isSignedIn));
  if (!signedIn) return [];
  return YouTubeMusicService.instance.getHistory();
});

final libraryAlbumsProvider = FutureProvider<List<FlipAlbum>>((ref) async {
  final signedIn = ref.watch(authProvider.select((s) => s.isSignedIn));
  if (!signedIn) return [];
  return YouTubeMusicService.instance.getLibraryAlbums();
});

final libraryArtistsProvider = FutureProvider<List<FlipArtist>>((ref) async {
  final signedIn = ref.watch(authProvider.select((s) => s.isSignedIn));
  if (!signedIn) return [];
  return YouTubeMusicService.instance.getLibraryArtists();
});

/// Both sides of a library list. One side failing still shows the other;
/// only when every connected side fails is the error passed on.
Future<List<T>> _merge<T>(List<Future<List<T>>> sides) async {
  final out = <T>[];
  Object? firstError;
  StackTrace? firstStack;
  var failures = 0;
  for (final f in sides) {
    try {
      out.addAll(await f);
    } catch (e, st) {
      failures++;
      firstError ??= e;
      firstStack ??= st;
    }
  }
  if (failures > 0 && failures == sides.length) {
    Error.throwWithStackTrace(firstError!, firstStack!);
  }
  return out;
}

final unifiedPlaylistsProvider = FutureProvider<List<FlipPlaylist>>((ref) async {
  final yt = ref.watch(authProvider.select((s) => s.isSignedIn));
  final sp = ref.watch(spotifyConnectedProvider);
  return _merge([
    if (yt) ref.watch(libraryPlaylistsProvider.future),
    if (sp)
      ref.watch(spotifyPlaylistsProvider.future).then((p) => [spotifyLikedPlaylist(), ...p]),
  ]);
});

final unifiedAlbumsProvider = FutureProvider<List<FlipAlbum>>((ref) async {
  final yt = ref.watch(authProvider.select((s) => s.isSignedIn));
  final sp = ref.watch(spotifyConnectedProvider);
  return _merge([
    if (yt) ref.watch(libraryAlbumsProvider.future),
    if (sp) ref.watch(spotifySavedAlbumsProvider.future),
  ]);
});

final unifiedArtistsProvider = FutureProvider<List<FlipArtist>>((ref) async {
  final yt = ref.watch(authProvider.select((s) => s.isSignedIn));
  final sp = ref.watch(spotifyConnectedProvider);
  return _merge([
    if (yt) ref.watch(libraryArtistsProvider.future),
    if (sp) ref.watch(spotifyFollowedArtistsProvider.future),
  ]);
});
