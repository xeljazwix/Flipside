import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../auth/yt_session.dart';
import '../models/music_models.dart';
import 'ytmusic_http_client.dart';

/// Screen-facing API. Turns raw InnerTube responses (via [YTMHttpClient])
/// into `Flip*` models. Structure follows the official web client:
///  - Home: `FEmusic_home` + chips + continuation paging
///  - Library: `FEmusic_liked_*` / `FEmusic_library_*` browse ids, paged
///  - Album: header metadata, tracks from the album's `OLAK5uy_` playlist
///  - Playlist: header metadata, tracks from `musicPlaylistShelfRenderer`
///  - Artist: immersive header + named shelves
///  - Radio / queue: `next` with `RDAMVM<videoId>` + continuation
class YouTubeMusicService {
  static YouTubeMusicService? _instance;
  late YTMHttpClient _httpClient;
  bool _initialized = false;

  YouTubeMusicService._();

  static YouTubeMusicService get instance {
    _instance ??= YouTubeMusicService._();
    return _instance!;
  }

  bool get isInitialized => _initialized;

  bool get isAuthenticated => _initialized && _httpClient.isAuthenticated;

  /// Why the last lenient request failed (null when it succeeded).
  YTRequestException? get lastError =>
      _initialized ? _httpClient.lastError : null;

  Future<SessionCheck> validateSession() => _httpClient.validateSession();

  /// Display info for the signed-in account. Throws [YTRequestException]
  /// when the request fails; returns null when no account is active.
  Future<YTAccountInfo?> fetchAccountInfo() => _httpClient.fetchAccountInfo();

  set onSessionExpired(void Function()? cb) =>
      YTMHttpClient.instance.onSessionExpired = cb;

  Future<void> initialize({YTSession? session}) async {
    _httpClient = YTMHttpClient.instance;
    await _httpClient.initialize(session: session);
    _initialized = true;
  }

  void _ensureInitialized() {
    if (!_initialized) throw StateError('YTMusicService not initialized');
  }

  /// Max continuation pages fetched for one list (playlist, library tab).
  static const int _maxPages = 25;

  Future<FlipHomePage> getHomePage({String? params}) async {
    _ensureInitialized();
    final data = await _httpClient.browse('FEmusic_home', params: params);
    final page = _homeFrom(data);
    if (params == null && page.shelves.isNotEmpty) unawaited(_saveHome(data));
    return page;
  }

  Future<File> _homeFile() async =>
      File('${(await getApplicationSupportDirectory()).path}/home.json');

  Future<void> _saveHome(Map data) async {
    try {
      final f = await _homeFile();
      await f.writeAsString('${isAuthenticated ? 1 : 0}${jsonEncode(data)}');
    } catch (e) {
      debugPrint('[YouTubeMusicService] home not saved: $e');
    }
  }

  /// Home as it was on the last visit, to show while the new one loads. Null
  /// when there is none, or it belongs to the other sign-in state.
  Future<FlipHomePage?> savedHomePage() async {
    try {
      final f = await _homeFile();
      if (!await f.exists()) return null;
      final text = await f.readAsString();
      if (!text.startsWith(isAuthenticated ? '1' : '0')) return null;
      final page = _homeFrom((jsonDecode(text.substring(1)) as Map).cast<String, dynamic>());
      return page.shelves.isEmpty ? null : page;
    } catch (e) {
      debugPrint('[YouTubeMusicService] saved home not read: $e');
      return null;
    }
  }

  FlipHomePage _homeFrom(Map<String, dynamic> data) {
    if (data.isEmpty) return const FlipHomePage();

    final sectionList = _primarySectionList(data);
    if (sectionList == null) return const FlipHomePage();

    final chips = <FlipChip>[];
    final chipList =
        sectionList['header']?['chipCloudRenderer']?['chips'] as List? ?? [];
    for (final c in chipList) {
      final r = c is Map ? c['chipCloudChipRenderer'] : null;
      if (r is! Map) continue;
      final title = _getText(r['text']);
      final be = r['navigationEndpoint']?['browseEndpoint'];
      if (title == null || be is! Map) continue;
      chips.add(FlipChip(
        title: title,
        browseId: be['browseId']?.toString() ?? 'FEmusic_home',
        params: be['params']?.toString(),
        isSelected: r['isSelected'] == true || r['isSelected'] == 'True',
      ));
    }

    return FlipHomePage(
      chips: chips,
      shelves: _parseShelves(sectionList['contents'] as List? ?? const []),
      continuation: YTMHttpClient.continuationOf(sectionList),
    );
  }

  Future<FlipHomePage> getHomeContinuation(String token) async {
    _ensureInitialized();
    final data = await _httpClient.browseContinuation(token);
    final payload = YTMHttpClient.continuationPayload(data);
    if (payload == null) return const FlipHomePage();
    final contents =
        (payload['contents'] ?? payload['continuationItems']) as List? ?? [];
    return FlipHomePage(
      shelves: _parseShelves(contents),
      continuation: YTMHttpClient.continuationOf(payload),
    );
  }

  /// Items behind a shelf's "More" / "See all" link (e.g. all albums of an
  /// artist). Follows grid continuations. On artist pages album cards omit
  /// the artist, so pass [artistName]/[artistId] to fill it in.
  Future<List<Object>> getBrowseItems(
    FlipBrowseLink link, {
    String? artistName,
    String? artistId,
  }) async {
    _ensureInitialized();
    final data = await _httpClient.browse(link.browseId, params: link.params);
    if (data.isEmpty) return const [];
    final items = await _collectAllItems(data);
    return items
        .map(_mapItem)
        .whereType<Object>()
        .map((o) => o is FlipAlbum && artistName != null
            ? _withArtist(o, artistName, artistId)
            : o)
        .toList();
  }

  /// Shelves and/or flat items behind a link. Pages made of several
  /// carousels (mood/genre categories) come back as [shelves]; grids
  /// ("all albums") as [items].
  Future<({List<FlipShelf> shelves, List<Object> items})> getBrowseContent(
    FlipBrowseLink link, {
    String? artistName,
    String? artistId,
  }) async {
    _ensureInitialized();
    final data = await _httpClient.browse(link.browseId, params: link.params);
    if (data.isEmpty) return (shelves: <FlipShelf>[], items: <Object>[]);
    final shelves =
        _parseShelves(_primarySectionList(data)?['contents'] as List? ?? const []);
    if (shelves.length >= 2) return (shelves: shelves, items: <Object>[]);
    final raw = await _collectAllItems(data);
    final items = raw
        .map(_mapItem)
        .whereType<Object>()
        .map((o) => o is FlipAlbum && artistName != null
            ? _withArtist(o, artistName, artistId)
            : o)
        .toList();
    return (shelves: <FlipShelf>[], items: items);
  }

