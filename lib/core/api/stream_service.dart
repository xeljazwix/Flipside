import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../auth/auth_service.dart';
import '../support/platform.dart';
import 'audio_addon.dart';
import 'audio_addon_service.dart';
import 'download_service.dart';
import 'jiosaavn_service.dart';
import 'music_cache.dart';
import 'stream_extractor.dart';
import 'ytmusic_http_client.dart';

/// An InnerTube client identity for direct (cipher-free) audio URLs.
class _DirectClient {
  final String name;
  final String version;
  final String id;
  final String userAgent;
  final Map<String, String> extra;

  const _DirectClient({
    required this.name,
    required this.version,
    required this.id,
    required this.userAgent,
    this.extra = const {},
  });
}

/// Stream extraction service. [StreamService.extractStream] tries, in order, an
/// offline or cached file, JioSaavn (320 kbps only), the signed-out VISIONOS
/// player clients, `youtube_explode_dart`, and finally the custom [StreamExtractor],
/// which sends the session cookies. That last one is needed for `LOGIN_REQUIRED`
/// tracks (age, premium or bot gated): anonymous clients cannot get their
/// manifests.
///
/// Every [StreamResult] carries the HTTP headers the player must send with
/// the media request (User-Agent, Referer, Cookie, ...). Without them,
/// googlevideo.com answers with 403.
class StreamService {
  static final StreamService instance = StreamService._();
  StreamService._();

  YoutubeExplode? _yt;

  YoutubeExplode get _client {
    _yt ??= YoutubeExplode();
    return _yt!;
  }

  /// Client rotation for anonymous extraction. iOS and Android VR are the
  /// most reliable identities for audio; the others are progressively more
  /// restrictive fallbacks.
  // `final`, not `const`: `YoutubeApiClient.ios` is not a compile-time
  // constant in youtube_explode_dart 2.5.x.
  static final List<List<YoutubeApiClient>> _clientSets = [
    [YoutubeApiClient.ios, YoutubeApiClient.androidVr],
    [YoutubeApiClient.androidVr],
    [YoutubeApiClient.ios],
    [YoutubeApiClient.android],
    [YoutubeApiClient.mweb],
    [YoutubeApiClient.tv],
  ];

  /// [AudioQuality.lossless] walks the user's audio source priority list
  /// (enabled HTTP audio add-ons, JioSaavn, YouTube Music). [AudioQuality.max]
  /// tries JioSaavn's 320 kbps first (when [jiosaavnEnabled]); every other
  /// quality plays from YouTube. [explicit] picks the explicit or clean
  /// version on external sources.
  Future<StreamResult?> extractStream(
    String videoId, {
    AudioQuality quality = AudioQuality.best,
    String? title,
    String? artist,
    List<String> artists = const [],
    Duration? duration,
    bool explicit = true,
    bool jiosaavnEnabled = true,
    List<AudioAddon> audioAddons = const [],
    List<String> sourceOrder = const [],
    Set<String> skipSources = const {},
  }) async {
    // Offline download takes priority unless it already failed to play.
    if (!skipSources.contains('offline')) {
      final offline = await DownloadService.instance.getOfflineStream(videoId);
      if (offline != null) {
        debugPrint('[StreamService] Playing offline file for $videoId');
        return offline;
      }
    }

    // A copy cached from an earlier play unless it already failed to play.
    if (!skipSources.contains('cache')) {
      final cached = await MusicCache.instance.lookup(videoId);
      if (cached != null) {
        debugPrint('[StreamService] Playing cached copy of $videoId');
        return cached;
      }
    }

    final prioritized = await _extractByPriority(
      videoId,
      quality: quality,
      title: title,
      artist: artist,
      artists: artists,
      duration: duration,
      explicit: explicit,
      jiosaavnEnabled: jiosaavnEnabled,
      audioAddons: audioAddons,
      sourceOrder: sourceOrder,
      skipSources: skipSources,
      directOnly: false,
    );
    if (prioritized != null) return prioritized;

    debugPrint('[StreamService] All extraction strategies failed for $videoId');
    return null;
  }

