import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import 'motion_source.dart';
import '../support/platform.dart';
import 'spotify_canvas_codec.dart';
import 'spotify_matcher.dart';
import 'spotify_service.dart';

/// Motion artwork for a track: either Apple Music's looping silent HLS video
/// (master playlist; [AnimatedArtworkService.playable] picks the stream) or a
/// direct MP4 loop such as Spotify Canvas ([isDirectMp4] = true).
class AnimatedArtwork {
  final String square;

  final String? tall;

  /// True when [square] / [tall] already point to a direct MP4 stream (Spotify
  /// Canvas) rather than an Apple HLS master playlist.
  final bool isDirectMp4;

  const AnimatedArtwork(this.square, this.tall, {this.isDirectMp4 = false});
}

/// Apple Music's motion album artwork for the songs we play.
///
/// Candidate albums come from the iTunes Search API and Apple Music's own
/// catalog search: the album, every album the song is on (singles, deluxe and
/// explicit editions often carry the video when the standard one does not),
/// and longer-titled editions. The US storefront is tried first, then the
/// device's. Apple's catalog API is then asked for all their `editorialVideo`s
/// in one request, with the web player's developer token, which is read out of
/// music.apple.com's JavaScript bundle. That token is Apple's, not ours: it can
/// stop working whenever Apple changes the site. It lasts weeks and is cached.
/// The video's HLS master playlist is narrowed to one H.264 variant.
///
/// When the album has none, the artist's own motion video can stand in.
///
/// Results (and misses) are cached on disk per album and per artist.
class AnimatedArtworkService {
  AnimatedArtworkService._();
  static final instance = AnimatedArtworkService._();

  static const _ua =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36';
  static const _storefront = 'us';

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 6),
    receiveTimeout: const Duration(seconds: 12),
    headers: {'User-Agent': _ua},
    responseType: ResponseType.plain,
  ));

static const _hitTtl = Duration(days: 30);
  static const _missTtl = Duration(days: 2);
  static const _artistMissTtl = Duration(days: 7);
  static const _maxEntries = 2000;

  final Map<String, _Entry> _cache = {};
  final Map<String, Future<AnimatedArtwork?>> _inFlight = {};
  Future<void>? _loaded;
  Timer? _saveTimer;

  Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/animated_artwork.json');

  Future<void> _load() => _loaded ??= () async {
        try {
          final f = await _file();
          if (!await f.exists()) return;
          final j = jsonDecode(await f.readAsString());
          if (j is! Map) return;
          j.forEach((k, v) {
            final e = _Entry.fromJson(v);
            if (k is String && e != null) _cache[k] = e;
          });
        } catch (e) {
          debugPrint('[AnimatedArtwork] cache load failed: $e');
        }
      }();

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () async {
      try {
        if (_cache.length > _maxEntries) {
          final oldest = _cache.entries.toList()..sort((a, b) => a.value.at.compareTo(b.value.at));
          for (final e in oldest.take(_cache.length - _maxEntries)) {
            _cache.remove(e.key);
          }
        }
        final f = await _file();
        await f.writeAsString(jsonEncode({for (final e in _cache.entries) e.key: e.value.toJson()}));
      } catch (e) {
        debugPrint('[AnimatedArtwork] cache save failed: $e');
      }
    });
  }

  Future<void> clearCache() async {
    await _load();
    _cache.clear();
    _variants.clear();
    _scheduleSave();
    try {
      final d = await _localDir();
      await d.delete(recursive: true);
      _dir = null;
    } catch (e) {
      debugPrint('[AnimatedArtwork] local copies not cleared: $e');
    }
  }

  Future<({int bytes, int videos})> usage() async {
    var bytes = 0;
    var videos = 0;
    try {
      await for (final e in (await _localDir()).list()) {
        if (e is File && !e.path.endsWith('.part')) {
          bytes += await e.length();
          videos++;
        }
      }
    } catch (_) {}
    return (bytes: bytes, videos: videos);
  }

  Future<bool> hasLocalCopy(String mediaUrl, {bool isDirectMp4 = false}) async {
    final dir = await _localDir();
    final key = isDirectMp4 ? 'mp4:$mediaUrl' : mediaUrl;
    if (_localInFlight.containsKey(key)) return false;
    final name = md5.convert(utf8.encode(mediaUrl)).toString();
    for (final ext in ['mp4', 'ts']) {
      final f = File('${dir.path}/$name.$ext');
      if (await f.exists() && await f.length() > 0) return true;
    }
    return false;
  }

  /// Set while a lookup runs: a part of it could not get an answer (a
  /// rate-limited search, no catalog token, a dropped connection). A lookup
  /// that finds nothing then is not saved as "no motion artwork", or one bad
  /// moment would hide a song's artwork for days.
  static final _degradedKey = Object();

  static void _degrade() {
    final box = Zone.current[_degradedKey];
    if (box is List<bool>) box[0] = true;
  }