  Future<List<({String title, String group, int color, FlipBrowseLink link})>>
      getMoodCategories() async {
    _ensureInitialized();
    final data = await _httpClient.browse('FEmusic_moods_and_genres');
    final out = <({String title, String group, int color, FlipBrowseLink link})>[];
    final sections = _primarySectionList(data)?['contents'] as List? ?? const [];
    for (final s in sections) {
      final grid = s is Map ? s['gridRenderer'] : null;
      if (grid is! Map) continue;
      final group =
          _getText(grid['header']?['gridHeaderRenderer']?['title']) ?? '';
      for (final it in grid['items'] as List? ?? const []) {
        final b = it is Map ? it['musicNavigationButtonRenderer'] : null;
        if (b is! Map) continue;
        final be = b['clickCommand']?['browseEndpoint'];
        final title = _getText(b['buttonText']);
        if (be is! Map || title == null) continue;
        out.add((
          title: title,
          group: group,
          color: (b['solid']?['leftStripeColor'] as num?)?.toInt() ?? 0xFF8C8EFF,
          link: FlipBrowseLink(
              browseId: be['browseId'].toString(), params: be['params']?.toString()),
        ));
      }
    }
    return out;
  }

  FlipAlbum _withArtist(FlipAlbum a, String name, String? id) {
    if (a.artists.isNotEmpty) return a;
    return FlipAlbum(
      id: a.id,
      title: a.title,
      artistName: name,
      artistId: id,
      artists: [FlipArtistRef(name: name, id: id)],
      thumbnailUrl: a.thumbnailUrl,
      year: a.year,
      type: a.type,
      playlistId: a.playlistId,
    );
  }

  // Search filter params used by the web client.
  static const _songsFilter = 'EgWKAQIIAWoMEA4QChADEAQQCRAF';
  static const _albumsFilter = 'EgWKAQIYAWoMEA4QChADEAQQCRAF';
  static const _artistsFilter = 'EgWKAQIgAWoMEA4QChADEAQQCRAF';
  static const _playlistsFilter = 'EgeKAQQoAEABagwQDhAKEAMQBBAJEAU%3D';

  Future<FlipSearchResults> search(String query) async {
    _ensureInitialized();
    final data = await _httpClient.search(query);
    final items = <Map<String, dynamic>>[];
    Object? topResult;

    // The "top result" card lists songs without an artist column: the
    // artist is the card itself. Parse it separately and fill that in.
    final card = _findKey(data, 'musicCardShelfRenderer');
    if (card is Map) {
      final parsed = _httpClient.parseCard(card);
      if (parsed != null) topResult = _mapItem(parsed);
      final cardTitleRuns = card['title']?['runs'] as List?;
      final cardBrowse = _findKey(cardTitleRuns, 'browseEndpoint');
      final cardId = cardBrowse?['browseId']?.toString();
      final cardName = _getText(card['title']);
      final isArtistCard = cardId != null && cardId.startsWith('UC');
      final cardItems = <Map<String, dynamic>>[];
      _httpClient.findAllItems(card['contents'], cardItems);
      for (final m in cardItems) {
        final a = m['artists'];
        if (isArtistCard && cardName != null && (a is! List || a.isEmpty)) {
          m['artists'] = [
            {'name': cardName, 'id': cardId},
          ];
        }
      }
      items.addAll(cardItems);
    }
    for (final s in _primarySectionList(data)?['contents'] as List? ?? const []) {
      if (s is Map && s.containsKey('musicCardShelfRenderer')) continue;
      _httpClient.findAllItems(s, items);
    }

    final tracks = <FlipTrack>[];
    final albums = <FlipAlbum>[];
    final artists = <FlipArtist>[];
    final playlists = <FlipPlaylist>[];
    for (final m in items) {
      // Podcast episodes, user profiles, and music videos are excluded from
      // search so results come strictly from YouTube Music's audio catalog.
      final type = m['itemType']?.toString().toLowerCase();
      if (type == 'episode' || type == 'profile' || type == 'podcast') {
        continue;
      }
      final obj = _mapItem(m);
      if (obj is FlipTrack && !isVideoTrack(obj)) tracks.add(obj);
      if (obj is FlipAlbum) albums.add(obj);
      if (obj is FlipArtist) artists.add(obj);
      if (obj is FlipPlaylist) playlists.add(obj);
    }

    if (topResult is FlipTrack && isVideoTrack(topResult)) {
      topResult = await findSongVersion(topResult);
    }

    String? corrected;
    final fix = _findKey(data, 'showingResultsForRenderer') ??
        _findKey(data, 'didYouMeanRenderer');
    if (fix is Map) corrected = _getText(fix['correctedQuery']);

    final cleanTracks = _dedupeTracks(tracks);
    topResult ??= cleanTracks.firstOrNull ??
        artists.firstOrNull ??
        albums.firstOrNull ??
        playlists.firstOrNull;

    final topId = switch (topResult) {
      FlipTrack t => t.id,
      FlipAlbum a => a.id,
      FlipArtist r => r.id,
      FlipPlaylist p => p.id,
      _ => null,
    };
    bool notTop(String id) => id != topId;

    return FlipSearchResults(
      topResult: topResult,
      correctedQuery: corrected,
      tracks: cleanTracks.where((t) => notTop(t.id)).toList(),
      albums: albums.where((a) => notTop(a.id)).toList(),
      artists: artists.where((a) => notTop(a.id)).toList(),
      playlists: playlists.where((p) => notTop(p.id)).toList(),
    );
  }

  static const _videosFilter = 'EgWKAQIQAWoMEA4QChADEAQQCRAF';

  Future<List<FlipTrack>> searchVideos(String query, {int limit = 30}) async {
    final items = await _filteredSearch(query, _videosFilter);
    return items.whereType<FlipTrack>().take(limit).toList();
  }

  /// Autocomplete suggestions for [input] (signed in, YouTube mixes in
  /// the user's own search history).
  Future<List<String>> getSearchSuggestions(String input) async {
    _ensureInitialized();
    if (input.trim().isEmpty) return const [];
    final data = await _httpClient.post('/music/get_search_suggestions', {'input': input});
    final out = <String>[];
    void walk(dynamic o) {
      if (o is Map) {
        final r = o['searchSuggestionRenderer'] ?? o['historySuggestionRenderer'];
        if (r is Map) {
          final q = r['navigationEndpoint']?['searchEndpoint']?['query']?.toString() ??
              _getText(r['suggestion']);
          if (q != null && q.isNotEmpty && !out.contains(q)) out.add(q);
          return;
        }
        o.values.forEach(walk);
      } else if (o is List) {
        o.forEach(walk);
      }
    }

    walk(data['contents']);
    return out;
  }

  Future<List<FlipTrack>> searchSongs(String query, {int limit = 20}) async {
    final items = await _filteredSearch(query, _songsFilter);
    return items
        .whereType<FlipTrack>()
        .where((t) => !isVideoTrack(t))
        .take(limit)
        .toList();
  }

  Future<List<FlipArtist>> searchArtists(String query, {int limit = 20}) async {
    final items = await _filteredSearch(query, _artistsFilter);
    return items.whereType<FlipArtist>().take(limit).toList();
  }

  Future<List<FlipAlbum>> searchAlbums(String query, {int limit = 20}) async {
    final items = await _filteredSearch(query, _albumsFilter);
    return items.whereType<FlipAlbum>().take(limit).toList();
  }

  Future<List<FlipPlaylist>> searchPlaylists(
    String query, {
    int limit = 20,
  }) async {
    final items = await _filteredSearch(query, _playlistsFilter);
    return items.whereType<FlipPlaylist>().take(limit).toList();
  }

  Future<List<Object>> _filteredSearch(String query, String params) async {
    _ensureInitialized();
    final data = await _httpClient.search(query, params: params);
    final items = <Map<String, dynamic>>[];
    _httpClient.findAllItems(data, items);
    return items.map(_mapItem).whereType<Object>().toList();
  }

