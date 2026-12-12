import 'dart:math' as math;

/// One parsed song entry from JioSaavn's `search.getResults` payload.
class JioSaavnCandidate {
  final String id;
  final String title;
  final List<String> artists;
  final String? album;
  final Duration? duration;
  final String encryptedMediaUrl;
  final bool has320kbps;
  final bool isProOnly;

  /// JioSaavn often lists a clean edit next to the explicit original, with
  /// the same title, artists and length.
  final bool isExplicit;

  const JioSaavnCandidate({
    required this.id,
    required this.title,
    required this.artists,
    this.album,
    this.duration,
    required this.encryptedMediaUrl,
    this.has320kbps = false,
    this.isProOnly = false,
    this.isExplicit = false,
  });

  String get artistDisplay => artists.join(', ');
}

/// Parsing, URL rewriting and matching for JioSaavn search results.
class JioSaavnParser {
  JioSaavnParser._();

  static final _qualitySuffixRe = RegExp(r'_(48|96|160|320)\.(mp4|aac|m4a|mp3)$');

  static List<JioSaavnCandidate> parseSearchResults(Map<String, dynamic> root) {
    final results = root['results'];
    if (results is! List) return const [];

    final out = <JioSaavnCandidate>[];
    for (final raw in results) {
      if (raw is! Map) continue;
      final id = raw['id']?.toString().trim() ?? '';
      final title = unescapeHtml(raw['title']?.toString() ?? '').trim();
      final info = raw['more_info'];
      if (id.isEmpty || title.isEmpty || info is! Map) continue;

      final encUrl = info['encrypted_media_url']?.toString().trim() ?? '';
      if (encUrl.isEmpty) continue;

      final rights = info['rights'];
      final rightsCode = rights is Map ? rights['code']?.toString() ?? '' : '';
      final rightsReason = rights is Map ? rights['reason']?.toString() ?? '' : '';
      final isProOnly =
          rightsCode == '1' || rightsReason.toLowerCase().contains('pro only');

      final secs = int.tryParse(info['duration']?.toString() ?? '');
      final artists = _extractArtists(info);
      final has320 = info['320kbps']?.toString().toLowerCase() == 'true';
      final explicit = raw['explicit_content']?.toString() == '1';

      out.add(JioSaavnCandidate(
        id: id,
        title: title,
        artists: artists,
        album: unescapeHtml(info['album']?.toString() ?? '').trim().nilIfEmpty,
        duration: secs != null && secs > 0 ? Duration(seconds: secs) : null,
        encryptedMediaUrl: encUrl,
        has320kbps: has320,
        isProOnly: isProOnly,
        isExplicit: explicit,
      ));
    }
    return out;
  }

  static List<String> _extractArtists(Map info) {
    final seen = <String>{};
    final out = <String>[];

    void addName(dynamic raw) {
      final cleaned = unescapeHtml(raw?.toString() ?? '').trim();
      if (cleaned.isEmpty) return;
      if (seen.add(cleaned.toLowerCase())) out.add(cleaned);
    }

    final map = info['artistMap'];
    if (map is Map) {
      for (final key in const ['primary_artists', 'featured_artists']) {
        final list = map[key];
        if (list is List) {
          for (final entry in list) {
            if (entry is Map) addName(entry['name']);
          }
        }
      }
      if (out.isEmpty && map['artists'] is List) {
        for (final entry in map['artists'] as List) {
          if (entry is Map && entry['role'] == 'singer') {
            addName(entry['name']);
          }
        }
      }
    }

    if (out.isEmpty) {
      final music = info['music']?.toString() ?? '';
      for (final part in music.split(',')) {
        addName(part);
      }
    }
    return out;
  }

