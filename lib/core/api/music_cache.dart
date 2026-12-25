import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'stream_service.dart';

/// Songs you stream, kept on disk so replays start instantly and work
/// offline (Settings, Storage).
///
/// After a streamed song starts, the same direct stream is fetched in the
/// background (1 MiB ranges, like downloads) into `music_cache/<id>.<ext>`,
/// with a small sidecar (`<id>.json`) holding its loudness for
/// normalization. A file's modification time is its last play: when the
/// cache passes its size limit the least recently played songs go first.
/// Unlike downloads, the cache is the app's to empty.
class MusicCache {
  static final MusicCache instance = MusicCache._();
  MusicCache._();

  static const _chunk = 1 << 20;
  static const _extensions = ['flac', 'webm', 'm4a', 'mp3', 'aac'];

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 30),
  ));

  Future<Directory>? _dirFuture;
  Future<Directory> _dir() => _dirFuture ??= () async {
        final base = await getApplicationSupportDirectory();
        final d = Directory('${base.path}/music_cache');
        await d.create(recursive: true);
        return d;
      }();

  Future<void> _queue = Future.value();
  final _pending = <String>{};

  /// The cached copy of [videoId] as a playable stream, marking it as just
  /// played. Null when not cached.
  Future<StreamResult?> lookup(String videoId) async {
    try {
      final dir = await _dir();
      for (final ext in _extensions) {
        final f = File('${dir.path}/$videoId.$ext');
        if (!await f.exists()) continue;
        unawaited(f.setLastModified(DateTime.now()).catchError((_) {}));
        double? loudness;
        var bitrate = 0;
        String? mime;
        var itag = 0;
        var source = 'cache';
        String? sourceName;
        int? bitDepth;
        int? sampleRate;
        int? ms;
        try {
          final meta = File('${dir.path}/$videoId.json');
          if (await meta.exists()) {
            final decoded = jsonDecode(await meta.readAsString());
            if (decoded is Map) {
              loudness = (decoded['loudness'] as num?)?.toDouble();
              bitrate = (decoded['bitrate'] as num?)?.toInt() ?? 0;
              mime = decoded['mime']?.toString();
              itag = (decoded['itag'] as num?)?.toInt() ?? 0;
              final savedSource = decoded['source']?.toString();
              if (savedSource != null && savedSource.isNotEmpty) {
                source = savedSource;
              }
              final savedName = decoded['sourceName']?.toString();
              if (savedName != null && savedName.isNotEmpty) {
                sourceName = savedName;
              }
              bitDepth = (decoded['bitDepth'] as num?)?.toInt();
              sampleRate = (decoded['sampleRate'] as num?)?.toInt();
              ms = (decoded['ms'] as num?)?.toInt();
            }
          }
        } catch (_) {}
        return StreamResult(
          url: 'file://${f.path}',
          mimeType: (mime != null && mime.isNotEmpty)
              ? mime
              : switch (ext) {
                  'flac' => 'audio/flac',
                  'webm' => 'audio/webm',
                  'mp3' => 'audio/mpeg',
                  'aac' => 'audio/aac',
                  _ => 'audio/mp4',
                },
          bitrate: bitrate,
          itag: itag,
          duration: ms == null ? null : Duration(milliseconds: ms),
          isLocalFile: true,
          isCached: true,
          loudnessDb: loudness,
          source: source,
          sourceName: sourceName,
          bitDepth: bitDepth,
          sampleRate: sampleRate,
        );
      }
    } catch (e) {
      debugPrint('[MusicCache] lookup failed: $e');
    }
    return null;
  }

  void store(String videoId, StreamResult stream, {required int limitMb}) {
    if (stream.isLocalFile || _pending.contains(videoId)) return;
    _pending.add(videoId);
    _queue = _queue.then((_) async {
      try {
        if (await lookup(videoId) == null) await _fetch(videoId, stream);
        await trim(limitMb);
      } catch (e) {
        debugPrint('[MusicCache] caching $videoId failed: $e');
      } finally {
        _pending.remove(videoId);
      }
    });
  }

  /// Caches [videoId] and waits for it: the file's path, or null when it
  /// could not be saved.
  Future<String?> storeAndWait(String videoId, StreamResult stream, {required int limitMb}) async {
    store(videoId, stream, limitMb: limitMb);
    await _queue;
    return (await lookup(videoId))?.url;
  }

  Future<void> _fetch(String videoId, StreamResult stream) async {
    final dir = await _dir();
    final lowerMime = stream.mimeType.toLowerCase();
    final ext = lowerMime.contains('flac')
        ? 'flac'
        : lowerMime.contains('webm')
            ? 'webm'
            : lowerMime.contains('mpeg') || lowerMime.contains('mp3')
                ? 'mp3'
                : (lowerMime == 'audio/aac' ? 'aac' : 'm4a');
    final part = File('${dir.path}/$videoId.$ext.part');
    final sink = part.openWrite();
    var ok = false;
    try {
      int? total = int.tryParse(Uri.parse(stream.url).queryParameters['clen'] ?? '');
      var offset = 0;
      while (total == null || offset < total) {
        final end =
            total == null ? offset + _chunk - 1 : (offset + _chunk - 1).clamp(0, total - 1);
        final r = await _dio.get<List<int>>(
          stream.url,
          options: Options(
            responseType: ResponseType.bytes,
            headers: {...stream.headers, 'Range': 'bytes=$offset-$end'},
          ),
        );
        final bytes = r.data ?? const [];
        if (bytes.isEmpty) break;
        if (total == null) {
          final cr = r.headers.value('content-range'); // bytes 0-1/12345
          total = int.tryParse(cr?.split('/').last ?? '') ?? bytes.length;
        }
        sink.add(bytes);
        offset += bytes.length;
      }
      ok = total != null && offset >= total;
    } finally {
      await sink.flush();
      await sink.close();
    }
    if (!ok) {
      await part.delete().catchError((_) => part);
      return;
    }
    await part.rename('${dir.path}/$videoId.$ext');
    await File('${dir.path}/$videoId.json').writeAsString(jsonEncode({
      'loudness': stream.loudnessDb,
      'bitrate': stream.bitrate,
      'mime': stream.mimeType,
      'itag': stream.itag,
      'source': stream.source,
      if (stream.duration != null) 'ms': stream.duration!.inMilliseconds,
      if (stream.sourceName != null) 'sourceName': stream.sourceName,
      if (stream.bitDepth != null) 'bitDepth': stream.bitDepth,
      if (stream.sampleRate != null) 'sampleRate': stream.sampleRate,
    }));
    debugPrint('[MusicCache] cached $videoId');
  }

  Future<List<File>> _audioFiles() async {
    final dir = await _dir();
    return [
      await for (final e in dir.list())
        if (e is File && _extensions.any((x) => e.path.endsWith('.$x'))) e,
    ];
  }

  Future<({int bytes, int songs})> usage() async {
    var bytes = 0;
    final files = await _audioFiles();
    for (final f in files) {
      bytes += await f.length();
    }
    return (bytes: bytes, songs: files.length);
  }

  Future<void> trim(int limitMb) async {
    final limit = limitMb * 1024 * 1024;
    final files = await _audioFiles();
    final stats = [for (final f in files) (f, await f.stat())];
    var total = stats.fold<int>(0, (s, e) => s + e.$2.size);
    if (total <= limit) return;
    stats.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    for (final (f, st) in stats) {
      if (total <= limit) break;
      await _remove(f);
      total -= st.size;
    }
  }

  Future<void> _remove(File audio) async {
    try {
      await audio.delete();
      final id = audio.uri.pathSegments.last.split('.').first;
      final meta = File('${audio.parent.path}/$id.json');
      if (await meta.exists()) await meta.delete();
    } catch (_) {}
  }

  Future<void> clear() async {
    final dir = await _dir();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
    _dirFuture = null;
  }
}