  Future<List<FlipTrack>> getLikedSongs() async {
    final p = await getPlaylist('LM');
    return p?.tracks ?? const [];
  }

  /// What the signed-in user played lately on YouTube Music (the History
  /// page), newest first.
  Future<List<FlipTrack>> getHistory() async =>
      (await _libraryItems('FEmusic_history')).whereType<FlipTrack>().toList();

  Future<List<FlipPlaylist>> getLibraryPlaylists() async {
    final items = await _libraryItems('FEmusic_liked_playlists');
    return items.whereType<FlipPlaylist>().toList();
  }

  Future<List<FlipAlbum>> getLibraryAlbums() async {
    final items = await _libraryItems('FEmusic_liked_albums');
    return items.whereType<FlipAlbum>().toList();
  }

  /// Artists in the library: subscriptions first, then artists of saved
  /// songs that are not subscribed.
  Future<List<FlipArtist>> getLibraryArtists() async {
    final subs = (await _libraryItems('FEmusic_library_corpus_artists'))
        .whereType<FlipArtist>()
        .toList();
    final fromSongs =
        (await _libraryItems('FEmusic_library_corpus_track_artists'))
            .whereType<FlipArtist>();
    final seen = subs.map((a) => a.id).toSet();
    return [...subs, ...fromSongs.where((a) => seen.add(a.id))];
  }

  Future<List<Object>> _libraryItems(String browseId) async {
    _ensureInitialized();
    if (!isAuthenticated) return const [];
    final data = await _httpClient.browse(browseId);
    if (data.isEmpty) return const [];
    final items = await _collectAllItems(data);
    final out = items.map(_mapItem).whereType<Object>().toList();
    debugPrint('[YTMusic] library $browseId: ${out.length} items');
    return out;
  }

  Future<FlipAlbum?> getAlbum(String albumId) async {
    _ensureInitialized();
    final data = await _httpClient.browse(albumId);
    if (data.isEmpty) return null;

    final header = _findKey(data, 'musicResponsiveHeaderRenderer') ??
        _findKey(data, 'musicDetailHeaderRenderer');
    final title = _getText(header?['title']) ?? 'Unknown Album';

    final artists = _artistRefs(header?['straplineTextOne']);
    final thumb = _extractThumbnail(header?['thumbnail']);

    // "Album • 1997" / "Single • 2021" / "EP • 2019"
    final subtitleParts = _splitDot(_getText(header?['subtitle']));
    final type = subtitleParts.isNotEmpty ? subtitleParts.first : null;
    final year = subtitleParts
        .firstWhere((p) => RegExp(r'^\d{4}$').hasMatch(p), orElse: () => '');

    // "12 songs • 53 minutes"
    final second = _splitDot(_getText(header?['secondSubtitle']));
    final trackCountText = second.firstWhere(
        (p) => RegExp(r'\b(songs?|tracks?)\b').hasMatch(p),
        orElse: () => '');
    final durationText = second.firstWhere(
        (p) => RegExp(r'\b(minutes?|hours?|hr|min)\b').hasMatch(p),
        orElse: () => '');

    final playlistId = _albumPlaylistId(data, header);
    final inLibrary = _toggleState(header);

    // Tracks: the album's playlist carries complete rows (artists with ids,
    // album link, thumbnails). The album page rows have only title/duration.
    var tracks = <FlipTrack>[];
    if (playlistId != null) {
      final p = await _fetchPlaylistData('VL$playlistId');
      if (p != null) tracks = p.tracks;
    }
    if (tracks.isEmpty) {
      final shelf = _findKey(data['contents']?['twoColumnBrowseResultsRenderer']
              ?['secondaryContents'], 'musicShelfRenderer') ??
          _findKey(data, 'musicShelfRenderer');
      final items = <Map<String, dynamic>>[];
      _httpClient.findAllItems(shelf, items);
      tracks = items
          .where((m) => m['videoId'] != null)
          .map(_mapToTrack)
          .toList();
    }

    final firstArtist = artists.isNotEmpty ? artists.first : null;
    tracks = tracks.map((t) {
      final noArtist = t.artistName == 'Unknown Artist' || t.artists.isEmpty;
      return t.copyWith(
        artistName: noArtist && artists.isNotEmpty
            ? artists.map((a) => a.name).join(', ')
            : t.artistName,
        artistId: t.artistId ?? firstArtist?.id,
        artists: noArtist ? artists : t.artists,
        thumbnailUrl: t.thumbnailUrl ?? thumb,
        albumId: albumId,
        albumName: title,
      );
    }).toList();

    // Secondary carousels: "Other versions", "Releases for you"...
    final otherVersions = <FlipAlbum>[];
    final secondary = data['contents']?['twoColumnBrowseResultsRenderer']
        ?['secondaryContents']?['sectionListRenderer']?['contents'] as List?;
    for (final s in secondary ?? const []) {
      final carousel = s is Map ? s['musicCarouselShelfRenderer'] : null;
      if (carousel == null) continue;
      final items = <Map<String, dynamic>>[];
      _httpClient.findAllItems(carousel['contents'], items);
      otherVersions.addAll(items.map(_mapItem).whereType<FlipAlbum>());
    }

    return FlipAlbum(
      id: albumId,
      title: title,
      artistName: artists.isNotEmpty
          ? artists.map((a) => a.name).join(', ')
          : 'Unknown Artist',
      artistId: firstArtist?.id,
      artists: artists,
      thumbnailUrl: thumb,
      year: year.isEmpty ? null : year,
      type: type,
      tracks: tracks,
      playlistId: playlistId,
      description: _descriptionText(header?['description']),
      trackCountText: trackCountText.isEmpty ? null : trackCountText,
      durationText: durationText.isEmpty ? null : durationText,
      inLibrary: inLibrary,
      otherVersions: otherVersions,
    );
  }

  String? _albumPlaylistId(Map<String, dynamic> data, Map? header) {
    final canonical =
        data['microformat']?['microformatDataRenderer']?['urlCanonical']
            ?.toString();
    if (canonical != null) {
      final list = Uri.tryParse(canonical)?.queryParameters['list'];
      if (list != null && list.isNotEmpty) return list;
    }
    final play = _findKey(header?['buttons'], 'musicPlayButtonRenderer');
    final ep = play?['playNavigationEndpoint'];
    return (ep?['watchPlaylistEndpoint']?['playlistId'] ??
            ep?['watchEndpoint']?['playlistId'])
        ?.toString();
  }

  Future<FlipPlaylist?> getPlaylist(String playlistId) async {
    _ensureInitialized();
    final browseId = playlistId.startsWith('VL') ? playlistId : 'VL$playlistId';
    return _fetchPlaylistData(browseId);
  }

