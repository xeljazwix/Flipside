import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'apple_lyrics.dart';
import 'lyrics_service.dart';

/// Where a song's lyrics can come from, best first. The lyrics view lists
/// the ones that found the song in this order, and the first one shows
/// unless the listener picks another.
///
/// Apart from LRCLib, these are community-run servers with no published
/// terms or uptime promise, so each request has a short timeout and a
/// failure only removes that source from the list.
enum LyricsSource {
  apple('Apple Music'),
  lyricsPlus('LyricsPlus'),
  lrcRed('lrc.red'),
  unison('Unison'),
  lrcMux('LRCMux'),
  lrcLib('LRCLib'),

  /// Plain text from YouTube Music, used only when nothing else has the
  /// song.
  youtube('YouTube Music');

  final String label;
  const LyricsSource(this.label);

  static LyricsSource? byLabel(String label) {
    for (final s in values) {
      if (s.label == label) return s;
    }
    return null;
  }
}

/// How finely a result is timed.
enum LyricsTiming {
  word('Word by word'),
  line('Synced lines'),
  plain('Plain text');

  final String label;
  const LyricsTiming(this.label);

  static LyricsTiming of(LyricsResult r) {
    final lines = r.syncedLines;
    if (lines == null || lines.isEmpty) return plain;
    return lines.any((l) => l.isWordSynced) ? word : line;
  }
}

/// What a lookup needs to know about the song.
class LyricsQuery {
  final String title;
  final String artist;
  final List<String> artists;
  final String? album;
  final Duration? duration;
  final String? videoId;
  final String? isrc;

  const LyricsQuery({
    required this.title,
    required this.artist,
    this.artists = const [],
    this.album,
    this.duration,
    this.videoId,
    this.isrc,
  });
}

/// The lookups and parsers for the sources other than Apple Music and
/// YouTube Music (those live in [AppleLyrics] and the YouTube service).
class LyricsSources {
  LyricsSources._();

  static const _timeout = Duration(seconds: 10);
  static const _headers = {'User-Agent': 'Flipside/2.0 (music player app)'};

  static Future<String?> _get(Uri uri) async {
    try {
      final r = await http.get(uri, headers: _headers).timeout(_timeout);
      if (r.statusCode != 200) return null;
      return utf8.decode(r.bodyBytes);
    } catch (e) {
      debugPrint('[LyricsSources] ${uri.host}: $e');
      return null;
    }
  }

  static Map<String, String> _songParams(LyricsQuery q, {String titleKey = 'title'}) => {
        titleKey: q.title,
        'artist': q.artist,
        if (q.album != null && q.album!.isNotEmpty) 'album': q.album!,
        if (q.duration != null && q.duration! > Duration.zero) 'duration': '${q.duration!.inSeconds}',
      };

  /// LyricsPlus: Apple Music, Musixmatch and other catalogues behind one
  /// JSON API, word timed for most songs.
  static Future<LyricsResult?> lyricsPlus(LyricsQuery q) async {
    final body = await _get(Uri.https('lyricsplus.binimum.org', '/v2/lyrics/get', _songParams(q)));
    if (body == null) return null;
    try {
      return parseLyricsPlus(jsonDecode(body));
    } catch (_) {
      return null;
    }
  }

  /// lrc.red: Apple Music TTML found by ISRC, or by a title search whose
  /// best hit must match the song's title and length.
  static Future<LyricsResult?> lrcRed(LyricsQuery q) async {
    var isrc = q.isrc;
    if (isrc == null || isrc.isEmpty) {
      final body = await _get(Uri.https('lrc.red', '/match.json', _songParams(q, titleKey: 'track')));
      if (body == null) return null;
      try {
        isrc = pickLrcRedHit(jsonDecode(body), title: q.title, duration: q.duration);
      } catch (_) {
        return null;
      }
      if (isrc == null) return null;
    }
    final ttml = await _get(Uri.https('lrc.red', '/s/${Uri.encodeComponent(isrc)}.ttml'));
    if (ttml == null) return null;
    return _ttml(ttml, LyricsSource.lrcRed);
  }

  /// Unison: TTML looked up by the YouTube video id, or by title and
  /// artist.
  static Future<LyricsResult?> unison(LyricsQuery q) async {
    final params = q.videoId != null
        ? {'v': q.videoId!}
        : {
            ..._songParams(q, titleKey: 'song'),
          };
    var body = await _get(Uri.https('unison.boidu.dev', '/lyrics', params));
    // The video id often names a different upload than the one it knows.
    if (body == null && q.videoId != null) {
      body = await _get(Uri.https('unison.boidu.dev', '/lyrics', _songParams(q, titleKey: 'song')));
    }
    if (body == null) return null;
    try {
      final data = (jsonDecode(body) as Map)['data'];
      final ttml = data is Map ? data['lyrics'] : null;
      return ttml is String ? _ttml(ttml, LyricsSource.unison) : null;
    } catch (_) {
      return null;
    }
  }

