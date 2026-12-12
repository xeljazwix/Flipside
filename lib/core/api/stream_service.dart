import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../auth/auth_service.dart';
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

  /// [AudioQuality.max] tries JioSaavn's 320 kbps first (when
  /// [jiosaavnEnabled]); every other quality, and a song JioSaavn does not
  /// have, plays from YouTube. [explicit] picks the explicit or the clean
  /// version on JioSaavn.
  Future<StreamResult?> extractStream(
    String videoId, {
    AudioQuality quality = AudioQuality.best,
    String? title,
    String? artist,
    List<String> artists = const [],
    Duration? duration,
    bool explicit = true,
    bool jiosaavnEnabled = true,
  }) async {
    // Offline download takes priority
    final offline = await DownloadService.instance.getOfflineStream(videoId);
    if (offline != null) {
      debugPrint('[StreamService] Playing offline file for $videoId');
      return offline;
    }

    // A copy cached from an earlier play.
    final cached = await MusicCache.instance.lookup(videoId);
    if (cached != null) {
      debugPrint('[StreamService] Playing cached copy of $videoId');
      return cached;
    }

    // JioSaavn at 320 kbps, then YouTube.
    final saavn = await _jioSaavn(videoId, quality, title, artist, artists, duration,
        explicit: explicit, enabled: jiosaavnEnabled);
    if (saavn != null) return saavn;
    final yt = await _extractYouTube(videoId, quality);
    if (yt != null) return yt;

    debugPrint('[StreamService] All extraction strategies failed for $videoId');
    return null;
  }

  Future<StreamResult?> _extractYouTube(
    String videoId,
    AudioQuality quality,
  ) async {
    // visionOS player client: direct audio URLs, no cipher or PO token,
    // ~1s. The fastest working client (needs visitorData).
    for (final client in _visionClients) {
      final direct = await _extractDirect(videoId, client, quality);
      if (direct != null) return direct;
    }

    // youtube_explode anonymous multi-client attempt
    final exploded = await _extractWithExplode(videoId, quality);
    if (exploded != null) return exploded;

    // Authenticated InnerTube fallback (handles LOGIN_REQUIRED tracks)
    debugPrint('[StreamService] explode failed — trying InnerTube extractor');
    final cookies = await _getSessionCookies();
    final extracted = await StreamExtractor.extractStream(
      videoId,
      authToken: cookies,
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
  }) async {
    if (!enabled || quality != AudioQuality.max) return null;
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
  ///  - low:    139 AAC-HE ~48 kbps
  ///  - medium: 250 Opus ~70 kbps
  ///  - high:   140 AAC-LC ~128 kbps
  ///  - best:   251 Opus ~150 kbps (YouTube's best audio)
  ///  - max:    as best, when JioSaavn has no 320 kbps copy
  static const Map<AudioQuality, List<int>> _preferredItags = {
    AudioQuality.low: [139, 249, 250],
    AudioQuality.medium: [250, 249, 140],
    AudioQuality.high: [140, 251, 250],
    AudioQuality.best: [251, 140, 250],
    AudioQuality.max: [251, 140, 250],
  };

  static Map pickAudioFormat(List<Map> formats, AudioQuality quality) {
    for (final itag in _preferredItags[quality]!) {
      for (final f in formats) {
        if ((f['itag'] as num?)?.toInt() == itag) return f;
      }
    }
    final sorted = [...formats]..sort((a, b) =>
        ((a['bitrate'] as num?) ?? 0).compareTo((b['bitrate'] as num?) ?? 0));
    return switch (quality) {
      AudioQuality.low => sorted.first,
      AudioQuality.medium => sorted[sorted.length ~/ 2],
      AudioQuality.high || AudioQuality.best || AudioQuality.max => sorted.last,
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
  }) async {
    final saavn = await _jioSaavn(videoId, quality, title, artist, artists, duration,
        explicit: explicit, enabled: jiosaavnEnabled);
    if (saavn != null) return saavn;
    for (final client in _visionClients) {
      final r = await _extractDirect(videoId, client, quality);
      if (r != null) return r;
    }
    return null;
  }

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

  /// Ask the music player endpoint as [c] (signed out, with visitorData)
  /// and pick an audio format that has a direct URL.
  Future<StreamResult?> _extractDirect(
    String videoId,
    _DirectClient c,
    AudioQuality quality,
  ) async {
    try {
      final visitorData = await YTMHttpClient.instance.ensureVisitorData();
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
        'https://music.youtube.com/youtubei/v1/player?prettyPrint=false',
        data: jsonEncode(body),
        options: Options(headers: {
          'Content-Type': 'application/json',
          'User-Agent': c.userAgent,
          'Origin': 'https://music.youtube.com',
          'X-YouTube-Client-Name': c.id,
          'X-YouTube-Client-Version': c.version,
          'X-Goog-Visitor-Id': ?visitorData,
        }),
      );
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
              (f['url']?.toString().isNotEmpty ?? false))
          .toList();
      if (formats.isEmpty) return null;

      final pick = pickAudioFormat(formats, quality);
      final secs = int.tryParse(
          data['videoDetails']?['lengthSeconds']?.toString() ?? '');
      debugPrint('[StreamService] stream via ${c.name} ${c.version} — '
          'itag:${pick['itag']}, ${((pick['bitrate'] as num?) ?? 0) ~/ 1000}kbps');
      return StreamResult(
        url: pick['url'].toString(),
        mimeType: pick['mimeType'].toString(),
        bitrate: (pick['bitrate'] as num?)?.toInt() ?? 0,
        itag: (pick['itag'] as num?)?.toInt() ?? 0,
        duration: secs != null ? Duration(seconds: secs) : null,
        loudnessDb: ((data['playerConfig']?['audioConfig']?['loudnessDb'] ??
                pick['loudnessDb']) as num?)
            ?.toDouble(),
        headers: {
          'User-Agent': c.userAgent,
          'Origin': 'https://music.youtube.com',
          'Referer': 'https://music.youtube.com/',
        },
      );
    } catch (e) {
      debugPrint('[StreamService] ${c.name} ${c.version} failed: $e');
      return null;
    }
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

        final audioStreams = manifest.audioOnly.sortByBitrate().toList();
        if (audioStreams.isEmpty) continue;

        final selected = _selectQuality(audioStreams, quality);

        final names = clients
            .map((c) => c.payload['context']?['client']?['clientName'])
            .join('+');
        debugPrint(
          '[StreamService] stream via $names — itag:${selected.tag}, '
          '${selected.bitrate.kiloBitsPerSecond.round()}kbps',
        );

        return StreamResult(
          url: selected.url.toString(),
          mimeType: selected.codec.toString(),
          bitrate: selected.bitrate.bitsPerSecond.round(),
          itag: selected.tag,
          headers: const {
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
          },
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

/// Streaming and download quality. [max] is JioSaavn's 320 kbps AAC; the
/// others are YouTube formats. New values go at the end: the Wi-Fi and
/// download settings are saved by index.
enum AudioQuality { low, medium, high, best, max }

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

  /// Provider identifier (`'youtube'`, `'jiosaavn'`, `'offline'`).
  final String source;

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
  });

  int get kbps => bitrate > 0 ? (bitrate / 1000).round() : 0;

  bool get isHighBitrate => kbps >= 256;

  String get codecLabel {
    final m = mimeType.toLowerCase();
    if (m.contains('flac')) return 'FLAC';
    if (m.contains('opus') || m.contains('webm') || itag == 249 || itag == 250 || itag == 251) {
      return 'OPUS';
    }
    if (m.contains('mp4') || m.contains('aac') || m.contains('mp4a') || itag == 139 || itag == 140 || itag == 141) {
      return 'AAC';
    }
    if (m.contains('mpeg') || m.contains('mp3')) return 'MP3';
    return '';
  }

  String get qualityLabel {
    final k = kbps;
    final c = codecLabel;
    if (k > 0 && c.isNotEmpty) return '$k kbps $c';
    if (k > 0) return '$k kbps';
    return c;
  }

  String get sourceLabel => switch (source) {
        'jiosaavn' => 'JioSaavn',
        'youtube' => 'YouTube Music',
        'offline' => 'Offline download',
        'cache' => 'Cached stream',
        _ => source,
      };
}