  Future<FlipPlaylist?> _fetchPlaylistData(String browseId) async {
    final data = await _httpClient.browse(browseId);
    if (data.isEmpty) return null;
    final id = browseId.replaceFirst(RegExp('^VL'), '');

    final editable = _findKey(data, 'musicEditablePlaylistDetailHeaderRenderer');
    final header = _findKey(data, 'musicResponsiveHeaderRenderer') ??
        _findKey(data, 'musicDetailHeaderRenderer');
    final micro = data['microformat']?['microformatDataRenderer'];

    final title = _getText(header?['title']) ??
        micro?['title']?.toString() ??
        'Playlist';
    final thumb = _extractThumbnail(header?['thumbnail']) ??
        _extractThumbnail(micro?['thumbnail']);

    // Author: facepile (new header) or strapline / subtitle link (old).
    String? author;
    String? authorId;
    final facepile = header?['facepile']?['avatarStackViewModel'];
    if (facepile is Map) {
      author = facepile['text']?['content']?.toString();
      authorId = _findKey(facepile['rendererContext'], 'browseEndpoint')
          ?['browseId']
          ?.toString();
    }
    if (author == null) {
      final refs = _artistRefs(header?['straplineTextOne']);
      if (refs.isNotEmpty) {
        author = refs.first.name;
        authorId = refs.first.id;
      }
    }

    // "Playlist • 2022" and "8.8K views • 13 tracks • 1 hour"
    final sub = _splitDot(_getText(header?['subtitle']));
    final year =
        sub.firstWhere((p) => RegExp(r'^\d{4}$').hasMatch(p), orElse: () => '');
    if (author == null && sub.length > 1) {
      // Older headers: "Playlist • Author • 2022"
      final candidate = sub[1];
      if (!RegExp(r'^\d{4}$').hasMatch(candidate)) author = candidate;
    }
    final stats = _splitDot(_getText(header?['secondSubtitle']));
    String? views;
    String? durationText;
    int? trackCount;
    for (final p in stats) {
      final lower = p.toLowerCase();
      if (lower.contains('view')) {
        views = p;
      } else if (RegExp(r'\b(songs?|tracks?|episodes?)\b').hasMatch(lower)) {
        trackCount = _parseCount(p);
      } else if (RegExp(r'\b(minutes?|hours?|hr|min)\b').hasMatch(lower)) {
        durationText = p;
      }
    }

    // Tracks: the playlist shelf, plus its continuations. Never the
    // "Suggestions" section, which has its own continuation.
    final shelf = _findKey(data, 'musicPlaylistShelfRenderer');
    final items = <Map<String, dynamic>>[];
    if (shelf is Map) {
      _httpClient.findAllItems(shelf['contents'], items);
      var token = YTMHttpClient.continuationOf(shelf);
      var pages = 1;
      while (token != null && pages < _maxPages) {
        final next = await _httpClient.browseContinuation(token);
        final payload = YTMHttpClient.continuationPayload(next);
        if (payload == null) break;
        _httpClient.findAllItems(
            payload['contents'] ?? payload['continuationItems'], items);
        token = YTMHttpClient.continuationOf(payload);
        pages++;
      }
    } else {
      // Album playlists (OLAK5uy_) put rows in a plain musicShelfRenderer.
      final plain = _findKey(data, 'musicShelfRenderer');
      _httpClient.findAllItems(plain, items);
    }

    final seen = <String>{};
    final tracks = <FlipTrack>[];
    for (final m in items.where((i) => i['videoId'] != null)) {
      final t = _mapToTrack(m);
      // Same video may appear twice in a playlist; setVideoId tells them apart.
      final key = '${t.id}|${t.setVideoId ?? ''}';
      if (t.id.isNotEmpty && seen.add(key)) tracks.add(t);
    }

    return FlipPlaylist(
      id: id,
      title: title,
      author: author,
      authorId: authorId,
      thumbnailUrl: thumb,
      trackCount: trackCount ?? tracks.length,
      tracks: tracks,
      description: _descriptionText(header?['description']) ??
          _descriptionText(editable?['description']),
      year: year.isEmpty ? null : year,
      viewsText: views,
      durationText: durationText,
      isEditable: editable != null,
      inLibrary: _toggleState(header),
    );
  }

  Future<FlipArtist?> getArtist(String artistId) async {
    _ensureInitialized();
    final data = await _httpClient.browse(artistId);
    if (data.isEmpty) return null;

    final hdr = data['header'];
    final header = hdr?['musicImmersiveHeaderRenderer'] ??
        hdr?['musicVisualHeaderRenderer'] ??
        hdr?['musicHeaderRenderer'] ??
        _findKey(data, 'musicResponsiveHeaderRenderer');
    final name = _getText(header?['title']) ?? 'Unknown Artist';
    final thumb = _extractThumbnail(header?['thumbnail']) ??
        _extractThumbnail(header?['foregroundThumbnail']);

    final sub = header?['subscriptionButton']?['subscribeButtonRenderer'];
    final subscribers = _getText(sub?['longSubscriberCountText']) ??
        _getText(sub?['subscriberCountText']);

    String? radioId = header?['startRadioButton']?['buttonRenderer']
            ?['navigationEndpoint']?['watchEndpoint']?['playlistId']
        ?.toString();
    String? shuffleId = header?['playButton']?['buttonRenderer']
            ?['navigationEndpoint']?['watchEndpoint']?['playlistId']
        ?.toString();

    var topTracks = <FlipTrack>[];
    String? topSongsPlaylistId;
    final albums = <FlipAlbum>[];
    final singles = <FlipAlbum>[];
    final videos = <FlipTrack>[];
    final playlists = <FlipPlaylist>[];
    final featuredOn = <FlipPlaylist>[];
    final related = <FlipArtist>[];
    FlipBrowseLink? albumsLink;
    FlipBrowseLink? singlesLink;
    String? viewsText;
    String? description = _getText(header?['description']);

    final sections = _primarySectionList(data)?['contents'] as List? ?? [];
    for (final s in sections) {
      if (s is! Map) continue;
      if (s['musicShelfRenderer'] is Map) {
        final shelf = s['musicShelfRenderer'] as Map;
        final items = <Map<String, dynamic>>[];
        _httpClient.findAllItems(shelf['contents'], items);
        topTracks = items
            .where((m) => m['videoId'] != null)
            .map(_mapToTrack)
            .map((t) => t.artists.isEmpty
                ? t.copyWith(
                    artistName: name,
                    artistId: artistId,
                    artists: [FlipArtistRef(name: name, id: artistId)])
                : t)
            .toList();
        final more = shelf['bottomEndpoint']?['browseEndpoint']?['browseId']
            ?.toString();
        if (more != null) topSongsPlaylistId = more.replaceFirst('VL', '');
        continue;
      }
      if (s['musicDescriptionShelfRenderer'] is Map) {
        final d = s['musicDescriptionShelfRenderer'] as Map;
        description ??= _getText(d['description']);
        viewsText = _getText(d['subheader']);
        continue;
      }
      final carousel = s['musicCarouselShelfRenderer'];
      if (carousel is! Map) continue;
      final head = carousel['header']?['musicCarouselShelfBasicHeaderRenderer'];
      final title = (_getText(head?['title']) ?? '').toLowerCase();
      final moreEp = head?['moreContentButton']?['buttonRenderer']
          ?['navigationEndpoint']?['browseEndpoint'];
      final link = moreEp is Map && moreEp['browseId'] != null
          ? FlipBrowseLink(
              browseId: moreEp['browseId'].toString(),
              params: moreEp['params']?.toString())
          : null;
      final raw = <Map<String, dynamic>>[];
      _httpClient.findAllItems(carousel['contents'], raw);
      final items = raw.map(_mapItem).whereType<Object>().toList();

      if (title == 'albums') {
        albums.addAll(
            items.whereType<FlipAlbum>().map((a) => _withArtist(a, name, artistId)));
        albumsLink = link;
      } else if (title.startsWith('singles')) {
        singles.addAll(
            items.whereType<FlipAlbum>().map((a) => _withArtist(a, name, artistId)));
        singlesLink = link;
      } else if (title == 'videos' || title.startsWith('live')) {
        videos.addAll(items.whereType<FlipTrack>());
      } else if (title.startsWith('featured on')) {
        featuredOn.addAll(items.whereType<FlipPlaylist>());
      } else if (title.startsWith('playlists')) {
        playlists.addAll(items.whereType<FlipPlaylist>());
      } else if (title.startsWith('fans might also like') ||
          title.startsWith('similar')) {
        related.addAll(items.whereType<FlipArtist>());
      } else {
        // Unknown shelf: keep its content in the closest bucket.
        albums.addAll(items.whereType<FlipAlbum>());
        playlists.addAll(items.whereType<FlipPlaylist>());
      }
    }

    return FlipArtist(
      id: artistId,
      name: name,
      thumbnailUrl: thumb,
      subscribers: subscribers,
      topTracks: topTracks,
      albums: albums,
      description: description,
      monthlyAudience: _getText(header?['monthlyListenerCount']),
      viewsText: viewsText,
      subscribeChannelId: sub?['channelId']?.toString(),
      isSubscribed: sub?['subscribed'] == true || sub?['subscribed'] == 'True'
          ? true
          : (sub == null ? null : false),
      topSongsPlaylistId: topSongsPlaylistId,
      radioPlaylistId: radioId,
      shufflePlaylistId: shuffleId,
      singles: singles,
      videos: videos,
      playlists: playlists,
      featuredOn: featuredOn,
      related: related,
      albumsLink: albumsLink,
      singlesLink: singlesLink,
    );
  }

