import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../models/music_models.dart';

/// Pure helpers and parsers for Spotify authentication (cookies + TOTP) and
/// responses (Pathfinder GraphQL + REST fallbacks).
///
/// Zero I/O inside this class so every function is unit-testable.
class SpotifyParser {
  SpotifyParser._();

  // Cookie parsing and TOTP

  /// Parses a user-provided raw `sp_dc` value or full browser `Cookie:` header
  /// string into `(spDc, spKey)`.
  static ({String spDc, String spKey}) parseCookieInput(
    String input, {
    String manualKey = '',
  }) {
    var cleaned = input.trim();
    if (cleaned.toLowerCase().startsWith('cookie:')) {
      cleaned = cleaned.substring(cleaned.indexOf(':') + 1).trim();
    }
    cleaned = _stripQuotes(cleaned);

    var spDc = '';
    var spKey = _stripQuotes(manualKey.trim());

    if (cleaned.toLowerCase().contains('sp_dc=')) {
      for (final part in cleaned.split(RegExp(r'[;\r\n]+'))) {
        final trimmed = part.trim();
        final lower = trimmed.toLowerCase();
        if (lower.startsWith('sp_dc=')) {
          spDc = _stripQuotes(trimmed.substring(trimmed.indexOf('=') + 1).trim());
        } else if (lower.startsWith('sp_key=') && spKey.isEmpty) {
          spKey = _stripQuotes(trimmed.substring(trimmed.indexOf('=') + 1).trim());
        }
      }
    } else if (!cleaned.contains('=') && cleaned.isNotEmpty) {
      spDc = cleaned;
    } else {
      for (final part in cleaned.split(RegExp(r'[;\r\n]+'))) {
        final trimmed = part.trim();
        if (trimmed.toLowerCase().startsWith('sp_dc=')) {
          spDc = _stripQuotes(trimmed.substring(trimmed.indexOf('=') + 1).trim());
        }
      }
      if (spDc.isEmpty && !cleaned.contains('=')) {
        spDc = cleaned;
      }
    }

    return (spDc: spDc, spKey: spKey);
  }

  static String _stripQuotes(String s) {
    var out = s;
    if (out.length >= 2 &&
        ((out.startsWith('"') && out.endsWith('"')) ||
            (out.startsWith("'") && out.endsWith("'")))) {
      out = out.substring(1, out.length - 1);
    }
    return out.trim();
  }

  static bool isValidBase32Secret(String input) {
    if (input.trim().isEmpty) return false;
    return RegExp(r'^[A-Za-z2-7=]+$').hasMatch(input.trim());
  }