  /// Rewrites a decrypted JioSaavn CDN URL (typically `_96.mp4`) to [kbps]
  /// (`320` by default). Returns null if the result is not an HTTP(S) URL.
  static String? rewriteBitrateUrl(String decryptedUrl, {int kbps = 320}) {
    final trimmed = decryptedUrl.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return null;
    }
    if (_qualitySuffixRe.hasMatch(trimmed)) {
      return trimmed.replaceFirstMapped(
        _qualitySuffixRe,
        (m) => '_$kbps.${m.group(2)}',
      );
    }
    if (trimmed.contains('_96.')) {
      return trimmed.replaceFirst('_96.', '_$kbps.');
    }
    return trimmed;
  }

  static String unescapeHtml(String input) {
    if (!input.contains('&')) return input;
    return input
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }
}

/// Scores JioSaavn search candidates against a target track's metadata.
class JioSaavnMatcher {
  JioSaavnMatcher._();

  static const int minScore = 75;
  static const int _maxDurationDeltaMs = 8000;

  static const _stopWords = {
    'the', 'a', 'an', 'of', 'and', 'feat', 'ft', 'featuring',
    'with', 'to', 'in', 'for', 'on', 'by', 'at', 'from',
  };

  static const _versionModifiers = [
    'live',
    'remix',
    'acoustic',
    'instrumental',
    'demo',
    'unplugged',
    'lofi',
    'lo-fi',
  ];

  static const _disallowedVariants = [
    'karaoke',
    'tribute',
    'cover',
    'slowed',
    'reverb',
    'sped up',
    'speed up',
    'nightcore',
    '8d',
    'backing track',
    'instrumental version',
    'in the style of',
    'originally performed',
  ];

  static String cleanQueryTitle(String title) {
    return title
        .replaceAll(
          RegExp(
            r'\s*[\(\[]\s*(official\s*(music\s*)?(video|audio)|lyrics?\s*video|visualizer|audio|hd|4k|mv)\s*[\)\]]',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'\s+by\s+.*$', caseSensitive: false), '')
        .trim();
  }

  static String cleanQueryArtist(String artist) {
    return artist
        .replaceAll(RegExp(r'\s*-\s*topic$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*vevo$', caseSensitive: false), '')
        .trim();
  }

  /// Picks the highest-scoring playable candidate above [minScore], or null.
  ///
  /// With [explicit], an explicit version that matches wins over any clean
  /// one, and a clean edit is only used when no explicit version matches
  /// (the song has none). Without it, explicit versions are never picked.
  static JioSaavnCandidate? pickBest(
    List<JioSaavnCandidate> candidates, {
    required String wantedTitle,
    List<String> wantedArtists = const [],
    Duration? wantedDuration,
    bool explicit = true,
  }) {
    JioSaavnCandidate? best;
    var bestScore = minScore - 1;
    var bestExplicit = false;

    for (final c in candidates) {
      if (c.isProOnly || c.encryptedMediaUrl.isEmpty) continue;
      if (!explicit && c.isExplicit) continue;
      final s = scoreCandidate(
        wantedTitle: wantedTitle,
        wantedArtists: wantedArtists,
        wantedDuration: wantedDuration,
        candidate: c,
      );
      if (s < minScore) continue;
      final better = explicit && c.isExplicit != bestExplicit
          ? c.isExplicit
          : s > bestScore;
      if (best == null || better) {
        bestScore = s;
        best = c;
        bestExplicit = c.isExplicit;
      }
    }
    return best;
  }

