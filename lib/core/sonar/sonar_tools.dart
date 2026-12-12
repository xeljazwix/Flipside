import 'dart:convert';

import '../models/music_models.dart';
import 'sonar_models.dart';
import 'sonar_wire.dart';

class SonarTools {
  SonarTools._();

  static const search = 'search_music';
  static const details = 'get_details';
  static const library = 'get_library';
  static const show = 'show_results';
  static const draft = 'draft_playlist';
  static const wiki = 'search_wikipedia';
  static const news = 'search_news';
  static const web = 'search_web';
  static const releases = 'latest_releases';
  static const findImages = 'find_images';
  static const showImages = 'show_images';
  static const ask = 'ask_choice';

  static const display = {show, draft, showImages, ask};

  static const noMoreLookups = '{"error": "No more lookups in this answer. Show what you '
      'already found now: show_results with ids from the earlier results (and '
      'show_images, ask_choice or draft_playlist if they fit)."}';

  static const maxPictures = 6;
  static const maxChoices = 6;

  static const maxCards = 12;

  static const maxDraftSongs = 100;

  static List<SonarToolSpec> specs({required bool library, bool lookups = false, bool webSearch = false}) => [
    const SonarToolSpec(
      search,
      'Search YouTube Music. Returns songs, albums, artists or playlists, '
      'each with an id to use with show_results and get_details.',
      {
        'type': 'object',
        'properties': {
          'query': {
            'type': 'string',
            'description': 'What to look for, e.g. "Teardrop Massive Attack" or "rainy day jazz".',
          },
          'type': {
            'type': 'string',
            'enum': ['songs', 'albums', 'artists', 'playlists'],
            'description': 'The kind of results. Default: songs.',
          },
          'limit': {'type': 'integer', 'description': 'How many results, 1 to 10. Default: 6.'},
        },
        'required': ['query'],
      },
    ),
    const SonarToolSpec(
      details,
      "Open an album, playlist or artist by id: an album's or playlist's "
      "songs, or an artist's top songs, albums, singles and related "
      'artists.',
      {
        'type': 'object',
        'properties': {
          'type': {
            'type': 'string',
            'enum': ['album', 'playlist', 'artist'],
          },
          'id': {'type': 'string', 'description': 'The id a tool returned.'},
        },
        'required': ['type', 'id'],
      },
    ),
    if (lookups)
      const SonarToolSpec(
        wiki,
        'Look facts up on Wikipedia: an artist\'s story, when an album came '
        'out, what a genre is, who produced a song. Returns the opening '
        'of the best matching articles. It has no news from the last '
        'few weeks.',
        {
          'type': 'object',
          'properties': {
            'query': {
              'type': 'string',
              'description': 'What to look up, e.g. "Views Drake album" or "shoegaze".',
            },
          },
          'required': ['query'],
        },
      ),
    if (lookups && webSearch)
      const SonarToolSpec(
        web,
        'Search the whole web: forums, Reddit, reviews, interviews, lyrics '
        'sites, anything Wikipedia does not cover (what a song samples, what '
        'people say it sounds like, backstories). Returns titles, snippets '
        'and links. Use precise words, and site:reddit.com to read what '
        'listeners say.',
        {
          'type': 'object',
          'properties': {
            'query': {'type': 'string', 'description': 'What to search for.'},
            'within': {
              'type': 'string',
              'enum': ['day', 'week', 'month', 'year'],
              'description': 'Only pages from this recent period.',
            },
          },
          'required': ['query'],
        },
      ),
    if (lookups) ...[
      const SonarToolSpec(
        news,
        'Search recent news headlines (Google News): tours, announcements, '
        'awards, anything that happened lately. Returns headlines with '
        'their source and date.',
        {
          'type': 'object',
          'properties': {
            'query': {'type': 'string', 'description': 'What to look for, e.g. "Drake".'},
            'within': {
              'type': 'string',
              'enum': ['day', 'week', 'month', 'year'],
              'description': 'Only news from this recent period. Default: month.',
            },
          },
          'required': ['query'],
        },
      ),
      const SonarToolSpec(
        releases,
        "An artist's newest albums, EPs and singles with their release "
        'dates (from Deezer). Use it for "what\'s new from…" questions, '
        'then search_music for the ones to show.',
        {
          'type': 'object',
          'properties': {
            'artist': {'type': 'string', 'description': "The artist's name."},
          },
          'required': ['artist'],
        },
      ),
    ],
    if (lookups)
      const SonarToolSpec(
        findImages,
        'Find pictures of an artist, a band, a place or a scene, to show with '
        'show_images. Returns picture ids with captions. Photos of artists '
        'and album covers from the music tools need no search: show_images '
        'takes their type:id directly.',
        {
          'type': 'object',
          'properties': {
            'query': {'type': 'string', 'description': 'What the pictures should show, e.g. "Drake".'},
          },
          'required': ['query'],
        },
      ),
    if (library)
      const SonarToolSpec(
        SonarTools.library,
        "Read the listener's library (YouTube Music and Spotify): liked "
        'songs, saved playlists, saved albums or followed artists. Only '
        'when they ask about their own music or for picks based on their '
        'taste; never to find music like a song they named.',
        {
          'type': 'object',
          'properties': {
            'section': {
              'type': 'string',
              'enum': ['liked_songs', 'playlists', 'albums', 'artists'],
            },
            'limit': {'type': 'integer', 'description': 'How many, newest first. Default: 30, at most 100.'},
          },
          'required': ['section'],
        },
      ),
    const SonarToolSpec(
      show,
      'Show music to the listener as cards they can tap to play or open. '
      'Use ids exactly as the other tools returned them. Songs marked '
      '"known" (the listener liked or played them lately) are left out '
      'unless include_known is true.',
      {
        'type': 'object',
        'properties': {
          'include_known': {
            'type': 'boolean',
            'description': 'Show songs the listener already knows. Only when they ask for their own music.',
          },
          'title': {'type': 'string', 'description': 'A short title for the group, e.g. "Late night drive".'},
          'items': {
            'type': 'array',
            'description': 'The items in the order to show them, at most 12.',
            'items': {
              'type': 'object',
              'properties': {
                'type': {
                  'type': 'string',
                  'enum': ['song', 'album', 'artist', 'playlist'],
                },
                'id': {'type': 'string'},
              },
              'required': ['type', 'id'],
            },
          },
        },
        'required': ['items'],
      },
    ),
    const SonarToolSpec(
      showImages,
      'Show pictures in your message: an artist photo when talking about '
      'an artist, covers when talking about albums, pictures from '
      'find_images or search_wikipedia. Takes picture ids from those '
      'tools, or an item as type:id from the music tools (e.g. '
      '"artist:UC123", "album:MPRE456").',
      {
        'type': 'object',
        'properties': {
          'images': {
            'type': 'array',
            'description': 'At most $maxPictures, in the order to show them.',
            'items': {
              'type': 'object',
              'properties': {
                'id': {'type': 'string'},
                'caption': {'type': 'string', 'description': 'A few words under the picture.'},
              },
              'required': ['id'],
            },
          },
        },
        'required': ['images'],
      },
    ),
    const SonarToolSpec(
      ask,
      'Ask the listener a question with choices to tap; they can also type '
      'their own answer (Other). Use it to learn their mood, taste, '
      'era or purpose before picking music, or to offer next steps. '
      'Their answer arrives as their next message, so the answer ends '
      'here.',
      {
        'type': 'object',
        'properties': {
          'question': {'type': 'string', 'description': 'One short question.'},
          'options': {
            'type': 'array',
            'description': '2 to $maxChoices short choices (a few words each).',
            'items': {'type': 'string'},
          },
          'multiple': {'type': 'boolean', 'description': 'Let them pick more than one. Default: false.'},
        },
        'required': ['question', 'options'],
      },
    ),
    SonarToolSpec(
      draft,
      'Propose a playlist: a new one, or songs to add to one of the '
      "listener's own playlists. The listener sees a draft and decides "
      'whether to save it; nothing changes before that.',
      {
        'type': 'object',
        'properties': {
          'title': {
            'type': 'string',
            'description': "The new playlist's title. Not needed when adding to an existing playlist.",
          },
          'description': {'type': 'string', 'description': 'One short line about the new playlist.'},
          'song_ids': {
            'type': 'array',
            'description':
                'Ids of songs the other tools returned, in playlist order, '
                'at most $maxDraftSongs.',
            'items': {'type': 'string'},
          },
          if (library)
            'playlist_id': {
              'type': 'string',
              'description':
                  "To add to one of the listener's playlists instead: its id "
                  'from get_library.',
            },
        },
        'required': ['song_ids'],
      },
    ),
  ];

static const wikiArticles = 3;
  static const wikiChars = 900;

