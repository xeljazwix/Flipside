import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/library/providers/library_provider.dart';
import '../../features/spotify/spotify_providers.dart';
import '../api/spotify_service.dart';
import '../api/youtube_music_service.dart';
import '../auth/auth_service.dart';
import '../auth/spotify_auth_notifier.dart';
import '../models/music_models.dart';
import '../player/player_provider.dart';
import '../player/playback_settings.dart';
import '../sources/music_source_provider.dart';
import 'car_ids.dart';

/// Flipside's menus in Android Auto: Home, Library, Liked and History tabs,
/// search, and playing from them.
///
/// The car draws these menus itself from the items returned here, so the
/// app only shapes them: cards for albums, playlists and artists, rows for
/// songs, headings for Home's shelves and the app's own rounded icons.
/// Lists are cached for a few minutes and kept short, since every item
/// costs the car a request and an image.
class CarBrowser {
  final ProviderContainer _c;
  CarBrowser(this._c);

  static const _shelves = 8;
  static const _perShelf = 10;
  static const _maxSongs = 100;
  static const _maxFolders = 60;
  static const _ttl = Duration(minutes: 5);

  /// Song lists by key, for playing what the car showed (oldest first).
  final _lists = <String, ({List<FlipTrack> tracks, DateTime at})>{};

  PlayerNotifier get _player => _c.read(playerProvider.notifier);

  Future<List<MediaItem>> children(String parent) async {
    try {
      await _signInsLoaded();
      return await _children(parent);
    } catch (e) {
      debugPrint('[Car] $parent: $e');
      return const [];
    }
  }

  Future<List<MediaItem>> _children(String parent) async {
    switch (parent) {
      case AudioService.browsableRootId:
        return [
          _tab('home', 'Home', 'ic_auto_home', browsable: CarStyle.grid),
          _tab('library', 'Library', 'ic_auto_library', browsable: CarStyle.categoryList),
          _tab('liked', 'Liked', 'ic_auto_liked', browsable: CarStyle.categoryList),
          _tab('history', 'History', 'ic_auto_recent'),
        ];
      case AudioService.recentRootId:
        final s = _c.read(playerProvider);
        final t = s.currentTrack;
        if (t == null) return const [];
        return [_song(t, id: CarQueueSong.id(s.queueIndex < 0 ? 0 : s.queueIndex))];
      case 'home':
        return _home();
      case 'library':
        // One tile per connected service; with only one, its folders
        // directly (fewer taps while driving).
        final sources = _sources;
        if (sources.isEmpty) return [_signIn()];
        if (sources.length == 1) return _libraryOf(sources.single);
        return [for (final src in sources) _sourceTile('lib:$src', src)];
      case 'lib:yt' || 'lib:sp':
        return _libraryOf(parent.substring(4));
      case 'lib:yt:playlists':
        final p = await _c.read(libraryPlaylistsProvider.future);
        return [for (final x in p.take(_maxFolders)) _playlist(x)];
      case 'lib:sp:playlists':
        final p = await _c.read(spotifyPlaylistsProvider.future);
        return [for (final x in p.take(_maxFolders)) _playlist(x)];
      case 'lib:yt:albums':
        final a = await _c.read(libraryAlbumsProvider.future);
        return [for (final x in a.take(_maxFolders)) _album(x)];
      case 'lib:sp:albums':
        final a = await _c.read(spotifySavedAlbumsProvider.future);
        return [for (final x in a.take(_maxFolders)) _album(x)];
      case 'lib:yt:artists':
        final a = await _c.read(libraryArtistsProvider.future);
        return [for (final x in a.take(_maxFolders)) _artist(x)];
      case 'lib:sp:artists':
        final a = await _c.read(spotifyFollowedArtistsProvider.future);
        return [for (final x in a.take(_maxFolders)) _artist(x)];
      case 'liked':
        final sources = _sources;
        if (sources.isEmpty) return [_signIn()];
        if (sources.length == 1) {
          final key = 'liked:${sources.single}';
          return _songs(key, await _tracks(key), shuffle: true);
        }
        return [for (final src in sources) _sourceTile('liked:$src', src)];
      case 'liked:yt' || 'liked:sp':
        return _songs(parent, await _tracks(parent), shuffle: true);
      case 'history':
        if (!_ytSignedIn) {
          return [
            const MediaItem(
              id: 'info:history',
              title: 'Sign in to YouTube Music on your phone',
              displaySubtitle: 'History comes from your YouTube Music account',
              playable: false,
            ),
          ];
        }
        return _songs('history', await _tracks('history'));
    }
    if (parent.startsWith('ar:yt:')) return _artistPage(parent);
    if (parent.startsWith('pl:') || parent.startsWith('al:') || parent.startsWith('ar:sp:')) {
      return _songs(parent, await _tracks(parent), shuffle: true);
    }
    if (parent.startsWith('search:')) return _songs(parent, await _tracks(parent));
    return const [];
  }