  /// LRCMux: several catalogues merged, with word timings where one has
  /// them.
  static Future<LyricsResult?> lrcMux(LyricsQuery q) async {
    final body = await _get(Uri.https('api.lrcmux.dev', '/get', _songParams(q)));
    if (body == null) return null;
    try {
      return parseLrcMux(jsonDecode(body));
    } catch (_) {
      return null;
    }
  }

  static LyricsResult? _ttml(String ttml, LyricsSource source) {
    final r = AppleLyrics.parseTtml(ttml);
    if (r == null) return null;
    return LyricsResult(plainLyrics: r.plainLyrics, syncedLines: r.syncedLines, source: source.label);
  }

  /// The ISRC of the lrc.red hit that is the song: same title (ignoring
  /// version notes) and, when both lengths are known, within 4 seconds.
  @visibleForTesting
  static String? pickLrcRedHit(Object? json, {required String title, Duration? duration}) {
    if (json is! Map || json['hits'] is! List) return null;
    final want = AppleLyrics.normalize(AppleLyrics.stripNotes(title));
    for (final h in json['hits'] as List) {
      if (h is! Map) continue;
      final isrc = h['isrc'];
      final name = h['title'];
      if (isrc is! String || name is! String) continue;
      if (AppleLyrics.normalize(AppleLyrics.stripNotes(name)) != want) continue;
      final len = h['duration'];
      if (duration != null && len is num && (len - duration.inMilliseconds / 1000).abs() > 4) continue;
      return isrc;
    }
    return null;
  }

  /// LyricsPlus JSON: `lyrics` rows with `time`/`duration` in milliseconds
  /// and a `syllabus` of timed pieces; pieces marked `isBackground` are
  /// background vocals.
  @visibleForTesting
  static LyricsResult? parseLyricsPlus(Object? json) {
    if (json is! Map || json['lyrics'] is! List) return null;
    final wordTimed = '${json['type']}'.toLowerCase() == 'word';
    final synced = '${json['type']}'.toLowerCase() != 'none';
    final lines = <LyricLine>[];
    final plain = <String>[];
    for (final row in json['lyrics'] as List) {
      if (row is! Map) continue;
      final start = _ms(row['time']);
      final length = _ms(row['duration']);
      final pieces = row['syllabus'];
      final main = <LyricPiece>[];
      final bg = <LyricPiece>[];
      if (wordTimed && pieces is List) {
        for (final p in pieces) {
          if (p is! Map || p['text'] is! String) continue;
          final at = _ms(p['time']);
          if (at == null) continue;
          final piece = LyricPiece(p['text'] as String, at, at + (_ms(p['duration']) ?? Duration.zero));
          (p['isBackground'] == true ? bg : main).add(piece);
        }
      }
      final text = main.isEmpty ? '${row['text'] ?? ''}'.trim() : null;
      final line = main.isNotEmpty
          ? buildLine(main, end: start != null && length != null ? start + length : null)
          : (text != null && text.isNotEmpty && start != null
              ? LyricLine(timestamp: start, text: text, end: length != null ? start + length : null)
              : null);
      final back = bg.isEmpty ? null : buildLine(bg, stripParens: true);
      if (line == null) {
        if (text != null && text.isNotEmpty) plain.add(text);
        continue;
      }
      plain.add(back == null ? line.text : '${line.text} (${back.text})');
      lines.add(back == null
          ? line
          : LyricLine(timestamp: line.timestamp, text: line.text, end: line.end, words: line.words, background: back));
    }
    if (plain.isEmpty) return null;
    if (!synced || lines.isEmpty) {
      return LyricsResult(plainLyrics: plain.join('\n'), source: LyricsSource.lyricsPlus.label);
    }
    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return LyricsResult(plainLyrics: plain.join('\n'), syncedLines: lines, source: LyricsSource.lyricsPlus.label);
  }

  /// LRCMux JSON: `lines` with `start`/`end` in milliseconds and `words`
  /// timed the same way when the catalogue has them.
  @visibleForTesting
  static LyricsResult? parseLrcMux(Object? json) {
    if (json is! Map || json['lines'] is! List) return null;
    final lines = <LyricLine>[];
    final plain = <String>[];
    for (final row in json['lines'] as List) {
      if (row is! Map) continue;
      final text = '${row['text'] ?? ''}'.trim();
      if (text.isEmpty) continue;
      plain.add(text);
      final start = _ms(row['start']);
      if (start == null) continue;
      final end = _ms(row['end']);
      final words = [
        for (final w in (row['words'] is List ? row['words'] as List : const []))
          if (w is Map && w['text'] is String && _ms(w['start']) != null)
            LyricPiece(w['text'] as String, _ms(w['start'])!, _ms(w['end']) ?? _ms(w['start'])!),
      ];
      lines.add(words.isNotEmpty ? buildLine(words, end: end)! : LyricLine(timestamp: start, text: text, end: end));
    }
    if (plain.isEmpty) return null;
    if (lines.isEmpty) return LyricsResult(plainLyrics: plain.join('\n'), source: LyricsSource.lrcMux.label);
    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return LyricsResult(plainLyrics: plain.join('\n'), syncedLines: lines, source: LyricsSource.lrcMux.label);
  }