/// The motion artwork of [track], or null when it has none or it could not
  /// be found. [sources] are asked in order and the first hit wins: Apple
  /// Music's album cover, or the track's Spotify Canvas (needs Spotify to be
  /// connected). After them comes the artist's Apple motion video, when
  /// [artistFallback] is enabled and Apple Music is one of the sources.
  Future<AnimatedArtwork?> lookup(
    FlipTrack track, {
    required List<MotionSource> sources,
    bool artistFallback = false,
  }) async {
    final artist = (track.artists.isNotEmpty ? track.artists.first.name : track.artistName).trim();
    if (artist.isEmpty || track.title.trim().isEmpty) return null;
    final album = track.albumName?.trim();
    for (final source in sources) {
      final art = switch (source) {
        MotionSource.appleMusic => await _cached(
            '${_norm(artist)}|${_normAlbum(album ?? track.title)}',
            _missTtl,
            '$artist / ${album ?? track.title}',
            () => _find(artist, album, track.title),
          ),
        MotionSource.spotifyCanvas => SpotifyService.instance.hasSession
            ? await _cached(
                'sp_canvas:${_norm(artist)}|${_normTitle(track.title)}',
                _missTtl,
                'spotify canvas $artist / ${track.title}',
                () => _findSpotifyCanvas(track, artist),
              )
            : null,
      };
      if (art != null) return art;
    }

    if (!artistFallback || !sources.contains(MotionSource.appleMusic)) return null;
    return _cached('artist:${_norm(artist)}', _artistMissTtl, 'artist $artist', () => _artistVideo(artist));
  }

  /// Pre-resolves and caches motion artwork (plus its local video file) in the
  /// background for the upcoming track so skips start playing immediately.
  Future<void> prefetch(
    FlipTrack track, {
    required bool tall,
    required bool lite,
    required List<MotionSource> sources,
    bool artistFallback = false,
  }) async {
    try {
      final art = await lookup(
        track,
        sources: sources,
        artistFallback: artistFallback,
      );
      if (art == null) return;
      final sourceUrl = tall ? (art.tall ?? art.square) : art.square;
      final playableUrl = art.isDirectMp4
          ? sourceUrl
          : await playable(sourceUrl, lite: lite);
      await localCopy(playableUrl, isDirectMp4: art.isDirectMp4);
    } catch (_) {}
  }

  /// Warms the Apple Music web-player JWT in the background so the first
  /// artwork lookup doesn't wait for the 3 MB JS bundle download.
  Future<void> warmUpToken() async {
    try {
      await _token();
    } catch (_) {}
  }

  /// One cached lookup: a hit for [_hitTtl], a miss for [missTtl]. A network
  /// failure is not cached, so it is tried again next time.
  Future<AnimatedArtwork?> _cached(
    String key,
    Duration missTtl,
    String label,
    Future<AnimatedArtwork?> Function() find,
  ) async {
    await _load();
    final hit = _cache[key];
    if (hit != null) {
      final age = DateTime.now().difference(hit.at);
      // Version 2 could take a compilation's video (an Apple Music DJ mix
      // holding the song) for the song's own: drop its hits and misses.
      // Older misses are retried (up to version 3, a failed search could be
      // saved as a miss); older hits stay.
      final stale = hit.version == 2 || (hit.square == null && hit.version < _Entry.current);
      if (!stale && age < (hit.square == null ? missTtl : _hitTtl)) {
        return hit.square == null
            ? null
            : AnimatedArtwork(hit.square!, hit.tall, isDirectMp4: hit.isDirectMp4);
      }
    }
    return _inFlight[key] ??= () async {
      try {
        final degraded = [false];
        var found = await runZoned(find, zoneValues: {_degradedKey: degraded});
        if (found == null && degraded[0]) found = _failed;
        debugPrint('[AnimatedArtwork] $label: '
            '${found == _failed ? 'lookup failed' : found == null ? 'no motion artwork' : 'found'}');
        if (found != _failed) {
          _cache[key] = _Entry(
            found?.square,
            found?.tall,
            DateTime.now(),
            isDirectMp4: found?.isDirectMp4 ?? false,
          );
          _scheduleSave();
        }
        return found == _failed ? null : found;
      } finally {
        _inFlight.remove(key);
      }
    }();
  }

  static const _failed = AnimatedArtwork('', null);

  /// Storefronts to look in: the US catalog (largest), then the device's
  /// own (regional releases and localized album titles).
  static List<String> get _storefronts {
    final local = PlatformDispatcher.instance.locale.countryCode?.toLowerCase();
    return [
      _storefront,
      if (local != null && local.length == 2 && local != _storefront) local,
    ];
  }

  Future<AnimatedArtwork?> _findSpotifyCanvas(FlipTrack track, String artist) async {
    try {
      final sp = SpotifyService.instance;
      if (!sp.hasSession) return null;

      String? spotifyId;
      if (track.isSpotify) {
        spotifyId = track.id;
      } else {
        spotifyId = SpotifyMatcher.instance.cachedSpotifyIdForYoutube(track.id);
      }

      if (spotifyId == null || spotifyId.isEmpty) {
        final cleanTitle = _stripNotes(track.title);
        final res = await sp.searchType('$cleanTitle $artist', 'track', max: 5);
        final wantTitle = _normTitle(track.title);
        for (final cand in res.tracks) {
          final candTitle = _normTitle(cand.title);
          final titleOk = candTitle == wantTitle ||
              (wantTitle.length >= 4 && (candTitle.contains(wantTitle) || wantTitle.contains(candTitle)));
          final artistOk = _sameArtist(artist, cand.artistName) ||
              cand.artists.any((a) => _sameArtist(artist, a.name));
          if (titleOk && artistOk) {
            spotifyId = cand.id;
            break;
          }
        }
      }

      if (spotifyId == null || spotifyId.isEmpty) return null;
      final url = await sp.getTrackCanvasUrl(spotifyId);
      if (url == null || !SpotifyCanvasCodec.isTrustedCanvasUrl(url)) return null;
      return AnimatedArtwork(url, url, isDirectMp4: true);
    } catch (e) {
      debugPrint('[AnimatedArtwork] spotify canvas lookup failed: $e');
      return _failed;
    }
  }

  Future<AnimatedArtwork?> _find(String artist, String? album, String title) async {
    try {
      for (final sf in _storefronts) {
        // Fast path: Apple's catalog search returns inline `editorialVideo`
        // on matching albums in a single ~0.5s round-trip.
        final fast = await _fastCatalogVideo(sf, artist, album, title);
        if (fast != null) return fast;

        final ids = await _collections(sf, artist, album, title);
        if (ids.isEmpty) continue;
        final found = await _firstWithVideo(sf, ids, artist);
        if (found != null) return found;
      }
      return null;
    } on DioException catch (e) {
      debugPrint('[AnimatedArtwork] lookup failed: ${e.type}');
      return _failed;
    } catch (e) {
      debugPrint('[AnimatedArtwork] lookup failed: $e');
      return _failed;
    }
  }

  Future<AnimatedArtwork?> _fastCatalogVideo(
    String sf,
    String artist,
    String? album,
    String title,
  ) async {
    final token = await _token();
    if (token == null) {
      _degrade();
      return null;
    }
    final term = (album != null && album.isNotEmpty)
        ? '$artist ${_stripNotes(album)}'
        : '$artist ${_stripNotes(title)}';
    try {
      final r = await _dio.get<String>(
        'https://amp-api.music.apple.com/v1/catalog/$sf/search',
        queryParameters: {
          'term': term,
          'types': 'albums',
          'limit': 8,
          'extend': 'editorialVideo',
        },
        options: Options(headers: _ampHeaders(token)),
      );
      final j = jsonDecode(r.data ?? '{}');
      final data = ((j is Map ? j['results'] : null) as Map?)?['albums']?['data'];
      if (data is! List) return null;

      final wantAlbum = album == null ? '' : _normAlbum(album);
      for (final d in data.whereType<Map>()) {
        final at = d['attributes'];
        if (at is! Map) continue;
        if (at['isCompilation'] == true || !_sameArtist(artist, at['artistName'])) continue;
        final ev = at['editorialVideo'];
        if (ev is! Map) continue;
        if (wantAlbum.isNotEmpty) {
          final candAlbum = _normAlbum('${at['name'] ?? ''}');
          if (candAlbum.isEmpty ||
              (candAlbum != wantAlbum &&
                  !candAlbum.startsWith(wantAlbum) &&
                  !wantAlbum.startsWith(candAlbum))) {
            continue;
          }
        }
        final square = _video(ev, 'motionSquareVideo1x1') ?? _video(ev, 'motionDetailSquare');
        final tall = _video(ev, 'motionTallVideo3x4') ?? _video(ev, 'motionDetailTall');
        if (square != null || tall != null) {
          return AnimatedArtwork(square ?? tall!, tall);
        }
      }
      return null;
    } catch (_) {
      _degrade();
      return null;
    }
  }

  Future<AnimatedArtwork?> _artistVideo(String artist) async {
    try {
      final a = _norm(artist);
      for (final sf in _storefronts) {
        final results = await _search(sf, artist, 'musicArtist');
        final match = results.where((r) => _norm('${r['artistName'] ?? ''}') == a).firstOrNull;
        final id = match?['artistId'];
        if (id is! int) continue;
        final ev = await _catalogEditorialVideo(sf, 'artists/$id');
        if (ev == null) continue;
        final square = _video(ev, 'motionArtistSquare1x1') ??
            _video(ev, 'motionArtistFullscreen16x9') ??
            _video(ev, 'motionArtistWide16x9');
        if (square != null) return AnimatedArtwork(square, null);
      }
      return null;
    } on DioException catch (e) {
      debugPrint('[AnimatedArtwork] artist lookup failed: ${e.type}');
      return _failed;
    } catch (e) {
      debugPrint('[AnimatedArtwork] artist lookup failed: $e');
      return _failed;
    }
  }