  /// Android Auto can start the app with no screen and ask for menus at
  /// once: wait (up to 8 s) for the saved sign-ins to load, or every menu
  /// would say nobody is signed in.
  Future<void> _signInsLoaded() async {
    bool loading() =>
        _c.read(authProvider).isLoading || _c.read(spotifyAuthProvider).isLoading;
    final end = DateTime.now().add(const Duration(seconds: 8));
    while (loading() && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  bool get _ytSignedIn => _c.read(authProvider.select((s) => s.isSignedIn));
  bool get _spConnected => _c.read(spotifyConnectedProvider);

  /// The connected services, YouTube Music first: `yt`, `sp`.
  List<String> get _sources => [if (_ytSignedIn) 'yt', if (_spConnected) 'sp'];

  static String _sourceName(String src) => src == 'sp' ? 'Spotify' : 'YouTube Music';

  /// A service's library: its liked songs, playlists, albums and artists.
  List<MediaItem> _libraryOf(String src) => [
        _category('liked:$src', 'Liked songs', 'ic_auto_liked'),
        _category('lib:$src:playlists', 'Playlists', 'ic_auto_playlist'),
        _category('lib:$src:albums', 'Albums', 'ic_auto_album'),
        _category('lib:$src:artists', 'Artists', 'ic_auto_artist'),
      ];

  /// A tile for one service, with its logo.
  MediaItem _sourceTile(String id, String src) => _category(
        id,
        _sourceName(src),
        src == 'sp' ? 'ic_auto_spotify' : 'ic_auto_youtube_music',
        browsable: CarStyle.categoryList,
      );

  bool get _hideExplicit => _c.read(playbackSettingsProvider).hideExplicit;

  /// The songs behind a list key, from the cache while it is fresh.
  Future<List<FlipTrack>> _tracks(String key) async {
    final hit = _lists[key];
    if (hit != null && DateTime.now().difference(hit.at) < _ttl) return hit.tracks;
    var tracks = await _fetch(key);
    if (_hideExplicit) tracks = [for (final t in tracks) if (!t.isExplicit) t];
    tracks = tracks.take(_maxSongs).toList();
    _remember(key, tracks);
    return tracks;
  }

  void _remember(String key, List<FlipTrack> tracks) {
    _lists.remove(key);
    _lists[key] = (tracks: tracks, at: DateTime.now());
    while (_lists.length > 24) {
      _lists.remove(_lists.keys.first);
    }
  }

  Future<List<FlipTrack>> _fetch(String key) async {
    final yt = YouTubeMusicService.instance;
    final sp = SpotifyService.instance;
    if (key == 'liked:yt') return _c.read(likedSongsProvider.future);
    if (key == 'liked:sp') return _c.read(spotifySavedTracksProvider.future);
    if (key == 'history') return _c.read(listenHistoryProvider.future);
    if (key.startsWith('home#')) {
      await _home();
      return _lists[key]?.tracks ?? const [];
    }
    if (key.startsWith('search:')) return yt.searchSongs(key.substring(7), limit: 20);
    final id = key.length > 6 ? key.substring(6) : '';
    return switch (key.substring(0, key.length < 6 ? key.length : 6)) {
      'pl:yt:' => (await yt.getPlaylist(id))?.tracks ?? const [],
      'pl:sp:' => id == 'me' ? _c.read(spotifySavedTracksProvider.future) : sp.getPlaylistTracks(id),
      'al:yt:' => (await yt.getAlbum(id))?.tracks ?? const [],
      'al:sp:' => (await sp.getAlbum(id))?.tracks ?? const [],
      'ar:yt:' => (await yt.getArtist(id))?.topTracks ?? const [],
      'ar:sp:' => yt.searchSongs(id, limit: 20),
      _ => const [],
    };
  }

  /// Home's shelves under their titles; each shelf's songs play as one
  /// list.
  Future<List<MediaItem>> _home() async {
    // Follows the app's Home setting: YouTube Music, Spotify, or both
    // (YouTube Music's shelves first, then Spotify's).
    final source = _c.read(homeSourceProvider);
    final sp = _spConnected && source != HomeSource.youtube;
    final yt = source != HomeSource.spotify || !sp;
    final results = await Future.wait([
      yt ? _safeShelves(() async => (await YouTubeMusicService.instance.getHomePage()).shelves) : Future.value(<FlipShelf>[]),
      sp ? _safeShelves(() => _c.read(spotifyHomeProvider.future)) : Future.value(<FlipShelf>[]),
    ]);
    final both = yt && sp;
    // With both feeds, Spotify's headings say so, so the two stay apart.
    final shelves = [
      for (final sh in results[0].take(both ? 5 : _shelves)) (sh, sh.title),
      for (final sh in results[1].take(both ? 3 : _shelves)) (sh, both ? 'Spotify · ${sh.title}' : sh.title),
    ];
    final out = <MediaItem>[];
    var n = 0;
    for (final (shelf, title) in shelves) {
      if (n >= _shelves) break;
      final items = shelf.items.take(_perShelf).toList();
      final songs = [
        for (final i in items)
          if (i is FlipTrack && !(_hideExplicit && i.isExplicit)) i,
      ];
      final key = 'home#$n';
      _remember(key, songs);
      final group = {CarStyle.groupTitle: title};
      var songIndex = 0;
      final shelfItems = <MediaItem>[];
      for (final i in items) {
        if (i is FlipTrack) {
          if (_hideExplicit && i.isExplicit) continue;
          shelfItems.add(_song(i, id: CarSong.id(key, songIndex++), extras: group));
        } else if (i is FlipAlbum) {
          shelfItems.add(_album(i, extras: group));
        } else if (i is FlipPlaylist) {
          shelfItems.add(_playlist(i, extras: group));
        } else if (i is FlipArtist) {
          shelfItems.add(_artist(i, extras: group));
        }
      }
      if (shelfItems.isEmpty) continue;
      out.addAll(shelfItems);
      n++;
    }
    return out;
  }

  Future<List<FlipShelf>> _safeShelves(Future<List<FlipShelf>> Function() load) async {
    try {
      return await load();
    } catch (e) {
      debugPrint('[Car] home: $e');
      return const [];
    }
  }

  /// An artist: top songs, then albums and singles.
  Future<List<MediaItem>> _artistPage(String key) async {
    final a = await YouTubeMusicService.instance.getArtist(key.substring(6));
    if (a == null) return const [];
    var top = a.topTracks;
    if (_hideExplicit) top = [for (final t in top) if (!t.isExplicit) t];
    _remember(key, top);
    const songs = {CarStyle.groupTitle: 'Top songs'};
    const albums = {CarStyle.groupTitle: 'Albums'};
    const singles = {CarStyle.groupTitle: 'Singles'};
    return [
      for (final (i, t) in top.indexed) _song(t, id: CarSong.id(key, i), extras: songs),
      for (final al in a.albums.take(12)) _album(al, extras: albums),
      for (final s in a.singles.take(12)) _album(s, extras: singles),
    ];
  }

  List<MediaItem> _songs(String key, List<FlipTrack> tracks, {bool shuffle = false}) => [
        if (shuffle && tracks.length > 2)
          MediaItem(
            id: CarShuffle.id(key),
            title: 'Shuffle',
            displaySubtitle: '${tracks.length} songs',
            artUri: carIcon('ic_auto_shuffle'),
            playable: true,
          ),
        for (final (i, t) in tracks.indexed) _song(t, id: CarSong.id(key, i)),
      ];

  MediaItem _tab(String id, String title, String icon, {int browsable = CarStyle.grid}) => MediaItem(
        id: id,
        title: title,
        artUri: carIcon(icon),
        playable: false,
        extras: {CarStyle.browsableHint: browsable, CarStyle.playableHint: CarStyle.list},
      );

  /// A folder shown as an icon row. [browsable] is how its own folders
  /// are drawn; its songs are always rows.
  MediaItem _category(String id, String title, String icon,
          {int browsable = CarStyle.grid}) =>
      MediaItem(
        id: id,
        title: title,
        artUri: carIcon(icon),
        playable: false,
        extras: {
          CarStyle.browsableHint: browsable,
          CarStyle.playableHint: CarStyle.list,
          CarStyle.singleItem: CarStyle.categoryList,
        },
      );

  MediaItem _signIn() => const MediaItem(
        id: 'info:signin',
        title: 'Sign in on your phone',
        displaySubtitle: 'Connect YouTube Music or Spotify in Flipside to see your library here',
        playable: false,
      );

  MediaItem _song(FlipTrack t, {required String id, Map<String, dynamic>? extras}) => MediaItem(
        id: id,
        title: t.title,
        artist: t.artistName,
        album: t.albumName,
        duration: t.duration,
        artUri: carCoverArt(t.thumbnailUrl),
        playable: true,
        extras: {...?extras, if (t.isExplicit) CarStyle.explicit: 1},
      );

  MediaItem _album(FlipAlbum a, {Map<String, dynamic>? extras}) => MediaItem(
        id: '${a.source == FlipSource.spotify ? 'al:sp:' : 'al:yt:'}${a.id}',
        title: a.title,
        artist: a.artistName,
        displaySubtitle: [a.type, a.artistName].whereType<String>().join(' · '),
        artUri: carCoverArt(a.thumbnailUrl) ?? carIcon('ic_auto_album'),
        playable: false,
        extras: {...?extras, CarStyle.playableHint: CarStyle.list},
      );

  MediaItem _playlist(FlipPlaylist p, {Map<String, dynamic>? extras}) => MediaItem(
        id: '${p.source == FlipSource.spotify ? 'pl:sp:' : 'pl:yt:'}${p.id}',
        title: p.title,
        displaySubtitle: p.author,
        artUri: carCoverArt(p.thumbnailUrl) ??
            carIcon(p.id == 'me' || p.id == 'LM' ? 'ic_auto_liked' : 'ic_auto_playlist'),
        playable: false,
        extras: {...?extras, CarStyle.playableHint: CarStyle.list},
      );

  MediaItem _artist(FlipArtist a, {Map<String, dynamic>? extras}) => MediaItem(
        id: a.source == FlipSource.spotify ? 'ar:sp:${a.name}' : 'ar:yt:${a.id}',
        title: a.name,
        displaySubtitle: 'Artist',
        artUri: carCoverArt(a.thumbnailUrl) ?? carIcon('ic_auto_artist'),
        playable: false,
        extras: {...?extras, CarStyle.playableHint: CarStyle.list, CarStyle.browsableHint: CarStyle.grid},
      );

  /// Plays what the car's item stands for.
  Future<void> play(String mediaId) async {
    final id = CarId.parse(mediaId);
    try {
      switch (id) {
        case CarSong(:final list, :final index):
          final tracks = await _tracks(list);
          if (index >= tracks.length) return;
          await _player.playTrack(tracks[index], queue: tracks, queueIndex: index);
        case CarShuffle(:final list):
          final tracks = List<FlipTrack>.of(await _tracks(list))..shuffle();
          if (tracks.isEmpty) return;
          await _player.playTrack(tracks.first, queue: tracks, queueIndex: 0);
        case CarQueueSong(:final index):
          await _player.skipToQueueItem(index);
        case CarFolder(:final id):
          // A folder sent to play (voice: "play my liked songs"): its songs.
          final tracks = await _tracks(id);
          if (tracks.isNotEmpty) await _player.playTrack(tracks.first, queue: tracks, queueIndex: 0);
        case null:
          return;
      }
    } catch (e) {
      debugPrint('[Car] play $mediaId: $e');
    }
  }

  /// The car's search screen: songs for [query], played as one list.
  Future<List<MediaItem>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    try {
      return _songs('search:$q', await _tracks('search:$q'));
    } catch (e) {
      debugPrint('[Car] search: $e');
      return const [];
    }
  }

  /// Voice ("play X on Flipside"): the best song for [query] with a radio
  /// after it. With no query, resume, or shuffle liked songs.
  Future<void> playFromSearch(String query) async {
    final q = query.trim();
    try {
      if (q.isEmpty) {
        final s = _c.read(playerProvider);
        if (s.currentTrack != null) {
          await _player.resume();
        } else if (_sources.isNotEmpty) {
          await play(CarShuffle.id('liked:${_sources.first}'));
        }
        return;
      }
      final found = await YouTubeMusicService.instance.searchSongs(q, limit: 1);
      if (found.isNotEmpty) await _player.playTrack(found.first);
    } catch (e) {
      debugPrint('[Car] voice: $e');
    }
  }
}
