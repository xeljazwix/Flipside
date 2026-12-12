import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';

/// Local proxy between the audio player and Google's media servers: it adds the
/// mandatory YouTube headers (User-Agent, Referer) before forwarding the request.
class YTProxy {
  static final YTProxy _instance = YTProxy._internal();
  HttpServer? _server;
  int _port = 0;

  YTProxy._internal();
  static YTProxy get instance => _instance;

  int get port => _port;
  bool get isRunning => _server != null;

  Future<void> start() async {
    if (_server != null) return;

    try {
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _port = _server!.port;
      debugPrint('[YTProxy] Started on port $_port');

      _server!.listen((HttpRequest request) async {
        final encodedUrl = request.uri.queryParameters['url'];
        final b64Headers = request.uri.queryParameters['h'];
        
        if (encodedUrl == null) {
          request.response.statusCode = HttpStatus.badRequest;
          request.response.close();
          return;
        }

        final targetUrl = Uri.decodeComponent(encodedUrl);
        Map<String, String> extraHeaders = {};
        if (b64Headers != null) {
          try {
            final decoded = utf8.decode(base64.decode(b64Headers));
            final map = jsonDecode(decoded) as Map;
            extraHeaders = map.map((k, v) => MapEntry(k.toString(), v.toString()));
          } catch (e) {
            debugPrint('[YTProxy] Header decode error: $e');
          }
        }

        final client = HttpClient();
        
        try {
          final ytRequest = await client.getUrl(Uri.parse(targetUrl));
          
          extraHeaders.forEach((name, value) {
            ytRequest.headers.set(name, value);
          });

          if (!extraHeaders.containsKey('User-Agent')) {
            ytRequest.headers.set('User-Agent', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36');
          }
          ytRequest.headers.set('Referer', 'https://music.youtube.com/');
          ytRequest.headers.set('Origin', 'https://music.youtube.com');
          
          // Forward range headers from the player (CRITICAL for seeking)
          final range = request.headers.value('range');
          if (range != null) {
            ytRequest.headers.set('Range', range);
          }

          final ytResponse = await ytRequest.close();
          request.response.statusCode = ytResponse.statusCode;
          
          ytResponse.headers.forEach((name, values) {
            if (name == 'content-type' || name == 'content-length' || name == 'accept-ranges' || name == 'content-range') {
              for (var value in values) {
                request.response.headers.add(name, value);
              }
            }
          });

          if (ytResponse.statusCode == 403) {
            final body = await ytResponse.transform(utf8.decoder).join();
            debugPrint('[YTProxy] 403 FORBIDDEN. Body: $body');
            request.response.write(body);
            await request.response.close();
          } else {
            await ytResponse.pipe(request.response);
          }
        } catch (e) {
          debugPrint('[YTProxy] Forwarding error: $e');
          request.response.statusCode = HttpStatus.internalServerError;
          request.response.close();
        } finally {
          client.close();
        }
      });
    } catch (e) {
      debugPrint('[YTProxy] Startup error: $e');
    }
  }

  String getProxyUrl(String originalUrl, {Map<String, String>? headers}) {
    if (!isRunning) return originalUrl;
    final base = 'http://127.0.0.1:$_port/?url=${Uri.encodeComponent(originalUrl)}';
    if (headers != null && headers.isNotEmpty) {
      final b64 = base64.encode(utf8.encode(jsonEncode(headers)));
      return '$base&h=${Uri.encodeComponent(b64)}';
    }
    return base;
  }

  void stop() {
    _server?.close();
    _server = null;
    _port = 0;
  }
}