/// Candidate album ids, best first. Motion artwork often sits on only one
  /// edition (deluxe, explicit, the single), so every plausible one is
  /// collected and then checked together ([_firstWithVideo]):
  Future<List<String>> _collections(String sf, String artist, String? album, String title) async {
    bool sameArtist(Object? name) => _sameArtist(artist, name);

    final exact = <String>[];
    final fromSong = <String>[];
    final editions = <String>[];
    void add(List<String> to, Object? id) {
      final s = id?.toString();
      if (s == null || s.isEmpty) return;
      if (exact.contains(s) || fromSong.contains(s) || editions.contains(s)) return;
      to.add(s);
    }

    void albumHit(Object? id, Object? name, Object? artistName) {
      if (album == null || !sameArtist(artistName)) return;
      final want = _normAlbum(album);
      final n = _normAlbum('${name ?? ''}');
      if (n.isEmpty || want.isEmpty) return;
      if (n == want) {
        add(exact, id);
      } else if (n.startsWith(want) || want.startsWith(n)) {
        add(editions, id);
      }
    }

    final t = _normTitle(title);
    void songHit(Object? albumId, Object? name, Object? artistName) {
      if (!sameArtist(artistName)) return;
      if (_normTitle('${name ?? ''}') == t) add(fromSong, albumId);
    }

    final albumTerm = album == null || album.isEmpty ? null : '$artist ${_stripNotes(album)}';
    final songTerm = '$artist ${_stripNotes(title)}';
    final searches = await Future.wait([
      albumTerm == null ? Future.value(const <Map>[]) : _search(sf, albumTerm, 'album'),
      _search(sf, songTerm, 'song'),
      _catalogSearch(sf, songTerm),
      if (albumTerm != null) _catalogSearch(sf, albumTerm),
    ]);

    for (final r in searches[0]) {
      albumHit(r['collectionId'], r['collectionName'], r['artistName']);
    }
    for (final r in searches[1]) {
      songHit(r['collectionId'], r['trackName'], r['artistName']);
      albumHit(r['collectionId'], r['collectionName'], r['artistName']);
    }
    for (final r in searches.skip(2).expand((x) => x)) {
      if (r['type'] == 'albums') {
        albumHit(r['id'], r['name'], r['artistName']);
      } else {
        songHit(r['albumId'], r['name'], r['artistName']);
        albumHit(r['albumId'], r['albumName'], r['artistName']);
      }
    }

    // An album title the artist search missed (compilations, another
    // script in this storefront): search the title alone.
    if (album != null && album.isNotEmpty && exact.isEmpty && fromSong.isEmpty) {
      for (final r in await _search(sf, _stripNotes(album), 'album')) {
        albumHit(r['collectionId'], r['collectionName'], r['artistName']);
      }
    }
    debugPrint('[AnimatedArtwork] $sf candidates for $artist / ${album ?? title}: '
        'exact $exact, song $fromSong, editions $editions');
    return [...exact, ...fromSong, ...editions].take(30).toList();
  }

  Future<List<Map>> _search(String sf, String term, String entity) async {
    try {
      final r = await _dio.get<String>('https://itunes.apple.com/search', queryParameters: {
        'term': term,
        'entity': entity,
        'limit': 20,
        'country': sf,
      });
      final j = jsonDecode(r.data ?? '{}');
      final results = j is Map ? j['results'] : null;
      return results is List ? results.whereType<Map>().toList() : const [];
    } on DioException catch (e) {
      // iTunes Search rate-limits (403/429); the other source may still work.
      final s = e.response?.statusCode;
      if (s != null && s >= 400 && s < 500) {
        _degrade();
        return const [];
      }
      rethrow;
    }
  }

  /// Apple Music catalog search, flattened to
  /// `{type, id, name, artistName, albumName, albumId}` maps. Empty when the
  /// token or the endpoint is unavailable.
  Future<List<Map>> _catalogSearch(String sf, String term) async {
    try {
      final token = await _token();
      if (token == null) {
        _degrade();
        return const [];
      }
      final r = await _dio.get<String>(
        'https://amp-api.music.apple.com/v1/catalog/$sf/search',
        queryParameters: {'term': term, 'types': 'albums,songs', 'limit': 25},
        options: Options(headers: _ampHeaders(token)),
      );
      final j = jsonDecode(r.data ?? '{}');
      final results = j is Map ? j['results'] : null;
      if (results is! Map) return const [];
      final out = <Map>[];
      for (final type in ['albums', 'songs']) {
        final data = (results[type] as Map?)?['data'];
        if (data is! List) continue;
        for (final d in data.whereType<Map>()) {
          final at = d['attributes'];
          if (at is! Map) continue;
          out.add({
            'type': type,
            'id': d['id'],
            'name': at['name'],
            'artistName': at['artistName'],
            'albumName': at['albumName'],
            // Song URLs end in /album/<name>/<albumId>?i=<songId>.
            if (type == 'songs')
              'albumId': RegExp(r'/album/[^/]+/(\d+)').firstMatch('${at['url'] ?? ''}')?.group(1),
          });
        }
      }
      return out;
    } catch (e) {
      debugPrint('[AnimatedArtwork] catalog search failed: $e');
      _degrade();
      return const [];
    }
  }