  /// Resolves every available audio source that has this track (offline file,
  /// enabled HTTP audio add-ons, JioSaavn, YouTube Music) in priority order
  /// so the listener can switch sources for the current playing session
  /// without changing default settings.
  Future<List<StreamResult>> findAvailableSources(
    String videoId, {
    AudioQuality youtubeQuality = AudioQuality.best,
    String? title,
    String? artist,
    List<String> artists = const [],
    Duration? duration,
    bool explicit = true,
    List<AudioAddon> audioAddons = const [],
    List<String> sourceOrder = const [],
  }) async {
    final addonBySource = {for (final a in audioAddons) a.sourceId: a};
    final order = AudioAddonParser.normalizeOrder(sourceOrder, audioAddons);
    final tasks = <Future<StreamResult?>>[];

    // Check offline download first if present.
    tasks.add(
      DownloadService.instance
          .getOfflineStream(videoId)
          .catchError((_) => null),
    );

    for (final sourceId in order) {
      if (sourceId == AudioAddonParser.kSourceYouTube) {
        tasks.add(
          _extractYouTube(videoId, youtubeQuality)
              .timeout(const Duration(seconds: 10), onTimeout: () => null)
              .catchError((_) => null),
        );
      } else if (sourceId == AudioAddonParser.kSourceJioSaavn) {
        if (title == null || title.trim().isEmpty) continue;
        tasks.add(
          _jioSaavn(
            videoId,
            AudioQuality.max,
            title,
            artist,
            artists,
            duration,
            explicit: explicit,
            enabled: true,
          )
              .timeout(const Duration(seconds: 8), onTimeout: () => null)
              .catchError((_) => null),
        );
      } else {
        final addon = addonBySource[sourceId];
        if (addon == null || !addon.enabled) continue;
        if (title == null || title.trim().isEmpty) continue;
        tasks.add(
          AudioAddonService.instance
              .resolveStream(
                addon: addon,
                videoId: videoId,
                title: title,
                artist: artist,
                artists: artists,
                duration: duration,
                explicit: explicit,
              )
              .timeout(const Duration(seconds: 10), onTimeout: () => null)
              .catchError((_) => null),
        );
      }
    }

    final results = await Future.wait(tasks);
    final seen = <String>{};
    final out = <StreamResult>[];
    for (final r in results) {
      if (r == null) continue;
      final key = '${r.source}|${r.isLocalFile}';
      if (seen.add(key)) out.add(r);
    }
    return out;
  }

  /// Builds the exact ordered list of source IDs to try for a track.
  ///
  /// Pass 1 walks the user's priority order for sources matching [quality].
  /// Pass 2 appends every remaining enabled source in the same priority order
  /// so playback falls through 1st -> 2nd -> 3rd and never fails until all
  /// enabled sources have no playable audio.
  static List<String> buildSourcePlan({
    required AudioQuality quality,
    required List<String> sourceOrder,
    required List<AudioAddon> audioAddons,
    required bool jiosaavnEnabled,
    Set<String> skipSources = const {},
    bool forDownload = false,
  }) {
    final addonBySource = {for (final a in audioAddons) a.sourceId: a};
    final order = AudioAddonParser.normalizeOrder(sourceOrder, audioAddons);
    final eligible = <String>[];
    for (final sourceId in order) {
      if (skipSources.contains(sourceId)) continue;
      if (sourceId == AudioAddonParser.kSourceYouTube) {
        eligible.add(sourceId);
      } else if (sourceId == AudioAddonParser.kSourceJioSaavn) {
        if (jiosaavnEnabled) eligible.add(sourceId);
      } else {
        final addon = addonBySource[sourceId];
        if (addon == null || !addon.enabled) continue;
        if (forDownload && !addon.allowDownloads) continue;
        eligible.add(sourceId);
      }
    }

    bool matchesPreferredTier(String sourceId) {
      if (quality == AudioQuality.lossless) return true;
      if (quality == AudioQuality.max) {
        return sourceId == AudioAddonParser.kSourceJioSaavn ||
            sourceId == AudioAddonParser.kSourceYouTube;
      }
      return sourceId == AudioAddonParser.kSourceYouTube;
    }

    final plan = <String>[];
    for (final id in eligible) {
      if (matchesPreferredTier(id)) plan.add(id);
    }
    for (final id in eligible) {
      if (!matchesPreferredTier(id)) plan.add(id);
    }
    return plan;
  }

