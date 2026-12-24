import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'stream_service.dart' show AudioQuality, StreamResult, StreamService;

/// Multi-client InnerTube extractor used as a fallback when direct signed-out
/// clients fail (for example on age-restricted or account-gated tracks).
class StreamExtractor {
  static final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 12),
    validateStatus: (_) => true,
    headers: {
      'Content-Type': 'application/json',
    },
  ));

  static const String _apiKey = 'AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8';
  static const String _origin = 'https://music.youtube.com';
  static const int _sigTimestamp = 20241;

  static Map<String, dynamic> _buildWebRemixContext(String? visitorData) => {
    'client': {
      'clientName': 'WEB_REMIX',
      'clientVersion': '1.20260707.12.00',
      'hl': 'en',
      'gl': 'US',
      'visitorData': ?visitorData,
    },
  };

  static Map<String, dynamic> _buildWebContext(String? visitorData) => {
    'client': {
      'clientName': 'WEB',
      'clientVersion': '2.20250101.01.00',
      'hl': 'en',
      'gl': 'US',
      'visitorData': ?visitorData,
    },
  };

  static Map<String, dynamic> _buildAndroidMusicContext(String? visitorData) => {
    'client': {
      'clientName': 'ANDROID_MUSIC',
      'clientVersion': '8.10.52',
      'androidSdkVersion': 34,
      'hl': 'en',
      'gl': 'US',
      'visitorData': ?visitorData,
    },
  };

  static Map<String, dynamic> _buildAndroidVrContext(String? visitorData) => {
    'client': {
      'clientName': 'ANDROID_VR',
      'clientVersion': '1.65.10',
      'deviceMake': 'Oculus',
      'deviceModel': 'Quest 3',
      'androidSdkVersion': 32,
      'osName': 'Android',
      'osVersion': '12L',
      'hl': 'en',
      'gl': 'US',
      'visitorData': ?visitorData,
    },
  };

  static Map<String, dynamic> _buildWebEmbeddedContext(String? visitorData) => {
    'client': {
      'clientName': 'WEB_EMBEDDED_PLAYER',
      'clientVersion': '1.20250101.01.00',
      'hl': 'en',
      'gl': 'US',
      'visitorData': ?visitorData,
    },
    'thirdParty': {
      'embedUrl': 'https://www.youtube.com/embed/',
    },
  };

  static Map<String, dynamic> _buildIosContext(String? visitorData) => {
    'client': {
      'clientName': 'IOS',
      'clientVersion': '21.03.1',
      'deviceMake': 'Apple',
      'deviceModel': 'iPhone16,2',
      'osName': 'iPhone',
      'osVersion': '18.3.2.22D82',
      'hl': 'en',
      'gl': 'US',
      'visitorData': ?visitorData,
    },
  };

  static String? _generateSapisidHash(String cookies, String origin) {
    final match = RegExp(
      r'(?:^|;\s*)(?:SAPISID|__Secure-3PAPISID|__Secure-1PAPISID)=([^;\s]+)',
    ).firstMatch(cookies);
    if (match == null) return null;
    final sapisid = match.group(1)!;
    final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final data = '$timestamp $sapisid $origin';
    final hash = sha1.convert(utf8.encode(data)).toString();
    return 'SAPISIDHASH ${timestamp}_$hash';
  }

  static Future<StreamResult?> extractStream(
    String videoId, {
    String? authToken,
    String? visitorData,
    AudioQuality quality = AudioQuality.best,
  }) async {
    final bool hasAuth = authToken != null && authToken.isNotEmpty;

    final clients = [
      {
        'name': 'WEB_REMIX',
        'ctx': _buildWebRemixContext(visitorData),
        'id': 67,
        'ver': '1.20260707.12.00',
        'host': 'https://music.youtube.com',
        'ua': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0',
        'auth': true,
      },
      {
        'name': 'IOS',
        'ctx': _buildIosContext(visitorData),
        'id': 5,
        'ver': '21.03.1',
        'host': 'https://www.youtube.com',
        'ua': 'com.google.ios.youtube/21.03.1 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
        'auth': true,
      },
      {
        'name': 'ANDROID_VR',
        'ctx': _buildAndroidVrContext(visitorData),
        'id': 28,
        'ver': '1.65.10',
        'host': 'https://www.youtube.com',
        'ua': 'com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
        'auth': false,
      },
      {
        'name': 'ANDROID_MUSIC',
        'ctx': _buildAndroidMusicContext(visitorData),
        'id': 21,
        'ver': '8.10.52',
        'host': 'https://music.youtube.com',
        'ua': 'com.google.android.apps.youtube.music/8.10.52 (Linux; U; Android 14; en_US; Pixel 8 Pro) gzip',
        'auth': true,
      },
      {
        'name': 'WEB',
        'ctx': _buildWebContext(visitorData),
        'id': 1,
        'ver': '2.20250101.01.00',
        'host': 'https://www.youtube.com',
        'ua': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        'auth': true,
      },
      {
        'name': 'WEB_EMBEDDED',
        'ctx': _buildWebEmbeddedContext(visitorData),
        'id': 56,
        'ver': '1.20250101.01.00',
        'host': 'https://www.youtube.com',
        'ua': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        'auth': false,
      },
    ];

    StreamResult? throttledFallback;

    for (final useAuth in [if (hasAuth) true, false]) {
      for (final c in clients) {
        if (useAuth && c['auth'] == false) continue;

        final result = await _tryExtract(
          videoId,
          c['ctx'] as Map<String, dynamic>,
          useAuth ? authToken : null,
          clientId: c['id'] as int,
          clientVersion: c['ver'] as String,
          host: c['host'] as String,
          userAgent: c['ua'] as String,
          visitorData: visitorData,
          quality: quality,
        );

        if (result == null) continue;
        if (!await StreamService.instance.probeStreamPlayable(result.url, result.headers)) {
          debugPrint('[StreamExtractor] ${c['name']} URL failed reachability check');
          continue;
        }
        final isThrottled = result.url.contains('&n=') || result.url.contains('?n=');
        if (!isThrottled) {
          debugPrint('[StreamExtractor] Playable clean stream from ${c['name']}');
          return result;
        }
        throttledFallback ??= result;
      }
    }

    return throttledFallback;
  }

  static Future<StreamResult?> _tryExtract(
    String videoId,
    Map<String, dynamic> context,
    String? cookies, {
    required int clientId,
    required String clientVersion,
    required String host,
    required String userAgent,
    String? visitorData,
    required AudioQuality quality,
  }) async {
    try {
      final origin = host.isNotEmpty ? host : _origin;
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'User-Agent': userAgent,
        'Origin': origin,
        'X-Goog-Api-Format-Version': '2',
        'X-YouTube-Client-Name': '$clientId',
        'X-YouTube-Client-Version': clientVersion,
        'X-Goog-Visitor-Id': ?visitorData,
        if (context['client']['clientName'] == 'WEB_EMBEDDED_PLAYER') ...{
          'Referer': 'https://www.youtube.com/embed/$videoId',
        },
      };

      if (cookies != null && cookies.isNotEmpty) {
        headers['Cookie'] = cookies;
        headers['X-Goog-AuthUser'] = '0';
        final authHeader = _generateSapisidHash(cookies, origin);
        if (authHeader != null) headers['Authorization'] = authHeader;
      }

      final response = await _dio.post(
        '$origin/youtubei/v1/player?key=$_apiKey&prettyPrint=false',
        options: Options(headers: headers),
        data: jsonEncode({
          'context': context,
          'videoId': videoId,
          'playbackContext': {
            'contentPlaybackContext': {
              'signatureTimestamp': _sigTimestamp,
            },
          },
          'racyCheckOk': true,
          'contentCheckOk': true,
        }),
      );

      if (response.statusCode != 200) return null;

      final data = response.data is String
          ? jsonDecode(response.data as String)
          : response.data;
      final playability = data is Map ? data['playabilityStatus'] : null;
      final playStatus = playability is Map ? playability['status'] : null;
      if (data is! Map || playStatus != 'OK') {
        debugPrint(
          '[StreamExtractor] ${context['client']['clientName']} fail: '
          '${playStatus ?? response.statusCode}',
        );
        return null;
      }

      final streamingData = data['streamingData'];
      if (streamingData is! Map) return null;

      final adaptiveFormats = (streamingData['adaptiveFormats'] as List? ?? const [])
          .whereType<Map>()
          .where((f) =>
              (f['mimeType']?.toString() ?? '').startsWith('audio/') &&
              StreamService.canPlay(f['mimeType'].toString()) &&
              (f['url']?.toString().isNotEmpty ?? false))
          .toList();
      if (adaptiveFormats.isEmpty) return null;

      final pick = StreamService.pickAudioFormat(adaptiveFormats, quality);
      final url = pick['url']?.toString();
      if (url == null || url.isEmpty) return null;

      final secs = int.tryParse(
        data['videoDetails']?['lengthSeconds']?.toString() ?? '',
      );

      return StreamResult(
        url: url,
        mimeType: pick['mimeType']?.toString() ?? 'audio/mp4',
        bitrate: (pick['bitrate'] as num?)?.toInt() ?? 0,
        itag: (pick['itag'] as num?)?.toInt() ?? 0,
        duration: StreamService.exactDuration(pick) ??
            (secs != null ? Duration(seconds: secs) : null),
        loudnessDb: ((data['playerConfig']?['audioConfig']?['loudnessDb'] ??
                pick['loudnessDb']) as num?)
            ?.toDouble(),
        headers: {
          'User-Agent': userAgent,
          'Referer': '$origin/',
          'Origin': origin,
          'Cookie': ?cookies,
          'Accept': '*/*',
        },
      );
    } catch (e) {
      debugPrint('[StreamExtractor] Error in _tryExtract: $e');
      return null;
    }
  }
}
