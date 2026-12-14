import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'lyrics_service.dart';

/// Apple Music lyrics, word by word for most popular songs:
///
/// 1. The song is found in Apple's catalog with the public iTunes Search
///    API (title, artist and length must match).
/// 2. Its lyrics come as TTML from the Paxsenix lyrics proxy
///    (lyrics.paxsenix.org). That service is a third party, not Apple: it
///    can stop working at any time, and then LRCLib takes over.
///
/// Results, and songs Apple Music has no lyrics for, are kept in memory for
/// the session. A request that fails is not remembered, so the song is
/// tried again.
class AppleLyrics {
  AppleLyrics._();
  static final instance = AppleLyrics._();

  static const _timeout = Duration(seconds: 15);
  static const _ua =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36';

  final Map<String, LyricsResult?> _cache = {};
  final Map<String, Future<LyricsResult?>> _inFlight = {};

  /// [artists] are the song's separate artist names, when known. A second call
  /// for a song still loading joins the first.
  Future<LyricsResult?> fetch({
    required String title,
    required String artist,
    List<String> artists = const [],
    Duration? duration,
  }) {
    final key = '${normalize(artist)}|${normalize(title)}';
    if (_cache.containsKey(key)) return Future.value(_cache[key]);
    return _inFlight[key] ??= () async {
      try {
        return await _fetch(key, title, artist, artists, duration);
      } finally {
        _inFlight.remove(key);
      }
    }();
  }

  Future<LyricsResult?> _fetch(
      String key, String title, String artist, List<String> artists, Duration? duration) async {
    try {
      final id = await _findSongId(title, artist, artists, duration);
      if (id == null) return null;
      if (id == 0) return _cache[key] = null; // not in Apple's catalog
      http.Response? r;
      // One more try after a failed request: the proxy fetches a song it
      // has not seen before from Apple first, which can be slow.
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          r = await http.get(
            Uri.parse('https://lyrics.paxsenix.org/apple-music/lyrics?id=$id&ttml=true'),
            headers: {'User-Agent': _ua},
          ).timeout(_timeout);
          if (r.statusCode == 200 || r.statusCode == 404) break;
        } catch (e) {
          if (attempt == 1) rethrow;
        }
      }
      if (r == null) return null;
      if (r.statusCode == 404) return _cache[key] = null;
      if (r.statusCode != 200) {
        debugPrint('[AppleLyrics] lyrics request failed: ${r.statusCode}');
        return null;
      }
      final body = utf8.decode(r.bodyBytes).trim();
      var ttml = body;
      if (!body.startsWith('<')) {
        final j = jsonDecode(body);
        ttml = j is Map && j['content'] is String ? j['content'] as String : '';
      }
      final parsed = parseTtml(ttml);
      debugPrint('[AppleLyrics] $artist / $title: '
          '${parsed == null ? 'none' : parsed.hasSyncedLyrics ? '${parsed.syncedLines!.first.isWordSynced ? 'word' : 'line'} synced' : 'plain'}');
      // An answer without lyrics in it may be a passing proxy error: not
      // remembered, so the next play asks again.
      if (parsed == null) return null;
      return _cache[key] = parsed;
    } catch (e) {
      debugPrint('[AppleLyrics] failed: $e');
      return null;
    }
  }

  /// The song's Apple Music id; 0 when Apple's catalog answered and has no
  /// such song; null when the search failed.
  Future<int?> _findSongId(
      String title, String artist, List<String> artists, Duration? duration) async {
    final primary = artists.isNotEmpty ? artists.first : artist;
    final r = await http.get(
      Uri.https('itunes.apple.com', '/search', {
        'term': '${stripNotes(title)} $primary',
        'entity': 'song',
        'limit': '15',
        'country': 'us',
      }),
    ).timeout(_timeout);
    if (r.statusCode != 200) return null;
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final results = j is Map ? j['results'] : null;
    if (results is! List) return null;
    return pickSong(results.whereType<Map>().toList(),
            title: title, artist: artist, artists: artists, duration: duration) ??
        0;
  }