  /// Extracts a YouTube `visitorData` token from a `/sw.js_data` payload.
  static String? extractVisitorDataFromSwJs(String raw) {
    var body = raw.trimLeft();
    if (body.startsWith(")]}'")) {
      body = body.substring(4).trimLeft();
    }
    if (body.isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      String? scan(Object? node) {
        if (node is String && node.startsWith('Cg') && node.length > 15) {
          return node;
        }
        if (node is List) {
          for (final item in node) {
            final found = scan(item);
            if (found != null) return found;
          }
        }
        return null;
      }
      return scan(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<StreamResult?> _extractByPriority(
    String videoId, {
    required AudioQuality quality,
    required String? title,
    required String? artist,
    required List<String> artists,
    required Duration? duration,
    required bool explicit,
    required bool jiosaavnEnabled,
    required List<AudioAddon> audioAddons,
    required List<String> sourceOrder,
    required Set<String> skipSources,
    required bool directOnly,
    bool forDownload = false,
  }) async {
    final addonBySource = {for (final a in audioAddons) a.sourceId: a};
    final plan = buildSourcePlan(
      quality: quality,
      sourceOrder: sourceOrder,
      audioAddons: audioAddons,
      jiosaavnEnabled: jiosaavnEnabled,
      skipSources: skipSources,
      forDownload: forDownload,
    );

    for (final sourceId in plan) {
      if (sourceId == AudioAddonParser.kSourceYouTube) {
        final yt = directOnly
            ? await _extractDirectYouTube(videoId, quality)
            : await _extractYouTube(videoId, quality);
        if (yt != null) return yt;
      } else if (sourceId == AudioAddonParser.kSourceJioSaavn) {
        final saavn = await _jioSaavn(
          videoId,
          quality,
          title,
          artist,
          artists,
          duration,
          explicit: explicit,
          enabled: jiosaavnEnabled,
          ignoreQualityGate: true,
        );
        if (saavn != null) return saavn;
      } else {
        final addon = addonBySource[sourceId];
        if (addon == null || !addon.enabled) continue;
        if (forDownload && !addon.allowDownloads) continue;
        if (title == null || title.trim().isEmpty) continue;
        final r = await AudioAddonService.instance.resolveStream(
          addon: addon,
          videoId: videoId,
          title: title,
          artist: artist,
          artists: artists,
          duration: duration,
          explicit: explicit,
        );
        if (r != null) return r;
      }
    }
    return null;
  }

  Future<StreamResult?> _extractDirectYouTube(
    String videoId,
    AudioQuality quality,
  ) async {
    final firstVd = await _getFreshAnonVisitorData();
    for (final client in _visionClients) {
      final r = await _extractDirect(
        videoId,
        client,
        quality,
        visitorData: firstVd,
        host: 'https://music.youtube.com',
      );
      if (r != null) return r;
    }

    // Signed-out player clients reject stale or expired visitor IDs with
    // UNPLAYABLE / LOGIN_REQUIRED; refresh once and retry across both hosts.
    final freshVd = await _getFreshAnonVisitorData(forceRefresh: true);
    if (freshVd != null && freshVd != firstVd) {
      for (final host in const ['https://music.youtube.com', 'https://www.youtube.com']) {
        for (final client in _visionClients) {
          final r = await _extractDirect(
            videoId,
            client,
            quality,
            visitorData: freshVd,
            host: host,
          );
          if (r != null) return r;
        }
      }
    }
    return null;
  }

  Future<StreamResult?> _extractYouTube(
    String videoId,
    AudioQuality quality,
  ) async {
    // visionOS player clients return cipher-free direct audio URLs that accept
    // open-ended HTTP requests from ExoPlayer when paired with a fresh
    // anonymous visitorData.
    final direct = await _extractDirectYouTube(videoId, quality);
    if (direct != null) return direct;

    // youtube_explode anonymous multi-client attempt (each candidate is probed
    // so 403-only URLs are rejected before reaching ExoPlayer).
    final exploded = await _extractWithExplode(videoId, quality);
    if (exploded != null) return exploded;

    // Authenticated InnerTube fallback (handles LOGIN_REQUIRED / age-gated tracks).
    debugPrint('[StreamService] direct + explode failed — trying InnerTube extractor');
    final cookies = await _getSessionCookies();
    final vd = await _getFreshAnonVisitorData();
    final extracted = await StreamExtractor.extractStream(
      videoId,
      authToken: cookies,
      visitorData: vd,
      quality: quality,
    );
    if (extracted != null) return extracted;
    return null;
  }

  Future<StreamResult?> _jioSaavn(
    String videoId,
    AudioQuality quality,
    String? title,
    String? artist,
    List<String> artists,
    Duration? duration, {
    required bool explicit,
    required bool enabled,
    bool ignoreQualityGate = false,
  }) async {
    if (!enabled) return null;
    if (!ignoreQualityGate &&
        quality != AudioQuality.max &&
        quality != AudioQuality.lossless) {
      return null;
    }
    if (title == null || title.trim().isEmpty) return null;
    return JioSaavnService.instance.resolveStream(
      videoId: videoId,
      title: title,
      artist: artist,
      artists: artists,
      duration: duration,
      explicit: explicit,
    );
  }

  /// YouTube audio itags per quality setting, most preferred first:
  ///  - low:      139 AAC-HE ~48 kbps
  ///  - medium:   250 Opus ~70 kbps
  ///  - high:     140 AAC-LC ~128 kbps
  ///  - best:     251 Opus ~150 kbps (YouTube's best audio)
  ///  - max:      as best, when JioSaavn has no 320 kbps copy
  ///  - lossless: as best, when no lossless or 320 kbps source matches
  static const Map<AudioQuality, List<int>> _preferredItags = {
    AudioQuality.low: [139, 249, 250],
    AudioQuality.medium: [250, 249, 140],
    AudioQuality.high: [140, 251, 250],
    AudioQuality.best: [251, 140, 250],
    AudioQuality.max: [251, 140, 250],
    AudioQuality.lossless: [251, 140, 250],
  };

  /// The iPhone's player has no Opus or WebM: AAC only, 141 (256 kbps, for
  /// Premium accounts) before 140 where quality counts.
  static const Map<AudioQuality, List<int>> _appleItags = {
    AudioQuality.low: [139, 140],
    AudioQuality.medium: [140, 139],
    AudioQuality.high: [141, 140],
    AudioQuality.best: [141, 140],
    AudioQuality.max: [141, 140],
    AudioQuality.lossless: [141, 140],
  };

  /// Whether this device can decode [mimeType].
  static bool canPlay(String mimeType) {
    if (!onIPhone) return true;
    final m = mimeType.toLowerCase();
    return !(m.contains('webm') || m.contains('opus') || m.contains('vorbis') || m.contains('ogg'));
  }

  static Map pickAudioFormat(List<Map> formats, AudioQuality quality) {
    for (final itag in (onIPhone ? _appleItags : _preferredItags)[quality]!) {
      for (final f in formats) {
        if ((f['itag'] as num?)?.toInt() == itag) return f;
      }
    }
    final sorted = [...formats]..sort((a, b) =>
        ((a['bitrate'] as num?) ?? 0).compareTo((b['bitrate'] as num?) ?? 0));
    return switch (quality) {
      AudioQuality.low => sorted.first,
      AudioQuality.medium => sorted[sorted.length ~/ 2],
      AudioQuality.high ||
      AudioQuality.best ||
      AudioQuality.max ||
      AudioQuality.lossless =>
        sorted.last,
    };
  }

  Future<StreamResult?> extractDirect(
    String videoId, {
    AudioQuality quality = AudioQuality.best,
    String? title,
    String? artist,
    List<String> artists = const [],
    Duration? duration,
    bool explicit = true,
    bool jiosaavnEnabled = true,
    List<AudioAddon> audioAddons = const [],
    List<String> sourceOrder = const [],
    bool forDownload = false,
    Set<String> skipSources = const {},
  }) =>
      _extractByPriority(
        videoId,
        quality: quality,
        title: title,
        artist: artist,
        artists: artists,
        duration: duration,
        explicit: explicit,
        jiosaavnEnabled: jiosaavnEnabled,
        audioAddons: audioAddons,
        sourceOrder: sourceOrder,
        skipSources: skipSources,
        directOnly: true,
        forDownload: forDownload,
      );

  static const _visionClients = <_DirectClient>[
    _DirectClient(
      name: 'VISIONOS',
      version: '0.1',
      id: '101',
      userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 14_6) '
          'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15',
      extra: {
        'osName': 'VISION_OS',
        'osVersion': '1.3',
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice14,1',
        'platform': 'MOBILE',
      },
    ),
    _DirectClient(
      name: 'VISIONOS',
      version: '1.02',
      id: '101',
      userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) '
          'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
      extra: {
        'osName': 'visionOS',
        'osVersion': '26.5.23O471',
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice17,1',
      },
    ),
  ];

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 15),
    validateStatus: (_) => true,
  ));

  final Dio _probeDio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 5),
    receiveTimeout: const Duration(seconds: 6),
    validateStatus: (_) => true,
  ));

  static const _anonVisitorTtl = Duration(minutes: 20);
  String? _anonVisitorData;
  DateTime? _anonVisitorAt;
  Future<String?>? _anonVisitorInFlight;

  /// Fetches a fresh signed-out `visitorData` independent of any saved login
  /// session. Signed-out player clients reject stale or cookie-bound session
  /// visitor IDs with `UNPLAYABLE` / `LOGIN_REQUIRED`.
  Future<String?> _getFreshAnonVisitorData({bool forceRefresh = false}) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _anonVisitorData != null &&
        _anonVisitorAt != null &&
        now.difference(_anonVisitorAt!) < _anonVisitorTtl) {
      return _anonVisitorData;
    }
    if (!forceRefresh && _anonVisitorInFlight != null) {
      return _anonVisitorInFlight;
    }
    final fut = _fetchFreshAnonVisitorData();
    _anonVisitorInFlight = fut;
    try {
      final vd = await fut;
      if (vd != null && vd.isNotEmpty) {
        _anonVisitorData = vd;
        _anonVisitorAt = DateTime.now();
        return vd;
      }
    } finally {
      if (identical(_anonVisitorInFlight, fut)) _anonVisitorInFlight = null;
    }
    return YTMHttpClient.instance.ensureVisitorData();
  }

  Future<String?> _fetchFreshAnonVisitorData() async {
    try {
      final r = await _dio.post(
        'https://music.youtube.com/youtubei/v1/browse?prettyPrint=false',
        data: jsonEncode(const {
          'context': {
            'client': {
              'clientName': 'WEB_REMIX',
              'clientVersion': '1.20260707.12.00',
              'hl': 'en',
              'gl': 'US',
            },
          },
          'browseId': 'FEmusic_home',
        }),
        options: Options(headers: const {
          'Content-Type': 'application/json',
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) '
              'Gecko/20100101 Firefox/140.0',
          'Origin': 'https://music.youtube.com',
          'X-YouTube-Client-Name': '67',
          'X-YouTube-Client-Version': '1.20260707.12.00',
        }),
      );
      final data = r.data is String ? jsonDecode(r.data as String) : r.data;
      if (data is Map) {
        final vd = data['responseContext']?['visitorData']?.toString().trim();
        if (vd != null && vd.isNotEmpty) return vd;
      }
    } catch (e) {
      debugPrint('[StreamService] anonymous visitorData browse failed: $e');
    }

    try {
      final r = await _dio.get<String>(
        'https://music.youtube.com/sw.js_data',
        options: Options(
          responseType: ResponseType.plain,
          headers: const {
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
                'AppleWebKit/537.36 (KHTML, like Gecko) '
                'Chrome/131.0.0.0 Safari/537.36',
          },
        ),
      );
      if (r.statusCode == 200 && r.data != null) {
        final vd = extractVisitorDataFromSwJs(r.data!);
        if (vd != null && vd.isNotEmpty) return vd;
      }
    } catch (e) {
      debugPrint('[StreamService] sw.js_data visitorData fetch failed: $e');
    }

    return null;
  }

  /// Verifies that ExoPlayer can open [url] with an open-ended HTTP range
  /// request (`Range: bytes=0-`) without hitting HTTP 403 or an HTML error.
  Future<bool> probeStreamPlayable(
    String url,
    Map<String, String> headers,
  ) async {
    final cancel = CancelToken();
    try {
      final res = await _probeDio.get<ResponseBody>(
        url,
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          headers: {
            ...headers,
            'Range': 'bytes=0-',
          },
        ),
      );
      final code = res.statusCode ?? 0;
      final ct = (res.headers.value('content-type') ?? '').toLowerCase();
      final body = res.data;
      if (body != null) {
        final sub = body.stream.listen((_) {}, onError: (_) {});
        await sub.cancel();
      }
      if (code != 200 && code != 206) return false;
      if (ct.contains('text/html') ||
          ct.contains('application/json') ||
          ct.contains('text/plain') ||
          ct.contains('application/xml')) {
        return false;
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      if (!cancel.isCancelled) cancel.cancel();
    }
  }

  /// Ask the player endpoint on [host] as [c] (signed out, with [visitorData])
  /// and pick an audio format that has a playable direct URL.
  Future<StreamResult?> _extractDirect(
    String videoId,
    _DirectClient c,
    AudioQuality quality, {
    String? visitorData,
    String host = 'https://music.youtube.com',
  }) async {
    try {
      final body = {
        'context': {
          'client': {
            'clientName': c.name,
            'clientVersion': c.version,
            ...c.extra,
            'hl': 'en',
            'gl': 'US',
            'visitorData': ?visitorData,
          },
        },
        'videoId': videoId,
        'contentCheckOk': true,
        'racyCheckOk': true,
      };
      final r = await _dio.post(
        '$host/youtubei/v1/player?prettyPrint=false',
        data: jsonEncode(body),
        options: Options(headers: {
          'Content-Type': 'application/json',
          'User-Agent': c.userAgent,
          'Origin': host,
          'X-YouTube-Client-Name': c.id,
          'X-YouTube-Client-Version': c.version,
          'X-Goog-Visitor-Id': ?visitorData,
        }),
      );
      if (r.statusCode != 200) {
        debugPrint('[StreamService] ${c.name} ${c.version}: HTTP ${r.statusCode}');
        return null;
      }
      final data = r.data is String ? jsonDecode(r.data as String) : r.data;
      if (data is! Map) return null;
      final status = data['playabilityStatus']?['status']?.toString();
      if (status != 'OK') {
        debugPrint('[StreamService] ${c.name} ${c.version}: $status');
        return null;
      }
      final formats = (data['streamingData']?['adaptiveFormats'] as List? ?? [])
          .whereType<Map>()
          .where((f) =>
              (f['mimeType']?.toString() ?? '').startsWith('audio/') &&
              canPlay(f['mimeType'].toString()) &&
              (f['url']?.toString().isNotEmpty ?? false))
          .toList();
      if (formats.isEmpty) return null;

      final pick = pickAudioFormat(formats, quality);
      final url = pick['url'].toString();
      final headers = {
        'User-Agent': c.userAgent,
        'Origin': host,
        'Referer': '$host/',
      };
      if (!await probeStreamPlayable(url, headers)) {
        debugPrint('[StreamService] ${c.name} ${c.version}: stream rejected open range');
        return null;
      }
      final secs = int.tryParse(
          data['videoDetails']?['lengthSeconds']?.toString() ?? '');
      debugPrint('[StreamService] stream via ${c.name} ${c.version} — '
          'itag:${pick['itag']}, ${((pick['bitrate'] as num?) ?? 0) ~/ 1000}kbps');
      return StreamResult(
        url: url,
        mimeType: pick['mimeType'].toString(),
        bitrate: (pick['bitrate'] as num?)?.toInt() ?? 0,
        itag: (pick['itag'] as num?)?.toInt() ?? 0,
        duration: exactDuration(pick) ?? (secs != null ? Duration(seconds: secs) : null),
        loudnessDb: ((data['playerConfig']?['audioConfig']?['loudnessDb'] ??
                pick['loudnessDb']) as num?)
            ?.toDouble(),
        headers: headers,
      );
    } catch (e) {
      debugPrint('[StreamService] ${c.name} ${c.version} failed: $e');
      return null;
    }
  }

  /// A format's own length in milliseconds; `lengthSeconds` is rounded.
  static Duration? exactDuration(Map format) {
    final ms = int.tryParse(format['approxDurationMs']?.toString() ?? '');
    return ms == null || ms <= 0 ? null : Duration(milliseconds: ms);
  }

  Future<StreamResult?> _extractWithExplode(
    String videoId,
    AudioQuality quality,
  ) async {
    for (final clients in _clientSets) {
      try {
        final manifest = await _client.videos.streams.getManifest(
          videoId,
          ytClients: clients,
        );

        final audioStreams = manifest.audioOnly
            .sortByBitrate()
            .where((s) => canPlay(s.codec.toString()))
            .toList();
        if (audioStreams.isEmpty) continue;

        final selected = _selectQuality(audioStreams, quality);
        const headers = {
          // googlevideo rejects requests that present a non-client UA on
          // some identities; a generic browser UA is the most permissive.
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
              'AppleWebKit/537.36 (KHTML, like Gecko) '
              'Chrome/128.0.0.0 Safari/537.36',
          'Referer': 'https://music.youtube.com/',
          'Origin': 'https://music.youtube.com',
          'Accept': '*/*',
          'Connection': 'keep-alive',
        };
        final url = selected.url.toString();
        if (!await probeStreamPlayable(url, headers)) {
          debugPrint('[StreamService] explode stream failed reachability check');
          continue;
        }

        final names = clients
            .map((c) => c.payload['context']?['client']?['clientName'])
            .join('+');
        debugPrint(
          '[StreamService] stream via $names — itag:${selected.tag}, '
          '${selected.bitrate.kiloBitsPerSecond.round()}kbps',
        );

        return StreamResult(
          url: url,
          mimeType: selected.codec.toString(),
          bitrate: selected.bitrate.bitsPerSecond.round(),
          itag: selected.tag,
          headers: headers,
        );
      } catch (e) {
        debugPrint('[StreamService] explode client set failed: $e');
        continue;
      }
    }
    return null;
  }

  AudioOnlyStreamInfo _selectQuality(
    List<AudioOnlyStreamInfo> sorted,
    AudioQuality quality,
  ) {
    switch (quality) {
      case AudioQuality.low:
        return sorted.first; // lowest bitrate
      case AudioQuality.medium:
        return sorted[sorted.length ~/ 2];
      case AudioQuality.high:
        return sorted.length > 1 ? sorted[sorted.length - 2] : sorted.last;
      case AudioQuality.best:
      case AudioQuality.max:
      case AudioQuality.lossless:
        return sorted.last; // highest bitrate
    }
  }

  Future<String?> _getSessionCookies() async {
    try {
      final session = await AuthService.loadSession();
      return (session != null && session.hasAuthCookie) ? session.cookie : null;
    } catch (_) {
      return null;
    }
  }

  Future<StreamResult?> extractStreamWithQuality(
    String videoId, {
    AudioQuality quality = AudioQuality.best,
  }) =>
      extractStream(videoId, quality: quality);

  Stream<List<int>>? getDownloadStream(AudioOnlyStreamInfo streamInfo) {
    try {
      return _client.videos.streams.get(streamInfo);
    } catch (e) {
      debugPrint('[StreamService] Download stream error: $e');
      return null;
    }
  }

  Future<StreamManifest?> getManifest(String videoId) async {
    for (final clients in _clientSets) {
      try {
        return await _client.videos.streams.getManifest(
          videoId,
          ytClients: clients,
        );
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  void dispose() {
    _yt?.close();
    _yt = null;
  }
}

/// Streaming and download quality. [max] is JioSaavn's 320 kbps AAC;
/// [lossless] tries user-configured HTTP audio add-ons in priority order
/// before falling back. New values go at the end: the Wi-Fi and download
/// settings are saved by index.
enum AudioQuality { low, medium, high, best, max, lossless }

/// Result of a stream extraction.
class StreamResult {
  final String url;
  final String mimeType;
  final int bitrate;
  final int itag;
  final Duration? duration;

  /// Headers the player must attach to media requests for this URL.
  final Map<String, String> headers;

  final bool isLocalFile;

  /// A copy from the music cache (still a stream play for history).
  final bool isCached;

  /// Track loudness relative to YouTube's reference level (positive =
  /// louder), for volume normalization. Null when unknown.
  final double? loudnessDb;

  /// Provider identifier (`'youtube'`, `'jiosaavn'`, `'addon:<id>'`, `'offline'`).
  final String source;

  /// Display name of the source when it comes from a user-added add-on.
  final String? sourceName;

  /// Measured or advertised PCM bit depth for lossless streams (e.g. 16 or 24).
  final int? bitDepth;

  /// Measured or advertised sample rate in Hz (e.g. 44100, 48000, 96000).
  final int? sampleRate;

  const StreamResult({
    required this.url,
    required this.mimeType,
    required this.bitrate,
    required this.itag,
    this.duration,
    this.headers = const {},
    this.isLocalFile = false,
    this.isCached = false,
    this.loudnessDb,
    this.source = 'youtube',
    this.sourceName,
    this.bitDepth,
    this.sampleRate,
  });

  int get kbps => bitrate > 0 ? (bitrate / 1000).round() : 0;

  bool get isLossless {
    final m = mimeType.toLowerCase();
    return m.contains('flac') || m.contains('alac') || m.contains('wav') || m.contains('pcm');
  }

  bool get isDolbyAtmos {
    final m = mimeType.toLowerCase();
    return m.contains('eac3-joc') || m.contains('ec-3-joc') || m.contains('atmos');
  }

  bool get isDolby {
    final m = mimeType.toLowerCase();
    return isDolbyAtmos ||
        m.contains('eac3') ||
        m.contains('ec-3') ||
        m.contains('ac3') ||
        m.contains('ac-3') ||
        m.contains('ac4') ||
        m.contains('ac-4') ||
        m.contains('truehd');
  }

  bool get isHiRes =>
      isLossless && ((bitDepth ?? 0) >= 24 || (sampleRate ?? 0) > 48000);

  bool get isHighBitrate => isLossless || isDolby || kbps >= 256;

  bool get isAddon => source.startsWith('addon:');

  String get codecLabel {
    final m = mimeType.toLowerCase();
    if (isDolbyAtmos) return 'ATMOS';
    if (m.contains('truehd')) return 'TRUEHD';
    if (m.contains('ac4') || m.contains('ac-4')) return 'AC-4';
    if (m.contains('eac3') || m.contains('ec-3')) return 'DD+';
    if (m.contains('ac3') || m.contains('ac-3')) return 'DD';
    if (m.contains('flac')) return 'FLAC';
    if (m.contains('alac')) return 'ALAC';
    if (m.contains('wav') || m.contains('pcm')) return 'WAV';
    if (m.contains('opus') || m.contains('webm') || itag == 249 || itag == 250 || itag == 251) {
      return 'OPUS';
    }
    if (m.contains('mp4') || m.contains('aac') || m.contains('mp4a') || itag == 139 || itag == 140 || itag == 141) {
      return 'AAC';
    }
    if (m.contains('mpeg') || m.contains('mp3')) return 'MP3';
    return '';
  }

  /// Formatted sample resolution when known, e.g. `24-bit / 96 kHz` or `16-bit / 44.1 kHz`.
  String? get resolutionLabel {
    final sr = sampleRate;
    final bd = bitDepth;
    if (sr == null && bd == null) return null;
    final khz = sr == null
        ? null
        : (sr % 1000 == 0 ? '${sr ~/ 1000} kHz' : '${(sr / 1000).toStringAsFixed(1)} kHz');
    if (bd != null && khz != null) return '$bd-bit / $khz';
    if (bd != null) return '$bd-bit';
    return khz;
  }

  String get qualityLabel {
    final c = codecLabel;
    if (isDolbyAtmos) return 'Dolby Atmos';
    if (isDolby) return 'Dolby $c';
    if (isLossless) {
      final res = resolutionLabel;
      if (res != null && c.isNotEmpty) return '$res $c';
      if (c.isNotEmpty) return 'Lossless $c';
      return 'Lossless';
    }
    final k = kbps;
    if (k > 0 && c.isNotEmpty) return '$k kbps $c';
    if (k > 0) return '$k kbps';
    return c;
  }

  String get sourceLabel {
    if (sourceName != null && sourceName!.trim().isNotEmpty) {
      return sourceName!.trim();
    }
    return switch (source) {
      'jiosaavn' => 'JioSaavn',
      'youtube' => 'YouTube Music',
      'offline' => 'Offline download',
      'cache' => 'Cached stream',
      _ => source.startsWith('addon:') ? source.substring(6) : source,
    };
  }
}