  static Uint8List base32Decode(String input) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    final cleaned = input.toUpperCase().replaceAll('=', '');
    final out = <int>[];
    var buffer = 0;
    var bitsLeft = 0;
    for (var i = 0; i < cleaned.length; i++) {
      final value = alphabet.indexOf(cleaned[i]);
      if (value < 0) continue;
      buffer = (buffer << 5) | value;
      bitsLeft += 5;
      if (bitsLeft >= 8) {
        bitsLeft -= 8;
        out.add((buffer >> bitsLeft) & 0xFF);
      }
    }
    return Uint8List.fromList(out);
  }

  /// Generates a 6-digit RFC 6238 HMAC-SHA1 TOTP for Spotify's `/api/token`.
  static String generateTotp(String base32Secret, int serverTimeSec) {
    final key = base32Decode(base32Secret);
    final timeStep = serverTimeSec ~/ 30;
    final timeBytes = Uint8List(8);
    var v = timeStep;
    for (var i = 7; i >= 0; i--) {
      timeBytes[i] = v & 0xFF;
      v = v >> 8;
    }
    final digest = Hmac(sha1, key).convert(timeBytes).bytes;
    final offset = digest[digest.length - 1] & 0x0F;
    final code = ((digest[offset] & 0x7F) << 24) |
        ((digest[offset + 1] & 0xFF) << 16) |
        ((digest[offset + 2] & 0xFF) << 8) |
        (digest[offset + 3] & 0xFF);
    return (code % 1000000).toString().padLeft(6, '0');
  }

  // Pathfinder GraphQL parsers

  static String? gqlImage(Object? sources) {
    if (sources is! List || sources.isEmpty) return null;
    Map? best;
    var bestW = -1;
    for (final s in sources) {
      if (s is! Map || s['url'] is! String) continue;
      final w = (s['width'] as num?)?.toInt() ?? 0;
      if (w >= bestW) {
        best = s;
        bestW = w;
      }
    }
    return best?['url'] as String?;
  }

  static String? gqlPlaylistImage(Map<String, dynamic>? imagesObj) {
    final items = imagesObj?['items'];
    if (items is! List || items.isEmpty) {
      return gqlImage(imagesObj?['sources']);
    }
    for (final group in items) {
      if (group is Map) {
        final url = gqlImage(group['sources']);
        if (url != null) return url;
      }
    }
    return null;
  }

  static List<FlipArtistRef> _gqlArtists(Object? list) => [
        for (final a in (list is List ? list : const []))
          if (a is Map)
            if ((a['profile'] is Map ? a['profile']['name'] : a['name'])
                case final String name)
              FlipArtistRef(
                name: name,
                id: (a['uri'] as String?)?.split(':').lastOrNull ??
                    a['id'] as String?,
              ),
      ];

  static int? _gqlDurationMs(Map<String, dynamic> data) {
    final durObj = _asMap(data['duration']) ?? _asMap(data['trackDuration']);
    for (final cand in [
      durObj?['totalMilliseconds'],
      durObj?['total_milliseconds'],
      durObj?['milliseconds'],
      durObj?['durationMs'],
      data['durationMs'],
      data['duration_ms'],
      data['durationMilliseconds'],
      data['totalMilliseconds'],
    ]) {
      if (cand is num && cand > 0) return cand.toInt();
    }
    final sec = data['duration'];
    if (sec is num && sec > 0) return (sec * 1000).toInt();
    return null;
  }

  static FlipTrack? gqlTrack(
    Map<String, dynamic> data, {
    FlipAlbum? albumOverride,
    String? uriOverride,
  }) {
    final typeName = data['__typename'] as String?;
    if (typeName != null &&
        typeName != 'Track' &&
        !typeName.contains('Track')) {
      return null;
    }
    if (data['isLocal'] == true || data['is_local'] == true) return null;
    final uri = uriOverride ??
        (data['uri'] as String?) ??
        (data['_uri'] as String?) ??
        '';
    final id = uri.contains(':') ? uri.split(':').last : (data['id'] as String? ?? '');
    if (id.isEmpty) return null;

    final artists = _gqlArtists(_asMap(data['artists'])?['items']);
    final albumData = _asMap(data['albumOfTrack']) ?? _asMap(data['album']);
    final albumUri = albumData?['uri'] as String?;
    final albumId = albumUri != null && albumUri.contains(':')
        ? albumUri.split(':').last
        : (albumData?['id'] as String? ?? albumOverride?.id);
    final albumName =
        albumData?['name'] as String? ?? albumOverride?.title;
    final thumb = gqlImage(_asMap(albumData?['coverArt'])?['sources']) ??
        albumOverride?.thumbnailUrl;
    final ms = _gqlDurationMs(data);
    final rating = _asMap(data['contentRating'])?['label'] as String?;

    return FlipTrack(
      id: id,
      title: data['name'] as String? ?? '',
      artistName: artists.isEmpty ? '' : artists.map((x) => x.name).join(', '),
      artistId: artists.isEmpty ? null : artists.first.id,
      artists: artists,
      albumName: albumName,
      albumId: albumId,
      thumbnailUrl: thumb,
      duration: ms == null ? null : Duration(milliseconds: ms),
      isExplicit: rating == 'EXPLICIT' || data['explicit'] == true,
      source: FlipSource.spotify,
    );
  }

  static int? _gqlPlaylistTrackCount(Map<String, dynamic> data) {
    for (final objKey in ['content', 'contents', 'tracks', 'tracksV2']) {
      final n = _asMap(data[objKey])?['totalCount'];
      if (n is num) return n.toInt();
    }
    for (final k in ['totalCount', 'trackCount', 'numTracks']) {
      final n = data[k];
      if (n is num) return n.toInt();
    }
    return null;
  }

  static FlipPlaylist? gqlLibraryPlaylist(Map<String, dynamic> wrapper) {
    final data = _asMap(wrapper['data']);
    if (data == null || data['__typename'] != 'Playlist') return null;
    final uri = wrapper['_uri'] as String? ?? data['uri'] as String?;
    if (uri == null || uri.isEmpty) return null;
    final id = uri.split(':').last;
    if (id.isEmpty) return null;
    final ownerData = _asMap(_asMap(data['ownerV2'])?['data']);
    final ownerUri = ownerData?['uri'] as String?;
    final ownerId = ownerUri?.split(':').last ?? ownerData?['id'] as String?;
    final desc = (data['description'] as String?)?.trim();
    return FlipPlaylist(
      id: id,
      title: data['name'] as String? ?? '',
      author: ownerData?['name'] as String? ?? ownerId,
      authorId: ownerId,
      thumbnailUrl: gqlPlaylistImage(_asMap(data['images'])),
      trackCount: _gqlPlaylistTrackCount(data),
      description: desc == null || desc.isEmpty ? null : _stripHtml(desc),
      source: FlipSource.spotify,
    );
  }

  static FlipPlaylist? gqlPlaylistDetail(
    Map<String, dynamic> playlistV2, {
    required String playlistId,
  }) {
    final ownerData = _asMap(_asMap(playlistV2['ownerV2'])?['data']);
    final ownerUri = ownerData?['uri'] as String?;
    final desc = (playlistV2['description'] as String?)?.trim();
    final members = _asMap(playlistV2['members'])?['items'];
    return FlipPlaylist(
      id: playlistId,
      title: playlistV2['name'] as String? ?? '',
      author: ownerData?['name'] as String? ?? ownerUri?.split(':').last,
      authorId: ownerUri?.split(':').last,
      thumbnailUrl: gqlPlaylistImage(_asMap(playlistV2['images'])),
      trackCount: _gqlPlaylistTrackCount(playlistV2),
      description: desc == null || desc.isEmpty ? null : _stripHtml(desc),
      isEditable: members is List && members.length > 1,
      source: FlipSource.spotify,
    );
  }

  static FlipAlbum? gqlAlbum(
    Map<String, dynamic> data, {
    String? idOverride,
    String? uriOverride,
  }) {
    final uri = uriOverride ??
        data['uri'] as String? ??
        data['_uri'] as String? ??
        '';
    final id = idOverride ?? (uri.contains(':') ? uri.split(':').last : (data['id'] as String? ?? ''));
    if (id.isEmpty) return null;
    final artists = _gqlArtists(_asMap(data['artists'])?['items']);
    final dateMap = _asMap(data['date']);
    final year = dateMap?['year']?.toString() ??
        (dateMap?['isoString'] as String?)?.split('-').firstOrNull;
    final rawType = (data['type'] as String? ?? '').toLowerCase();
    final type = switch (rawType) {
      'single' => 'Single',
      'compilation' => 'Compilation',
      'ep' => 'EP',
      'album' => 'Album',
      _ => null,
    };
    final thumb = gqlImage(_asMap(data['coverArt'])?['sources']) ??
        gqlPlaylistImage(_asMap(data['images']));
    final shell = FlipAlbum(
      id: id,
      title: data['name'] as String? ?? '',
      artistName: artists.map((x) => x.name).join(', '),
      artistId: artists.isEmpty ? null : artists.first.id,
      artists: artists,
      thumbnailUrl: thumb,
      year: year,
      type: type,
      source: FlipSource.spotify,
    );

    final tracksV2 = _asMap(data['tracksV2']) ?? _asMap(data['tracks']);
    final rawItems = tracksV2?['items'];
    if (rawItems is! List) return shell;
    final tracks = <FlipTrack>[];
    for (final entry in rawItems) {
      if (entry is! Map) continue;
      final tMap = _asMap(entry['track']) ?? entry.cast<String, dynamic>();
      final parsed = gqlTrack(tMap, albumOverride: shell);
      if (parsed != null) tracks.add(parsed);
    }
    if (tracks.isEmpty) return shell;
    final total = (tracksV2?['totalCount'] as num?)?.toInt();
    return _withTracks(shell, tracks, total: total);
  }

  static FlipArtist? gqlArtist(
    Map<String, dynamic> data, {
    String? idOverride,
    String? uriOverride,
  }) {
    final uri = uriOverride ??
        data['uri'] as String? ??
        data['_uri'] as String? ??
        '';
    final id = idOverride ?? (uri.contains(':') ? uri.split(':').last : (data['id'] as String? ?? ''));
    if (id.isEmpty) return null;
    final profile = _asMap(data['profile']);
    final visuals = _asMap(data['visuals']);
    final thumb = gqlImage(_asMap(visuals?['avatarImage'])?['sources']) ??
        gqlImage(_asMap(data['avatar'])?['sources']);
    return FlipArtist(
      id: id,
      name: profile?['name'] as String? ?? data['name'] as String? ?? '',
      thumbnailUrl: thumb,
      source: FlipSource.spotify,
    );
  }

  static List<FlipShelf> gqlHomeShelves(Map<String, dynamic> homeData) {
    final sections = _asMap(_asMap(homeData['sectionContainer'])?['sections'])?['items'];
    if (sections is! List) return const [];
    final shelves = <FlipShelf>[];
    for (final s in sections) {
      if (s is! Map) continue;
      final sMap = s.cast<String, dynamic>();
      final data = _asMap(sMap['data']);
      final titleObj = _asMap(data?['title']);
      final title = (titleObj?['transformedLabel'] ??
              titleObj?['translatedBaseText'] ??
              titleObj?['text'])
          ?.toString();
      if (title == null || title.trim().isEmpty) continue;

      final rawItems = _asMap(sMap['sectionItems'])?['items'];
      if (rawItems is! List) continue;
      final items = <Object>[];
      for (final entry in rawItems) {
        final content = entry is Map ? _asMap(entry['content']) : null;
        final itemData = _asMap(content?['data']);
        if (itemData == null) continue;
        final type = content?['__typename'] as String? ??
            itemData['__typename'] as String? ??
            '';
        final uri = itemData['uri'] as String? ??
            itemData['_uri'] as String? ??
            (entry is Map ? entry['uri'] as String? : null) ??
            '';
        if (type.contains('Playlist') || uri.startsWith('spotify:playlist:')) {
          final p = _gqlHomePlaylist(itemData, uri);
          if (p != null) items.add(p);
        } else if (type.contains('Album') || uri.startsWith('spotify:album:')) {
          final a = gqlAlbum(itemData);
          if (a != null) items.add(a);
        } else if (type.contains('Artist') || uri.startsWith('spotify:artist:')) {
          final ar = gqlArtist(itemData);
          if (ar != null) items.add(ar);
        }
      }
      if (items.isNotEmpty) {
        shelves.add(FlipShelf(title: title.trim(), items: items));
      }
    }
    return shelves;
  }

  static FlipPlaylist? _gqlHomePlaylist(Map<String, dynamic> data, String uri) {
    final id = uri.contains(':') ? uri.split(':').last : (data['id'] as String? ?? '');
    if (id.isEmpty) return null;
    final nameObj = data['name'];
    final title = nameObj is String
        ? nameObj
        : (_asMap(nameObj)?['text'] as String? ?? '');
    final ownerV2 = _asMap(_asMap(data['ownerV2'])?['data']);
    final owner = _asMap(data['owner']);
    final author = ownerV2?['name'] as String? ??
        owner?['displayName'] as String? ??
        owner?['name'] as String?;
    final rawDesc = data['description'] as String?;
    final desc = rawDesc == null ? null : _stripHtml(rawDesc);
    final thumb = gqlPlaylistImage(_asMap(data['images'])) ??
        gqlImage(_asMap(data['coverArt'])?['sources']);
    return FlipPlaylist(
      id: id,
      title: title,
      author: author,
      thumbnailUrl: thumb,
      description: desc == null || desc.isEmpty ? null : desc,
      source: FlipSource.spotify,
    );
  }

  static FlipSearchResults gqlSearchResults(Map<String, dynamic> searchV2) {
    final tracks = <FlipTrack>[];
    for (final entry in (_asMap(searchV2['tracksV2'])?['items'] as List? ?? const [])) {
      if (entry is! Map) continue;
      final data = _asMap(_asMap(entry['item'])?['data']);
      if (data == null) continue;
      final t = gqlTrack(data);
      if (t != null) tracks.add(t);
    }

    final albums = <FlipAlbum>[];
    for (final entry in (_asMap(searchV2['albumsV2'])?['items'] as List? ?? const [])) {
      if (entry is! Map) continue;
      final data = _asMap(entry['data']) ?? _asMap(_asMap(entry['item'])?['data']);
      if (data == null) continue;
      final a = gqlAlbum(data);
      if (a != null) albums.add(a);
    }

    final artists = <FlipArtist>[];
    for (final entry in (_asMap(searchV2['artists'])?['items'] as List? ?? const [])) {
      if (entry is! Map) continue;
      final data = _asMap(entry['data']) ?? _asMap(_asMap(entry['item'])?['data']);
      if (data == null) continue;
      final ar = gqlArtist(data);
      if (ar != null) artists.add(ar);
    }

    final playlists = <FlipPlaylist>[];
    for (final entry in (_asMap(searchV2['playlists'])?['items'] as List? ?? const [])) {
      if (entry is! Map) continue;
      final data = _asMap(entry['data']) ?? _asMap(_asMap(entry['item'])?['data']);
      if (data == null) continue;
      final uri = data['uri'] as String? ?? '';
      final p = _gqlHomePlaylist(data, uri);
      if (p != null) playlists.add(p);
    }

    return FlipSearchResults(
      tracks: tracks,
      albums: albums,
      artists: artists,
      playlists: playlists,
      topResult: tracks.isNotEmpty
          ? tracks.first
          : (artists.isNotEmpty ? artists.first : null),
    );
  }

  // REST fallback parsers

  /// `fields` filter for REST playlist metadata requests.
  static const playlistFields =
      'id,name,description,images,owner(id,display_name),collaborative,'
      'items(total),tracks(total)';

  static String? image(Object? images) {
    if (images is! List || images.isEmpty) return null;
    Map? best;
    var bestW = -1;
    for (final i in images) {
      if (i is! Map || i['url'] is! String) continue;
      final w = (i['width'] as num?)?.toInt() ?? 0;
      if (w > bestW) {
        best = i;
        bestW = w;
      }
    }
    return best?['url'] as String?;
  }

  static List<FlipArtistRef> _artists(Object? list) => [
        for (final a in (list is List ? list : const []))
          if (a is Map && a['name'] is String)
            FlipArtistRef(name: a['name'] as String, id: a['id'] as String?),
      ];

  static FlipTrack? track(Map<String, dynamic> t, {FlipAlbum? album}) {
    final id = t['id'];
    if (id is! String || id.isEmpty || t['is_local'] == true) return null;
    final type = t['type'];
    if (type != null && type != 'track') return null;
    final artists = _artists(t['artists']);
    final a = t['album'] is Map ? (t['album'] as Map).cast<String, dynamic>() : null;
    final ms = (t['duration_ms'] as num?)?.toInt();
    final ext = t['external_ids'];
    return FlipTrack(
      id: id,
      title: t['name'] as String? ?? '',
      artistName: artists.isEmpty ? '' : artists.map((x) => x.name).join(', '),
      artistId: artists.isEmpty ? null : artists.first.id,
      artists: artists,
      albumName: a?['name'] as String? ?? album?.title,
      albumId: a?['id'] as String? ?? album?.id,
      thumbnailUrl: image(a?['images']) ?? album?.thumbnailUrl,
      duration: ms == null ? null : Duration(milliseconds: ms),
      isExplicit: t['explicit'] == true,
      source: FlipSource.spotify,
      isrc: ext is Map ? ext['isrc'] as String? : null,
    );
  }

  static FlipTrack? playlistEntry(Map<String, dynamic> e) {
    final t = e['item'] ?? e['track'];
    return t is Map ? track(t.cast<String, dynamic>()) : null;
  }

  static FlipPlaylist? playlist(Map<String, dynamic> p) {
    final id = p['id'];
    if (id is! String || id.isEmpty) return null;
    final owner = p['owner'] is Map ? p['owner'] as Map : const {};
    final counts = p['items'] ?? p['tracks'];
    final desc = (p['description'] as String?)?.trim();
    return FlipPlaylist(
      id: id,
      title: p['name'] as String? ?? '',
      author: owner['display_name'] as String? ?? owner['id'] as String?,
      authorId: owner['id'] as String?,
      thumbnailUrl: image(p['images']),
      trackCount: counts is Map ? (counts['total'] as num?)?.toInt() : null,
      description: desc == null || desc.isEmpty ? null : _stripHtml(desc),
      isEditable: p['collaborative'] == true,
      source: FlipSource.spotify,
    );
  }

  static FlipAlbum? album(Map<String, dynamic> a) {
    final id = a['id'];
    if (id is! String || id.isEmpty) return null;
    final artists = _artists(a['artists']);
    final date = a['release_date'] as String?;
    final type = switch (a['album_type']) {
      'single' => 'Single',
      'compilation' => 'Compilation',
      'album' => 'Album',
      _ => null,
    };
    final shell = FlipAlbum(
      id: id,
      title: a['name'] as String? ?? '',
      artistName: artists.map((x) => x.name).join(', '),
      artistId: artists.isEmpty ? null : artists.first.id,
      artists: artists,
      thumbnailUrl: image(a['images']),
      year: date != null && date.length >= 4 ? date.substring(0, 4) : null,
      type: type,
      source: FlipSource.spotify,
    );
    final tracksObj = a['tracks'];
    final rawTracks = tracksObj is Map ? tracksObj['items'] : null;
    if (rawTracks is! List) return shell;
    final total = (a['total_tracks'] as num?)?.toInt();
    return _withTracks(shell, [
      for (final t in rawTracks)
        if (t is Map) ?track(t.cast<String, dynamic>(), album: shell),
    ], total: total);
  }

  static FlipAlbum withMoreAlbumTracks(FlipAlbum album, List<Map<String, dynamic>> more) =>
      _withTracks(album, [
        ...album.tracks,
        for (final t in more) ?track(t, album: album),
      ]);

  static FlipAlbum _withTracks(FlipAlbum a, List<FlipTrack> tracks, {int? total}) {
    final length = tracks.fold<Duration>(Duration.zero, (s, t) => s + (t.duration ?? Duration.zero));
    final count = total ?? tracks.length;
    return FlipAlbum(
      id: a.id,
      title: a.title,
      artistName: a.artistName,
      artistId: a.artistId,
      artists: a.artists,
      thumbnailUrl: a.thumbnailUrl,
      year: a.year,
      type: a.type,
      tracks: tracks,
      trackCountText: '$count ${count == 1 ? 'song' : 'songs'}',
      durationText: tracks.isEmpty ? null : _durationText(length),
      source: FlipSource.spotify,
    );
  }

  static FlipArtist? artist(Map<String, dynamic> a) {
    final id = a['id'];
    if (id is! String || id.isEmpty) return null;
    final genres = (a['genres'] as List?)?.whereType<String>().take(2).join(', ');
    return FlipArtist(
      id: id,
      name: a['name'] as String? ?? '',
      thumbnailUrl: image(a['images']),
      subscribers: genres == null || genres.isEmpty ? null : genres,
      source: FlipSource.spotify,
    );
  }

  static FlipSearchResults searchResults(Map<String, dynamic> r) {
    List<Map<String, dynamic>> items(String key) {
      final o = r[key];
      final list = o is Map ? o['items'] : null;
      return [
        for (final i in (list is List ? list : const []))
          if (i is Map) i.cast<String, dynamic>(),
      ];
    }

    final tracks = [for (final t in items('tracks')) ?track(t)];
    final artists = [for (final a in items('artists')) ?artist(a)];
    return FlipSearchResults(
      tracks: tracks,
      albums: [for (final a in items('albums')) ?album(a)],
      artists: artists,
      playlists: [for (final p in items('playlists')) ?playlist(p)],
      topResult: tracks.isNotEmpty ? tracks.first : (artists.isNotEmpty ? artists.first : null),
    );
  }

  static Map<String, dynamic>? _asMap(Object? o) =>
      o is Map ? o.cast<String, dynamic>() : null;

  static String _durationText(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes % 60;
    if (h > 0) return '$h hr $m min';
    return '${d.inMinutes} min';
  }

  static String _stripHtml(String s) => s
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#x27;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&#x2F;', '/')
      .trim();
}
