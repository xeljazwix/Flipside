import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../auth/spotify_session.dart';
import '../models/music_models.dart';
import 'spotify_canvas_codec.dart';
import 'spotify_parser.dart';

/// Why a Spotify request failed.
enum SpotifyErrorKind {
  /// Spotify rejected the credentials (anonymous token, invalid/expired
  /// `sp_dc` cookie, or unrecoverable 401). The session must be cleared.
  rejected,

  /// No connection, timeout, 5xx, rate limit: the session may still be fine.
  network,

  /// Any other answer (400, 404, GraphQL error...).
  other,
}

class SpotifyException implements Exception {
  final SpotifyErrorKind kind;
  final String message;
  final int? status;
  const SpotifyException(this.kind, this.message, {this.status});

  @override
  String toString() => 'SpotifyException($kind, $status): $message';
}

/// Spotify client:
///
///  1. Authenticates via `sp_dc` (+ optional `sp_key`) cookies using Spotify's
///     internal web-player endpoint (`open.spotify.com/api/token` + TOTP),
///     with no Spotify Developer Client ID or PKCE setup.
///  2. Uses Spotify's Pathfinder GraphQL API (`api-partner.spotify.com`) for
///     profile, library playlists/albums/artists, playlist tracks, liked songs,
///     personalized Home feed, albums, and search, with REST `/v1` fallbacks
///     where supported.
///  3. Spotify audio is DRM-protected: tracks play through their YouTube Music
///     match (`SpotifyMatcher`).
class SpotifyService {
  static final SpotifyService instance = SpotifyService._();
  SpotifyService._();

  static const String loginUrl =
      'https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F';
  static const String apiBase = 'https://api.spotify.com/v1';
  static const String _gqlUrl =
      'https://api-partner.spotify.com/pathfinder/v2/query';
  static const String _tokenUrl = 'https://open.spotify.com/api/token';
  static const String _serverTimeUrl =
      'https://open.spotify.com/api/server-time';
  static const String _nuanceUrl =
      'https://gist.githubusercontent.com/sonic-liberation/22ed9c6ba463899e933427f7de1f0eef/raw/nuances.json';

  static const String _authUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static const ({String s, int v}) _fallbackNuance = (
    s: 'GM3TMMJTGYZTQNZVGM4DINJZHA4TGOBYGMZTCMRTGEYDSMJRHE4TEOBUG4YTCMRUGQ4DQOJUGQYTAMRRGA2TCMJSHE3TCMBY',
    v: 61,
  );
  static const Duration _nuanceCacheTtl = Duration(minutes: 5);

  /// Persisted-query SHA-256 hashes used by the web player.
  static const Map<String, String> _gqlHashes = {
    'profileAttributes':
        '53bcb064f6cd18c23f752bc324a791194d20df612d8e1239c735144ab0399ced',
    'libraryV3':
        '973e511ca44261fda7eebac8b653155e7caee3675abb4fb110cc1b8c78b091c3',
    'fetchPlaylist':
        '346811f856fb0b7e4f6c59f8ebea78dd081c6e2fb01b77c954b26259d5fc6763',
    'fetchLibraryTracks':
        '087278b20b743578a6262c2b0b4bcd20d879c503cc359a2285baf083ef944240',
    'searchDesktop':
        '4801118d4a100f756e833d33984436a3899cff359c532f8fd3aaf174b60b3b49',
    'queryArtistOverview':
        '5b9e64f43843fa3a9b6a98543600299b0a2cbbbccfdcdcef2402eb9c1017ca4c',
    'getAlbum':
        'b9bfabef66ed756e5e13f68a942deb60bd4125ec1f1be8cc42769dc0259b4b10',
    'home':
        '23e37f2e58d82d567f27080101d36609009d8c3676457b1086cb0acc55b72a5d',
    'canvas':
        '575138ab27cd5c1b3e54da54d0a7cc8d85485402de26340c2145f0f6bb5e7a9f',
    'addToPlaylist':
        'b907ad6b088d5bf7680fa81198996d58398c2d55dfcdf59fcc959e0be98a418a',
    'addToLibrary':
        '896ebcb47815681340860d121cb5d494e157e2a78d3950385cd54e0393c67148',
    'removeFromLibrary':
        '896ebcb47815681340860d121cb5d494e157e2a78d3950385cd54e0393c67148',
    'areEntitiesInLibrary':
        '134337999233cc6fdd6b1e6dbf94841409f04a946c5c7b744b09ba0dfe5a85ed',
  };