  /// Start a radio (up-next queue) from a track, or play a playlist as a
  /// queue when [playlistId] is given. The first item is the seed track.
  Future<FlipQueuePage> getRadio(
    String videoId, {
    String? playlistId,
    String? params,
  }) async {
    _ensureInitialized();
    final data = await _httpClient.post('/next', {
      'videoId': videoId,
      'playlistId': playlistId ?? 'RDAMVM$videoId',
      'isAudioOnly': true,
      'enablePersistentPlaylistPanel': true,
      'tunerSettingValue': 'AUTOMIX_SETTING_NORMAL',
      'params': ?params,
    });
    final panel = _findKey(data, 'playlistPanelRenderer');
    return _parseQueuePanel(panel);
  }

  Future<FlipQueuePage> getRadioContinuation(
    String token, {
    String? playlistId,
  }) async {
    _ensureInitialized();
    final data = await _httpClient.post('/next', {
      'continuation': token,
      'playlistId': ?playlistId,
      'isAudioOnly': true,
      'enablePersistentPlaylistPanel': true,
    });
    final payload = YTMHttpClient.continuationPayload(data);
    return _parseQueuePanel(payload);
  }

  FlipQueuePage _parseQueuePanel(dynamic panel) {
    if (panel is! Map) return const FlipQueuePage();
    final tracks = <FlipTrack>[];
    for (final c in panel['contents'] as List? ?? const []) {
      if (c is! Map) continue;
      final r = c['playlistPanelVideoRenderer'] ??
          c['playlistPanelVideoWrapperRenderer']?['primaryRenderer']
              ?['playlistPanelVideoRenderer'];
      if (r is! Map) continue;
      final t = _mapPanelVideo(r);
      if (t != null) tracks.add(t);
    }
    String? token;
    final conts = panel['continuations'];
    if (conts is List && conts.isNotEmpty) {
      final c = conts.first;
      token = (c['nextRadioContinuationData']?['continuation'] ??
              c['nextContinuationData']?['continuation'])
          ?.toString();
    }
    return FlipQueuePage(
      tracks: tracks,
      continuation: token,
      playlistId: panel['playlistId']?.toString(),
    );
  }

  FlipTrack? _mapPanelVideo(Map r) {
    final id = r['videoId']?.toString();
    if (id == null || id.isEmpty) return null;
    final byline = r['longBylineText']?['runs'] as List? ?? const [];
    final artists = <FlipArtistRef>[];
    String? albumName;
    String? albumId;
    for (final run in byline) {
      if (run is! Map) continue;
      final text = run['text']?.toString().trim() ?? '';
      if (text.isEmpty || text == '•' || text == '&' || text == ',') continue;
      final be = run['navigationEndpoint']?['browseEndpoint'];
      final bid = be?['browseId']?.toString();
      if (bid == null) {
        // Unlinked names come before the album/year parts.
        if (albumName == null && !RegExp(r'^\d{4}$').hasMatch(text) &&
            !text.toLowerCase().contains('view')) {
          if (artists.isEmpty) artists.add(FlipArtistRef(name: text));
        }
        continue;
      }
      if (bid.startsWith('MPRE')) {
        albumName = text;
        albumId = bid;
      } else {
        artists.add(FlipArtistRef(name: text, id: bid));
      }
    }
    final dur = YTMHttpClient.parseDurationText(_getText(r['lengthText']));
    return FlipTrack(
      id: id,
      title: _getText(r['title']) ?? 'Unknown',
      artistName: artists.isNotEmpty
          ? artists.map((a) => a.name).join(', ')
          : (_getText(r['shortBylineText']) ?? 'Unknown Artist'),
      artistId: artists.isNotEmpty ? artists.first.id : null,
      artists: artists,
      albumName: albumName,
      albumId: albumId,
      thumbnailUrl: _extractThumbnail(r['thumbnail']),
      duration: dur != null ? Duration(seconds: dur) : null,
      videoType: r['navigationEndpoint']?['watchEndpoint']
              ?['watchEndpointMusicSupportedConfigs']?['watchEndpointMusicConfig']
              ?['musicVideoType']
          ?.toString(),
      setVideoId: r['playlistSetVideoId']?.toString(),
      isExplicit: _findKey(r['badges'], 'musicInlineBadgeRenderer') != null &&
          r['badges'].toString().contains('EXPLICIT'),
    );
  }

  final Map<String, FlipTrack?> _songVersionCache = {};

  // Matches found are kept on disk (misses only in memory, they may appear
  // later), so a playlist shows its song versions at once next time.
  Future<void>? _songDiskLoad;
  Timer? _songDiskSave;
  static const _songDiskMax = 4000;

  Future<File> _songDiskFile() async =>
      File('${(await getApplicationSupportDirectory()).path}/song_versions.json');

  Future<void> _loadSongVersions() => _songDiskLoad ??= () async {
        try {
          final f = await _songDiskFile();
          if (!await f.exists()) return;
          final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
          for (final e in m.entries) {
            _songVersionCache.putIfAbsent(
                e.key, () => FlipTrack.fromJson(e.value as Map<String, dynamic>));
          }
        } catch (e) {
          debugPrint('[YTMusic] song version cache unreadable: $e');
        }
      }();

  void _saveSongVersions() {
    _songDiskSave?.cancel();
    _songDiskSave = Timer(const Duration(seconds: 2), () async {
      try {
        final hits = {
          for (final e in _songVersionCache.entries)
            if (e.value != null) e.key: e.value!.toJson(),
        };
        // Keep the newest entries (insertion order) under the cap.
        final keys = hits.keys.toList();
        if (keys.length > _songDiskMax) {
          for (final k in keys.take(keys.length - _songDiskMax)) {
            hits.remove(k);
          }
        }
        await (await _songDiskFile()).writeAsString(jsonEncode(hits));
      } catch (e) {
        debugPrint('[YTMusic] song version cache not saved: $e');
      }
    });
  }