  static Uri wikiUri(String query) => Uri.https('en.wikipedia.org', '/w/api.php', {
    'action': 'query',
    'format': 'json',
    'formatversion': '2',
    'generator': 'search',
    'gsrsearch': query,
    'gsrlimit': '$wikiArticles',
    'prop': 'extracts|info|pageimages',
    'piprop': 'thumbnail',
    'pithumbsize': '640',
    'exintro': '1',
    'explaintext': '1',
    'exlimit': '$wikiArticles',
    'inprop': 'url',
    'redirects': '1',
  });

  static String wikiResults(Object? json, {String Function(SonarPicture)? picture}) {
    final pages = json is Map && json['query'] is Map ? (json['query'] as Map)['pages'] : null;
    final list = [
      if (pages is List)
        for (final p in pages)
          if (p is Map && p['title'] is String) p,
    ]..sort((a, b) => ((a['index'] as num?) ?? 99).compareTo((b['index'] as num?) ?? 99));
    final results = [
      for (final p in list)
        if ('${p['extract'] ?? ''}'.trim().isNotEmpty)
          {
            'title': p['title'],
            'summary': _cutText('${p['extract']}'.trim(), wikiChars),
            if (p['fullurl'] is String) 'url': p['fullurl'],
            if (picture != null && _wikiThumb(p) != null)
              'picture_id': picture(
                SonarPicture(_wikiThumb(p)!, caption: p['title'] as String, source: 'Wikipedia'),
              ),
          },
    ];
    if (results.isEmpty) {
      return jsonEncode({
        'results': [],
        'note': 'Nothing on Wikipedia. Try other words, or answer without it.',
      });
    }
    return jsonEncode({'results': results});
  }