static bool _sameArtist(String artist, Object? name) {
    final a = _norm(artist);
    final n = _norm('${name ?? ''}');
    return a.isNotEmpty && n.isNotEmpty && (n == a || n.contains(a) || a.contains(n));
  }

  /// The first of [ids] (in order) with motion artwork, checking them in
  /// batches instead of one request per album. Only the artist's own
  /// releases count: a compilation or DJ mix that contains the song has the
  /// mix's artwork, not the song's.
  Future<AnimatedArtwork?> _firstWithVideo(String sf, List<String> ids, String artist) async {
    for (var i = 0; i < ids.length; i += 25) {
      final chunk = ids.sublist(i, math.min(ids.length, i + 25));
      final byId = await _albumsEditorialVideos(sf, chunk);
      for (final id in chunk) {
        final album = byId[id];
        if (album == null || album.compilation || !_sameArtist(artist, album.artistName)) {
          continue;
        }
        final ev = album.video;
        final square = _video(ev, 'motionSquareVideo1x1') ?? _video(ev, 'motionDetailSquare');
        final tall = _video(ev, 'motionTallVideo3x4') ?? _video(ev, 'motionDetailTall');
        if (square != null || tall != null) return AnimatedArtwork(square ?? tall!, tall);
      }
    }
    return null;
  }

  Future<Map<String, ({String artistName, bool compilation, Map video})>> _albumsEditorialVideos(
      String sf, List<String> ids,
      {bool retried = false}) async {
    final token = await _token(refresh: retried);
    if (token == null) {
      _degrade();
      return const {};
    }
    final Response<String> r;
    try {
      r = await _dio.get<String>(
        'https://amp-api.music.apple.com/v1/catalog/$sf/albums',
        queryParameters: {'ids': ids.join(','), 'extend': 'editorialVideo', 'platform': 'web'},
        options: Options(headers: _ampHeaders(token)),
      );
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 401 && !retried) return _albumsEditorialVideos(sf, ids, retried: true);
      if (status == 404 || status == 400) return const {};
      rethrow;
    }
    final j = jsonDecode(r.data ?? '{}');
    final data = j is Map ? j['data'] : null;
    final out = <String, ({String artistName, bool compilation, Map video})>{};
    if (data is! List) return out;
    for (final d in data.whereType<Map>()) {
      final at = d['attributes'];
      if (at is! Map) continue;
      final ev = at['editorialVideo'];
      if (ev is Map && d['id'] != null) {
        out['${d['id']}'] = (
          artistName: '${at['artistName'] ?? ''}',
          compilation: at['isCompilation'] == true,
          video: ev,
        );
      }
    }
    return out;
  }

  static Map<String, String> _ampHeaders(String token) => {
        'Authorization': 'Bearer $token',
        'Origin': 'https://music.apple.com',
        'Accept': 'application/json',
      };

  static String? _video(Map ev, String key) {
    final e = ev[key];
    final v = e is Map ? e['video'] : null;
    return v is String && _trusted(v) ? v : null;
  }

  Future<Map?> _catalogEditorialVideo(String sf, String resource, {bool retried = false}) async {
    final token = await _token(refresh: retried);
    if (token == null) {
      _degrade();
      return null;
    }
    final Response<String> r;
    try {
      r = await _dio.get<String>(
        'https://amp-api.music.apple.com/v1/catalog/$sf/$resource',
        queryParameters: {'extend': 'editorialVideo', 'platform': 'web'},
        options: Options(headers: _ampHeaders(token)),
      );
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 401 && !retried) return _catalogEditorialVideo(sf, resource, retried: true);
      if (status == 404) return null;
      rethrow;
    }
    final j = jsonDecode(r.data ?? '{}');
    final data = j is Map ? j['data'] : null;
    if (data is! List || data.isEmpty || data.first is! Map) return null;
    final ev = ((data.first as Map)['attributes'] as Map?)?['editorialVideo'];
    return ev is Map ? ev : null;
  }