  /// Song versions of the music videos in [tracks], resolved in the
  /// background a few at a time (one search each), in list order so the
  /// rows on screen come first. [onFound] gets the index and the song;
  /// [cancelled] stops early (the page was closed).
  Future<void> resolveSongVersions(
    List<FlipTrack> tracks, {
    required void Function(int index, FlipTrack song) onFound,
    bool Function()? cancelled,
    int concurrency = 3,
  }) async {
    await _loadSongVersions();
    final todo = [
      for (var i = 0; i < tracks.length; i++)
        if (isVideoTrack(tracks[i])) i,
    ];
    var next = 0;
    Future<void> worker() async {
      while (next < todo.length) {
        if (cancelled?.call() ?? false) return;
        final i = todo[next++];
        final song = await findSongVersion(tracks[i]);
        if (song != null && !(cancelled?.call() ?? false)) onFound(i, song);
      }
    }

    await Future.wait([for (var w = 0; w < concurrency; w++) worker()]);
  }

  static bool isVideoTrack(FlipTrack t) {
    if (t.videoType != null) return t.videoType != 'MUSIC_VIDEO_TYPE_ATV';
    return t.thumbnailUrl?.contains('i.ytimg.com') ?? false;
  }

  /// The audio-only "song" (ATV) version of a music video, like YouTube
  /// Music plays in audio mode: same title (minus "Official Video" etc.),
  /// a shared artist, and a duration no longer than the video + 30s.
  /// Returns null when there is no confident match.
  Future<FlipTrack?> findSongVersion(FlipTrack video) async {
    await _loadSongVersions();
    final cached = _songVersionCache[video.id];
    if (cached != null) return cached;
    FlipTrack? match;
    try {
      final wanted = _normTitle(video.title, video.artists);
      if (wanted.isNotEmpty) {
        final artist =
            video.artists.isNotEmpty ? video.artists.first.name : video.artistName;
        final results = await searchSongs('$wanted $artist', limit: 10);
        final videoArtistIds =
            video.artists.map((a) => a.id).whereType<String>().toSet();
        final videoArtistNames =
            video.artists.map((a) => a.name.toLowerCase()).toSet()
              ..add(video.artistName.toLowerCase());
        FlipTrack? partial;
        for (final s in results) {
          if (isVideoTrack(s)) continue;
          final candTitle = _normTitle(s.title, s.artists);
          if (candTitle.isEmpty) continue;
          final exactTitle = candTitle == wanted;
          final closeTitle = exactTitle ||
              candTitle.contains(wanted) ||
              wanted.contains(candTitle);
          if (!closeTitle) continue;
          final sJoined = s.artistName.toLowerCase();
          final sharesArtist = s.artists.any((a) =>
                  (a.id != null && videoArtistIds.contains(a.id)) ||
                  videoArtistNames.contains(a.name.toLowerCase())) ||
              videoArtistNames.contains(sJoined) ||
              videoArtistNames.any((n) => n.isNotEmpty && sJoined.contains(n));
          if (!sharesArtist) continue;
          final vd = video.duration, sd = s.duration;
          if (vd != null && sd != null && (sd - vd).abs() > const Duration(seconds: 30)) {
            continue;
          }
          if (exactTitle) {
            match = s;
            break;
          }
          partial ??= s;
        }
        match ??= partial;
      }
    } catch (e) {
      debugPrint('[YTMusic] song version lookup failed: $e');
    }
    if (match != null) {
      _songVersionCache[video.id] = match;
      _saveSongVersions();
    }
    debugPrint('[YTMusic] song version of ${video.id}: ${match?.id ?? 'none'}');
    return match;
  }