  static String? _wikiThumb(Map p) {
    final t = p['thumbnail'];
    final url = t is Map ? t['source'] : null;
    return url is String && url.startsWith('https://') ? url : null;
  }

static const webResults = 6;
  static final webUri = Uri.https('api.firecrawl.dev', '/v2/search');

  static Map<String, Object?> webBody(String query, {String? within}) => {
    'query': query,
    'limit': webResults,
    'sources': [
      {'type': 'web'},
    ],
    'tbs': ?const {'day': 'qdr:d', 'week': 'qdr:w', 'month': 'qdr:m', 'year': 'qdr:y'}[within],
  };

  static String webSearchResults(Object? json) {
    final data = json is Map ? json['data'] : null;
    final raw = data is Map ? data['web'] : data;
    final results = [
      if (raw is List)
        for (final r in raw.take(webResults))
          if (r is Map && r['url'] is String)
            {
              'title': '${r['title'] ?? ''}'.trim(),
              'snippet': _cutText('${r['description'] ?? r['snippet'] ?? ''}'.trim(), 300),
              'site': Uri.tryParse(r['url'] as String)?.host.replaceFirst('www.', '') ?? '',
              'url': r['url'],
            },
    ];
    if (results.isEmpty) return jsonEncode({'results': [], 'note': 'Nothing found. Try other words.'});
    return jsonEncode({'results': results});
  }

