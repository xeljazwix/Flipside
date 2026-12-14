import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../auth/yt_session.dart';

/// Why an InnerTube request failed.
enum YTErrorKind {
  /// No response: offline, DNS, timeout, TLS.
  network,

  /// 401 (or 403 on an authenticated call): the session is no longer valid.
  unauthorized,

  /// Any other non-2xx status.
  http,

  /// 2xx with a body that is not a JSON object.
  parse,
}

class YTRequestException implements Exception {
  final YTErrorKind kind;
  final String endpoint;
  final int? statusCode;
  final String message;

  const YTRequestException(
    this.kind,
    this.endpoint, {
    this.statusCode,
    this.message = '',
  });

  @override
  String toString() =>
      'YTRequestException($kind, $endpoint, status=$statusCode${message.isEmpty ? '' : ', $message'})';
}

enum SessionCheck {
  /// InnerTube reports the account as signed in.
  valid,

  /// InnerTube answered and the session is rejected/expired.
  invalid,

  /// Could not reach InnerTube. The session may still be fine.
  unreachable,
}

/// Talks to InnerTube as the official YouTube Music web client (`WEB_REMIX`).
/// Every request carries the same identity as music.youtube.com:
///  - `User-Agent`, `Origin`, `X-Origin`, `Referer`
///  - `X-YouTube-Client-Name` / `X-YouTube-Client-Version`
///  - `X-Goog-Visitor-Id` + `context.client.visitorData`
///  - when signed in: `Cookie`, a per-request `SAPISIDHASH` `Authorization`,
///    `X-Goog-AuthUser`, and `context.user.onBehalfOfUser` (DATASYNC_ID)
class YTMHttpClient {
  static YTMHttpClient? _instance;
  late Dio _dio;
  YTSession? _session;

  String? _anonVisitorData;
  bool _initialized = false;

  YTRequestException? lastError;

  /// Called when an authenticated request is rejected with 401, meaning the
  /// stored session expired or was revoked.
  void Function()? onSessionExpired;

  static const String _baseUrl = 'https://music.youtube.com/youtubei/v1';
  static const String _apiKey = 'AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8';
  static const String _origin = 'https://music.youtube.com';