  static int scoreCandidate({
    required String wantedTitle,
    required List<String> wantedArtists,
    required JioSaavnCandidate candidate,
    Duration? wantedDuration,
  }) {
    final wNormFull = _normalize(wantedTitle);
    final cNormFull = _normalize(candidate.title);
    final cArtistNorm = _normalize(candidate.artistDisplay);

    for (final bad in _disallowedVariants) {
      final padded = ' $bad ';
      if (' $cArtistNorm '.contains(padded)) return -1;
      if (' $cNormFull '.contains(padded) && !' $wNormFull '.contains(padded)) {
        return -1;
      }
    }

    for (final mod in _versionModifiers) {
      final padded = ' $mod ';
      if (' $wNormFull '.contains(padded) != ' $cNormFull '.contains(padded)) {
        return -1;
      }
    }

    final wBase = _normalizeTitle(wantedTitle);
    final cBase = _normalizeTitle(candidate.title);
    if (wBase.isEmpty || cBase.isEmpty) return -1;

    // Title agreement (max 50 pts)
    final wTokens = _tokens(wBase);
    final cTokens = _tokens(cBase);
    final titleOverlap = wBase == cBase ? 1.0 : _overlap(wTokens, cTokens);
    if (wTokens.length <= 2 && titleOverlap < 0.80 && wBase != cBase) return -1;
    if (titleOverlap < 0.70) return -1;

    final titlePts = titleOverlap >= 0.95
        ? 50
        : (titleOverlap >= 0.80 ? 40 : 30);

    // Artist agreement (max 30 pts)
    final cleanedWantedArtists = wantedArtists
        .map((a) => _normalize(cleanQueryArtist(a)))
        .where((a) => a.isNotEmpty)
        .toList();

    final int artistPts;
    if (cleanedWantedArtists.isNotEmpty) {
      if (candidate.artists.isEmpty) return -1;
      final candidateArtistNorms = candidate.artists
          .map(_normalize)
          .where((a) => a.isNotEmpty)
          .toList();
      if (candidateArtistNorms.isEmpty) return -1;

      var maxOverlap = 0.0;
      for (final wa in cleanedWantedArtists) {
        final wArtTok = _tokens(wa);
        for (final ca in candidateArtistNorms) {
          final sim = wa == ca ? 1.0 : _overlap(wArtTok, _tokens(ca));
          if (sim > maxOverlap) maxOverlap = sim;
        }
        final combinedSim = _overlap(wArtTok, _tokens(candidateArtistNorms.join(' ')));
        if (combinedSim > maxOverlap) maxOverlap = combinedSim;
      }
      if (maxOverlap < 0.60) return -1;
      artistPts = maxOverlap >= 0.90 ? 30 : (maxOverlap >= 0.75 ? 25 : 20);
    } else {
      artistPts = 15;
    }

    // Duration agreement (max 20 pts)
    var durationPts = 5;
    final cd = candidate.duration;
    if (wantedDuration != null &&
        cd != null &&
        wantedDuration.inMilliseconds > 0 &&
        cd.inMilliseconds > 0) {
      final deltaMs = (wantedDuration.inMilliseconds - cd.inMilliseconds).abs();
      if (deltaMs > _maxDurationDeltaMs) return -1;
      durationPts = deltaMs <= 3000 ? 20 : (deltaMs <= 6000 ? 10 : 0);
    }

    return titlePts + artistPts + durationPts;
  }

  static String _normalize(String s) {
    return JioSaavnParser.unescapeHtml(s)
        .toLowerCase()
        .replaceAll('&', ' and ')
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _normalizeTitle(String s) {
    final stripped = JioSaavnParser.unescapeHtml(s)
        .replaceAll(
          RegExp(
            r'\s*[\(\[][^\)\]]*\b(remaster|remastered|anniversary|deluxe|version|edition|bonus|explicit|clean|official|audio|video|from)\b[^\)\]]*[\)\]]',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'\s*-\s*[^-\n]*\b(remaster|remastered|anniversary|deluxe|version|edition|bonus|explicit|clean|official|audio|video)\b.*$',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(r'\s*[\(\[]\s*(feat\.?|ft\.?|featuring)\b.*?[\)\]]',
              caseSensitive: false),
          ' ',
        );

    return _normalize(stripped)
        .replaceAll(RegExp(r'\b(feat|ft|featuring)\b.*$'), '')
        .replaceAll(
          RegExp(
            r'\b(explicit|clean|remaster|remastered|anniversary|deluxe|edition|audio|official|video|mv|hd|4k)\b',
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\b(19|20)\d{2}\b'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static Set<String> _tokens(String norm) => norm
      .split(' ')
      .where((w) => w.length >= 2 && !_stopWords.contains(w))
      .toSet();

  static double _overlap(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0.0;
    final shared = a.intersection(b).length;
    return shared / math.max(a.length, b.length);
  }
}

extension _StringNilExt on String {
  String? get nilIfEmpty => isEmpty ? null : this;
}