  /// What the model reads when the search fails, by HTTP status. Never
  /// Firecrawl's own message.
  static String webError(int status) => jsonEncode({
    'error': switch (status) {
      401 || 403 => 'The web search key was not accepted. Answer without the web, and say so.',
      402 => "This month's free web searches are used up. Answer without the web, and say so.",
      429 => 'Too many web searches this minute. Answer with what you have.',
      _ => 'The web search did not answer ($status). Answer without it.',
    },
  });

static const newsItems = 6;

  static Uri newsUri(String query, {String? within}) {
    final when = const {'day': '1d', 'week': '7d', 'month': '30d', 'year': '1y'}[within] ?? '30d';
    return Uri.https('news.google.com', '/rss/search', {
      'q': '$query when:$when',
      'hl': 'en-US',
      'gl': 'US',
      'ceid': 'US:en',
    });
  }

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');

  /// The model's reading of the news feed: each headline (without the
  /// " - Source" Google adds), its source and its date.
  static String newsResults(String rss) {
    String? tag(String item, String name) {
      final m = RegExp('<$name[^>]*>(.*?)</$name>', dotAll: true).firstMatch(item);
      if (m == null) return null;
      final v = _unescape(m.group(1)!.replaceAll(RegExp(r'<!\[CDATA\[|\]\]>'), '')).trim();
      return v.isEmpty ? null : v;
    }

    final results = <Map<String, Object?>>[];
    for (final m in RegExp(r'<item>(.*?)</item>', dotAll: true).allMatches(rss)) {
      final item = m.group(1)!;
      var title = tag(item, 'title');
      if (title == null) continue;
      final source = tag(item, 'source');
      if (source != null && title.endsWith(' - $source')) {
        title = title.substring(0, title.length - source.length - 3);
      }
      final date = DateTime.tryParse(_rfc822(tag(item, 'pubDate') ?? '') ?? '');
      results.add({
        'headline': title,
        'source': ?source,
        if (date != null) 'date': date.toIso8601String().substring(0, 10),
      });
      if (results.length >= newsItems) break;
    }
    if (results.isEmpty) {
      return jsonEncode({'results': [], 'note': 'No recent news found. Try other words or a longer period.'});
    }
    return jsonEncode({'results': results});
  }

  static String? _rfc822(String s) {
    final m = RegExp(r'(\d{1,2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2})').firstMatch(s);
    if (m == null) return null;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final mo = months.indexOf(m.group(2)!) + 1;
    if (mo == 0) return null;
    String two(String x) => x.padLeft(2, '0');
    return '${m.group(3)}-${two('$mo')}-${two(m.group(1)!)}T${m.group(4)}:${m.group(5)}:${m.group(6)}Z';
  }

static Uri deezerArtistUri(String name) =>
      Uri.https('api.deezer.com', '/search/artist', {'q': name, 'limit': '5'});

  static Uri deezerAlbumsUri(int artistId) =>
      Uri.https('api.deezer.com', '/artist/$artistId/albums', {'limit': '50'});

  static ({int id, String name, String? picture})? deezerArtist(Object? json, String name) {
    final data = json is Map ? json['data'] : null;
    if (data is! List || data.isEmpty) return null;
    String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');
    final want = norm(name);
    final list = data.whereType<Map>().where((a) => a['id'] is int).toList();
    if (list.isEmpty) return null;
    final a = list.where((a) => norm('${a['name']}') == want).firstOrNull ?? list.first;
    final pic = a['picture_xl'] ?? a['picture_big'];
    return (
      id: a['id'] as int,
      name: '${a['name']}',
      picture: pic is String && pic.startsWith('https://') && !pic.contains('/artist//') ? pic : null,
    );
  }

