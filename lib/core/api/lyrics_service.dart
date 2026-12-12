import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../api/youtube_music_service.dart';
import 'apple_lyrics.dart';

/// Synced lyrics from Apple Music, LRCLib (https://lrclib.net) and YouTube
/// Music's own lyrics endpoint, in that order.
class LyricsService {
  static final LyricsService instance = LyricsService._();
  LyricsService._();

  static const String _lrcLibBase = 'https://lrclib.net/api';

  /// How long the Apple Music lyrics are waited for before other sources.
  static const appleWait = Duration(seconds: 6);

  Future<LyricsResult> fetchLyrics({
    required String trackName,
    required String artistName,
    String? albumName,
    Duration? duration,
    String? videoId,
    List<String> artists = const [],
  }) async {
    // Apple Music: word-synced for most popular songs. It goes through a
    // third-party proxy that is sometimes slow; after a few seconds the
    // other sources are shown meanwhile, and the Apple lyrics replace them
    // once they arrive (LyricsNotifier asks again).
    final apple = await AppleLyrics.instance
        .fetch(title: trackName, artist: artistName, artists: artists, duration: duration)
        .timeout(appleWait, onTimeout: () => null);
    if (apple != null) return apple;

    try {
      final result = await _fetchFromLrcLib(
        trackName: trackName,
        artistName: artistName,
        albumName: albumName,
        duration: duration,
      );
      if (result != null) return result;
    } catch (e) {
      debugPrint('[LyricsService] LRCLib error: $e');
    }

    try {
      final result = await _searchLrcLib(
        trackName: trackName,
        artistName: artistName,
      );
      if (result != null) return result;
    } catch (e) {
      debugPrint('[LyricsService] LRCLib search error: $e');
    }

    if (videoId != null) {
      try {
        final ytLyrics = await YouTubeMusicService.instance.getLyrics(videoId);
        if (ytLyrics != null && ytLyrics.isNotEmpty) {
          return LyricsResult(
            plainLyrics: ytLyrics,
            syncedLines: null,
            source: 'YouTube Music',
          );
        }
      } catch (e) {
        debugPrint('[LyricsService] YouTube lyrics error: $e');
      }
    }

    return LyricsResult(
      plainLyrics: null,
      syncedLines: null,
      source: 'none',
    );
  }

  Future<LyricsResult?> _fetchFromLrcLib({
    required String trackName,
    required String artistName,
    String? albumName,
    Duration? duration,
  }) async {
    final params = <String, String>{
      'track_name': trackName,
      'artist_name': artistName,
    };
    if (albumName != null) params['album_name'] = albumName;
    if (duration != null) params['duration'] = duration.inSeconds.toString();

    final uri = Uri.parse('$_lrcLibBase/get').replace(queryParameters: params);
    final response = await http.get(uri, headers: {
      'User-Agent': 'Flipside/1.0 (https://github.com/xeljazwix/Flipside)',
    });

    if (response.statusCode != 200) return null;

    final data = jsonDecode(response.body);
    if (data is! Map) return null;

    final syncedLyrics = data['syncedLyrics'] as String?;
    final plainLyrics = data['plainLyrics'] as String?;

    if (syncedLyrics != null && syncedLyrics.isNotEmpty) {
      return LyricsResult(
        plainLyrics: plainLyrics,
        syncedLines: parseLrc(syncedLyrics),
        source: 'LRCLib',
      );
    }

    if (plainLyrics != null && plainLyrics.isNotEmpty) {
      return LyricsResult(
        plainLyrics: plainLyrics,
        syncedLines: null,
        source: 'LRCLib',
      );
    }

    return null;
  }

  Future<LyricsResult?> _searchLrcLib({
    required String trackName,
    required String artistName,
  }) async {
    final uri = Uri.parse('$_lrcLibBase/search').replace(queryParameters: {
      'q': '$artistName $trackName',
    });

    final response = await http.get(uri, headers: {
      'User-Agent': 'Flipside/1.0 (https://github.com/xeljazwix/Flipside)',
    });

    if (response.statusCode != 200) return null;

    final data = jsonDecode(response.body);
    if (data is! List || data.isEmpty) return null;

    final best = data.first;
    final syncedLyrics = best['syncedLyrics'] as String?;
    final plainLyrics = best['plainLyrics'] as String?;

    if (syncedLyrics != null && syncedLyrics.isNotEmpty) {
      return LyricsResult(
        plainLyrics: plainLyrics,
        syncedLines: parseLrc(syncedLyrics),
        source: 'LRCLib',
      );
    }

    if (plainLyrics != null && plainLyrics.isNotEmpty) {
      return LyricsResult(
        plainLyrics: plainLyrics,
        syncedLines: null,
        source: 'LRCLib',
      );
    }

    return null;
  }