  /// Must stay in sync with the user agent the web client is known to use
  /// with this version (`WEB_REMIX`).
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) '
      'Gecko/20100101 Firefox/140.0';
  static const String _webRemixVersion = '1.20260707.12.00';
  static const String _webRemixClientId = '67';

  /// Parsers match English labels ("songs", "subscribers", "Album", ...), so
  /// the interface language stays English. The region follows the device so
  /// recommendations and charts match where the user is.
  static const String _hl = 'en';

  static String get _gl {
    if (_regionRefused) return 'US';
    return _deviceRegion;
  }

  static String get _deviceRegion {
    final cc = PlatformDispatcher.instance.locale.countryCode;
    return (cc != null && cc.length == 2) ? cc.toUpperCase() : 'US';
  }

  /// Set when YouTube Music answers 400 for the device's region (countries
  /// where it is not offered, such as Myanmar, refuse every request). The
  /// rest of the session then asks as the US.
  static bool _regionRefused = false;

  /// Item-type labels that appear as the first subtitle run of cards.
  static const _itemTypeLabels = {
    'song', 'video', 'album', 'single', 'ep', 'playlist',
    'artist', 'podcast', 'profile', 'episode',
  };

  YTMHttpClient._();

  static YTMHttpClient get instance {
    _instance ??= YTMHttpClient._();
    return _instance!;
  }

  bool get isInitialized => _initialized;
  bool get isAuthenticated => _session?.hasAuthCookie ?? false;
  YTSession? get session => _session;
  String? get cookies => _session?.cookie;
  String? get visitorData => _session?.visitorData ?? _anonVisitorData;

  Future<void> initialize({YTSession? session}) async {
    _session = (session != null && session.hasAuthCookie) ? session : null;
    lastError = null;

    _dio = Dio(BaseOptions(
      baseUrl: _baseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      responseType: ResponseType.json,
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': _userAgent,
        'Accept-Language': 'en-US,en;q=0.9',
        'Origin': _origin,
        'X-Origin': _origin,
        'Referer': '$_origin/',
        'X-Goog-Api-Format-Version': '2',
        'X-YouTube-Client-Name': _webRemixClientId,
        'X-YouTube-Client-Version': _webRemixVersion,
      },
    ));

    _initialized = true;
  }

  String _sapisidHash(String sapisid) {
    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final hash = sha1.convert(utf8.encode('$ts $sapisid $_origin')).toString();
    return 'SAPISIDHASH ${ts}_$hash';
  }

  Map<String, dynamic> _buildContext(String clientName, String clientVersion) {
    final vd = visitorData;
    final onBehalf = isAuthenticated ? _session?.dataSyncId : null;
    return {
      'client': {
        'clientName': clientName,
        'clientVersion': clientVersion,
        'hl': _hl,
        'gl': _gl,
        'visitorData': ?vd,
      },
      'user': {
        'lockedSafetyMode': false,
        if (onBehalf != null && onBehalf.isNotEmpty) 'onBehalfOfUser': onBehalf,
      },
    };
  }

  Map<String, dynamic> _requestHeaders() {
    final h = <String, dynamic>{};
    final vd = visitorData;
    if (vd != null) h['X-Goog-Visitor-Id'] = vd;
    final s = _session;
    final sapisid = s?.sapisid;
    if (s != null && sapisid != null) {
      h['Cookie'] = s.cookie;
      h['Authorization'] = _sapisidHash(sapisid);
      h['X-Goog-AuthUser'] = s.authUser;
    }
    return h;
  }

  /// Throws [YTRequestException] on any failure. A 401 on an authenticated
  /// request also fires [onSessionExpired].
  Future<Map<String, dynamic>> postOrThrow(
    String endpoint,
    Map<String, dynamic> body, {
    String? clientName,
    String? clientVersion,
  }) async {
    final path = endpoint.startsWith('/') ? endpoint : '/$endpoint';
    final fullBody = {
      'context': _buildContext(
        clientName ?? 'WEB_REMIX',
        clientVersion ?? _webRemixVersion,
      ),
      ...body,
    };

    final Response r;
    try {
      r = await _dio.post(
        '$path?key=$_apiKey&prettyPrint=false',
        data: jsonEncode(fullBody),
        options: Options(headers: _requestHeaders()),
      );
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == null) {
        throw YTRequestException(YTErrorKind.network, path,
            message: e.type.name);
      }
      final authed = isAuthenticated;
      if (authed && status == 401) {
        onSessionExpired?.call();
        throw YTRequestException(YTErrorKind.unauthorized, path,
            statusCode: status);
      }
      if (status == 400 && !_regionRefused && _deviceRegion != 'US') {
        _regionRefused = true;
        debugPrint('[YTMHttp] region $_deviceRegion refused, using US');
        return postOrThrow(endpoint, body,
            clientName: clientName, clientVersion: clientVersion);
      }
      throw YTRequestException(YTErrorKind.http, path, statusCode: status);
    }

    final data = r.data;
    if (data is! Map) {
      throw YTRequestException(YTErrorKind.parse, path,
          statusCode: r.statusCode, message: 'body is ${data.runtimeType}');
    }
    final map = Map<String, dynamic>.from(data);
    _learnVisitorData(map);
    return map;
  }

  /// Lenient variant of [postOrThrow]: returns `{}` on failure and records
  /// the reason in [lastError].
  Future<Map<String, dynamic>> post(
    String endpoint,
    Map<String, dynamic> body, {
    String? clientName,
    String? clientVersion,
  }) async {
    try {
      final res = await postOrThrow(
        endpoint,
        body,
        clientName: clientName,
        clientVersion: clientVersion,
      );
      lastError = null;
      return res;
    } on YTRequestException catch (e) {
      lastError = e;
      debugPrint('[YTMHttp] $e');
      return {};
    } catch (e) {
      lastError = YTRequestException(YTErrorKind.parse, endpoint,
          message: e.toString());
      debugPrint('[YTMHttp] Unexpected error on $endpoint: $e');
      return {};
    }
  }

  /// Keep the visitor id InnerTube assigns so later signed-out requests are
  /// recognised as the same visitor (needed for consistent recommendations).
  void _learnVisitorData(Map<String, dynamic> data) {
    if (_session?.visitorData != null || _anonVisitorData != null) return;
    final vd = data['responseContext']?['visitorData']?.toString();
    final clean = YTSession.sanitizeVisitorData(vd);
    if (clean != null) _anonVisitorData = clean;
  }

  Future<Map<String, dynamic>> browse(String browseId, {String? params}) async {
    return post('/browse', {
      'browseId': browseId,
      'params': ?params,
    });
  }

  /// Fetch a continuation page (long playlists/albums paginate via
  /// continuation tokens instead of plain browseIds).
  Future<Map<String, dynamic>> browseContinuation(String token) async {
    return post('/browse', {'continuation': token});
  }

  Future<Map<String, dynamic>> search(String query, {String? params}) async {
    return post('/search', {
      'query': query,
      'params': ?params,
    });
  }

  Future<Map<String, dynamic>> next(String videoId, {String? playlistId}) async {
    return post('/next', {
      'videoId': videoId,
      'isAudioOnly': true,
      'playlistId': playlistId ?? 'RDAMVM$videoId',
    });
  }

  /// A visitor id for signed-out requests (stream clients need one). Uses
  /// the session's, or the one learned from earlier responses, or fetches
  /// one with a lightweight browse.
  Future<String?> ensureVisitorData() async {
    final vd = visitorData;
    if (vd != null) return vd;
    if (!_initialized) await initialize();
    await post('/browse', {'browseId': 'FEmusic_home'});
    return visitorData;
  }

  static const _statsHosts = {'s.youtube.com', 'music.youtube.com', 'www.youtube.com'};
  static const _statsPaths = {'/api/stats/playback', '/api/stats/watchtime'};

  /// GET a `videostats*Url` from a player response with the session
  /// identity, adding [params]. Returns true on 2xx.
  Future<bool> pingStats(String baseUrl, Map<String, String> params) async {
    final base = Uri.tryParse(baseUrl);
    if (base == null ||
        base.scheme != 'https' ||
        !_statsHosts.contains(base.host) ||
        !_statsPaths.contains(base.path)) {
      debugPrint('[YTMHttp] refusing stats url host=${base?.host}');
      return false;
    }
    final query = Map<String, String>.from(base.queryParameters)
      ..remove('cpn')
      ..addAll({'ver': '2', 'c': 'WEB_REMIX', ...params});
    final url = base.replace(queryParameters: query);
    try {
      final r = await _dio.getUri(
        url,
        options: Options(
          headers: _requestHeaders(),
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
      );
      final ok = (r.statusCode ?? 0) >= 200 && (r.statusCode ?? 0) < 300;
      if (!ok) debugPrint('[YTMHttp] stats ping HTTP ${r.statusCode}');
      return ok;
    } catch (e) {
      debugPrint('[YTMHttp] stats ping failed: $e');
      return false;
    }
  }

  /// Returns null when the response has no active account (signed out).
  /// Throws [YTRequestException] when the request itself fails.
  Future<YTAccountInfo?> fetchAccountInfo() async {
    final data = await postOrThrow('/account/account_menu', {});
    return parseAccountInfo(data);
  }

  static YTAccountInfo? parseAccountInfo(Map<String, dynamic> data) {
    final header = _findKeyStatic(data, 'activeAccountHeaderRenderer');
    if (header is! Map) return null;
    String? runs(String key) {
      final obj = header[key];
      if (obj is! Map) return null;
      final r = obj['runs'];
      if (r is List && r.isNotEmpty) {
        final t = r.map((e) => e is Map ? (e['text'] ?? '') : '').join();
        return t.isEmpty ? null : t;
      }
      final s = obj['simpleText']?.toString();
      return (s == null || s.isEmpty) ? null : s;
    }

    final name = runs('accountName');
    if (name == null || name.trim().isEmpty) return null;
    final thumbs = header['accountPhoto']?['thumbnails'];
    String? photo;
    if (thumbs is List && thumbs.isNotEmpty) {
      photo = thumbs.last is Map ? thumbs.last['url']?.toString() : null;
    }
    return YTAccountInfo(
      name: name,
      email: runs('email'),
      handle: runs('channelHandle'),
      photoUrl: photo,
    );
  }

  /// Distinguishes a rejected session from a network failure so callers
  /// never discard credentials just because the device is offline.
  Future<SessionCheck> validateSession() async {
    if (!isAuthenticated) return SessionCheck.invalid;
    try {
      final data = await postOrThrow('/account/account_menu', {});
      if (parseAccountInfo(data) != null) return SessionCheck.valid;
      return isLoggedInResponse(data)
          ? SessionCheck.valid
          : SessionCheck.invalid;
    } on YTRequestException catch (e) {
      lastError = e;
      switch (e.kind) {
        case YTErrorKind.unauthorized:
          return SessionCheck.invalid;
        case YTErrorKind.network:
          return SessionCheck.unreachable;
        case YTErrorKind.http:
          // 5xx / 429 are transient. 403 on an authed call means rejected.
          return e.statusCode == 403
              ? SessionCheck.invalid
              : SessionCheck.unreachable;
        case YTErrorKind.parse:
          return SessionCheck.unreachable;
      }
    }
  }

  static bool isLoggedInResponse(Map<String, dynamic> data) {
    final params = data['responseContext']?['serviceTrackingParams'];
    if (params is List) {
      for (final sp in params) {
        final ps = sp is Map ? sp['params'] : null;
        if (ps is List) {
          for (final p in ps) {
            if (p is Map && p['key'] == 'logged_in') {
              return p['value'] == '1';
            }
          }
        }
      }
    }
    return false;
  }

  static dynamic _findKeyStatic(dynamic data, String key) {
    if (data is Map) {
      if (data.containsKey(key)) return data[key];
      for (final v in data.values) {
        final res = _findKeyStatic(v, key);
        if (res != null) return res;
      }
    } else if (data is List) {
      for (final v in data) {
        final res = _findKeyStatic(v, key);
        if (res != null) return res;
      }
    }
    return null;
  }

  void findAllItems(dynamic data, List<Map<String, dynamic>> out) {
    if (data is Map) {
      if (data.containsKey('musicTwoRowItemRenderer')) {
        final p = parseTwoRow(data['musicTwoRowItemRenderer'] as Map);
        if (p != null) out.add(p);
        return;
      }
      if (data.containsKey('musicResponsiveListItemRenderer')) {
        final p = parseListItem(data['musicResponsiveListItemRenderer'] as Map);
        if (p != null) out.add(p);
        return;
      }
      for (final v in data.values) {
        findAllItems(v, out);
      }
    } else if (data is List) {
      for (final v in data) {
        findAllItems(v, out);
      }
    }
  }

  /// Continuation token of a renderer (shelf, grid, section list or a
  /// continuation response), in either InnerTube format:
  ///  - `continuations[0].nextContinuationData.continuation` (classic)
  ///  - a trailing `continuationItemRenderer` item (newer)
  ///
  /// Only looks at [node] itself and its direct `contents`/`items`, so it
  /// never picks up the token of an unrelated nested section (for example
  /// the "suggestions" list under a playlist).
  static String? continuationOf(dynamic node) {
    if (node is! Map) return null;
    final conts = node['continuations'];
    if (conts is List && conts.isNotEmpty) {
      final c = conts.first;
      final t = c is Map
          ? (c['nextContinuationData']?['continuation'] ??
              c['reloadContinuationData']?['continuation'])
          : null;
      if (t != null) return t.toString();
    }
    for (final key in const ['contents', 'items', 'continuationItems']) {
      final list = node[key];
      if (list is List && list.isNotEmpty) {
        final last = list.last;
        final cir = last is Map ? last['continuationItemRenderer'] : null;
        final t = cir?['continuationEndpoint']?['continuationCommand']
            ?['token'];
        if (t != null) return t.toString();
      }
    }
    return null;
  }

  /// The payload of a continuation response, whatever its wrapper:
  /// `continuationContents.<anything>Continuation` or
  /// `onResponseReceivedActions[].appendContinuationItemsAction`.
  static Map? continuationPayload(Map<String, dynamic> response) {
    final cc = response['continuationContents'];
    if (cc is Map && cc.isNotEmpty) {
      final v = cc.values.first;
      if (v is Map) return v;
    }
    final actions = response['onResponseReceivedActions'];
    if (actions is List) {
      for (final a in actions) {
        final append = a is Map
            ? (a['appendContinuationItemsAction'] ??
                a['reloadContinuationItemsCommand'])
            : null;
        if (append is Map) return append;
      }
    }
    return null;
  }

  /// Legacy helper: first continuation token anywhere in [data].
  String? extractContinuation(dynamic data) {
    final payload =
        data is Map<String, dynamic> ? continuationPayload(data) : null;
    if (payload != null) return continuationOf(payload);
    final renderer = _findKey(data, 'continuationItemRenderer');
    final token = renderer?['continuationEndpoint']?['continuationCommand']
        ?['token'];
    if (token != null) return token.toString();
    final next = _findKey(data, 'nextContinuationData');
    return next?['continuation']?.toString();
  }

  dynamic _findKey(dynamic data, String key) => _findKeyStatic(data, key);

  /// Parse a `musicTwoRowItemRenderer` card (carousels, grids, search top
  /// results). Subtitle runs carry the type label, artists, year, track
  /// counts and subscriber counts.
  Map<String, dynamic>? parseTwoRow(Map r) {
    try {
      final titleRuns = _getRuns(r['title']);
      final title = _joinRuns(titleRuns) ?? 'Unknown';
      final nav = r['navigationEndpoint'];

      final videoId = _getVideoId(titleRuns) ??
          nav?['watchEndpoint']?['videoId']?.toString() ??
          _getVideoIdFromOverlay(r);
      final browseEp = _firstBrowseEndpoint(titleRuns) ?? nav?['browseEndpoint'];
      final browseId = browseEp?['browseId']?.toString();
      final pageType = _pageType(browseEp);
      final subtitleRuns = _getRuns(r['subtitle']) ?? const [];
      final meta = _parseInfoRuns(subtitleRuns);
      final watch = nav?['watchEndpoint'] ?? _overlayWatch(r);

      return {
        'title': title,
        'videoId': videoId,
        'browseId': browseId,
        'browseParams': browseEp?['params']?.toString(),
        'pageType': pageType,
        'playlistId': _overlayPlaylistId(r) ??
            nav?['watchPlaylistEndpoint']?['playlistId']?.toString(),
        'videoType': _videoType(watch),
        'artists': meta.artists,
        'album': meta.album,
        'thumbnails': _getThumbnails(r['thumbnailRenderer'] ?? r['thumbnail']),
        'itemType': meta.itemType ?? _typeFromPageType(pageType),
        'year': meta.year,
        'subscribers': meta.subscribers,
        'trackCount': meta.trackCount,
        'durationSeconds': meta.durationSeconds,
        'plays': meta.plays,
        'subtitle': meta.subtitleText,
        'isExplicit': _isExplicit(r),
        'isVideoCard': (r['aspectRatio']?.toString() ?? '').contains('16_9'),
      };
    } catch (e) {
      debugPrint('[YTMHttp] parseTwoRow failed: $e');
      return null;
    }
  }

  Map<String, dynamic>? parseCard(Map r) {
    try {
      final titleRuns = _getRuns(r['title']);
      final title = _joinRuns(titleRuns) ?? 'Unknown';
      final browseEp = _firstBrowseEndpoint(titleRuns);
      var watch = _firstWatchEndpoint(titleRuns);
      final buttons = r['buttons'];
      if (watch == null && buttons is List) {
        for (final b in buttons) {
          final w = b is Map ? (b['buttonRenderer']?['command']?['watchEndpoint']) : null;
          if (w is Map && w['videoId'] != null) {
            watch = w;
            break;
          }
        }
      }
      final pageType = _pageType(browseEp);
      final meta = _parseInfoRuns(_getRuns(r['subtitle']) ?? const []);
      return {
        'title': title,
        'videoId': browseEp == null ? (watch?['videoId']?.toString()) : null,
        'browseId': browseEp?['browseId']?.toString(),
        'pageType': pageType,
        'videoType': _videoType(watch),
        'artists': meta.artists,
        'album': meta.album,
        'thumbnails': _getThumbnails(r['thumbnail']),
        'itemType': meta.itemType ?? _typeFromPageType(pageType),
        'year': meta.year,
        'subscribers': meta.subscribers,
        'durationSeconds': meta.durationSeconds,
        'plays': meta.plays,
        'subtitle': meta.subtitleText,
        'isExplicit': _isExplicit(r),
      };
    } catch (e) {
      debugPrint('[YTMHttp] parseCard failed: $e');
      return null;
    }
  }

  /// Parse a `musicResponsiveListItemRenderer` row. Flex columns hold the
  /// title / artist / album, the fixed column holds the duration, and badges
  /// flag explicit content.
  Map<String, dynamic>? parseListItem(Map r) {
    try {
      final flex = r['flexColumns'] as List? ?? [];
      if (flex.isEmpty) return null;

      final titleObj =
          flex[0]['musicResponsiveListItemFlexColumnRenderer']?['text'];
      final titleRuns = _getRuns(titleObj);
      final title = _joinRuns(titleRuns) ?? 'Unknown';

      final itemData = r['playlistItemData'];
      final videoId = _getVideoId(titleRuns) ??
          itemData?['videoId']?.toString() ??
          _getVideoIdFromOverlay(r);
      final browseEp =
          _firstBrowseEndpoint(titleRuns) ?? r['navigationEndpoint']?['browseEndpoint'];
      final browseId = browseEp?['browseId']?.toString();
      final pageType = _pageType(browseEp);

      // Columns 1.. carry artist / album / plays. Parse them together so
      // each field lands in the right slot whatever the column order.
      final meta = _ItemMeta();
      for (var i = 1; i < flex.length; i++) {
        final runs = _getRuns(
                flex[i]['musicResponsiveListItemFlexColumnRenderer']?['text']) ??
            const [];
        final part = _parseInfoRuns(runs);
        meta.merge(part);
      }

      // Duration lives in the fixed column for song rows ("3:45")
      int? durationSeconds = meta.durationSeconds;
      final fixed = r['fixedColumns'] as List? ?? [];
      if (durationSeconds == null && fixed.isNotEmpty) {
        final fixedText = _joinRuns(_getRuns(
            fixed[0]['musicResponsiveListItemFixedColumnRenderer']?['text']));
        durationSeconds = parseDurationText(fixedText);
      }

      return {
        'title': title,
        'videoId': videoId,
        'browseId': browseId,
        'browseParams': browseEp?['params']?.toString(),
        'pageType': pageType,
        'playlistId': _overlayPlaylistId(r),
        'setVideoId': itemData?['playlistSetVideoId']?.toString(),
        'videoType': _videoType(
            _firstWatchEndpoint(titleRuns) ?? _overlayWatch(r)),
        'artists': meta.artists,
        'album': meta.album,
        'thumbnails': _getThumbnails(r['thumbnail'] ?? r['thumbnails']),
        'itemType': meta.itemType ?? _typeFromPageType(pageType),
        'year': meta.year,
        'subscribers': meta.subscribers,
        'trackCount': meta.trackCount,
        'durationSeconds': durationSeconds,
        'plays': meta.plays,
        'subtitle': meta.subtitleText,
        'isExplicit': _isExplicit(r),
      };
    } catch (e) {
      debugPrint('[YTMHttp] parseListItem failed: $e');
      return null;
    }
  }

  /// Run examples:
  ///  - Song row:     ["Artist", " • ", "Album"]
  ///  - Album card:   ["Album", " • ", "Artist", " • ", "2023"]
  ///  - Artist card:  ["Artist", " • ", "1.2M subscribers"]
  ///  - Playlist card:["Playlist", " • ", "YouTube Music"] / "123 songs"
  _ItemMeta _parseInfoRuns(List runs) {
    final meta = _ItemMeta();
    final textParts = <String>[];

    for (int i = 0; i < runs.length; i++) {
      final run = runs[i];
      if (run is! Map) continue;
      final text = run['text']?.toString() ?? '';
      final trimmed = text.trim();
      if (trimmed.isEmpty || trimmed == '•' || trimmed == '&' || trimmed == ',') {
        continue;
      }

      final browse = run['navigationEndpoint']?['browseEndpoint'];
      final browseId = browse?['browseId']?.toString();
      final pageType = _pageType(browse);

      textParts.add(trimmed);
      final lower = trimmed.toLowerCase();

      // Leading type label ("Song", "Album", "Artist", ...)
      if (browseId == null && i == 0 && _itemTypeLabels.contains(lower)) {
        meta.itemType = trimmed;
        continue;
      }

      // Year ("2023")
      if (browseId == null && RegExp(r'^\d{4}$').hasMatch(trimmed)) {
        meta.year = trimmed;
        continue;
      }

      // Duration ("3:45" / "1:02:33")
      final dur = parseDurationText(trimmed);
      if (dur != null) {
        meta.durationSeconds = dur;
        continue;
      }

      // Subscriber / audience count
      if (lower.contains('subscriber') || lower.contains('monthly audience')) {
        meta.subscribers = trimmed;
        continue;
      }

      // Plays / views ("1.6B plays", "12M views")
      if (browseId == null &&
          RegExp(r'^[\d.,]+[kmb]?\s+(plays?|views?)$').hasMatch(lower)) {
        meta.plays = trimmed;
        continue;
      }

      // Track count ("123 songs" / "12 tracks")
      final countMatch =
          RegExp(r'^([\d,\.kKmM+]+)\s+(songs?|tracks?|episodes?)$').firstMatch(lower);
      if (countMatch != null) {
        meta.trackCount = _parseCompactCount(countMatch.group(1)!);
        continue;
      }

      if (browseId != null) {
        if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
            browseId.startsWith('MPRE')) {
          meta.album ??= {'name': trimmed, 'id': browseId};
        } else if (browseId.startsWith('UC') ||
            browseId.startsWith('FEmusic_library_privately_owned_artist') ||
            pageType == 'MUSIC_PAGE_TYPE_ARTIST' ||
            pageType == 'MUSIC_PAGE_TYPE_USER_CHANNEL') {
          meta.artists.add({'name': trimmed, 'id': browseId});
        } else if (meta.artists.isEmpty && pageType == null) {
          // Endpoint of unknown type: treat as artist if it is the first
          // navigable name in the row.
          meta.artists.add({'name': trimmed, 'id': browseId});
        }
        continue;
      }

      // Plain text without an endpoint. A name with no link (e.g. "Various
      // Artists" or an un-linked featured artist) is still an artist when it
      // is not a known label.
      if (meta.itemType == null && _itemTypeLabels.contains(lower)) {
        meta.itemType = trimmed;
      } else if (!_itemTypeLabels.contains(lower)) {
        meta.unlinkedNames.add(trimmed);
      }
    }

    // Songs whose artists have no channel link still need an artist name.
    if (meta.artists.isEmpty && meta.unlinkedNames.isNotEmpty) {
      meta.artists.add({'name': meta.unlinkedNames.first, 'id': null});
    }

    // Keep the subtitle exactly as YouTube shows it ("A, B & C • 2021").
    final raw = runs
        .map((r) => r is Map ? (r['text']?.toString() ?? '') : '')
        .join('')
        .trim();
    meta.subtitleText = raw.isNotEmpty ? raw : textParts.join(' • ');
    return meta;
  }

  int? _parseCompactCount(String raw) {
    final cleaned = raw.replaceAll(',', '').replaceAll('+', '');
    final m = RegExp(r'^([\d.]+)([kKmM]?)$').firstMatch(cleaned);
    if (m == null) return null;
    final value = double.tryParse(m.group(1)!) ?? 0;
    final suffix = m.group(2)!.toLowerCase();
    final mult = suffix == 'k' ? 1000 : (suffix == 'm' ? 1000000 : 1);
    return (value * mult).round();
  }

  static int? parseDurationText(String? text) {
    if (text == null) return null;
    final t = text.trim();
    if (!RegExp(r'^\d{1,2}(:\d{2}){1,2}$').hasMatch(t)) return null;
    final parts = t.split(':').map(int.parse).toList();
    if (parts.length == 2) return parts[0] * 60 + parts[1];
    return parts[0] * 3600 + parts[1] * 60 + parts[2];
  }

  bool _isExplicit(Map r) {
    for (final key in const ['badges', 'subtitleBadges']) {
      final badges = r[key];
      if (badges is List) {
        for (final b in badges) {
          final renderer = b is Map ? b['musicInlineBadgeRenderer'] : null;
          final icon = renderer?['icon']?['iconType']?.toString();
          if (icon == 'MUSIC_EXPLICIT_BADGE') return true;
          final label = renderer?['accessibilityData']?['accessibilityData']
                  ?['label']
              ?.toString()
              .toLowerCase();
          if (label != null && label.contains('explicit')) return true;
        }
      }
    }
    return false;
  }

  String? _joinRuns(List? runs) {
    if (runs == null || runs.isEmpty) return null;
    final joined = runs.map((r) => r['text']?.toString() ?? '').join('');
    return joined.isEmpty ? null : joined;
  }

  List? _getRuns(dynamic obj) {
    if (obj is Map) return obj['runs'] as List?;
    return null;
  }

  Map? _firstBrowseEndpoint(List? runs) {
    if (runs == null) return null;
    for (final r in runs) {
      final be = r is Map ? (r['navigationEndpoint']?['browseEndpoint']) : null;
      if (be is Map) return be;
    }
    return null;
  }

  Map? _firstWatchEndpoint(List? runs) {
    if (runs == null) return null;
    for (final r in runs) {
      final we = r is Map ? (r['navigationEndpoint']?['watchEndpoint']) : null;
      if (we is Map) return we;
    }
    return null;
  }

  static String? _pageType(dynamic browseEndpoint) =>
      browseEndpoint?['browseEndpointContextSupportedConfigs']
              ?['browseEndpointContextMusicConfig']?['pageType']
          ?.toString();

  static String? _typeFromPageType(String? pageType) => switch (pageType) {
        'MUSIC_PAGE_TYPE_ALBUM' => 'Album',
        'MUSIC_PAGE_TYPE_ARTIST' || 'MUSIC_PAGE_TYPE_USER_CHANNEL' => 'Artist',
        'MUSIC_PAGE_TYPE_PLAYLIST' => 'Playlist',
        'MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE' => 'Podcast',
        _ => null,
      };

  static String? _videoType(dynamic watchEndpoint) =>
      watchEndpoint?['watchEndpointMusicSupportedConfigs']
              ?['watchEndpointMusicConfig']?['musicVideoType']
          ?.toString();

  String? _getVideoId(List? runs) =>
      _firstWatchEndpoint(runs)?['videoId']?.toString();

  Map? _overlayEndpoint(Map r) {
    final ep = r['overlay']?['musicItemThumbnailOverlayRenderer']?['content']
        ?['musicPlayButtonRenderer']?['playNavigationEndpoint'];
    return ep is Map ? ep : null;
  }

  Map? _overlayWatch(Map r) {
    final w = _overlayEndpoint(r)?['watchEndpoint'];
    return w is Map ? w : null;
  }

  String? _getVideoIdFromOverlay(Map r) =>
      _overlayWatch(r)?['videoId']?.toString();

  String? _overlayPlaylistId(Map r) {
    final ep = _overlayEndpoint(r);
    return (ep?['watchPlaylistEndpoint']?['playlistId'] ??
            ep?['watchEndpoint']?['playlistId'])
        ?.toString();
  }

  List? _getThumbnails(dynamic obj) {
    if (obj is Map) {
      return obj['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] ??
          obj['thumbnails'] ??
          obj['thumbnail']?['thumbnails'];
    }
    return null;
  }

  void dispose() {
    _dio.close();
    _instance = null;
  }
}