  static String releasesResults(Object? json, String artist) {
    final data = json is Map ? json['data'] : null;
    final list = [
      if (data is List)
        for (final r in data)
          if (r is Map && r['title'] is String && r['release_date'] is String) r,
    ]..sort((a, b) => '${b['release_date']}'.compareTo('${a['release_date']}'));
    if (list.isEmpty) return jsonEncode({'releases': [], 'note': 'No releases found for $artist.'});
    return jsonEncode({
      'artist': artist,
      'releases': [
        for (final r in list.take(10))
          {'title': r['title'], 'kind': '${r['record_type'] ?? 'album'}', 'date': r['release_date']},
      ],
    });
  }

  static String _cutText(String s, int max) {
    final text = s.replaceAll(RegExp(r'\s*\n+\s*'), ' ');
    if (text.length <= max) return text;
    final cut = text.substring(0, max);
    final end = cut.lastIndexOf('. ');
    return end > max ~/ 2 ? cut.substring(0, end + 1) : '${cut.trimRight()}…';
  }

static String? length(Duration? d) {
    if (d == null || d == Duration.zero) return null;
    final s = d.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  static Map<String, Object?> songJson(FlipTrack t) => {
    'id': t.id,
    'title': t.title,
    'artist': t.artistName,
    'album': ?t.albumName,
    'length': ?length(t.duration),
    if (t.isMusicVideo) 'video': true,
    if (t.isSpotify) 'source': 'spotify',
  };

  static Map<String, Object?> albumJson(FlipAlbum a) => {
    'id': a.id,
    'title': a.title,
    'artist': a.artistName,
    'year': ?a.year,
    'kind': ?a.type,
    if (a.source == FlipSource.spotify) 'source': 'spotify',
  };

  static Map<String, Object?> artistJson(FlipArtist a) => {
    'id': a.id,
    'name': a.name,
    if (a.source == FlipSource.spotify) 'source': 'spotify',
  };

  static Map<String, Object?> playlistJson(FlipPlaylist p) => {
    'id': p.id,
    'title': p.title,
    'author': ?p.author,
    'songs': ?p.trackCount,
    if (p.source == FlipSource.spotify) 'source': 'spotify',
  };

  /// The keys a song is known by: its id, and its title (without
  /// "(feat. …)" or "[Remastered]" endings) with its first artist, so the
  /// same song under another id (an album copy, the Spotify version) is
  /// known too.
  static List<String> knownKeys(FlipTrack t) {
    String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');
    final title = norm(t.title.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), ''));
    final artist = norm(t.artists.isNotEmpty ? t.artists.first.name : t.artistName);
    return ['id:${t.id}', if (title.isNotEmpty && artist.isNotEmpty) '$title|$artist'];
  }

  static bool isKnown(FlipTrack t, Set<String> known) => knownKeys(t).any(known.contains);

  static bool endsAnswer(List<SonarToolCall> calls, List<String> results) {
    if (calls.isEmpty || calls.length != results.length) return false;
    if (!calls.every((c) => display.contains(c.name))) return false;
    for (final r in results) {
      try {
        final j = jsonDecode(r);
        if (j is! Map || j.containsKey('error') || j.containsKey('not_found') || j['shown'] == 0) {
          return false;
        }
      } catch (_) {
        return false;
      }
    }
    return true;
  }

  static Map<String, Object?> itemJson(Object item) => switch (item) {
    FlipTrack t => songJson(t),
    FlipAlbum a => albumJson(a),
    FlipArtist a => artistJson(a),
    FlipPlaylist p => playlistJson(p),
    _ => const {},
  };

  static String keyOf(Object item) => switch (item) {
    FlipTrack t => 'song:${t.id}',
    FlipAlbum a => 'album:${a.id}',
    FlipArtist a => 'artist:${a.id}',
    FlipPlaylist p => 'playlist:${p.id}',
    _ => '',
  };

