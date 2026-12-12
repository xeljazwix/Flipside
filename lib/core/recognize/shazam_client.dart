import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'shazam_signature.dart';

class ShazamMatch {
  final String title;
  final String artist;
  final String? album;
  final String? year;
  final String? genre;
  final String? coverUrl;
  final String? isrc;

  final String key;

  const ShazamMatch({
    required this.title,
    required this.artist,
    required this.key,
    this.album,
    this.year,
    this.genre,
    this.coverUrl,
    this.isrc,
  });

  Map<String, Object?> toJson() => {
        'title': title,
        'artist': artist,
        'key': key,
        if (album != null) 'album': album,
        if (year != null) 'year': year,
        if (genre != null) 'genre': genre,
        if (coverUrl != null) 'cover': coverUrl,
        if (isrc != null) 'isrc': isrc,
      };

  static ShazamMatch? fromJson(Object? j) {
    if (j is! Map || j['title'] is! String || j['artist'] is! String) return null;
    String? s(String k) => j[k] is String ? j[k] as String : null;
    final cover = s('cover');
    return ShazamMatch(
      title: j['title'] as String,
      artist: j['artist'] as String,
      key: s('key') ?? '',
      album: s('album'),
      year: s('year'),
      genre: s('genre'),
      coverUrl: cover != null && cover.startsWith('https://') ? cover : null,
      isrc: s('isrc'),
    );
  }

  @override
  String toString() => 'ShazamMatch("$title" by $artist)';
}

class ShazamException implements Exception {
  final String message;
  const ShazamException(this.message);
  @override
  String toString() => message;
}

/// Song recognition through Shazam's app API (not an official, documented
/// API: the request is the one the shazamio library sends, and it can stop
/// working whenever Shazam changes it).
class ShazamClient {
  ShazamClient._();

  static const _agent = 'Dalvik/2.1.0 (Linux; U; Android 13; Pixel 7 Build/TQ3A.230805.001)';

  static String _uuid(Random r) {
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  /// The recognize address; two random ids per request, as the app sends.
  static Uri uri([Random? random]) {
    final r = random ?? Random.secure();
    return Uri.parse('https://amp.shazam.com/discovery/v5/en/US/android/-/tag/${_uuid(r)}/${_uuid(r)}'
        '?sync=true&webv3=true&sampling=true&connected=&shazamapiversion=v3&sharehub=true'
        '&hubv5minorversion=v5.1&hidelb=true&video=v3');
  }

  static Map<String, Object?> body(String dataUri, int sampleCount, DateTime now) => {
        'timezone': 'Europe/London',
        'signature': {
          'uri': dataUri,
          'samplems': sampleCount * 1000 ~/ ShazamSignature.sampleRate,
        },
        'timestamp': now.millisecondsSinceEpoch,
        'context': {},
        'geolocation': {},
      };

  static ShazamMatch? parse(Object? json) {
    if (json is! Map) return null;
    final track = json['track'];
    if (track is! Map || track['title'] is! String) return null;
    String? meta(String name) {
      for (final s in track['sections'] is List ? track['sections'] as List : const []) {
        if (s is Map && s['type'] == 'SONG' && s['metadata'] is List) {
          for (final m in s['metadata'] as List) {
            if (m is Map && '${m['title']}'.toLowerCase() == name && m['text'] is String) return m['text'] as String;
          }
        }
      }
      return null;
    }

    final images = track['images'] is Map ? track['images'] as Map : const {};
    final cover = images['coverarthq'] ?? images['coverart'];
    final genres = track['genres'] is Map ? (track['genres'] as Map)['primary'] : null;
    return ShazamMatch(
      title: (track['title'] as String).trim(),
      artist: '${track['subtitle'] ?? ''}'.trim(),
      key: '${track['key'] ?? ''}',
      album: meta('album'),
      year: meta('released'),
      genre: genres is String ? genres : null,
      // Apple's image server sends any size the address asks for.
      coverUrl: cover is String && cover.startsWith('https://')
          ? cover.replaceFirst(RegExp(r'/\d+x\d+cc\.jpg$'), '/800x800cc.jpg')
          : null,
      isrc: track['isrc'] is String ? track['isrc'] as String : null,
    );
  }

  static Future<ShazamMatch?> recognize(Int16List samples, {String? dataUri}) async {
    final sig = dataUri ?? ShazamSignature.dataUri(samples);
    final http.Response r;
    try {
      r = await http
          .post(
            uri(),
            headers: {
              'X-Shazam-Platform': 'ANDROID',
              'X-Shazam-AppVersion': '14.1.0',
              'Accept': '*/*',
              'Accept-Language': 'en',
              'Content-Type': 'application/json',
              'User-Agent': _agent,
            },
            body: jsonEncode(body(sig, samples.length, DateTime.now())),
          )
          .timeout(const Duration(seconds: 15));
    } on SocketException {
      throw const ShazamException("Couldn't reach Shazam. Check your connection.");
    } on http.ClientException {
      throw const ShazamException("Couldn't reach Shazam. Check your connection.");
    } on Exception {
      throw const ShazamException('Shazam took too long to answer.');
    }
    if (r.statusCode == 429) throw const ShazamException('Shazam is busy. Try again in a minute.');
    if (r.statusCode != 200) throw ShazamException('Shazam did not answer (${r.statusCode}).');
    try {
      return parse(jsonDecode(utf8.decode(r.bodyBytes)));
    } on FormatException {
      throw const ShazamException('Shazam sent an answer Flipside could not read.');
    }
  }
}