class _ItemMeta {
  List<Map<String, dynamic>> artists = [];
  Map<String, dynamic>? album;
  String? itemType;
  String? year;
  String? subscribers;
  String? plays;
  int? trackCount;
  int? durationSeconds;
  String? subtitleText;
  List<String> unlinkedNames = [];

  /// Fold another column's metadata into this one (list rows spread their
  /// metadata over several flex columns).
  void merge(_ItemMeta o) {
    for (final a in o.artists) {
      final dup = artists.any((b) =>
          (a['id'] != null && b['id'] == a['id']) ||
          (a['id'] == null && b['name'] == a['name']));
      if (!dup) artists.add(a);
    }
    // An un-linked fallback artist from a later column must not displace a
    // real linked one found earlier.
    if (artists.length > 1) {
      artists.removeWhere((a) => a['id'] == null && artists.any((b) => b['id'] != null));
    }
    album ??= o.album;
    itemType ??= o.itemType;
    year ??= o.year;
    subscribers ??= o.subscribers;
    plays ??= o.plays;
    trackCount ??= o.trackCount;
    durationSeconds ??= o.durationSeconds;
    final parts = [
      if (subtitleText != null && subtitleText!.isNotEmpty) subtitleText!,
      if (o.subtitleText != null && o.subtitleText!.isNotEmpty) o.subtitleText!,
    ];
    subtitleText = parts.join(' • ');
  }
}