static SonarCard cardOf(Object item) => switch (item) {
    FlipTrack t => SonarCard(SonarCardType.song, t.toJson()),
    FlipAlbum a => SonarCard(SonarCardType.album, {
      'id': a.id,
      'title': a.title,
      'artist': a.artistName,
      'artistId': ?a.artistId,
      'thumb': ?a.thumbnailUrl,
      'year': ?a.year,
      'kind': ?a.type,
      if (a.source == FlipSource.spotify) 'source': 'spotify',
    }),
    FlipArtist a => SonarCard(SonarCardType.artist, {
      'id': a.id,
      'name': a.name,
      'thumb': ?a.thumbnailUrl,
      if (a.source == FlipSource.spotify) 'source': 'spotify',
    }),
    FlipPlaylist p => SonarCard(SonarCardType.playlist, {
      'id': p.id,
      'title': p.title,
      'author': ?p.author,
      'thumb': ?p.thumbnailUrl,
      'count': ?p.trackCount,
      if (p.source == FlipSource.spotify) 'source': 'spotify',
    }),
    _ => throw ArgumentError('Not a media item: $item'),
  };

  static Object itemOf(SonarCard c) {
    final d = c.data;
    String? s(String k) => d[k] is String ? d[k] as String : null;
    final source = s('source') == 'spotify' ? FlipSource.spotify : FlipSource.youtube;
    return switch (c.type) {
      SonarCardType.song => FlipTrack.fromJson(Map<String, dynamic>.from(d)),
      SonarCardType.album => FlipAlbum(
        id: c.id,
        title: s('title') ?? '',
        artistName: s('artist') ?? '',
        artistId: s('artistId'),
        thumbnailUrl: s('thumb'),
        year: s('year'),
        type: s('kind'),
        source: source,
      ),
      SonarCardType.artist => FlipArtist(
        id: c.id,
        name: s('name') ?? '',
        thumbnailUrl: s('thumb'),
        source: source,
      ),
      SonarCardType.playlist => FlipPlaylist(
        id: c.id,
        title: s('title') ?? '',
        author: s('author'),
        thumbnailUrl: s('thumb'),
        trackCount: d['count'] is int ? d['count'] as int : null,
        source: source,
      ),
    };
  }