  /// An empty line marks where the line before it ends (an instrumental
  /// break follows), so that line gets an [LyricLine.end].
  @visibleForTesting
  static List<LyricLine> parseLrc(String lrc) {
    final stamps = <(Duration, String)>[];
    final regex = RegExp(r'\[(\d{2}):(\d{2})\.(\d{2,3})\]\s*(.*)');

    for (final line in lrc.split('\n')) {
      final match = regex.firstMatch(line.trim());
      if (match == null) continue;

      final minutes = int.parse(match.group(1)!);
      final seconds = int.parse(match.group(2)!);
      final msStr = match.group(3)!;
      final milliseconds = msStr.length == 2
          ? int.parse(msStr) * 10
          : int.parse(msStr);
      final text = match.group(4)?.trim() ?? '';

      stamps.add((
        Duration(minutes: minutes, seconds: seconds, milliseconds: milliseconds),
        text,
      ));
    }

    stamps.sort((a, b) => a.$1.compareTo(b.$1));
    final lines = <LyricLine>[];
    for (var i = 0; i < stamps.length; i++) {
      final (at, text) = stamps[i];
      if (text.isEmpty) continue;
      final next = i + 1 < stamps.length ? stamps[i + 1] : null;
      lines.add(LyricLine(
        timestamp: at,
        text: text,
        end: next != null && next.$2.isEmpty ? next.$1 : null,
      ));
    }
    return lines;
  }
}

/// A single line of synced lyrics.
class LyricLine {
  final Duration timestamp;
  final String text;

  /// When the line ends, when the source says (Apple Music); otherwise the
  /// next line's start is used.
  final Duration? end;

  /// Word timings (Apple Music word-synced lyrics); empty for line-synced
  /// lyrics.
  final List<LyricWord> words;

  /// Background vocals sung with this line (Apple Music), shown smaller
  /// under it. Its own words carry their own timings.
  final LyricLine? background;

  const LyricLine({
    required this.timestamp,
    required this.text,
    this.end,
    this.words = const [],
    this.background,
  });

  bool get isWordSynced => words.isNotEmpty;

  @override
  String toString() => '[${timestamp.inSeconds}s] $text';
}

/// One sung piece of a line (a word, or a syllable when a word is split
/// across several timings): characters [startChar] to [endChar] (exclusive)
/// of the line's text, sung from [start] to [end].
class LyricWord {
  final int startChar;
  final int endChar;
  final Duration start;
  final Duration end;

  const LyricWord({
    required this.startChar,
    required this.endChar,
    required this.start,
    required this.end,
  });

  @override
  bool operator ==(Object other) =>
      other is LyricWord &&
      other.startChar == startChar &&
      other.endChar == endChar &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(startChar, endChar, start, end);

  @override
  String toString() => 'LyricWord($startChar-$endChar, ${start.inMilliseconds}-${end.inMilliseconds})';
}

/// One row of the synced lyrics view: a sung line, or a break with no
/// lyrics (the intro, or an instrumental part) shown as a note and a
/// progress bar until the next line.
@immutable
class LyricEntry {
  /// The line, or null for a break.
  final LyricLine? line;
  final Duration start;

  /// Where the break ends (the next line starts); null for lines.
  final Duration? end;

  LyricEntry.line(LyricLine this.line)
      : start = line.timestamp,
        end = null;

  const LyricEntry.gap(this.start, Duration this.end) : line = null;

  bool get isGap => line == null;

  /// How far through the break [pos] is, from 0 to 1.
  double progressAt(Duration pos) {
    final e = end;
    if (e == null || e <= start) return 1;
    return ((pos - start).inMicroseconds / (e - start).inMicroseconds).clamp(0.0, 1.0);
  }

  @override
  bool operator ==(Object other) =>
      other is LyricEntry && other.line == line && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(line, start, end);

  @override
  String toString() => isGap ? 'Gap(${start.inMilliseconds}-${end!.inMilliseconds})' : 'Line($line)';
}

/// The rows of synced lyrics, with breaks where nothing is sung.
class LyricTimeline {
  LyricTimeline._();

  /// Breaks shorter than this are left out.
  static const minGap = Duration(seconds: 5);

  /// [lines] with a break before the first line (a long intro) and after
  /// every line whose end is known and comes well before the next line.
  static List<LyricEntry> build(List<LyricLine> lines, {Duration min = minGap}) {
    if (lines.isEmpty) return const [];
    final out = <LyricEntry>[
      if (lines.first.timestamp >= min) LyricEntry.gap(Duration.zero, lines.first.timestamp),
    ];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      out.add(LyricEntry.line(line));
      final end = line.end;
      if (end == null || i + 1 >= lines.length) continue;
      final next = lines[i + 1].timestamp;
      if (next - end >= min) out.add(LyricEntry.gap(end, next));
    }
    return out;
  }

  /// The row playing at [pos]: the last one that has started, or -1 before
  /// the first.
  static int indexAt(List<LyricEntry> entries, Duration pos) {
    for (var i = entries.length - 1; i >= 0; i--) {
      if (pos >= entries[i].start) return i;
    }
    return -1;
  }
}

/// Result of a lyrics fetch operation.
class LyricsResult {
  final String? plainLyrics;
  final List<LyricLine>? syncedLines;
  final String source;

  const LyricsResult({
    this.plainLyrics,
    this.syncedLines,
    required this.source,
  });

  bool get hasSyncedLyrics => syncedLines != null && syncedLines!.isNotEmpty;
  bool get hasPlainLyrics => plainLyrics != null && plainLyrics!.isNotEmpty;
  bool get hasAnyLyrics => hasSyncedLyrics || hasPlainLyrics;
}
