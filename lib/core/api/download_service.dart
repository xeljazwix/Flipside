import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/music_models.dart';
import 'audio_addon.dart';
import 'offline_covers.dart';
import 'stream_service.dart';

/// Downloads tracks for offline playback.
///
/// Uses the same direct (cipher-free) streams as playback and fetches them
/// in 1 MiB ranges: googlevideo throttles or cuts single long requests.
/// Track metadata is kept next to the audio (`<id>.json`) so downloads can
/// be listed and played without network.
class DownloadService {
  static final DownloadService instance = DownloadService._();
  DownloadService._();

  static const _chunk = 1 << 20;
  static const _extensions = ['flac', 'webm', 'm4a', 'mp4', 'mp3', 'aac'];

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 30),
  ));

  final Map<String, double> activeDownloads = {};

  /// Callback for progress updates (1.0 done, -1.0 failed).
  Function(String videoId, double progress)? onProgress;

  Future<Directory>? _dirFuture;

  /// The downloads folder, resolved once (path_provider goes through JNI).
  Future<Directory> _dir() => _dirFuture ??= () async {
        final appDir = await getApplicationDocumentsDirectory();
        final d = Directory('${appDir.path}/downloads');
        if (!await d.exists()) await d.create(recursive: true);
        return d;
      }();

  Future<Set<String>> downloadedIds() async {
    final dir = await _dir();
    final ids = <String>{};
    await for (final f in dir.list()) {
      if (f is! File) continue;
      final name = f.uri.pathSegments.last;
      final dot = name.lastIndexOf('.');
      if (dot <= 0) continue;
      if (_extensions.contains(name.substring(dot + 1))) {
        ids.add(name.substring(0, dot));
      }
    }
    return ids;
  }

  Future<void> downloadTrack(
    FlipTrack track,
    AudioQuality quality, {
    bool explicit = true,
    bool jiosaavnEnabled = true,
    List<AudioAddon> audioAddons = const [],
    List<String> sourceOrder = const [],
    CancelToken? cancel,
    Set<String> skipSources = const {},
  }) async {
    if (activeDownloads.containsKey(track.id)) return;
    activeDownloads[track.id] = 0.0;
    onProgress?.call(track.id, 0.0);

    File? part;
    String? source;
    try {
      final stream = await StreamService.instance.extractDirect(
        track.id,
        quality: quality,
        title: track.title,
        artist: track.artistName,
        artists: track.artists.map((a) => a.name).toList(),
        duration: track.duration,
        explicit: explicit,
        jiosaavnEnabled: jiosaavnEnabled,
        audioAddons: audioAddons,
        sourceOrder: sourceOrder,
        forDownload: true,
        skipSources: skipSources,
      );
      if (cancel?.isCancelled ?? false) throw cancel!.cancelError!;
      source = stream?.source;
      if (stream == null) throw Exception('No downloadable stream');

      final lowerMime = stream.mimeType.toLowerCase();
      final ext = lowerMime.contains('flac')
          ? 'flac'
          : lowerMime.contains('webm')
              ? 'webm'
              : lowerMime.contains('mpeg') || lowerMime.contains('mp3')
                  ? 'mp3'
                  : (lowerMime == 'audio/aac' ? 'aac' : 'm4a');
      final dir = await _dir();
      part = File('${dir.path}/${track.id}.$ext.part');
      final sink = part.openWrite();

      // Total size: from the URL's clen, else the first response.
      int? total = int.tryParse(Uri.parse(stream.url).queryParameters['clen'] ?? '');
      var offset = 0;
      try {
        while (total == null || offset < total) {
          final end = total == null ? offset + _chunk - 1 : (offset + _chunk - 1).clamp(0, total - 1);
          final r = await _dio.get<List<int>>(
            stream.url,
            cancelToken: cancel,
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
          final p = (offset / total).clamp(0.0, 0.999);
          activeDownloads[track.id] = p;
          onProgress?.call(track.id, p);
        }
      } finally {
        await sink.flush();
        await sink.close();
      }

      await part.rename('${dir.path}/${track.id}.$ext');
      await File('${dir.path}/${track.id}.json').writeAsString(jsonEncode({
        'id': track.id,
        'title': track.title,
        'artist': track.artistName,
        'artistId': track.artistId,
        if (track.artists.isNotEmpty)
          'artists': [for (final a in track.artists) {'name': a.name, 'id': a.id}],
        if (track.isExplicit) 'explicit': true,
        'album': track.albumName,
        'albumId': track.albumId,
        'thumb': track.largeThumbnail ?? track.thumbnailUrl,
        'duration': track.duration?.inSeconds,
        if (stream.duration != null) 'ms': stream.duration!.inMilliseconds,
        'quality': quality.name,
        'bitrate': stream.bitrate,
        'mime': stream.mimeType,
        'itag': stream.itag,
        'source': stream.source,
        if (stream.sourceName != null) 'sourceName': stream.sourceName,
        if (stream.bitDepth != null) 'bitDepth': stream.bitDepth,
        if (stream.sampleRate != null) 'sampleRate': stream.sampleRate,
      }));

      await _saveCover(track, dir);

      activeDownloads.remove(track.id);
      onProgress?.call(track.id, 1.0);
    } catch (e) {
      debugPrint('[DownloadService] Download failed for ${track.id}: $e');
      try {
        if (part != null && await part.exists()) await part.delete();
      } catch (_) {}
      activeDownloads.remove(track.id);
      final cancelled = cancel?.isCancelled ?? false;
      if (!cancelled && source != null && !skipSources.contains(source)) {
        // This source refused: the next one in the listener's order.
        return downloadTrack(
          track,
          quality,
          explicit: explicit,
          jiosaavnEnabled: jiosaavnEnabled,
          audioAddons: audioAddons,
          sourceOrder: sourceOrder,
          cancel: cancel,
          skipSources: {...skipSources, source},
        );
      }
      if (!cancelled) onProgress?.call(track.id, -1.0);
    }
  }

  /// The cover beside the song, for when there is no network. The download
  /// stands without it.
  Future<void> _saveCover(FlipTrack track, Directory dir) async {
    final url = track.largeThumbnail ?? track.thumbnailUrl;
    if (url == null) return;
    try {
      final r = await _dio.get<List<int>>(url, options: Options(responseType: ResponseType.bytes));
      final bytes = r.data;
      if (bytes == null || bytes.isEmpty) return;
      final file = File('${dir.path}/${track.id}.jpg');
      await file.writeAsBytes(bytes);
      OfflineCovers.add(url, file.path);
    } catch (e) {
      debugPrint('[DownloadService] cover not saved for ${track.id}: $e');
    }
  }

  Future<bool> isDownloaded(String videoId) async =>
      (await getOfflinePath(videoId)) != null;

  Future<String?> getOfflinePath(String videoId) async {
    final dir = await _dir();
    for (final ext in _extensions) {
      final file = File('${dir.path}/$videoId.$ext');
      if (await file.exists()) return file.path;
    }
    return null;
  }

  Future<StreamResult?> getOfflineStream(String videoId) async {
    final path = await getOfflinePath(videoId);
    if (path == null) return null;
    final dir = await _dir();
    final defaultMime = path.endsWith('.flac')
        ? 'audio/flac'
        : path.endsWith('.webm')
            ? 'audio/webm'
            : path.endsWith('.mp3')
                ? 'audio/mpeg'
                : (path.endsWith('.aac') ? 'audio/aac' : 'audio/mp4');
    var bitrate = 0;
    var mime = defaultMime;
    var itag = 0;
    var source = 'offline';
    String? sourceName;
    int? bitDepth;
    int? sampleRate;
    Duration? duration;
    try {
      final meta = File('${dir.path}/$videoId.json');
      if (await meta.exists()) {
        final j = jsonDecode(await meta.readAsString());
        if (j is Map) {
          bitrate = (j['bitrate'] as num?)?.toInt() ?? 0;
          mime = j['mime']?.toString().trim().isNotEmpty == true
              ? j['mime'].toString()
              : defaultMime;
          itag = (j['itag'] as num?)?.toInt() ?? 0;
          if (j['source']?.toString().trim().isNotEmpty == true) {
            source = j['source'].toString();
          }
          if (j['sourceName']?.toString().trim().isNotEmpty == true) {
            sourceName = j['sourceName'].toString();
          }
          bitDepth = (j['bitDepth'] as num?)?.toInt();
          sampleRate = (j['sampleRate'] as num?)?.toInt();
          final ms = (j['ms'] as num?)?.toInt();
          final seconds = (j['duration'] as num?)?.toInt();
          duration = ms != null
              ? Duration(milliseconds: ms)
              : (seconds == null ? null : Duration(seconds: seconds));
        }
      }
    } catch (_) {}
    return StreamResult(
      url: 'file://$path',
      mimeType: mime,
      bitrate: bitrate,
      itag: itag,
      duration: duration,
      isLocalFile: true,
      source: source,
      sourceName: sourceName,
      bitDepth: bitDepth,
      sampleRate: sampleRate,
    );
  }

  Future<List<FlipTrack>> listDownloads() async {
    final dir = await _dir();
    final out = <(DateTime, FlipTrack)>[];
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        final m = jsonDecode(await f.readAsString()) as Map;
        final id = m['id'].toString();
        if (await getOfflinePath(id) == null) continue;
        final cover = File('${dir.path}/$id.jpg');
        if (await cover.exists()) OfflineCovers.add(m['thumb']?.toString(), cover.path);
        out.add((
          await f.lastModified(),
          FlipTrack(
            id: id,
            title: m['title']?.toString() ?? 'Unknown',
            artistName: m['artist']?.toString() ?? 'Unknown Artist',
            artistId: m['artistId']?.toString(),
            artists: [
              for (final a in (m['artists'] as List? ?? const []))
                if (a is Map)
                  FlipArtistRef(name: a['name']?.toString() ?? '', id: a['id']?.toString()),
            ],
            isExplicit: m['explicit'] == true,
            albumName: m['album']?.toString(),
            albumId: m['albumId']?.toString(),
            thumbnailUrl: m['thumb']?.toString(),
            duration: m['duration'] is int
                ? Duration(seconds: m['duration'] as int)
                : null,
            videoType: 'MUSIC_VIDEO_TYPE_ATV',
          ),
        ));
      } catch (_) {}
    }
    out.sort((a, b) => b.$1.compareTo(a.$1));
    return out.map((e) => e.$2).toList();
  }

  Future<void> deleteDownload(String videoId) async {
    final dir = await _dir();
    for (final ext in [..._extensions, 'json', 'jpg']) {
      final file = File('${dir.path}/$videoId.$ext');
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> clearAllDownloads() async {
    final appDir = await getApplicationDocumentsDirectory();
    final d = Directory('${appDir.path}/downloads');
    if (await d.exists()) await d.delete(recursive: true);
    _dirFuture = null; // recreated on next use
  }
}