/// A card note written by the model itself, copying the notes Flipside
  /// puts in its history (old and current wording), instead of calling
  /// [show]. Group 1 holds the "Title — Artist; …" list. The note ends at
  /// the bracket that closes its line, since titles have brackets too
  /// ("OK OK (Hamdi remix)").
  static final copiedNote = RegExp(
    r'[\(\[](?:Flipside note: )?[Ss]hown as cards:[ \t]*(.+?)[\)\]](?=[ \t]*(?:\n|$))',
  );

  static String recoverCards(String text, Iterable<Object> seen, String Function(SonarCardGroup) show) {
    if (!text.contains('as cards:')) return text;
    String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    final items = seen.toList();
    Object? find(String entry) {
      final cut = entry.indexOf(' — ');
      final title = norm(cut < 0 ? entry : entry.substring(0, cut));
      final by = cut < 0 ? '' : norm(entry.substring(cut + 3));
      if (title.isEmpty) return null;
      bool byOk(String artist) => by.isEmpty || by.contains(norm(artist)) || norm(artist).contains(by);
      for (final i in items.whereType<FlipTrack>()) {
        if (norm(i.title) == title && (byOk(i.artistName) || i.artists.any((a) => byOk(a.name)))) return i;
      }
      for (final i in items.whereType<FlipAlbum>()) {
        if (norm(i.title) == title && byOk(i.artistName)) return i;
      }
      for (final i in items.whereType<FlipPlaylist>()) {
        if (norm(i.title) == title) return i;
      }
      for (final i in items.whereType<FlipArtist>()) {
        if (norm(i.name) == title) return i;
      }
      return null;
    }

    return text.replaceAllMapped(copiedNote, (m) {
      final keys = <String>{};
      final cards = <SonarCard>[];
      for (final entry in m.group(1)!.split(';')) {
        final item = find(entry);
        if (item != null && keys.add(keyOf(item)) && cards.length < maxCards) cards.add(cardOf(item));
      }
      return cards.isEmpty ? '' : show(SonarCardGroup(items: cards)).trim();
    });
  }

  static List<SonarCard> namedIn(String text, Iterable<Object> seen) {
    final hay = ' ${text.toLowerCase().replaceAll(RegExp(r'[*_`#>\[\]]'), ' ').replaceAll(RegExp(r'\s+'), ' ')} ';
    int at(String name) {
      final n = name.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
      if (n.length < 3) return -1;
      final m = RegExp('(?<![\\p{L}\\p{N}])${RegExp.escape(n)}(?![\\p{L}\\p{N}])', unicode: true).firstMatch(hay);
      return m?.start ?? -1;
    }

    String plain(String t) => t.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '').trim();
    final found = <(int, Object)>[];
    final keys = <String>{};
    for (final item in seen) {
      final pos = switch (item) {
        FlipTrack x when at(x.artistName) >= 0 || x.artists.any((a) => at(a.name) >= 0) => at(plain(x.title)),
        FlipAlbum x when at(x.artistName) >= 0 => at(plain(x.title)),
        FlipArtist x => at(x.name),
        FlipPlaylist x => at(x.title),
        _ => -1,
      };
      if (pos >= 0 && keys.add(keyOf(item))) found.add((pos, item));
    }
    // An artist named only as the artist of a named song or album is not
    // a pick of its own.
    final byOthers = {
      for (final (_, i) in found)
        if (i is FlipTrack) ...[i.artistName.toLowerCase(), for (final a in i.artists) a.name.toLowerCase()]
        else if (i is FlipAlbum) i.artistName.toLowerCase(),
    };
    found.removeWhere((e) => e.$2 is FlipArtist && byOthers.contains((e.$2 as FlipArtist).name.toLowerCase()));
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final (_, i) in found.take(maxCards)) cardOf(i)];
  }

  /// [text] without paragraphs the model already wrote earlier in the same
  /// answer. Some models repeat their opening line in every tool round; a
  /// copy still being written (the start of an earlier paragraph) is
  /// dropped too. Markers are never dropped.
  static String dropRepeats(String text) {
    if (!text.contains('\n\n')) return text;
    String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    final seen = <String>[];
    final out = <String>[];
    for (final para in text.split(RegExp(r'\n{2,}'))) {
      final n = norm(para);
      final repeat = n.isNotEmpty &&
          !SonarCardMarker.any.hasMatch(para) &&
          seen.any((s) => s == n || (n.length >= 12 && s.startsWith(n)));
      if (repeat) continue;
      if (n.isNotEmpty) seen.add(n);
      out.add(para);
    }
    return out.join('\n\n');
  }

/// Liked Music, Episodes and mixes can't take songs added by hand.
  static bool canTakeSongs(String id) => id != 'LM' && id != 'SE' && !id.startsWith('RD');

  static ({SonarDraft? draft, String result}) draftFrom(
    Map<String, Object?> a, {
    required Map<String, Object> seen,
    required Set<String> own,
  }) {
    ({SonarDraft? draft, String result}) fail(String m) => (draft: null, result: jsonEncode({'error': m}));

    final raw = a['song_ids'];
    if (raw is! List || raw.isEmpty) return fail('Give the songs: song_ids from the other tools.');
    final songs = <SonarCard>[];
    final ids = <String>{};
    final missing = <String>[];
    for (final x in raw) {
      final id = '$x'.trim();
      if (id.isEmpty || ids.contains(id)) continue;
      final t = seen['song:$id'];
      if (t is! FlipTrack) {
        missing.add(id);
        continue;
      }
      if (songs.length >= maxDraftSongs) break;
      ids.add(id);
      songs.add(cardOf(t));
    }
    if (songs.isEmpty) {
      return fail('None of those ids came from a tool in this answer. Search for the songs first.');
    }

    final pid = (a['playlist_id'] as String? ?? '').trim();
    FlipPlaylist? target;
    if (pid.isNotEmpty) {
      final p = seen['playlist:$pid'];
      if (p is FlipPlaylist && p.source == FlipSource.spotify) {
        return fail("Spotify playlists can't be changed from Flipside. Draft a new playlist instead.");
      }
      if (p is! FlipPlaylist || !own.contains(pid)) {
        return fail(
          "Only the listener's own playlists from get_library can take songs. "
          'Leave playlist_id out to draft a new playlist.',
        );
      }
      target = p;
    }
    final title = (a['title'] as String? ?? '').trim();
    if (target == null && title.isEmpty) return fail('Give the new playlist a title.');
    final description = (a['description'] as String? ?? '').trim();

    return (
      draft: SonarDraft(
        title: target?.title ?? title,
        description: target == null && description.isNotEmpty ? description : null,
        playlistId: target?.id,
        songs: songs,
      ),
      result: jsonEncode({
        'drafted': songs.length,
        if (missing.isNotEmpty) 'not_found': missing,
        'note':
            'The listener now sees the draft and decides whether to save it. Nothing has '
            'changed yet: do not say the playlist was made or the songs were added.',
      }),
    );
  }

static (String, String)? label(SonarToolCall c) {
    String? arg(String k) {
      final v = c.args[k];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    switch (c.name) {
      case search:
        final kind = arg('type') ?? 'songs';
        final q = arg('query') ?? '';
        return ('Searching $kind for “$q”', 'Searched $kind for “$q”');
      case details:
        final kind = arg('type') ?? 'album';
        return ('Opening the $kind', 'Opened the $kind');
      case library:
        final section = (arg('section') ?? 'library').replaceAll('_', ' ');
        return ('Reading your $section', 'Read your $section');
      case wiki:
        final q = arg('query') ?? '';
        return ('Looking up “$q” on Wikipedia', 'Looked up “$q” on Wikipedia');
      case web:
        final q = arg('query') ?? '';
        return ('Searching the web for “$q”', 'Searched the web for “$q”');
      case news:
        final q = arg('query') ?? '';
        return ('Reading the news on “$q”', 'Read the news on “$q”');
      case releases:
        final a = arg('artist') ?? '';
        return ('Checking what $a released lately', 'Checked what $a released lately');
      case findImages:
        final q = arg('query') ?? '';
        return ('Finding pictures of “$q”', 'Found pictures of “$q”');
      case show:
      case draft:
      case showImages:
      case ask:
        return null;
      default:
        return ('Using ${c.name}', 'Used ${c.name}');
    }
  }

static String? taste({
    List<FlipTrack> liked = const [],
    List<FlipArtist> artists = const [],
    List<FlipAlbum> albums = const [],
    List<FlipPlaylist> playlists = const [],
  }) {
    String cut(String s) => s.length > 60 ? '${s.substring(0, 59)}…' : s;
    final counts = <String, int>{};
    for (final t in liked) {
      final names = t.artists.isNotEmpty ? t.artists.map((a) => a.name) : [t.artistName];
      for (final n in names) {
        final name = n.trim();
        if (name.isNotEmpty) counts[name] = (counts[name] ?? 0) + 1;
      }
    }
    final top = counts.entries.toList()
      ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
    final topNames = top.take(12).map((e) => e.key).toSet();
    final follows = [
      for (final a in artists)
        if (!topNames.contains(a.name.trim()) && a.name.trim().isNotEmpty) cut(a.name.trim()),
    ].take(15).toList();
    final lines = [
      if (top.isNotEmpty)
        'Most liked artists: ${top.take(12).map((e) => '${cut(e.key)} (${e.value})').join(', ')}',
      if (follows.isNotEmpty) 'Also follows: ${follows.join(', ')}',
      if (liked.isNotEmpty)
        'Recently liked: ${liked.take(8).map((t) => '${cut(t.title)} — ${cut(t.artistName)}').join('; ')}',
      if (albums.isNotEmpty)
        'Saved albums: ${albums.take(8).map((a) => '${cut(a.title)} — ${cut(a.artistName)}').join('; ')}',
      if (playlists.isNotEmpty) 'Their playlists: ${playlists.take(10).map((p) => cut(p.title)).join('; ')}',
    ];
    return lines.isEmpty ? null : lines.join('\n');
  }
}