  /// LRCLib's `lyricsfile`: a small YAML document whose `lines` entries
  /// carry `text`, `start_ms`, `end_ms` and an optional `words` list of the
  /// same fields. Only that shape is read; anything else gives null.
  static List<LyricLine>? parseLyricsfile(String yaml) {
    final rows = <Map<String, Object?>>[];
    Map<String, Object?>? line;
    Map<String, Object?>? word;
    var inLines = false;
    int? lineIndent;
    var wordIndent = -1;
    for (final raw in const LineSplitter().convert(yaml)) {
      if (raw.trim().isEmpty || raw.trimLeft().startsWith('#')) continue;
      final indent = raw.length - raw.trimLeft().length;
      var t = raw.trim();
      final item = t.startsWith('- ');
      if (indent == 0 && !item) {
        inLines = t == 'lines:';
        line = word = null;
        continue;
      }
      if (!inLines) continue;
      if (item) {
        t = t.substring(2);
        lineIndent ??= indent;
        if (indent == lineIndent) {
          line = {'words': <Map<String, Object?>>[]};
          rows.add(line);
          word = null;
        } else if (line != null) {
          word = {};
          wordIndent = indent;
          (line['words'] as List).add(word);
        }
      }
      final colon = t.indexOf(':');
      if (colon < 0 || line == null) continue;
      final key = t.substring(0, colon).trim();
      if (key == 'words') continue;
      final value = _yamlScalar(t.substring(colon + 1).trim());
      final toWord = word != null && (item ? indent == wordIndent : indent > wordIndent);
      if (!toWord && !item) word = null;
      (toWord ? word! : line)[key] = value;
    }
    final out = <LyricLine>[];
    for (final r in rows) {
      final text = '${r['text'] ?? ''}'.trim();
      final start = _ms(r['start_ms']);
      if (text.isEmpty || start == null) continue;
      final end = _ms(r['end_ms']);
      final words = [
        for (final w in r['words'] as List<Map<String, Object?>>)
          if (w['text'] is String && _ms(w['start_ms']) != null)
            LyricPiece(w['text'] as String, _ms(w['start_ms'])!, _ms(w['end_ms']) ?? _ms(w['start_ms'])!),
      ];
      out.add(words.isNotEmpty ? buildLine(words, end: end)! : LyricLine(timestamp: start, text: text, end: end));
    }
    if (out.isEmpty) return null;
    out.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return out;
  }

  static Object? _yamlScalar(String v) {
    if (v.isEmpty) return null;
    if (v.length >= 2 && v.startsWith('"') && v.endsWith('"')) {
      return v
          .substring(1, v.length - 1)
          .replaceAllMapped(RegExp(r'\\(.)'), (m) => switch (m[1]) { 'n' => '\n', 't' => '\t', final c => c! });
    }
    if (v.length >= 2 && v.startsWith("'") && v.endsWith("'")) {
      return v.substring(1, v.length - 1).replaceAll("''", "'");
    }
    return num.tryParse(v) ?? v;
  }

  static Duration? _ms(Object? v) => v is num ? Duration(milliseconds: v.round()) : null;

  /// A line built from timed pieces: the text is the pieces joined, and each
  /// piece's characters (without its trailing space) become a [LyricWord].
  /// With [stripParens], one pair of parentheses around the whole line is
  /// dropped (background vocals are written "(like this)").
  @visibleForTesting
  static LyricLine? buildLine(List<LyricPiece> pieces, {Duration? end, bool stripParens = false}) {
    var parts = [for (final p in pieces) if (p.text.isNotEmpty) p];
    if (parts.isEmpty) return null;
    if (stripParens) {
      final first = parts.first.text.trimLeft();
      final last = parts.last.text.trimRight();
      if (first.startsWith('(') && last.endsWith(')')) {
        parts = [...parts];
        parts[0] = parts[0].withText(first.substring(1));
        final i = parts.length - 1;
        parts[i] = parts[i].withText(parts[i].text.trimRight().substring(0, parts[i].text.trimRight().length - 1));
      }
    }
    final buf = StringBuffer();
    final words = <LyricWord>[];
    for (final p in parts) {
      var text = p.text;
      if (buf.isEmpty) text = text.trimLeft();
      final from = buf.length;
      buf.write(text);
      final sung = text.trimRight().length;
      if (sung > 0) {
        words.add(LyricWord(startChar: from, endChar: from + sung, start: p.start, end: p.end));
      }
    }
    final full = buf.toString();
    final trimmed = full.trimRight();
    if (trimmed.isEmpty) return null;
    return LyricLine(
      timestamp: parts.first.start,
      end: end ?? parts.last.end,
      text: trimmed,
      words: [
        for (final w in words)
          if (w.startChar < trimmed.length)
            w.endChar <= trimmed.length
                ? w
                : LyricWord(startChar: w.startChar, endChar: trimmed.length, start: w.start, end: w.end),
      ],
    );
  }
}

/// One timed piece of a line, as a source gives it.
class LyricPiece {
  final String text;
  final Duration start;
  final Duration end;
  const LyricPiece(this.text, this.start, this.end);
  LyricPiece withText(String t) => LyricPiece(t, start, end);
}