  final Dio _http = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 20),
  ));

  SpotifySession? _session;
  Future<SpotifySession>? _refreshing;
  Future<({String s, int v})>? _nuanceFetch;
  ({String s, int v})? _cachedNuance;
  DateTime? _nuanceFetchedAt;

  void Function(SpotifySession session)? onSessionChanged;

  /// Called when Spotify rejects the session for good, so the auth layer
  /// can sign out.
  void Function()? onRejected;

  void setSession(SpotifySession? session) => _session = session;
  SpotifySession? get session => _session;
  bool get hasSession => _session != null && _session!.hasCredentials;

  void clear() {
    _session = null;
    _refreshing = null;
  }

  // Web-player token exchange (sp_dc + TOTP)

  Future<({String s, int v})> _fetchNuance() async {
    final now = DateTime.now();
    if (_cachedNuance != null &&
        _nuanceFetchedAt != null &&
        now.difference(_nuanceFetchedAt!) < _nuanceCacheTtl) {
      return _cachedNuance!;
    }
    return _nuanceFetch ??= () async {
      try {
        final r = await _http.get<dynamic>(
          _nuanceUrl,
          options: Options(headers: {'User-Agent': _authUserAgent}),
        );
        final raw = r.data is String ? jsonDecode(r.data as String) : r.data;
        if (raw is List) {
          ({String s, int v})? best;
          for (final item in raw) {
            if (item is! Map) continue;
            final v = (item['v'] as num?)?.toInt() ?? 0;
            final s = item['s']?.toString() ?? '';
            if (v > 0 &&
                SpotifyParser.isValidBase32Secret(s) &&
                (best == null || v > best.v)) {
              best = (s: s, v: v);
            }
          }
          if (best != null) {
            _cachedNuance = best;
            _nuanceFetchedAt = DateTime.now();
            return best;
          }
        }
      } catch (e) {
        debugPrint('[Spotify] nuance fetch failed, using fallback: $e');
      } finally {
        _nuanceFetch = null;
      }
      return _cachedNuance ?? _fallbackNuance;
    }();
  }

  Future<int> _fetchServerTime() async {
    try {
      final r = await _http.get<dynamic>(
        _serverTimeUrl,
        options: Options(headers: {
          'User-Agent': _authUserAgent,
          'Accept': 'application/json',
        }),
      );
      final map = _decodeJsonMap(r.data);
      final t = (map['serverTime'] as num?)?.toInt();
      if (t != null && t > 0) return t;
    } catch (e) {
      debugPrint('[Spotify] server-time failed, using device clock: $e');
    }
    return DateTime.now().millisecondsSinceEpoch ~/ 1000;
  }

  /// Exchanges [spDc] (+ optional [spKey]) for a web-player access token.
  Future<SpotifySession> fetchAccessToken({
    required String spDc,
    String spKey = '',
  }) async {
    if (spDc.trim().isEmpty) {
      throw const SpotifyException(
          SpotifyErrorKind.rejected, 'Missing sp_dc cookie');
    }
    final nuance = await _fetchNuance();
    final serverTime = await _fetchServerTime();
    final totp = SpotifyParser.generateTotp(nuance.s, serverTime);

    final cookie = spKey.trim().isNotEmpty
        ? 'sp_dc=${spDc.trim()}; sp_key=${spKey.trim()}'
        : 'sp_dc=${spDc.trim()}';

    try {
      final r = await _http.get<dynamic>(
        _tokenUrl,
        queryParameters: {
          'reason': 'transport',
          'productType': 'web-player',
          'totp': totp,
          'totpServer': totp,
          'totpVer': nuance.v,
        },
        options: Options(headers: {
          'User-Agent': _authUserAgent,
          'Accept': 'application/json, text/plain, */*',
          'Accept-Language': 'en',
          'Cookie': cookie,
        }),
      );
      final map = _decodeJsonMap(r.data);
      final token = map['accessToken']?.toString() ?? '';
      final isAnon = map['isAnonymous'] == true;
      final expiresAt =
          (map['accessTokenExpirationTimestampMs'] as num?)?.toInt() ??
              (DateTime.now().millisecondsSinceEpoch + 3600000);

      if (isAnon || token.isEmpty) {
        throw const SpotifyException(
          SpotifyErrorKind.rejected,
          'Received anonymous token — sp_dc cookie is invalid or expired',
        );
      }

      final s = (_session ??
              SpotifySession(
                spDc: spDc.trim(),
                spKey: spKey.trim(),
                accessToken: token,
                expiresAtMs: expiresAt,
              ))
          .copyWith(
        spDc: spDc.trim(),
        spKey: spKey.trim(),
        accessToken: token,
        expiresAtMs: expiresAt,
      );
      _session = s;
      onSessionChanged?.call(s);
      return s;
    } on SpotifyException {
      rethrow;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 400 || status == 401 || status == 403) {
        throw SpotifyException(
          SpotifyErrorKind.rejected,
          'Spotify rejected session cookie (HTTP $status)',
          status: status,
        );
      }
      throw SpotifyException(
        _kindOf(e),
        e.message ?? 'Failed to fetch Spotify token',
        status: status,
      );
    }
  }

  /// Renews the web-player access token from the saved `sp_dc` cookie.
  /// Concurrent callers share one request.
  Future<SpotifySession> refresh() {
    return _refreshing ??= () async {
      try {
        final current = _session;
        if (current == null || current.spDc.isEmpty) {
          throw const SpotifyException(
            SpotifyErrorKind.rejected,
            'No sp_dc session cookie available to refresh',
          );
        }
        return await fetchAccessToken(
          spDc: current.spDc,
          spKey: current.spKey,
        );
      } finally {
        _refreshing = null;
      }
    }();
  }

  static SpotifyErrorKind _kindOf(DioException e) {
    final status = e.response?.statusCode;
    if (status == null) return SpotifyErrorKind.network;
    if (status == 429 || status >= 500) return SpotifyErrorKind.network;
    return SpotifyErrorKind.other;
  }

  static Map<String, dynamic> _decodeJsonMap(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return data.cast<String, dynamic>();
    if (data is String && data.isNotEmpty) {
      final decoded = jsonDecode(data);
      if (decoded is Map) return decoded.cast<String, dynamic>();
    }
    return const {};
  }

  // Pathfinder GraphQL and REST requests

  Future<String> _ensureToken() async {
    final s = _session;
    if (s == null || !s.hasCredentials) {
      throw const SpotifyException(
          SpotifyErrorKind.rejected, 'Not connected to Spotify');
    }
    if (s.isExpired) {
      if (s.spDc.isEmpty) {
        throw const SpotifyException(
            SpotifyErrorKind.rejected, 'Session expired');
      }
      final fresh = await refresh();
      return fresh.accessToken;
    }
    return s.accessToken;
  }

  Future<Map<String, dynamic>> _graphqlPost(
    String operationName, {
    Map<String, dynamic> variables = const {},
  }) async {
    final hash = _gqlHashes[operationName];
    if (hash == null) {
      throw SpotifyException(
          SpotifyErrorKind.other, 'Unknown GraphQL operation: $operationName');
    }
    final payload = {
      'variables': variables,
      'operationName': operationName,
      'extensions': {
        'persistedQuery': {
          'version': 1,
          'sha256Hash': hash,
        },
      },
    };

    try {
      return await _executeGqlWithRetries(operationName, payload);
    } on SpotifyException catch (e) {
      if (e.kind == SpotifyErrorKind.rejected && hasSession) {
        onRejected?.call();
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _executeGqlWithRetries(
    String operationName,
    Map<String, dynamic> payload,
  ) async {
    var refreshedOnce = false;
    for (var attempt = 0; attempt < 3; attempt++) {
      final token = await _ensureToken();
      try {
        final r = await _http.post<dynamic>(
          _gqlUrl,
          data: jsonEncode(payload),
          options: Options(
            headers: {
              'Authorization': 'Bearer $token',
              'User-Agent': _authUserAgent,
              'app-platform': 'WebPlayer',
              'Origin': 'https://open.spotify.com',
              'Referer': 'https://open.spotify.com/',
              'Accept': 'application/json',
              'Content-Type': 'application/json; charset=UTF-8',
            },
          ),
        );
        final json = _decodeJsonMap(r.data);
        final errors = json['errors'];
        if (errors is List && errors.isNotEmpty) {
          final msg = (errors.first is Map ? errors.first['message'] : null)
                  ?.toString() ??
              'GraphQL error';
          throw SpotifyException(SpotifyErrorKind.other, '$operationName: $msg');
        }
        return json;
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        if (status == 401) {
          if (!refreshedOnce && (_session?.spDc.isNotEmpty ?? false)) {
            refreshedOnce = true;
            await refresh();
            continue;
          }
          throw const SpotifyException(
            SpotifyErrorKind.rejected,
            'Spotify session expired',
            status: 401,
          );
        }
        if (status == 429 && attempt < 2) {
          final ra =
              int.tryParse(e.response?.headers.value('Retry-After') ?? '') ??
                  (2 * (attempt + 1));
          await Future<void>.delayed(Duration(seconds: ra.clamp(1, 10)));
          continue;
        }
        throw SpotifyException(
          _kindOf(e),
          '$operationName failed (HTTP $status)',
          status: status,
        );
      }
    }
    throw SpotifyException(
        SpotifyErrorKind.network, '$operationName rate limited');
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    if (!hasSession) {
      throw const SpotifyException(
          SpotifyErrorKind.rejected, 'Not connected to Spotify');
    }
    try {
      return await _authedRestGet(path, query);
    } on SpotifyException catch (e) {
      if (e.kind == SpotifyErrorKind.rejected && hasSession) {
        onRejected?.call();
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _authedRestGet(
    String path,
    Map<String, dynamic>? query,
  ) async {
    var refreshedOnce = false;
    for (var attempt = 0; attempt < 2; attempt++) {
      final token = await _ensureToken();
      final url = path.startsWith('http') ? path : '$apiBase$path';
      try {
        final r = await _http.get<dynamic>(
          url,
          queryParameters: query,
          options: Options(headers: {'Authorization': 'Bearer $token'}),
        );
        return _decodeJsonMap(r.data);
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        if (status == 401) {
          if (!refreshedOnce && (_session?.spDc.isNotEmpty ?? false)) {
            refreshedOnce = true;
            await refresh();
            continue;
          }
          throw const SpotifyException(
            SpotifyErrorKind.rejected,
            'Spotify session expired',
            status: 401,
          );
        }
        throw SpotifyException(_kindOf(e), '$path failed', status: status);
      }
    }
    throw SpotifyException(SpotifyErrorKind.other, '$path failed');
  }

  Future<List<Map<String, dynamic>>> _pages(
    String path, {
    Map<String, dynamic>? query,
    int max = 500,
    String? wrapper,
  }) async {
    final out = <Map<String, dynamic>>[];
    String? next = path;
    var q = query;
    while (next != null && out.length < max) {
      var page = await get(next, query: q);
      if (wrapper != null) {
        page = (page[wrapper] as Map?)?.cast<String, dynamic>() ?? const {};
      }
      for (final i in (page['items'] as List? ?? const [])) {
        if (i is Map) out.add(i.cast<String, dynamic>());
      }
      final n = page['next'];
      next = n is String && n.isNotEmpty ? n : null;
      q = null;
    }
    return out.length > max ? out.sublist(0, max) : out;
  }

Future<Map<String, dynamic>> getMe() async {
    try {
      final r = await _graphqlPost('profileAttributes');
      final data = r['data'] as Map?;
      final me = data?['me'] as Map?;
      final profile = me?['profile'] as Map?;
      if (profile != null) {
        final uri = profile['uri']?.toString() ?? '';
        final avatar = profile['avatar'] as Map?;
        final sources = avatar?['sources'] as List?;
        final imgUrl = SpotifyParser.gqlImage(sources);
        return {
          'id': uri.split(':').last,
          'display_name': profile['name']?.toString(),
          if (imgUrl != null)
            'images': [
              {'url': imgUrl, 'width': 640},
            ],
        };
      }
    } on SpotifyException catch (e) {
      if (e.kind == SpotifyErrorKind.rejected) rethrow;
      debugPrint('[Spotify] profileAttributes GQL failed, trying REST /me: $e');
    }
    return get('/me');
  }

  Future<List<FlipShelf>> getHomeShelves({int sectionItemsLimit = 10}) async {
    final r = await _graphqlPost('home', variables: {
      'homeEndUserIntegration': 'INTEGRATION_WEB_PLAYER',
      'timeZone': 'UTC',
      'sp_t': '',
      'facet': '',
      'sectionItemsLimit': sectionItemsLimit,
      'includeEpisodeContentRatingsV2': false,
    });
    final data = (r['data'] as Map?)?.cast<String, dynamic>();
    final home = (data?['home'] as Map?)?.cast<String, dynamic>();
    if (home == null) return const [];
    return SpotifyParser.gqlHomeShelves(home);
  }

  Future<List<FlipPlaylist>> getMyPlaylists({int max = 200}) async {
    final out = <FlipPlaylist>[];
    var offset = 0;
    const pageSize = 50;
    while (out.length < max) {
      final r = await _graphqlPost('libraryV3', variables: {
        'filters': ['Playlists'],
        'order': null,
        'textFilter': '',
        'features': [
          'LIKED_SONGS',
          'YOUR_EPISODES_V2',
          'PRERELEASES',
          'EVENTS',
        ],
        'limit': pageSize,
        'offset': offset,
        'flatten': true,
        'expandedFolders': const <String>[],
        'folderUri': null,
        'includeFoldersWhenFlattening': false,
      });
      final lib = ((r['data'] as Map?)?['me'] as Map?)?['libraryV3'] as Map?;
      if (lib == null) break;
      final total = (lib['totalCount'] as num?)?.toInt() ?? 0;
      final items = lib['items'] as List? ?? const [];
      for (final elem in items) {
        if (elem is! Map) continue;
        final wrapper = elem['item'];
        if (wrapper is! Map) continue;
        if (wrapper['__typename'] != 'PlaylistResponseWrapper') continue;
        final p = SpotifyParser.gqlLibraryPlaylist(wrapper.cast<String, dynamic>());
        if (p != null) out.add(p);
      }
      offset += items.length;
      if (items.length < pageSize || offset >= total) break;
    }
    return out.length > max ? out.sublist(0, max) : out;
  }

  /// The playlists songs can be added to: the user's own and shared ones.
  Future<List<FlipPlaylist>> getEditablePlaylists() async {
    final me = (await getMe())['id']?.toString();
    return [
      for (final p in await getMyPlaylists())
        if (p.isEditable || (me != null && me.isNotEmpty && p.authorId == me)) p,
    ];
  }

  static List<String> _trackUris(List<String> ids) => [for (final id in ids) 'spotify:track:$id'];

  Future<void> addToPlaylist(String playlistId, List<String> trackIds) =>
      _graphqlPost('addToPlaylist', variables: {
        'playlistUri': 'spotify:playlist:$playlistId',
        'playlistItemUris': _trackUris(trackIds),
        'newPosition': {'moveType': 'BOTTOM_OF_PLAYLIST', 'fromUid': null},
        'interactionId': null,
      });

  Future<void> setTracksLiked(List<String> trackIds, bool liked) =>
      _graphqlPost(liked ? 'addToLibrary' : 'removeFromLibrary', variables: {
        'libraryItemUris': _trackUris(trackIds),
        if (liked) 'interactionId': null,
      });

  Future<List<bool>> areTracksLiked(List<String> trackIds) async {
    final r = await _graphqlPost('areEntitiesInLibrary',
        variables: {'uris': _trackUris(trackIds)});
    final found = (r['data'] as Map?)?['lookup'] as List? ?? const [];
    return [
      for (var i = 0; i < trackIds.length; i++)
        i < found.length && ((found[i] as Map?)?['data'] as Map?)?['saved'] == true,
    ];
  }

  Future<FlipPlaylist?> getPlaylist(String id) async {
    final r = await _graphqlPost('fetchPlaylist', variables: {
      'uri': 'spotify:playlist:$id',
      'offset': 0,
      'limit': 25,
      'enableWatchFeedEntrypoint': true,
    });
    final p = (r['data'] as Map?)?['playlistV2'];
    if (p is! Map) return null;
    return SpotifyParser.gqlPlaylistDetail(
      p.cast<String, dynamic>(),
      playlistId: id,
    );
  }

  /// A playlist's tracks via `fetchPlaylist` GQL; works for public, curated, followed and owned playlists.
  Future<List<FlipTrack>> getPlaylistTracks(String id, {int max = 1000}) async {
    final out = <FlipTrack>[];
    var offset = 0;
    const pageSize = 100;
    while (out.length < max) {
      final r = await _graphqlPost('fetchPlaylist', variables: {
        'uri': 'spotify:playlist:$id',
        'offset': offset,
        'limit': pageSize,
        'enableWatchFeedEntrypoint': false,
      });
      final content = ((r['data'] as Map?)?['playlistV2'] as Map?)?['content'] as Map?;
      if (content == null) break;
      final total = (content['totalCount'] as num?)?.toInt() ?? 0;
      final items = content['items'] as List? ?? const [];
      for (final elem in items) {
        if (elem is! Map) continue;
        final itemWrapper = elem['itemV2'];
        if (itemWrapper is! Map) continue;
        final itemData = itemWrapper['data'];
        if (itemData is! Map) continue;
        final uri = itemWrapper['_uri']?.toString() ?? itemWrapper['uri']?.toString();
        final t = SpotifyParser.gqlTrack(
          itemData.cast<String, dynamic>(),
          uriOverride: uri,
        );
        if (t != null) out.add(t);
      }
      offset += items.length;
      if (items.length < pageSize || offset >= total) break;
    }
    return out.length > max ? out.sublist(0, max) : out;
  }

  Future<List<FlipTrack>> getSavedTracks({int max = 500}) async {
    final out = <FlipTrack>[];
    var offset = 0;
    const pageSize = 50;
    while (out.length < max) {
      final r = await _graphqlPost('fetchLibraryTracks', variables: {
        'offset': offset,
        'limit': pageSize,
      });
      final tracksData =
          (((r['data'] as Map?)?['me'] as Map?)?['library'] as Map?)?['tracks']
              as Map?;
      if (tracksData == null) break;
      final total = (tracksData['totalCount'] as num?)?.toInt() ?? 0;
      final items = tracksData['items'] as List? ?? const [];
      for (final elem in items) {
        if (elem is! Map) continue;
        final wrapper = elem['track'];
        if (wrapper is! Map) continue;
        final data = wrapper['data'];
        if (data is! Map) continue;
        final uri = wrapper['_uri']?.toString() ?? wrapper['uri']?.toString();
        final t = SpotifyParser.gqlTrack(
          data.cast<String, dynamic>(),
          uriOverride: uri,
        );
        if (t != null) out.add(t);
      }
      offset += items.length;
      if (items.length < pageSize || offset >= total) break;
    }
    return out.length > max ? out.sublist(0, max) : out;
  }

  Future<List<FlipAlbum>> getSavedAlbums({int max = 200}) async {
    try {
      final r = await _graphqlPost('libraryV3', variables: {
        'filters': ['Albums'],
        'order': null,
        'textFilter': '',
        'features': const <String>[],
        'limit': max.clamp(1, 50),
        'offset': 0,
        'flatten': true,
        'expandedFolders': const <String>[],
        'folderUri': null,
        'includeFoldersWhenFlattening': false,
      });
      final items =
          (((r['data'] as Map?)?['me'] as Map?)?['libraryV3'] as Map?)?['items']
              as List? ??
              const [];
      final out = <FlipAlbum>[];
      for (final elem in items) {
        if (elem is! Map) continue;
        final wrapper = elem['item'];
        if (wrapper is! Map) continue;
        final data = wrapper['data'];
        if (data is! Map) continue;
        final a = SpotifyParser.gqlAlbum(
          data.cast<String, dynamic>(),
          uriOverride: wrapper['_uri']?.toString(),
        );
        if (a != null) out.add(a);
      }
      if (out.isNotEmpty) return out;
    } on SpotifyException catch (e) {
      if (e.kind == SpotifyErrorKind.rejected) rethrow;
      debugPrint('[Spotify] libraryV3 Albums failed, trying REST: $e');
    }
    final items = await _pages('/me/albums', query: {'limit': 50}, max: max);
    return [
      for (final i in items)
        if (i['album'] is Map)
          ?SpotifyParser.album((i['album'] as Map).cast<String, dynamic>()),
    ];
  }

  Future<List<FlipArtist>> getFollowedArtists({int max = 200}) async {
    try {
      final r = await _graphqlPost('libraryV3', variables: {
        'filters': ['Artists'],
        'order': null,
        'textFilter': '',
        'features': const <String>[],
        'limit': max.clamp(1, 50),
        'offset': 0,
        'flatten': true,
        'expandedFolders': const <String>[],
        'folderUri': null,
        'includeFoldersWhenFlattening': false,
      });
      final items =
          (((r['data'] as Map?)?['me'] as Map?)?['libraryV3'] as Map?)?['items']
              as List? ??
              const [];
      final out = <FlipArtist>[];
      for (final elem in items) {
        if (elem is! Map) continue;
        final wrapper = elem['item'];
        if (wrapper is! Map) continue;
        final data = wrapper['data'];
        if (data is! Map) continue;
        final ar = SpotifyParser.gqlArtist(
          data.cast<String, dynamic>(),
          uriOverride: wrapper['_uri']?.toString(),
        );
        if (ar != null) out.add(ar);
      }
      if (out.isNotEmpty) return out;
    } on SpotifyException catch (e) {
      if (e.kind == SpotifyErrorKind.rejected) rethrow;
      debugPrint('[Spotify] libraryV3 Artists failed, trying REST: $e');
    }
    final items = await _pages('/me/following',
        query: {'type': 'artist', 'limit': 50}, max: max, wrapper: 'artists');
    return [for (final a in items) ?SpotifyParser.artist(a)];
  }

  Future<FlipAlbum?> getAlbum(String id) async {
    try {
      final r = await _graphqlPost('getAlbum', variables: {
        'uri': 'spotify:album:$id',
        'locale': '',
        'offset': 0,
        'limit': 50,
      });
      final albumUnion = (r['data'] as Map?)?['albumUnion'];
      if (albumUnion is Map) {
        final parsed = SpotifyParser.gqlAlbum(
          albumUnion.cast<String, dynamic>(),
          idOverride: id,
        );
        if (parsed != null && parsed.tracks.isNotEmpty) return parsed;
      }
    } on SpotifyException catch (e) {
      if (e.kind == SpotifyErrorKind.rejected) rethrow;
      debugPrint('[Spotify] getAlbum GQL failed, trying REST: $e');
    }
    final a = await get('/albums/$id');
    final album = SpotifyParser.album(a);
    if (album == null) return null;
    final tracks = (a['tracks'] as Map?)?.cast<String, dynamic>();
    final next = tracks?['next'];
    if (next is! String || next.isEmpty) return album;
    final rest = await _pages(next, max: 400);
    return SpotifyParser.withMoreAlbumTracks(album, rest);
  }

  Future<FlipSearchResults> search(String query, {int limit = 10}) async {
    try {
      final r = await _graphqlPost('searchDesktop', variables: {
        'searchTerm': query,
        'offset': 0,
        'limit': limit.clamp(1, 20),
        'numberOfTopResults': 5,
        'includeAudiobooks': false,
        'includeArtistHasConcertsField': false,
        'includePreReleases': false,
        'includeLocalConcertsField': false,
      });
      final searchV2 = (r['data'] as Map?)?['searchV2'];
      if (searchV2 is Map) {
        final parsed =
            SpotifyParser.gqlSearchResults(searchV2.cast<String, dynamic>());
        if (!parsed.isEmpty) return parsed;
      }
    } on SpotifyException catch (e) {
      if (e.kind == SpotifyErrorKind.rejected) rethrow;
      debugPrint('[Spotify] searchDesktop GQL failed, trying REST: $e');
    }
    final r = await get('/search', query: {
      'q': query,
      'type': 'track,album,artist,playlist',
      'limit': limit.clamp(1, 10),
    });
    return SpotifyParser.searchResults(r);
  }

  Future<FlipSearchResults> searchType(
    String query,
    String type, {
    int max = 30,
  }) async {
    try {
      final r = await _graphqlPost('searchDesktop', variables: {
        'searchTerm': query,
        'offset': 0,
        'limit': max.clamp(1, 30),
        'numberOfTopResults': 5,
        'includeAudiobooks': false,
        'includeArtistHasConcertsField': false,
        'includePreReleases': false,
        'includeLocalConcertsField': false,
      });
      final searchV2 = (r['data'] as Map?)?['searchV2'];
      if (searchV2 is Map) {
        final parsed =
            SpotifyParser.gqlSearchResults(searchV2.cast<String, dynamic>());
        if (!parsed.isEmpty) return parsed;
      }
    } on SpotifyException catch (e) {
      if (e.kind == SpotifyErrorKind.rejected) rethrow;
      debugPrint('[Spotify] searchType GQL failed, trying REST: $e');
    }
    final pages = await Future.wait([
      for (var offset = 0; offset < max; offset += 10)
        get('/search', query: {
          'q': query,
          'type': type,
          'limit': 10,
          'offset': offset,
        }).then<Map<String, dynamic>?>((r) => r).catchError(
            (Object e) => offset == 0 ? throw e : null),
    ]);
    final key = '${type}s';
    final items = <Object?>[
      for (final p in pages)
        if (p != null) ...((p[key] as Map?)?['items'] as List? ?? const []),
    ];
    return SpotifyParser.searchResults({
      key: {'items': items},
    });
  }

  /// Requires an authenticated Spotify session (`hasSession`); null
  /// when unauthenticated or when the track has no Canvas.
  Future<String?> getTrackCanvasUrl(String trackId) async {
    if (!hasSession) return null;
    final cleanId = trackId.replaceFirst('spotify:track:', '').trim();
    if (cleanId.isEmpty) return null;

    // Whether either endpoint actually answered. When both fail, the caller
    // must not take it as "this song has no Canvas".
    var answered = false;
    try {
      final gql = await _graphqlPost('canvas', variables: {
        'trackUri': 'spotify:track:$cleanId',
      });
      answered = true;
      final url = SpotifyCanvasCodec.parseGraphqlUrl(gql);
      if (url != null) return url;
    } on SpotifyException catch (e) {
      debugPrint('[Spotify] canvas GQL failed for $cleanId: $e');
    } catch (e) {
      debugPrint('[Spotify] canvas GQL error for $cleanId: $e');
    }

    // Fallback to spclient canvaz-cache protobuf endpoint.
    try {
      final token = await _ensureToken();
      final r = await _http.post<List<int>>(
        'https://spclient.wg.spotify.com/canvaz-cache/v0/canvases',
        data: SpotifyCanvasCodec.encodeCanvazRequest(cleanId),
        options: Options(
          responseType: ResponseType.bytes,
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/x-protobuf',
            'Accept': 'application/x-protobuf',
            'User-Agent': 'Spotify/8.8.84.518 Android/34',
          },
        ),
      );
      answered = true;
      final bytes = r.data;
      if (bytes != null && bytes.isNotEmpty) {
        return SpotifyCanvasCodec.decodeCanvazResponseUrl(Uint8List.fromList(bytes));
      }
    } catch (e) {
      debugPrint('[Spotify] canvaz-cache fallback failed for $cleanId: $e');
    }
    if (!answered) throw StateError('Canvas lookup failed');
    return null;
  }
}