  /// Lowercased title without video decorations, "Artist - " prefixes and
  /// featured-artist parts, for comparing a video with a song.
  static String _normTitle(String title, List<FlipArtistRef> artists) {
    var t = title.toLowerCase();
    // "Artist - Title" (uploads by labels/channels)
    for (final a in artists) {
      final prefix = '${a.name.toLowerCase()} - ';
      if (t.startsWith(prefix)) t = t.substring(prefix.length);
    }
    // Bracketed decorations and featuring credits.
    t = t.replaceAll(
        RegExp(
            r'[\(\[][^\)\]]*(official|music video|video|audio|lyric|visuali[sz]er|mv|hd|4k|1080p|remaster|explicit|clean|version|live|feat\.?|ft\.?|with )[^\)\]]*[\)\]]'),
        ' ');
    t = t.replaceAll(
        RegExp(r'\s[-–—|•/]+\s*(official|music video|lyric|audio|visuali[sz]er|live|remaster).*$'),
        ' ');
    t = t.replaceAll(RegExp(r'\s(feat\.?|ft\.?)\s.*$'), ' ');
    t = t.replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ');
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  Future<String?> getLyrics(String videoId) async {
    _ensureInitialized();
    return null;
  }

  /// Rate a song. [rating] is one of `LIKE`, `DISLIKE`, or `INDIFFERENT`.
  Future<bool> rateSong(String videoId, String rating) async {
    final endpoint = switch (rating.toUpperCase()) {
      'LIKE' => '/like/like',
      'DISLIKE' => '/like/dislike',
      'INDIFFERENT' || 'REMOVELIKE' => '/like/removelike',
      _ => null,
    };
    if (endpoint == null) return false;
    return _mutate(endpoint, {
      'target': {'videoId': videoId},
    });
  }

  /// Save or remove a playlist (or an album, via its `OLAK5uy_` playlist id)
  /// in the user's library.
  Future<bool> setPlaylistSaved(String playlistId, bool saved) {
    final id = playlistId.replaceFirst(RegExp('^VL'), '');
    return _mutate(saved ? '/like/like' : '/like/removelike', {
      'target': {'playlistId': id},
    });
  }

  Future<bool> setAlbumSaved(FlipAlbum album, bool saved) async {
    final pid = album.playlistId;
    if (pid == null) return false;
    return setPlaylistSaved(pid, saved);
  }

  Future<bool> setSubscribed(String channelId, bool subscribe) {
    return _mutate(
      subscribe ? '/subscription/subscribe' : '/subscription/unsubscribe',
      {
        'channelIds': [channelId],
      },
    );
  }

  /// [privacy] is `PRIVATE`, `UNLISTED` or `PUBLIC`.
  Future<String?> createPlaylist(
    String title, {
    String privacy = 'PRIVATE',
    String? description,
    List<String> videoIds = const [],
  }) async {
    if (!isAuthenticated) return null;
    try {
      final res = await _httpClient.postOrThrow('/playlist/create', {
        'title': title,
        'privacyStatus': privacy,
        if (description != null && description.isNotEmpty)
          'description': description,
        if (videoIds.isNotEmpty) 'videoIds': videoIds,
      });
      return res['playlistId']?.toString();
    } on YTRequestException catch (e) {
      debugPrint('[YTMusic] createPlaylist failed: $e');
      return null;
    }
  }

  Future<bool> deletePlaylist(String playlistId) => _mutate(
        '/playlist/delete',
        {'playlistId': playlistId.replaceFirst(RegExp('^VL'), '')},
      );

  Future<bool> renamePlaylist(String playlistId, String title) =>
      _editPlaylist(playlistId, [
        {'action': 'ACTION_SET_PLAYLIST_NAME', 'playlistName': title},
      ]);

  Future<bool> setPlaylistDescription(String playlistId, String description) =>
      _editPlaylist(playlistId, [
        {
          'action': 'ACTION_SET_PLAYLIST_DESCRIPTION',
          'playlistDescription': description,
        },
      ]);

  Future<bool> addToPlaylist(String playlistId, List<String> videoIds) =>
      _editPlaylist(playlistId, [
        for (final v in videoIds)
          {'action': 'ACTION_ADD_VIDEO', 'addedVideoId': v},
      ]);

  Future<bool> addPlaylistToPlaylist(String playlistId, String sourceId) =>
      _editPlaylist(playlistId, [
        {
          'action': 'ACTION_ADD_PLAYLIST',
          'addedFullListId': sourceId.replaceFirst(RegExp('^VL'), ''),
        },
      ]);

  /// Remove entries. Each track needs its [FlipTrack.setVideoId], which is
  /// only present on rows loaded from that playlist.
  Future<bool> removeFromPlaylist(String playlistId, List<FlipTrack> tracks) {
    final actions = [
      for (final t in tracks)
        if (t.setVideoId != null)
          {
            'action': 'ACTION_REMOVE_VIDEO',
            'setVideoId': t.setVideoId,
            'removedVideoId': t.id,
          },
    ];
    if (actions.isEmpty) return Future.value(false);
    return _editPlaylist(playlistId, actions);
  }

  Future<bool> movePlaylistTrack(
    String playlistId,
    FlipTrack track, {
    FlipTrack? before,
  }) {
    if (track.setVideoId == null) return Future.value(false);
    return _editPlaylist(playlistId, [
      {
        'action': 'ACTION_MOVE_VIDEO_BEFORE',
        'setVideoId': track.setVideoId,
        if (before?.setVideoId != null)
          'movedSetVideoIdSuccessor': before!.setVideoId,
      },
    ]);
  }

  Future<bool> _editPlaylist(String playlistId, List<Map> actions) =>
      _mutate('/browse/edit_playlist', {
        'playlistId': playlistId.replaceFirst(RegExp('^VL'), ''),
        'actions': actions,
      });

  Future<bool> _mutate(String endpoint, Map<String, dynamic> body) async {
    _ensureInitialized();
    if (!isAuthenticated) return false;
    try {
      final res = await _httpClient.postOrThrow(endpoint, body);
      final status = res['status']?.toString();
      // edit_playlist answers {"status": "STATUS_SUCCEEDED"}; others just
      // return a responseContext.
      return status == null || status == 'STATUS_SUCCEEDED';
    } on YTRequestException catch (e) {
      debugPrint('[YTMusic] $endpoint failed: $e');
      return false;
    }
  }

  List<FlipShelf> _parseShelves(List contents) {
    final shelves = <FlipShelf>[];
    for (final s in contents) {
      if (s is! Map) continue;
      final shelf = s['musicCarouselShelfRenderer'] ??
          s['musicShelfRenderer'] ??
          s['musicImmersiveCarouselShelfRenderer'] ??
          s['gridRenderer'];
      if (shelf is! Map) continue;

      final head = shelf['header']?['musicCarouselShelfBasicHeaderRenderer'] ??
          shelf['header']?['musicImmersiveCarouselShelfBasicHeaderRenderer'] ??
          shelf['header']?['gridHeaderRenderer'];
      final title =
          _getText(head?['title']) ?? _getText(shelf['title']) ?? '';
      final strapline = _getText(head?['strapline']);
      final moreEp = head?['moreContentButton']?['buttonRenderer']
              ?['navigationEndpoint']?['browseEndpoint'] ??
          shelf['bottomEndpoint']?['browseEndpoint'];

      final raw = <Map<String, dynamic>>[];
      _httpClient.findAllItems(shelf['contents'] ?? shelf['items'], raw);
      final items = raw.map(_mapItem).whereType<Object>().toList();
      if (items.isEmpty) continue;

      shelves.add(FlipShelf(
        title: title.isEmpty ? 'For you' : title,
        strapline: strapline,
        items: items,
        moreLink: moreEp is Map && moreEp['browseId'] != null
            ? FlipBrowseLink(
                browseId: moreEp['browseId'].toString(),
                params: moreEp['params']?.toString())
            : null,
      ));
    }
    return shelves;
  }

  /// Collect items from a browse response, following continuations of its
  /// main grid/shelf (capped by [_maxPages]).
  Future<List<Map<String, dynamic>>> _collectAllItems(
    Map<String, dynamic> firstPage,
  ) async {
    final items = <Map<String, dynamic>>[];
    _httpClient.findAllItems(firstPage, items);

    final container = _findKey(firstPage, 'gridRenderer') ??
        _findKey(firstPage, 'musicShelfRenderer') ??
        _findKey(firstPage, 'musicPlaylistShelfRenderer');
    var token = YTMHttpClient.continuationOf(container) ??
        YTMHttpClient.continuationOf(_primarySectionList(firstPage));
    var pages = 1;
    while (token != null && pages < _maxPages) {
      final next = await _httpClient.browseContinuation(token);
      final payload = YTMHttpClient.continuationPayload(next);
      if (payload == null) break;
      _httpClient.findAllItems(payload, items);
      token = YTMHttpClient.continuationOf(payload);
      pages++;
    }
    return items;
  }

  Map? _primarySectionList(Map<String, dynamic> data) {
    final contents = data['contents'];
    final tabs = contents?['singleColumnBrowseResultsRenderer']?['tabs'] ??
        contents?['twoColumnBrowseResultsRenderer']?['tabs'];
    if (tabs is List && tabs.isNotEmpty) {
      final sl = tabs.first?['tabRenderer']?['content']?['sectionListRenderer'];
      if (sl is Map) return sl;
    }
    final direct = contents?['sectionListRenderer'];
    if (direct is Map) return direct;
    final found = _findKey(data, 'sectionListRenderer');
    return found is Map ? found : null;
  }

  Object? _mapItem(Map<String, dynamic> m) {
    final browseId = m['browseId']?.toString();
    final pageType = m['pageType']?.toString();
    final type = m['itemType']?.toString().toLowerCase();

    if (browseId != null && browseId.isNotEmpty) {
      if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
          browseId.startsWith('MPRE') ||
          browseId.startsWith('FEmusic_library_privately_owned_release')) {
        return _mapToAlbum(m);
      }
      if (pageType == 'MUSIC_PAGE_TYPE_ARTIST' ||
          pageType == 'MUSIC_PAGE_TYPE_USER_CHANNEL' ||
          pageType == 'MUSIC_PAGE_TYPE_LIBRARY_ARTIST' ||
          browseId.startsWith('UC') ||
          browseId.startsWith('FEmusic_library_privately_owned_artist')) {
        return _mapToArtist(m);
      }
      if (pageType == 'MUSIC_PAGE_TYPE_PLAYLIST' ||
          browseId.startsWith('VL') ||
          browseId.startsWith('PL') ||
          browseId.startsWith('RD') ||
          browseId.startsWith('OLAK')) {
        return _mapToPlaylist(m);
      }
      if (m['videoId'] == null) return null; // podcasts, moods, etc.
    }

    if (m['videoId'] != null) {
      final t = _mapToTrack(m);
      return t.id.isEmpty ? null : t;
    }
    if (type == 'playlist' && m['playlistId'] != null) {
      return _mapToPlaylist(m);
    }
    return null;
  }

