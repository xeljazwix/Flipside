import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'stream_service.dart' show StreamResult;

/// Multi-client InnerTube extractor. Uses VR, embedded and legacy clients to
/// get around 403s and 'n' parameter throttling.
class StreamExtractor {
  static final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 15),
    headers: {
      'Content-Type': 'application/json',
    },
  ));

  static const String _apiKey = 'AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8';
  static const String _origin = 'https://music.youtube.com';
  static const int _sigTimestamp = 20241;

static Map<String, dynamic> _buildWebContext() => {
    'client': {
      'clientName': 'WEB',
      'clientVersion': '2.20240820.01.00',
      'hl': 'en',
      'gl': 'US',
    },
  };

  static Map<String, dynamic> _buildWebRemixContext() => {
    'client': {
      'clientName': 'WEB_REMIX',
      'clientVersion': '1.20260420.01.00',
      'hl': 'en',
      'gl': 'US',
    },
  };

  static Map<String, dynamic> _buildAndroidMusicContext() => {
    'client': {
      'clientName': 'ANDROID_MUSIC',
      'clientVersion': '6.41.52',
      'androidSdkVersion': '34',
      'hl': 'en',
      'gl': 'US',
    },
  };

  static Map<String, dynamic> _buildAndroidTestSuiteContext() => {
    'client': {
      'clientName': 'ANDROID_TESTSUITE',
      'clientVersion': '1.9.0',
      'androidSdkVersion': '30',
      'hl': 'en',
      'gl': 'US',
    },
  };

  static Map<String, dynamic> _buildAndroidVrContext() => {
    'client': {
      'clientName': 'ANDROID_VR',
      'clientVersion': '1.61.48',
      'androidSdkVersion': '32',
      'hl': 'en',
      'gl': 'US',
    },
  };

  static Map<String, dynamic> _buildEmbeddedContext() => {
    'client': {
      'clientName': 'ANDROID_EMBEDDED_PLAYER',
      'clientVersion': '19.29.37',
      'hl': 'en',
      'gl': 'US',
    },
  };

  static Map<String, dynamic> _buildWebEmbeddedContext() => {
    'client': {
      'clientName': 'WEB_EMBEDDED_PLAYER',
      'clientVersion': '1.20241014.01.00',
      'hl': 'en',
      'gl': 'US',
    },
    'thirdParty': {
      'embedUrl': 'https://www.youtube.com/embed/',
    },
  };

  static Map<String, dynamic> _buildAndroidMusicLegacyContext() => {
    'client': {
      'clientName': 'ANDROID_MUSIC',
      'clientVersion': '4.41.52',
      'androidSdkVersion': '29',
      'hl': 'en',
      'gl': 'US',
    },
  };

  static Map<String, dynamic> _buildIosContext() => {
    'client': {
      'clientName': 'IOS',
      'clientVersion': '21.03.1',
      'osVersion': '18.2.22C152',
      'hl': 'en',
      'gl': 'US',
    },
  };

  static String? _generateSapisidHash(String cookies) {
    final match = RegExp(r'SAPISID=([^; ]+)').firstMatch(cookies);
    if (match == null) return null;
    final sapisid = match.group(1)!;
    final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final data = '$timestamp $sapisid $_origin';
    final hash = sha1.convert(utf8.encode(data)).toString();
    return 'SAPISIDHASH ${timestamp}_$hash';
  }

  static Future<StreamResult?> extractStream(String videoId, {String? authToken}) async {
    final bool hasAuth = authToken != null && authToken.isNotEmpty;
    
    final clients = [
      {'name': 'WEB', 'ctx': _buildWebContext(), 'id': 28, 'ua': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36', 'auth': false},
      {'name': 'WEB_REMIX', 'ctx': _buildWebRemixContext(), 'id': 28, 'ua': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36', 'auth': true},
      {'name': 'ANDROID_MUSIC', 'ctx': _buildAndroidMusicContext(), 'id': 28, 'ua': 'com.google.android.apps.youtube.music/6.41.52 (Linux; U; Android 14; en_US; Pixel 8 Pro; Build/UQ1A.231205.015; Cronet/124.0.6367.82)', 'auth': true},
      {'name': 'TEST_SUITE', 'ctx': _buildAndroidTestSuiteContext(), 'id': 30, 'ua': 'com.google.android.apps.youtube.music/1.9.0 (Linux; U; Android 11; en_US; Pixel 4 XL; Build/RP1A.200720.009; Cronet/92.0.4515.131)', 'auth': false},
      {'name': 'ANDROID_VR', 'ctx': _buildAndroidVrContext(), 'id': 28, 'ua': 'com.google.android.apps.youtube.vr.oculus/1.61.48 (Linux; U; Android 12; en_US; Quest 3; Build/SQ3A.220605.009.A1; Cronet/132.0.6808.3)', 'auth': false},
      {'name': 'WEB_EMBEDDED', 'ctx': _buildWebEmbeddedContext(), 'id': 56, 'ua': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36', 'auth': false},
      {'name': 'LEGACY_MUSIC', 'ctx': _buildAndroidMusicLegacyContext(), 'id': 64, 'ua': 'com.google.android.apps.youtube.music/4.41.52 (Linux; U; Android 10) gzip', 'auth': true},
      {'name': 'EMBEDDED', 'ctx': _buildEmbeddedContext(), 'id': 122, 'ua': 'com.google.android.youtube/19.29.37 (Linux; U; Android 14) gzip', 'auth': true},
      {'name': 'IOS', 'ctx': _buildIosContext(), 'id': 5, 'ua': 'com.google.ios.youtube/21.03.1 (iPhone16,2; U; CPU iOS 18_2 like Mac OS X;)', 'auth': true},
    ];

    // Phase 1 & 2: Search for a 'Clean' URL (no throttling parameter 'n=')
    for (int phase = 1; phase <= 2; phase++) {
      final useAuth = phase == 1 && hasAuth;
      debugPrint('[StreamExtractor] Phase $phase (auth: $useAuth) searching for clean URL...');

      for (final c in clients) {
        if (useAuth && c['auth'] == false) continue;
        
        var result = await _tryExtract(videoId, c['ctx'] as Map<String, dynamic>, useAuth ? authToken : null, clientId: c['id'] as int, userAgent: c['ua'] as String);

        if (result != null) {
          final isThrottled = result.url.contains('&n=') || result.url.contains('?n=');
          if (isThrottled) {
            debugPrint('[StreamExtractor] Discarding throttled URL from ${c['name']}...');
            continue; 
          }
          debugPrint('[StreamExtractor] Success! Clean URL found from ${c['name']}.');
          return result;
        }
      }
    }

    // Phase 3: Final Fallback (Take any working stream)
    debugPrint('[StreamExtractor] Phase 3: Falling back to any available stream...');
    for (final c in clients) {
      var result = await _tryExtract(videoId, c['ctx'] as Map<String, dynamic>, hasAuth ? authToken : null, clientId: c['id'] as int, userAgent: c['ua'] as String);
      if (result != null) return result;
    }

    return null;
  }

  static Future<StreamResult?> _tryExtract(
    String videoId,
    Map<String, dynamic> context,
    String? cookies, {
    required int clientId,
    required String userAgent,
  }) async {
    try {
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'User-Agent': userAgent,
        'X-Goog-Api-Format-Version': '2',
        if (context['client']['clientName'] == 'WEB_EMBEDDED_PLAYER') ...{
          'Referer': 'https://www.youtube.com/embed/$videoId',
          'Origin': 'https://www.youtube.com',
        }
      };

      if (cookies != null && cookies.isNotEmpty) {
        headers['Cookie'] = cookies;
        headers['X-Goog-AuthUser'] = '0';
        if (cookies.contains('SAPISID=')) {
          final authHeader = _generateSapisidHash(cookies);
          if (authHeader != null) headers['Authorization'] = authHeader;
        }
      }

      final response = await _dio.post(
        'https://music.youtube.com/youtubei/v1/player?key=$_apiKey&prettyPrint=false',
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

      final data = response.data;
      if (data is! Map || data['playabilityStatus']?['status'] != 'OK') {
        debugPrint('[StreamExtractor] ${context['client']['clientName']} fail: ${data['playabilityStatus']?['status']}');
        return null;
      }

      final streamingData = data['streamingData'];
      if (streamingData == null) return null;

      final adaptiveFormats = streamingData['adaptiveFormats'] as List?;
      if (adaptiveFormats == null || adaptiveFormats.isEmpty) return null;

      final audioFormats = adaptiveFormats.where((f) => f['mimeType']?.toString().startsWith('audio/') == true).toList();
      if (audioFormats.isEmpty) return null;

      audioFormats.sort((a, b) => (b['bitrate'] as int? ?? 0).compareTo(a['bitrate'] as int? ?? 0));

      // Strategy: itag 140 (AAC 128k) is the most compatible for third-party streaming
      // then 251 (Opus), then any available
      dynamic bestFormat;
      try {
        bestFormat = audioFormats.firstWhere((f) => f['itag'] == 140);
      } catch (_) {
        try {
          bestFormat = audioFormats.firstWhere((f) => f['itag'] == 251);
        } catch (_) {
          bestFormat = audioFormats.first;
        }
      }

      final url = bestFormat['url'] as String?;
      if (url == null) return null;

      return StreamResult(
        url: url,
        mimeType: bestFormat['mimeType']?.toString() ?? 'audio/mp4',
        bitrate: bestFormat['bitrate'] as int? ?? 0,
        itag: bestFormat['itag'] as int? ?? 0,
        headers: {
          'User-Agent': userAgent,
          'Referer': context['client']['clientName'].toString().contains('WEB') ? 'https://www.youtube.com/' : 'https://music.youtube.com/',
          'Origin': 'https://music.youtube.com',
          'Cookie': ?cookies,
          'Accept': '*/*',
          'Accept-Encoding': 'gzip, deflate, br',
          'Connection': 'keep-alive',
          'X-Goog-Api-Format-Version': '2',
        },
      );
    } catch (e) {
      debugPrint('[StreamExtractor] Error in _tryExtract: $e');
      return null;
    }
  }
}