static const _localBudgetBytes = 300 * 1024 * 1024;
  final Map<String, Future<String?>> _localInFlight = {};

  /// A local file holding the whole video of [mediaPlaylist] (one variant,
  /// from [playable]), downloaded once and reused.
  ///
  /// Streamed HLS stalls at every loop: the player seeks back to the start
  /// and refetches the first segment. Apple serves each variant as one
  /// fragmented MP4 (an init section plus byte-range fragments), so the
  /// parts joined in order are a complete file that loops from disk with no
  /// gap. Null when the playlist is not in that shape or the download
  /// fails; the caller then streams.
  Future<String?> localCopy(String mediaUrl, {bool isDirectMp4 = false}) {
    final key = isDirectMp4 ? 'mp4:$mediaUrl' : mediaUrl;
    return _localInFlight[key] ??= () async {
      try {
        return isDirectMp4
            ? await _downloadDirectMp4(mediaUrl)
            : await _download(mediaUrl);
      } catch (e) {
        debugPrint('[AnimatedArtwork] local copy failed: $e');
        return null;
      } finally {
        _localInFlight.remove(key);
      }
    }();
  }

  Future<Directory>? _dir;

  /// Saved videos live with the app's own files, not in the cache folder
  /// Android empties on its own, so a cover that played once plays at once
  /// next time. Settings, Storage clears them.
  Future<Directory> _localDir() => _dir ??= () async {
        final d = Directory('${(await getApplicationSupportDirectory()).path}/motion_artwork');
        if (!await d.exists()) await d.create(recursive: true);
        try {
          final old = Directory('${(await getTemporaryDirectory()).path}/motion_artwork');
          if (await old.exists()) await old.delete(recursive: true);
        } catch (_) {}
        return d;
      }();

  Future<String?> _downloadDirectMp4(String mp4Url) async {
    if (!SpotifyCanvasCodec.isTrustedCanvasUrl(mp4Url)) return null;
    final dir = await _localDir();
    final name = md5.convert(utf8.encode(mp4Url)).toString();
    final mp4 = File('${dir.path}/$name.mp4');
    if (await mp4.exists() && await mp4.length() > 0) {
      unawaited(mp4.setLastModified(DateTime.now()).catchError((_) {}));
      return mp4.path;
    }

    final tmp = File('${mp4.path}.part');
    final res = await _dio.get<List<int>>(
      mp4Url,
      options: Options(
        responseType: ResponseType.bytes,
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
    final bytes = res.data;
    if (bytes == null || bytes.isEmpty) return null;
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(mp4.path);
    unawaited(_prune(dir));
    return mp4.path;
  }

  Future<String?> _download(String playlistUrl) async {
    if (!_trusted(playlistUrl)) return null;
    final dir = await _localDir();
    final name = md5.convert(utf8.encode(playlistUrl)).toString();
    final mp4 = File('${dir.path}/$name.mp4');
    final ts = File('${dir.path}/$name.ts');
    for (final f in [mp4, ts]) {
      if (await f.exists() && await f.length() > 0) {
        // Touch it, so pruning keeps recently played ones.
        unawaited(f.setLastModified(DateTime.now()).catchError((_) {}));
        return f.path;
      }
    }

    final r = await _dio.get<String>(playlistUrl);
    final parts = parseMediaPlaylist(r.data ?? '', Uri.parse(playlistUrl));
    if (parts == null || parts.parts.isEmpty) return null;
    for (final p in parts.parts) {
      if (!_trusted(p.url)) throw StateError('untrusted segment');
    }

    // The iPhone cannot open transport stream files; those keep streaming.
    if (!parts.fragmentedMp4 && onIPhone) return null;

    final out = parts.fragmentedMp4 ? mp4 : ts;
    final tmp = File('${out.path}.part');
    final sink = tmp.openWrite();
    try {
      // Download HLS segments in parallel batches of 4, then write in order.
      for (var i = 0; i < parts.parts.length; i += 4) {
        final batch = parts.parts.sublist(i, math.min(parts.parts.length, i + 4));
        final chunks = await Future.wait(batch.map((p) async {
          final res = await _dio.get<List<int>>(
            p.url,
            options: Options(
              responseType: ResponseType.bytes,
              receiveTimeout: const Duration(seconds: 20),
              headers: {
                if (p.length != null) 'Range': 'bytes=${p.offset}-${p.offset + p.length! - 1}',
              },
            ),
          );
          return res.data ?? const <int>[];
        }));
        for (final c in chunks) {
          sink.add(c);
        }
      }
      await sink.close();
    } catch (_) {
      await sink.close();
      if (await tmp.exists()) await tmp.delete();
      rethrow;
    }
    await tmp.rename(out.path);
    unawaited(_prune(dir));
    return out.path;
  }

  Future<void> _prune(Directory dir) async {
    try {
      final files = <File, FileStat>{};
      await for (final e in dir.list()) {
        if (e is File && !e.path.endsWith('.part')) files[e] = await e.stat();
      }
      var total = files.values.fold<int>(0, (s, st) => s + st.size);
      if (total <= _localBudgetBytes) return;
      final oldest = files.entries.toList()
        ..sort((a, b) => a.value.modified.compareTo(b.value.modified));
      for (final e in oldest) {
        if (total <= _localBudgetBytes) break;
        total -= e.value.size;
        await e.key.delete();
      }
    } catch (e) {
      debugPrint('[AnimatedArtwork] prune failed: $e');
    }
  }

  /// The parts of an HLS media playlist, in play order: the `EXT-X-MAP`
  /// init section (fragmented MP4) and every segment, with their byte
  /// ranges. Null for a master playlist.
  @visibleForTesting
  static ({bool fragmentedMp4, List<({String url, int offset, int? length})> parts})?
      parseMediaPlaylist(String text, Uri base) {
    final lines = const LineSplitter().convert(text).map((l) => l.trim()).toList();
    if (lines.any((l) => l.startsWith('#EXT-X-STREAM-INF'))) return null;
    final parts = <({String url, int offset, int? length})>[];
    final nextOffset = <String, int>{};

    ({String url, int offset, int? length}) part(String uri, String? range) {
      final url = base.resolve(uri).toString();
      if (range == null) return (url: url, offset: 0, length: null);
      final m = RegExp(r'^(\d+)(?:@(\d+))?$').firstMatch(range.replaceAll('"', ''));
      if (m == null) return (url: url, offset: 0, length: null);
      final length = int.parse(m.group(1)!);
      // No "@offset": it follows the previous range of the same resource.
      final offset = m.group(2) != null ? int.parse(m.group(2)!) : (nextOffset[url] ?? 0);
      nextOffset[url] = offset + length;
      return (url: url, offset: offset, length: length);
    }

    var fmp4 = false;
    String? pendingRange;
    for (final l in lines) {
      if (l.startsWith('#EXT-X-MAP:')) {
        final uri = RegExp(r'URI="([^"]+)"').firstMatch(l)?.group(1);
        final range = RegExp(r'BYTERANGE="([^"]+)"').firstMatch(l)?.group(1);
        if (uri != null) {
          parts.add(part(uri, range));
          fmp4 = true;
        }
      } else if (l.startsWith('#EXT-X-BYTERANGE:')) {
        pendingRange = l.substring('#EXT-X-BYTERANGE:'.length);
      } else if (l.isNotEmpty && !l.startsWith('#')) {
        parts.add(part(l, pendingRange));
        pendingRange = null;
      }
    }
    return (fragmentedMp4: fmp4, parts: parts);
  }

  static const _tokenKey = 'artwork.appleToken';
  static const _tokenExpKey = 'artwork.appleTokenExp';
  Future<String?>? _tokenFetch;
  String? _memToken;
  int _memTokenExp = 0;

  Future<String?> _token({bool refresh = false}) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (!refresh && _memToken != null && _memTokenExp - now > 3600) {
      return _memToken;
    }
    final p = await SharedPreferences.getInstance();
    if (!refresh) {
      final cached = p.getString(_tokenKey);
      final exp = p.getInt(_tokenExpKey) ?? 0;
      if (cached != null && exp - now > 3600) {
        _memToken = cached;
        _memTokenExp = exp;
        return cached;
      }
    }
    return _tokenFetch ??= () async {
      try {
        final html = await _dio.get<String>('https://music.apple.com/$_storefront/browse',
            options: Options(headers: {'Accept': 'text/html'}));
        final bundle = RegExp(r'''/assets/index[^"'\s]*\.js''').firstMatch(html.data ?? '')?.group(0);
        if (bundle == null) return null;
        final js = await _dio.get<String>(
          'https://music.apple.com$bundle',
          options: Options(receiveTimeout: const Duration(seconds: 25)),
        );
        String? best;
        var bestExp = 0;
        for (final m in RegExp(r'eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+')
            .allMatches(js.data ?? '')) {
          final payload = _jwtPayload(m.group(0)!);
          final exp = payload?['exp'];
          if (payload?['iss'] == 'AMPWebPlay' && exp is int && exp > now + 300 && exp > bestExp) {
            best = m.group(0);
            bestExp = exp;
          }
        }
        if (best == null) return null;
        _memToken = best;
        _memTokenExp = bestExp;
        await p.setString(_tokenKey, best);
        await p.setInt(_tokenExpKey, bestExp);
        return best;
      } finally {
        _tokenFetch = null;
      }
    }();
  }

  static Map? _jwtPayload(String jwt) {
    try {
      final part = base64Url.normalize(jwt.split('.')[1]);
      final j = jsonDecode(utf8.decode(base64Url.decode(part)));
      return j is Map ? j : null;
    } catch (_) {
      return null;
    }
  }

final Map<String, String> _variants = {};

  /// The stream to play for [master]: [lite] (mobile data) caps it at
  /// 768 px, otherwise 1080 px. Falls back to the master playlist, which
  /// the player can adapt itself.
  Future<String> playable(String master, {required bool lite}) async {
    final key = '$master|$lite';
    final known = _variants[key];
    if (known != null) return known;
    try {
      final v = await _variant(master, maxSide: lite ? 768 : 1080) ?? master;
      if (_variants.length > 200) _variants.clear();
      return _variants[key] = v;
    } catch (e) {
      debugPrint('[AnimatedArtwork] variant pick failed: $e');
      return master;
    }
  }

  /// The best H.264 variant whose short side is at most [maxSide] from an
  /// HLS master playlist (every Android decodes H.264; HEVC support
  /// varies). The smallest one when none is that small; the playlist itself
  /// when it lists no variants (a cached media playlist).
  Future<String?> _variant(String master, {required int maxSide}) async {
    if (!_trusted(master)) return null;
    final r = await _dio.get<String>(master);
    final lines = const LineSplitter().convert(r.data ?? '');
    String? best;
    var bestPixels = 0;
    var bestBandwidth = 0;
    String? smallest;
    var smallestPixels = 1 << 40;
    for (var i = 0; i < lines.length - 1; i++) {
      final info = lines[i].trim();
      if (!info.startsWith('#EXT-X-STREAM-INF:')) continue;
      final uri = lines[i + 1].trim();
      if (uri.isEmpty || uri.startsWith('#')) continue;
      final codecs = RegExp(r'CODECS="([^"]*)"').firstMatch(info)?.group(1) ?? '';
      if (codecs.isNotEmpty && !codecs.contains('avc1')) continue;
      final res = RegExp(r'RESOLUTION=(\d+)x(\d+)').firstMatch(info);
      if (res == null) continue;
      final w = int.parse(res.group(1)!);
      final h = int.parse(res.group(2)!);
      final url = Uri.parse(master).resolve(uri).toString();
      if (!_trusted(url)) continue;
      final pixels = w * h;
      if (pixels < smallestPixels) {
        smallest = url;
        smallestPixels = pixels;
      }
      if (math.min(w, h) > maxSide) continue;
      final bandwidth = int.tryParse(RegExp(r'BANDWIDTH=(\d+)').firstMatch(info)?.group(1) ?? '') ?? 0;
      if (pixels > bestPixels || (pixels == bestPixels && bandwidth > bestBandwidth)) {
        best = url;
        bestPixels = pixels;
        bestBandwidth = bandwidth;
      }
    }
    return best ?? smallest ?? master;
  }

  static bool _trusted(String url) {
    final u = Uri.tryParse(url);
    if (u == null || u.scheme != 'https' || u.userInfo.isNotEmpty) return false;
    final h = u.host.toLowerCase();
    return h.endsWith('.apple.com') || h.endsWith('.mzstatic.com');
  }

static String _norm(String s) => _fold(s.toLowerCase())
      .replaceAll('&', 'and')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  static const _accents = {
    'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'ā': 'a', //
    'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', //
    'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i', //
    'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ø': 'o', 'ō': 'o', //
    'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u', //
    'ñ': 'n', 'ç': 'c', 'ß': 'ss', 'ý': 'y', 'ÿ': 'y', //
    '’': "'", '‘': "'", //
  };

  static String _fold(String s) {
    if (!s.runes.any((r) => r > 127)) return s;
    final b = StringBuffer();
    for (final ch in s.split('')) {
      b.write(_accents[ch] ?? ch);
    }
    return b.toString();
  }

  static String _stripNotes(String s) => s
      .replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '')
      .replaceAll(RegExp(r'\s+-\s+(single|ep)$', caseSensitive: false), '')
      .trim();

  static String _normAlbum(String s) => _norm(_stripNotes(s));

  static String _normTitle(String s) =>
      _norm(_stripNotes(s).replaceAll(RegExp(r'\s+(feat|ft|with)\.?\s.*$', caseSensitive: false), ''));
}

class _Entry {
  /// Version of the lookup that produced the entry: misses of an older,
  /// narrower lookup are looked up again.
  static const current = 4;

  final String? square;
  final String? tall;
  final DateTime at;
  final int version;
  final bool isDirectMp4;
  const _Entry(
    this.square,
    this.tall,
    this.at, {
    this.version = current,
    this.isDirectMp4 = false,
  });

  Map<String, dynamic> toJson() => {
        's': square,
        't': tall,
        'at': at.millisecondsSinceEpoch,
        'v': version,
        if (isDirectMp4) 'd': true,
      };

  static _Entry? fromJson(Object? j) {
    if (j is! Map || j['at'] is! int) return null;
    return _Entry(
      j['s'] as String?,
      j['t'] as String?,
      DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
      version: (j['v'] as num?)?.toInt() ?? 1,
      isDirectMp4: j['d'] == true,
    );
  }
}
