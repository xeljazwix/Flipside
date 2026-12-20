import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'audio_addon.dart';
import 'flac_header.dart';
import 'jiosaavn_parser.dart';
import 'stream_service.dart';

class _CachedAddonStream {
  final StreamResult result;
  final DateTime expiresAt;
  _CachedAddonStream(this.result, this.expiresAt);
}

class AlbumLosslessAvailability {
  final bool available;
  final bool hiRes;
  final String? sourceName;

  const AlbumLosslessAvailability({
    required this.available,
    this.hiRes = false,
    this.sourceName,
  });

  static const none = AlbumLosslessAvailability(available: false);

  String get label => hiRes ? 'Hi-Res Lossless' : 'Lossless';
}

/// Client for user-configured HTTP audio add-ons (`manifest.json`, `/search`,
/// `/stream/{id}`).
///
/// Flipside ships no built-in add-on URLs. Each manifest URL is added by the
/// user in Settings, and stream URLs are probed with a 42-byte Range request
/// so real FLAC bit depth and sample rate are measured from the file header.
class AudioAddonService {
  static final AudioAddonService instance = AudioAddonService._();
  AudioAddonService._();

  static const _cacheTtl = Duration(minutes: 25);
  static const _userAgent = 'Flipside-AudioAddon/1.0';

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 12),
    validateStatus: (_) => true,
  ));

  final Dio _probeDio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 4),
    receiveTimeout: const Duration(seconds: 6),
    validateStatus: (_) => true,
  ));

  final Map<String, _CachedAddonStream> _cache = {};
  final Map<String, Future<StreamResult?>> _inFlight = {};
  final Set<String> _failedUrls = {};
  final Map<String, AlbumLosslessAvailability> _availabilityCache = {};
  final Map<String, Future<AlbumLosslessAvailability>> _availabilityInFlight = {};

  void markFailed(String url) {
    if (url.isEmpty) return;
    _failedUrls.add(url);
    _cache.removeWhere((_, v) => v.result.url == url);
  }

  void clearCache() {
    _cache.clear();
    _failedUrls.clear();
  }

  /// Fetches and parses an add-on's `manifest.json` from [rawUrl].
  /// Throws a [FormatException] with a plain error message on failure.
  Future<AudioAddon> fetchManifest(String rawUrl) async {
    final urls = AudioAddonParser.normalizeUrls(rawUrl);
    if (urls == null) {
      throw const FormatException('Enter a valid http:// or https:// manifest URL');
    }
    try {
      final res = await _dio.get<dynamic>(
        urls.manifestUrl,
        options: Options(
          headers: const {
            'User-Agent': _userAgent,
            'Accept': 'application/json',
          },
          responseType: ResponseType.plain,
        ),
      );
      final code = res.statusCode ?? 0;
      if (code < 200 || code >= 300 || res.data == null) {
        throw FormatException('Server returned HTTP $code');
      }
      final decoded = jsonDecode(res.data.toString());
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Manifest did not return a JSON object');
      }
      return AudioAddonParser.parseManifest(
        decoded,
        manifestUrl: urls.manifestUrl,
        baseUrl: urls.baseUrl,
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException("Couldn't reach this manifest URL");
    }
  }

  /// Lightweight check for whether an album has a matching lossless source on
  /// any enabled HTTP audio add-on (search match only, no audio bytes fetched).
  Future<AlbumLosslessAvailability> checkLosslessAvailability({
    required String albumKey,
    required String trackTitle,
    String? artist,
    List<String> artists = const [],
    Duration? duration,
    required List<AudioAddon> addons,
    required List<String> sourceOrder,
    bool explicit = true,
  }) async {
    final active = _orderedLosslessAddons(addons, sourceOrder);
    if (active.isEmpty) return AlbumLosslessAvailability.none;
    final cleanTitle = JioSaavnMatcher.cleanQueryTitle(trackTitle);
    if (cleanTitle.isEmpty) return AlbumLosslessAvailability.none;

    final sig = [
      albumKey,
      for (final a in active) '${a.id}:${a.selectedQuality ?? ''}',
    ].join('|');
    final cached = _availabilityCache[sig];
    if (cached != null) return cached;

    return _availabilityInFlight[sig] ??= () async {
      try {
        final cleanArtist = JioSaavnMatcher.cleanQueryArtist(artist ?? '');
        final wantedArtists = <String>[
          for (final a in artists)
            if (a.trim().isNotEmpty) a.trim(),
          if (artists.isEmpty && cleanArtist.isNotEmpty) cleanArtist,
        ];
        final query = cleanArtist.isNotEmpty ? '$cleanTitle $cleanArtist' : cleanTitle;
        for (final addon in active) {
          final candidates = await _search(addon, query);
          final best = AudioAddonParser.pickBest(
            candidates,
            wantedTitle: cleanTitle,
            wantedArtists: wantedArtists,
            wantedDuration: duration,
            explicit: explicit,
          );
          if (best != null) {
            final res = AlbumLosslessAvailability(
              available: true,
              hiRes: _advertisesHiRes(addon),
              sourceName: addon.name,
            );
            _availabilityCache[sig] = res;
            return res;
          }
        }
        _availabilityCache[sig] = AlbumLosslessAvailability.none;
        return AlbumLosslessAvailability.none;
      } catch (_) {
        return AlbumLosslessAvailability.none;
      } finally {
        _availabilityInFlight.remove(sig);
      }
    }();
  }

  static List<AudioAddon> _orderedLosslessAddons(
    List<AudioAddon> addons,
    List<String> sourceOrder,
  ) {
    final byId = {for (final a in addons) a.sourceId: a};
    final order = AudioAddonParser.normalizeOrder(sourceOrder, addons);
    final out = <AudioAddon>[];
    for (final id in order) {
      final a = byId[id];
      if (a == null || !a.enabled) continue;
      if (_advertisesLossyOnly(a)) continue;
      out.add(a);
    }
    return out;
  }

  static bool _advertisesLossyOnly(AudioAddon addon) {
    final q = '${addon.selectedQuality ?? ''} ${addon.selectedQualityLabel}'.toLowerCase();
    if (q.trim().isEmpty || q.contains('default')) return false;
    if (q.contains('flac') ||
        q.contains('lossless') ||
        q.contains('hi-res') ||
        q.contains('hires') ||
        q.contains('hi_res') ||
        q.contains('24') ||
        q.contains('16') ||
        q.contains('alac') ||
        q.contains('wav')) {
      return false;
    }
    return q.contains('mp3') ||
        q.contains('aac') ||
        q.contains('ogg') ||
        q.contains('opus') ||
        q.contains('128') ||
        q.contains('192') ||
        q.contains('256') ||
        q.contains('320');
  }

  static bool _advertisesHiRes(AudioAddon addon) {
    final q = '${addon.selectedQuality ?? ''} ${addon.selectedQualityLabel}'.toLowerCase();
    return q.contains('hi-res') ||
        q.contains('hires') ||
        q.contains('hi_res') ||
        q.contains('24-bit') ||
        q.contains('24bit') ||
        q.contains('192') ||
        q.contains('96');
  }

  /// Resolves a playable stream for the requested track from [addon], or null
  /// when the add-on has no confident match or no live stream.
  Future<StreamResult?> resolveStream({
    required AudioAddon addon,
    required String videoId,
    required String title,
    String? artist,
    List<String> artists = const [],
    Duration? duration,
    bool explicit = true,
  }) async {
    if (!addon.enabled) return null;
    final cleanTitle = JioSaavnMatcher.cleanQueryTitle(title);
    if (cleanTitle.isEmpty) return null;

    final cleanArtist = JioSaavnMatcher.cleanQueryArtist(artist ?? '');
    final wantedArtists = <String>[
      for (final a in artists)
        if (a.trim().isNotEmpty) a.trim(),
      if (artists.isEmpty && cleanArtist.isNotEmpty) cleanArtist,
    ];

    final key = '${addon.id}|$videoId|${addon.selectedQuality ?? ''}|${explicit ? 'e' : 'c'}';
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
          addon: addon,
          cleanTitle: cleanTitle,
          cleanArtist: cleanArtist,
          wantedArtists: wantedArtists,
          duration: duration,
          explicit: explicit,
        );
        if (result != null) {
          _cache[key] = _CachedAddonStream(result, DateTime.now().add(_cacheTtl));
        }
        return result;
      } finally {
        _inFlight.remove(key);
      }
    }();
  }

  Future<StreamResult?> _resolveUncached({
    required AudioAddon addon,
    required String cleanTitle,
    required String cleanArtist,
    required List<String> wantedArtists,
    required Duration? duration,
    required bool explicit,
  }) async {
    final primaryQuery = cleanArtist.isNotEmpty ? '$cleanTitle $cleanArtist' : cleanTitle;
    var candidates = await _search(addon, primaryQuery);
    var match = AudioAddonParser.pickBest(
      candidates,
      wantedTitle: cleanTitle,
      wantedArtists: wantedArtists,
      wantedDuration: duration,
      explicit: explicit,
    );

    if (match == null && cleanArtist.isNotEmpty) {
      candidates = await _search(addon, cleanTitle);
      match = AudioAddonParser.pickBest(
        candidates,
        wantedTitle: cleanTitle,
        wantedArtists: wantedArtists,
        wantedDuration: duration,
        explicit: explicit,
      );
    }
    if (match == null) return null;

    final encodedId = Uri.encodeComponent(match.id);
    final streamEndpoint = Uri.parse('${addon.baseUrl}/stream/$encodedId')
        .replace(queryParameters: addon.queryParams.isEmpty ? null : addon.queryParams);

    final res = await _dio.get<List<int>>(
      streamEndpoint.toString(),
      options: Options(
        headers: const {
          'User-Agent': _userAgent,
          'Accept': 'application/json, audio/*',
          'Range': 'bytes=0-41',
        },
        responseType: ResponseType.bytes,
        followRedirects: true,
      ),
    );

    final code = res.statusCode ?? 0;
    if (code < 200 || code >= 300 || res.data == null) return null;

    final ct = (res.headers.value('content-type') ?? '').toLowerCase();
    final bytes = res.data!;

    // Case 1: `/stream/{id}` returns JSON with the media URL and optional metadata.
    if (ct.contains('json') || (bytes.isNotEmpty && bytes.first == 0x7B)) {
      final decoded = _tryDecodeJson(bytes);
      final payload = AudioAddonParser.parseStreamResponse(decoded);
      if (payload == null || _failedUrls.contains(payload.url)) return null;

      final probe = await _probeMedia(payload.url, payload.headers);
      if (probe == null) {
        markFailed(payload.url);
        return null;
      }

      final flac = probe.flac;
      final mime = _resolveMime(
        payloadMime: payload.mimeType,
        payloadFormat: payload.format ?? match.format,
        probeMime: probe.contentType,
        isFlac: flac != null,
      );
      final bitDepth = flac?.bitDepth ?? payload.bitDepth;
      final sampleRate = flac?.sampleRate ?? payload.sampleRate;
      final bitrate = payload.bitrate ?? (flac != null ? _estimateFlacBitrate(flac) : 0);

      debugPrint(
        '[AudioAddon:${addon.name}] matched "${match.title}" '
        '(${bitDepth ?? '?'}b/${sampleRate ?? '?'}Hz $mime)',
      );
      return StreamResult(
        url: payload.url,
        mimeType: mime,
        bitrate: bitrate,
        itag: 0,
        duration: flac?.duration ?? payload.duration ?? match.duration ?? duration,
        headers: payload.headers,
        source: addon.sourceId,
        sourceName: addon.name,
        bitDepth: bitDepth,
        sampleRate: sampleRate,
      );
    }

    // Case 2: `/stream/{id}` streams audio bytes directly (e.g. HTTP 206).
    if (ct.contains('text/html') || ct.contains('text/plain') || ct.contains('xml')) {
      return null;
    }
    final directUrl = res.realUri.toString();
    if (_failedUrls.contains(directUrl)) return null;
    final flac = FlacHeader.parse(bytes);
    final mime = _resolveMime(
      payloadMime: null,
      payloadFormat: match.format,
      probeMime: ct,
      isFlac: flac != null,
    );
    return StreamResult(
      url: directUrl,
      mimeType: mime,
      bitrate: flac != null ? _estimateFlacBitrate(flac) : 0,
      itag: 0,
      duration: flac?.duration ?? match.duration ?? duration,
      headers: const {'User-Agent': _userAgent},
      source: addon.sourceId,
      sourceName: addon.name,
      bitDepth: flac?.bitDepth,
      sampleRate: flac?.sampleRate,
    );
  }

  Future<List<AddonTrackCandidate>> _search(AudioAddon addon, String query) async {
    try {
      final params = <String, String>{
        ...addon.queryParams,
        'q': query,
      };
      final uri = Uri.parse('${addon.baseUrl}/search').replace(queryParameters: params);
      final res = await _dio.get<dynamic>(
        uri.toString(),
        options: Options(
          headers: const {
            'User-Agent': _userAgent,
            'Accept': 'application/json',
          },
          responseType: ResponseType.plain,
        ),
      );
      if (res.statusCode != 200 || res.data == null) return const [];
      return AudioAddonParser.parseSearchResults(jsonDecode(res.data.toString()));
    } catch (e) {
      debugPrint('[AudioAddon:${addon.name}] search failed: $e');
      return const [];
    }
  }

  Future<({String contentType, FlacHeader? flac})?> _probeMedia(
    String url,
    Map<String, String> headers,
  ) async {
    try {
      final res = await _probeDio.get<List<int>>(
        url,
        options: Options(
          headers: {
            'User-Agent': _userAgent,
            ...headers,
            'Range': 'bytes=0-41',
          },
          responseType: ResponseType.bytes,
        ),
      );
      final code = res.statusCode ?? 0;
      if (code < 200 || code >= 400) return null;
      final ct = (res.headers.value('content-type') ?? '').toLowerCase();
      if (ct.contains('text/html') ||
          ct.contains('application/json') ||
          ct.contains('text/plain') ||
          ct.contains('application/xml')) {
        return null;
      }
      final flac = FlacHeader.parse(res.data ?? const []);
      return (contentType: ct, flac: flac);
    } catch (_) {
      return null;
    }
  }

  Object? _tryDecodeJson(List<int> bytes) {
    try {
      return jsonDecode(utf8.decode(bytes, allowMalformed: true));
    } catch (_) {
      return null;
    }
  }

  String _resolveMime({
    required String? payloadMime,
    required String? payloadFormat,
    required String probeMime,
    required bool isFlac,
  }) {
    if (isFlac) return 'audio/flac';
    if (payloadMime != null && payloadMime.startsWith('audio/')) return payloadMime;
    final fmt = (payloadFormat ?? '').toLowerCase();
    if (fmt.contains('atmos') || fmt.contains('eac3_joc') || fmt.contains('eac3-joc')) {
      return 'audio/eac3-joc';
    }
    if (fmt.contains('ac4') || fmt.contains('ac-4')) return 'audio/ac4';
    if (fmt.contains('eac3') || fmt.contains('ec-3') || fmt.contains('dd+')) return 'audio/eac3';
    if (fmt.contains('ac3') || fmt.contains('ac-3')) return 'audio/ac3';
    if (fmt.contains('flac')) return 'audio/flac';
    if (fmt.contains('mp3') || fmt.contains('mpeg')) return 'audio/mpeg';
    if (fmt.contains('opus') || fmt.contains('webm')) return 'audio/webm';
    if (fmt.contains('aac') || fmt.contains('m4a') || fmt.contains('mp4')) return 'audio/mp4';
    if (probeMime.startsWith('audio/')) return probeMime.split(';').first.trim();
    return 'audio/flac';
  }

  /// Typical FLAC compression is ~65% of uncompressed PCM; used only when the
  /// server did not provide a bitrate.
  int _estimateFlacBitrate(FlacHeader h) => (h.pcmBitrate * 0.65).round();
}