  List<FlipArtistRef> _refsFromParsed(dynamic list) {
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((a) => FlipArtistRef(
            name: a['name']?.toString() ?? '', id: a['id']?.toString()))
        .where((a) => a.name.isNotEmpty)
        .toList();
  }

  FlipTrack _mapToTrack(Map<String, dynamic> m) {
    final artists = _refsFromParsed(m['artists']);
    final album = m['album'] as Map?;
    final durationSecs = m['durationSeconds'] as int?;
    return FlipTrack(
      id: m['videoId']?.toString() ?? '',
      title: m['title']?.toString() ?? 'Unknown',
      artistName: artists.isNotEmpty
          ? artists.map((a) => a.name).join(', ')
          : 'Unknown Artist',
      artistId: artists.isNotEmpty ? artists.first.id : null,
      artists: artists,
      albumName: album?['name']?.toString(),
      albumId: album?['id']?.toString(),
      thumbnailUrl: _extractThumbnail(m['thumbnails']),
      duration: durationSecs != null ? Duration(seconds: durationSecs) : null,
      isExplicit: m['isExplicit'] == true,
      videoType: m['videoType']?.toString(),
      setVideoId: m['setVideoId']?.toString(),
      playsText: m['plays']?.toString(),
    );
  }

  FlipAlbum _mapToAlbum(Map<String, dynamic> m) {
    final artists = _refsFromParsed(m['artists']);
    final type = m['itemType']?.toString();
    return FlipAlbum(
      id: m['browseId']?.toString() ?? '',
      title: m['title']?.toString() ?? 'Unknown',
      artistName: artists.isNotEmpty
          ? artists.map((a) => a.name).join(', ')
          : 'Unknown Artist',
      artistId: artists.isNotEmpty ? artists.first.id : null,
      artists: artists,
      thumbnailUrl: _extractThumbnail(m['thumbnails']),
      year: m['year']?.toString(),
      type: (type == null || type.toLowerCase() == 'artist') ? 'Album' : type,
      playlistId: m['playlistId']?.toString(),
    );
  }

  FlipArtist _mapToArtist(Map<String, dynamic> m) {
    return FlipArtist(
      id: m['browseId']?.toString() ?? '',
      name: m['title']?.toString() ?? 'Unknown Artist',
      thumbnailUrl: _extractThumbnail(m['thumbnails']),
      subscribers: m['subscribers']?.toString(),
    );
  }

  FlipPlaylist _mapToPlaylist(Map<String, dynamic> m) {
    // Card subtitles are either the owner ("Playlist • YouTube Music") or,
    // for editorial mixes, the featured artists ("A, B, C"). Show the text
    // as YouTube does, minus the "Playlist" label and counts.
    final artists = _refsFromParsed(m['artists']);
    final rawId =
        m['browseId']?.toString() ?? m['playlistId']?.toString() ?? '';
    final parts = _splitDot(m['subtitle']?.toString())
        .where((p) =>
            p.toLowerCase() != 'playlist' &&
            !RegExp(r'^\d[\d.,]*[kmb]?\s+(songs?|tracks?|views?)',
                    caseSensitive: false)
                .hasMatch(p))
        .toList();
    final String? author = parts.isNotEmpty
        ? parts.join(' • ')
        : (artists.isNotEmpty ? artists.first.name : null);
    return FlipPlaylist(
      id: rawId.replaceFirst(RegExp('^VL'), ''),
      title: m['title']?.toString() ?? 'Unknown',
      author: author,
      authorId: artists.isNotEmpty ? artists.first.id : null,
      thumbnailUrl: _extractThumbnail(m['thumbnails']),
      trackCount: m['trackCount'] as int?,
    );
  }

  List<FlipTrack> _dedupeTracks(List<FlipTrack> tracks) {
    final seen = <String>{};
    return tracks.where((t) => seen.add(t.id)).toList();
  }

  String? _getText(dynamic obj) {
    if (obj == null) return null;
    if (obj is String) return obj;
    if (obj is! Map) return null;
    if (obj['runs'] is List) {
      final t = (obj['runs'] as List)
          .map((r) => r is Map ? (r['text']?.toString() ?? '') : '')
          .join('');
      return t.isEmpty ? null : t;
    }
    final s = obj['simpleText'] ?? obj['content'] ?? obj['text'];
    return s is String && s.isNotEmpty ? s : null;
  }

  String? _descriptionText(dynamic obj) {
    if (obj == null) return null;
    final shelf = obj is Map ? obj['musicDescriptionShelfRenderer'] : null;
    return _getText(shelf?['description'] ?? obj);
  }

  List<String> _splitDot(String? text) {
    if (text == null) return const [];
    return text
        .split('•')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
  }

  int? _parseCount(String text) {
    final m = RegExp(r'([\d,.]+)\s*([kKmM]?)').firstMatch(text);
    if (m == null) return null;
    final value = double.tryParse(m.group(1)!.replaceAll(',', ''));
    if (value == null) return null;
    final s = m.group(2)!.toLowerCase();
    return (value * (s == 'k' ? 1000 : s == 'm' ? 1000000 : 1)).round();
  }

  List<FlipArtistRef> _artistRefs(dynamic obj) {
    final runs = obj is Map ? obj['runs'] as List? : null;
    if (runs == null) return const [];
    final out = <FlipArtistRef>[];
    for (final r in runs) {
      if (r is! Map) continue;
      final text = r['text']?.toString().trim() ?? '';
      if (text.isEmpty || text == '•' || text == '&' || text == ',') continue;
      final id = r['navigationEndpoint']?['browseEndpoint']?['browseId']
          ?.toString();
      if (id == null && out.isNotEmpty) continue; // separators like " and "
      out.add(FlipArtistRef(name: text, id: id));
    }
    return out;
  }

  bool? _toggleState(Map? header) {
    final buttons = header?['buttons'];
    if (buttons is! List) return null;
    for (final b in buttons) {
      final t = b is Map ? b['toggleButtonRenderer'] : null;
      if (t is Map) {
        final v = t['isToggled'];
        return v == true || v == 'True';
      }
    }
    return null;
  }

  String? _extractThumbnail(dynamic obj) {
    if (obj == null) return null;
    List? thumbnails;
    if (obj is List) thumbnails = obj;
    if (obj is Map) {
      thumbnails = obj['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] ??
          obj['croppedSquareThumbnailRenderer']?['thumbnail']?['thumbnails'] ??
          obj['thumbnails'] ??
          obj['thumbnail']?['thumbnails'];
    }
    if (thumbnails != null && thumbnails.isNotEmpty) {
      final last = thumbnails.last;
      return last is Map ? last['url']?.toString() : null;
    }
    return null;
  }

  dynamic _findKey(dynamic data, String key) {
    if (data is Map) {
      if (data.containsKey(key)) return data[key];
      for (final v in data.values) {
        final res = _findKey(v, key);
        if (res != null) return res;
      }
    } else if (data is List) {
      for (final v in data) {
        final res = _findKey(v, key);
        if (res != null) return res;
      }
    }
    return null;
  }
}
