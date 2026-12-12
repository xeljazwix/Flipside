import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'des_ecb.dart';
import 'jiosaavn_parser.dart';
import 'stream_service.dart';

class _CachedSaavnStream {
  final StreamResult result;
  final DateTime expiresAt;
  _CachedSaavnStream(this.result, this.expiresAt);
}

/// Resolves direct 320 kbps AAC streams from JioSaavn's public catalog API.
///
/// Matches by sanitized title, artist list, and duration, decrypts the CDN URL
/// locally with [DesEcb], and runs a 1-byte range probe before returning.
class JioSaavnService {
  static final JioSaavnService instance = JioSaavnService._();
  JioSaavnService._();

  static const _endpoint = 'https://www.jiosaavn.com/api.php';
  static const _desKey = '38346591';
  static const _cacheTtl = Duration(hours: 4);
  static const _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';

  static const Map<String, String> _apiHeaders = {
    'User-Agent': _userAgent,
    'Accept': 'application/json',
    'Accept-Language': 'en-IN,en;q=0.9',
    'X-Forwarded-For': '49.36.0.1',
    'X-Real-IP': '49.36.0.1',
    'Cookie': 'explicit_content=1',
  };

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 4),
    receiveTimeout: const Duration(seconds: 4),
    validateStatus: (_) => true,
  ));

  final Dio _probeDio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 2),
    receiveTimeout: const Duration(seconds: 2),
    validateStatus: (_) => true,
  ));

  final Map<String, _CachedSaavnStream> _cache = {};
  final Map<String, Future<StreamResult?>> _inFlight = {};
  final Set<String> _failedUrls = {};

  void markFailed(String url) {
    if (url.isEmpty) return;
    _failedUrls.add(url);
    _cache.removeWhere((_, v) => v.result.url == url);
  }

  void clearCache() {
    _cache.clear();
    _failedUrls.clear();
  }

  /// Resolves a verified 320 kbps AAC stream for the requested track, or null
  /// when no confident match or live CDN stream is available.
  Future<StreamResult?> resolveStream({
    required String videoId,
    required String title,
    String? artist,
    List<String> artists = const [],
    Duration? duration,
    bool explicit = true,
    int targetKbps = 320,
  }) async {
    final cleanTitle = JioSaavnMatcher.cleanQueryTitle(title);
    if (cleanTitle.isEmpty) return null;

    final cleanArtist = JioSaavnMatcher.cleanQueryArtist(artist ?? '');
    final wantedArtists = <String>[
      for (final a in artists)
        if (a.trim().isNotEmpty) a.trim(),
      if (artists.isEmpty && cleanArtist.isNotEmpty) cleanArtist,
    ];

    final key = '${_cacheKey(videoId, cleanTitle, cleanArtist, targetKbps)}:${explicit ? 'e' : 'c'}';
    final now = DateTime.now();
    final cached = _cache[key];
    if (cached != null) {
      if (cached.expiresAt.isAfter(now) && !_failedUrls.contains(cached.result.url)) {
        return cached.result;
      }
      _cache.remove(key);
    }

    return _inFlight[key] ??= () async {
      try {
        final result = await _resolveUncached(
          cleanTitle: cleanTitle,
          cleanArtist: cleanArtist,
          wantedArtists: wantedArtists,
          duration: duration,
          explicit: explicit,
          targetKbps: targetKbps,
        );
        if (result != null) {
          _cache[key] = _CachedSaavnStream(result, DateTime.now().add(_cacheTtl));
        }
        return result;
      } finally {
        _inFlight.remove(key);
      }
    }();
  }

  Future<StreamResult?> _resolveUncached({
    required String cleanTitle,
    required String cleanArtist,
    required List<String> wantedArtists,
    required Duration? duration,
    required bool explicit,
    required int targetKbps,
  }) async {
    final primaryQuery =
        cleanArtist.isNotEmpty ? '$cleanTitle $cleanArtist' : cleanTitle;
    var candidates = await _search(primaryQuery);
    var match = JioSaavnMatcher.pickBest(
      candidates,
      wantedTitle: cleanTitle,
      wantedArtists: wantedArtists,
      wantedDuration: duration,
      explicit: explicit,
    );

    if (match == null && cleanArtist.isNotEmpty) {
      candidates = await _search(cleanTitle);
      match = JioSaavnMatcher.pickBest(
        candidates,
        wantedTitle: cleanTitle,
        wantedArtists: wantedArtists,
        wantedDuration: duration,
        explicit: explicit,
      );
    }

    if (match == null) return null;

    final decrypted = DesEcb.decryptBase64(match.encryptedMediaUrl, _desKey);
    if (decrypted == null) return null;

    final effectiveKbps = match.has320kbps ? targetKbps : 160;
    final streamUrl = JioSaavnParser.rewriteBitrateUrl(decrypted, kbps: effectiveKbps);
    if (streamUrl == null || _failedUrls.contains(streamUrl)) return null;

    if (!await _isLive(streamUrl)) {
      markFailed(streamUrl);
      return null;
    }

    final mimeType = streamUrl.endsWith('.aac') ? 'audio/aac' : 'audio/mp4';
    debugPrint(
      '[JioSaavn] matched "${match.title}" by ${match.artistDisplay} (${effectiveKbps}kbps)',
    );
    return StreamResult(
      url: streamUrl,
      mimeType: mimeType,
      bitrate: effectiveKbps * 1000,
      itag: 0,
      duration: match.duration ?? duration,
      source: 'jiosaavn',
    );
  }

  Future<List<JioSaavnCandidate>> _search(String query) async {
    try {
      final res = await _dio.get<dynamic>(
        _endpoint,
        queryParameters: {
          '__call': 'search.getResults',
          '_format': 'json',
          '_marker': '0',
          'api_version': '4',
          'ctx': 'android',
          'q': query,
          'p': '1',
          'n': '10',
        },
        options: Options(
          headers: _apiHeaders,
          responseType: ResponseType.plain,
        ),
      );
      if (res.statusCode != 200 || res.data == null) return const [];
      final decoded = jsonDecode(res.data.toString());
      if (decoded is! Map<String, dynamic>) return const [];
      return JioSaavnParser.parseSearchResults(decoded);
    } catch (e) {
      debugPrint('[JioSaavn] search failed: $e');
      return const [];
    }
  }

  Future<bool> _isLive(String url) async {
    try {
      final res = await _probeDio.get<List<int>>(
        url,
        options: Options(
          headers: const {'User-Agent': _userAgent, 'Range': 'bytes=0-0'},
          responseType: ResponseType.bytes,
        ),
      );
      final code = res.statusCode ?? 0;
      if (code < 200 || code >= 400) return false;
      final ct = (res.headers.value('content-type') ?? '').toLowerCase();
      if (ct.contains('text/html') ||
          ct.contains('application/json') ||
          ct.contains('text/plain') ||
          ct.contains('application/xml')) {
        return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  String _cacheKey(String videoId, String title, String artist, int kbps) {
    final idPart = videoId.isNotEmpty
        ? videoId
        : '${artist.toLowerCase()}|${title.toLowerCase()}';
    return '$idPart:$kbps';
  }
}