/// The iTunes Search result that is this song, or null when none is
  /// close enough: the title and the artist must both match, and a length
  /// more than 10 s off (when known) rules a result out.
  @visibleForTesting
  static int? pickSong(
    List<Map> results, {
    required String title,
    required String artist,
    List<String> artists = const [],
    Duration? duration,
  }) {
    final wantTitle = normalize(stripNotes(title));
    // Every name the song is credited to: "Drake, 21 Savage" on YouTube is
    // "Drake & 21 Savage" on Apple Music, so each one is checked alone too.
    final wantArtists = <String>{
      normalize(artist),
      for (final a in artists) normalize(a),
      for (final part in artist.split(RegExp(r'\s*(?:,|&|\bx\b|\bfeat\.?|\bft\.?|\band\b)\s*',
          caseSensitive: false)))
        normalize(part),
    }..removeWhere((a) => a.isEmpty);
    int? best;
    var bestScore = 0;
    for (final r in results) {
      final id = r['trackId'];
      if (id is! int) continue;
      final t = normalize(stripNotes('${r['trackName'] ?? ''}'));
      final a = normalize('${r['artistName'] ?? ''}');
      if (t.isEmpty || a.isEmpty) continue;
      var score = 0;
      if (t == wantTitle) {
        score += 20;
      } else if (t.contains(wantTitle) || wantTitle.contains(t)) {
        score += 10;
      } else {
        continue;
      }
      if (wantArtists.contains(a)) {
        score += 15;
      } else if (wantArtists.any((w) => _hasName(a, w) || _hasName(w, a))) {
        score += 8;
      } else {
        continue;
      }
      // A live, remixed or acoustic take has other timings: prefer the
      // studio version unless that take is what is playing.
      final rawTitle = '${r['trackName'] ?? ''}'.toLowerCase();
      final wantRaw = title.toLowerCase();
      if (_versionMarker.hasMatch(rawTitle) && !_versionMarker.hasMatch(wantRaw)) {
        score -= 15;
      }
      final ms = r['trackTimeMillis'];
      if (duration != null && duration > Duration.zero && ms is int) {
        final diff = (ms - duration.inMilliseconds).abs();
        if (diff > 10000) continue;
        score += diff < 3000 ? 10 : 5;
      }
      if (score > bestScore) {
        best = id;
        bestScore = score;
      }
    }
    return best;
  }

  static bool _hasName(String whole, String part) =>
      part.isNotEmpty && ' $whole '.contains(' $part ');

  static final _versionMarker =
      RegExp(r'\b(live|remix|acoustic|instrumental|karaoke|sped up|slowed|demo)\b');

  static String normalize(String s) => s
      .toLowerCase()
      .replaceAll('&', 'and')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  /// Drops "(feat. …)", "[Remastered]", " - Single" and the like.
  static String stripNotes(String s) => s
      .replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '')
      .replaceAll(RegExp(r'\s+-\s+.*$'), '')
      .trim();

/// Apple Music lyrics TTML as a [LyricsResult]: word-synced lines
  /// (`itunes:timing="Word"`), line-synced lines ("Line"), or plain text
  /// ("None"). Background vocals (`ttm:role="x-bg"`) become the line's
  /// [LyricLine.background], without their surrounding parentheses;
  /// translations and romanizations are left out. Null when the document
  /// has no lyrics.
  /// Also used for the other TTML sources (lrc.red, Unison).
  static LyricsResult? parseTtml(String ttml) {
    final bodyAt = ttml.indexOf('<body');
    if (bodyAt < 0) return null;
    final body = ttml.substring(bodyAt);
    final timing = RegExp(r'(?:itunes|lrc):timing="(\w+)"').firstMatch(ttml)?.group(1)?.toLowerCase();

    final lines = <LyricLine>[];
    final plain = <String>[];
    var synced = timing != 'none';
    for (final p in RegExp(r'<p\b([^>]*)>(.*?)</p>', dotAll: true).allMatches(body)) {
      final attrs = p.group(1)!;
      final begin = parseTime(_attr(attrs, 'begin'));
      final end = parseTime(_attr(attrs, 'end'));
      var (main, bg) = _parseLine(p.group(2)!, wordTimed: timing == 'word');
      // A line of only background vocals is shown as a line of its own.
      if (main.text.isEmpty) (main, bg) = (bg, (text: '', words: const <LyricWord>[]));
      if (main.text.isEmpty) continue;
      plain.add(bg.text.isEmpty ? main.text : '${main.text} (${bg.text})');
      if (begin == null) {
        synced = false;
        continue;
      }
      lines.add(LyricLine(
        timestamp: begin,
        end: end,
        text: main.text,
        words: main.words,
        background: bg.text.isEmpty
            ? null
            : LyricLine(
                timestamp: bg.words.isEmpty ? begin : bg.words.first.start,
                end: end,
                text: bg.text,
                words: bg.words,
              ),
      ));
    }
    if (plain.isEmpty) return null;
    if (!synced || lines.isEmpty) {
      return LyricsResult(plainLyrics: plain.join('\n'), source: 'Apple Music');
    }
    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return LyricsResult(plainLyrics: plain.join('\n'), syncedLines: lines, source: 'Apple Music');
  }

  static (_Part, _Part) _parseLine(String inner, {required bool wordTimed}) {
    final mainText = StringBuffer();
    final mainWords = <LyricWord>[];
    final bgText = StringBuffer();
    final bgWords = <LyricWord>[];
    // Open spans: their timing, whether their text is left out, and
    // whether they are background vocals.
    final stack = <({Duration? begin, Duration? end, bool skip, bool bg})>[];
    final token = RegExp(r'<(/?)(\w+(?::\w+)?)([^>]*?)(/?)>|([^<]+)', dotAll: true);
    for (final m in token.allMatches(inner)) {
      final inBg = stack.any((s) => s.bg);
      final text = inBg ? bgText : mainText;
      final words = inBg ? bgWords : mainWords;
      final raw = m.group(5);
      if (raw != null) {
        if (stack.any((s) => s.skip)) continue;
        final piece = _unescape(raw);
        final timed = stack.lastWhere(
          (s) => s.begin != null,
          orElse: () => (begin: null, end: null, skip: false, bg: false),
        );
        if (wordTimed && timed.begin != null && piece.trim().isNotEmpty) {
          // Leading spaces belong between words, not to the word.
          final lead = piece.length - piece.trimLeft().length;
          final word = piece.trim();
          text.write(piece.substring(0, lead));
          final start = text.length;
          text.write(word);
          words.add(LyricWord(
            startChar: start,
            endChar: text.length,
            start: timed.begin!,
            end: timed.end ?? timed.begin!,
          ));
          text.write(piece.substring(lead + word.length));
        } else {
          text.write(piece.replaceAll(RegExp(r'\s+'), ' '));
        }
        continue;
      }
      final closing = m.group(1) == '/';
      final selfClosing = m.group(4) == '/';
      final name = m.group(2)!;
      if (name == 'br' && !closing) {
        text.write(' ');
        continue;
      }
      if (name != 'span') continue;
      if (closing) {
        if (stack.isNotEmpty) stack.removeLast();
        continue;
      }
      if (selfClosing) continue;
      final attrs = m.group(3)!;
      final role = _attr(attrs, 'ttm:role');
      if (role == 'x-bg' && bgText.isNotEmpty && !bgText.toString().endsWith(' ')) {
        bgText.write(' ');
      }
      stack.add((
        begin: parseTime(_attr(attrs, 'begin')),
        end: parseTime(_attr(attrs, 'end')),
        skip: role == 'x-translation' || role == 'x-roman',
        bg: role == 'x-bg',
      ));
    }
    return (_tidy(mainText.toString(), mainWords), _unwrap(_tidy(bgText.toString(), bgWords)));
  }

  /// Collapses runs of spaces and trims, keeping the word positions right.
  static _Part _tidy(String src, List<LyricWord> words) {
    final out = StringBuffer();
    final map = List<int>.filled(src.length + 1, 0);
    var lastSpace = true; // drops leading spaces
    for (var i = 0; i < src.length; i++) {
      map[i] = out.length;
      final ch = src[i];
      final space = ch.trim().isEmpty;
      if (space && lastSpace) continue;
      out.write(space ? ' ' : ch);
      lastSpace = space;
    }
    map[src.length] = out.length;
    var result = out.toString();
    if (result.endsWith(' ')) result = result.substring(0, result.length - 1);
    return (
      text: result,
      words: [
        for (final w in words)
          LyricWord(
            startChar: map[w.startChar],
            endChar: map[w.endChar].clamp(0, result.length),
            start: w.start,
            end: w.end,
          ),
      ],
    );
  }

  static _Part _unwrap(_Part p) {
    final t = p.text;
    if (t.length < 3 || !t.startsWith('(') || !t.endsWith(')')) return p;
    final inner = t.substring(1, t.length - 1).trim();
    if (inner.contains('(') || inner.contains(')')) return p;
    // Characters dropped at the front: the parenthesis and any spaces.
    final cut = t.length - t.substring(1).trimLeft().length;
    return (
      text: inner,
      words: [
        for (final w in p.words)
          LyricWord(
            startChar: (w.startChar - cut).clamp(0, inner.length),
            endChar: (w.endChar - cut).clamp(0, inner.length),
            start: w.start,
            end: w.end,
          ),
      ],
    );
  }

  static String? _attr(String attrs, String name) =>
      RegExp('(?:^|\\s)${RegExp.escape(name)}="([^"]*)"').firstMatch(attrs)?.group(1);

  static String _unescape(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode(int.parse(m.group(1)!)))
      .replaceAll('&amp;', '&');

  /// A TTML clock time: "5.347", "3:20.690" or "00:01:02.5" (hours,
  /// minutes, seconds).
  @visibleForTesting
  static Duration? parseTime(String? s) {
    if (s == null || s.isEmpty) return null;
    final parts = s.split(':');
    final secs = double.tryParse(parts.last);
    if (secs == null) return null;
    var ms = (secs * 1000).round();
    var unit = 60000;
    for (final p in parts.reversed.skip(1)) {
      final v = int.tryParse(p);
      if (v == null) return null;
      ms += v * unit;
      unit *= 60;
    }
    return Duration(milliseconds: ms);
  }
}

typedef _Part = ({String text, List<LyricWord> words});
