import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../features/library/providers/library_provider.dart';
import '../api/spotify_matcher.dart';
import '../api/youtube_music_service.dart';
import '../models/music_models.dart';
import 'sonar_models.dart';
import 'sonar_tools.dart';

class SonarDraftException implements Exception {
  final String message;
  const SonarDraftException(this.message);

  @override
  String toString() => message;
}

/// Runs Sonar's tools for one answer. Remembers every item the tools
/// returned, so `show_results` can turn the model's ids into cards.
class SonarToolbox {
  final Ref _ref;

  final bool library;

  final _pictures = <String, SonarPicture>{};

  final _seen = <String, Object>{};

  /// Ids of the listener's own playlists (from `get_library`): the only
  /// ones a draft may add to.
  final _own = <String>{};

  final String? webKey;

  SonarToolbox(this._ref, {required this.library, this.webKey});

  /// Checks a Firecrawl key with a one-result search. Null when it works,
  /// else a short reason (never Firecrawl's own message).
  static Future<String?> checkWebKey(String key) async {
    try {
      final r = await _webPost(key, {'query': 'music', 'limit': 1});
      if (r.statusCode == 200) return null;
      return switch (r.statusCode) {
        401 || 403 => 'Firecrawl did not accept this key.',
        402 => "The key works, but this month's free credits are used up.",
        429 => 'Too many requests right now. Try again in a minute.',
        _ => 'Firecrawl did not answer (${r.statusCode}).',
      };
    } catch (_) {
      return "Couldn't reach Firecrawl. Check your connection.";
    }
  }

  static Future<http.Response> _webPost(String key, Map<String, Object?> body) => http
      .post(SonarTools.webUri,
          headers: {'Authorization': 'Bearer $key', 'Content-Type': 'application/json'},
          body: jsonEncode(body))
      .timeout(const Duration(seconds: 20));

  Future<String> _web(Map<String, Object?> a) async {
    final q = (a['query'] as String? ?? '').trim();
    if (q.isEmpty) return _error('Give something to search for.');
    final key = webKey;
    if (key == null) return _error('Web search is not set up. Answer without it.');
    final r = await _webPost(key, SonarTools.webBody(q, within: a['within'] as String?));
    if (r.statusCode != 200) return SonarTools.webError(r.statusCode);
    return SonarTools.webSearchResults(jsonDecode(utf8.decode(r.bodyBytes)));
  }

  /// Songs the listener liked or played lately ([SonarTools.knownKeys]),
  /// loaded once per answer and only when the library is shared.
  Future<Set<String>>? _known;

  Future<Set<String>> _knownSongs() => _known ??= () async {
        if (!library) return <String>{};
        Future<List<FlipTrack>> get(Future<List<FlipTrack>> f) =>
            f.timeout(const Duration(seconds: 8)).catchError((Object _) => <FlipTrack>[]);
        final r = await Future.wait([get(_ref.read(likedSongsProvider.future)), get(_ref.read(listenHistoryProvider.future))]);
        return {for (final t in r.expand((x) => x)) ...SonarTools.knownKeys(t)};
      }();

  String _addPicture(SonarPicture p) {
    final known = _pictures.entries.where((e) => e.value.url == p.url).firstOrNull;
    if (known != null) return known.key;
    final id = 'pic${_pictures.length + 1}';
    _pictures[id] = p;
    return id;
  }

  Iterable<Object> get seen => _seen.values;

  YouTubeMusicService get _yt => YouTubeMusicService.instance;

  static String _error(String message) => jsonEncode({'error': message});

  List<Map<String, Object?>> _keep(Iterable<Object> items) => [
        for (final i in items) ?_remember(i),
      ];

  Map<String, Object?>? _remember(Object item) {
    final key = SonarTools.keyOf(item);
    if (key.isEmpty) return null;
    _seen[key] = item;
    return SonarTools.itemJson(item);
  }

  /// Wikipedia's API needs no key; it asks apps to say who they are.
  static const _wikiAgent = 'Flipside/1.0 (music player app)';

  Future<String> _wikipedia(Map<String, Object?> a) async {
    final q = (a['query'] as String? ?? '').trim();
    if (q.isEmpty) return _error('Give something to look up.');
    final r = await _get(SonarTools.wikiUri(q));
    if (r.statusCode != 200) return _error('Wikipedia did not answer (${r.statusCode}).');
    return SonarTools.wikiResults(jsonDecode(utf8.decode(r.bodyBytes)), picture: _addPicture);
  }

  Future<http.Response> _get(Uri uri) => http
      .get(uri, headers: {'User-Agent': _wikiAgent})
      .timeout(const Duration(seconds: 12));

  Future<String> _news(Map<String, Object?> a) async {
    final q = (a['query'] as String? ?? '').trim();
    if (q.isEmpty) return _error('Give something to look for.');
    final r = await _get(SonarTools.newsUri(q, within: a['within'] as String?));
    if (r.statusCode != 200) return _error('The news search did not answer (${r.statusCode}).');
    return SonarTools.newsResults(utf8.decode(r.bodyBytes));
  }

  Future<({int id, String name, String? picture})?> _deezerArtist(String name) async {
    final r = await _get(SonarTools.deezerArtistUri(name));
    if (r.statusCode != 200) return null;
    return SonarTools.deezerArtist(jsonDecode(utf8.decode(r.bodyBytes)), name);
  }

  Future<String> _releases(Map<String, Object?> a) async {
    final name = (a['artist'] as String? ?? '').trim();
    if (name.isEmpty) return _error('Give the artist.');
    final artist = await _deezerArtist(name);
    if (artist == null) return jsonEncode({'releases': [], 'note': 'No artist called $name was found.'});
    final r = await _get(SonarTools.deezerAlbumsUri(artist.id));
    if (r.statusCode != 200) return _error('The release list did not answer (${r.statusCode}).');
    return SonarTools.releasesResults(jsonDecode(utf8.decode(r.bodyBytes)), artist.name);
  }

  Future<String> _findImages(Map<String, Object?> a) async {
    final q = (a['query'] as String? ?? '').trim();
    if (q.isEmpty) return _error('Say what the pictures should show.');
    final found = <SonarPicture>[];
    final results = await Future.wait([
      _deezerArtist(q).catchError((_) => null),
      _get(SonarTools.wikiUri(q)).then<http.Response?>((r) => r).catchError((_) => null),
    ]);
    final artist = results[0] as ({int id, String name, String? picture})?;
    if (artist?.picture != null) {
      String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');
      if (norm(artist!.name) == norm(q)) {
        found.add(SonarPicture(artist.picture!, caption: artist.name, source: 'Deezer', round: true));
      }
    }
    final wiki = results[1] as http.Response?;
    if (wiki != null && wiki.statusCode == 200) {
      final j = jsonDecode(utf8.decode(wiki.bodyBytes));
      final pages = j is Map && j['query'] is Map ? (j['query'] as Map)['pages'] : null;
      final list = [if (pages is List) ...pages.whereType<Map>()]
        ..sort((x, y) => ((x['index'] as num?) ?? 99).compareTo((y['index'] as num?) ?? 99));
      for (final p in list) {
        final t = p['thumbnail'] is Map ? (p['thumbnail'] as Map)['source'] : null;
        if (t is String && t.startsWith('https://')) {
          found.add(SonarPicture(t, caption: '${p['title']}', source: 'Wikipedia'));
        }
      }
    }
    if (found.isEmpty) return jsonEncode({'pictures': [], 'note': 'No pictures found.'});
    return jsonEncode({
      'pictures': [
        for (final p in found.take(SonarTools.maxPictures))
          {'id': _addPicture(p), 'caption': ?p.caption, 'source': ?p.source},
      ],
    });
  }

  String _showImages(Map<String, Object?> a, void Function(SonarPictureGroup)? onPictures) {
    final raw = a['images'];
    if (raw is! List || raw.isEmpty) return _error('Give the picture ids to show.');
    final shown = <SonarPicture>[];
    final missing = <String>[];
    for (final x in raw.take(SonarTools.maxPictures)) {
      final id = (x is Map ? '${x['id'] ?? ''}' : '$x').trim();
      final caption = x is Map && x['caption'] is String && (x['caption'] as String).trim().isNotEmpty
          ? (x['caption'] as String).trim()
          : null;
      final pic = _pictures[id] ?? _pictureOfItem(id);
      if (pic == null) {
        missing.add(id);
      } else if (!shown.any((p) => p.url == pic.url)) {
        shown.add(SonarPicture(pic.url, caption: caption ?? pic.caption, source: pic.source, round: pic.round));
      }
    }
    if (shown.isNotEmpty) onPictures?.call(SonarPictureGroup(shown));
    return jsonEncode({
      'shown': shown.length,
      if (missing.isNotEmpty) 'not_found': missing,
      if (missing.isNotEmpty)
        'note': 'Use picture ids from find_images or search_wikipedia, or type:id of a music item.',
    });
  }

  SonarPicture? _pictureOfItem(String id) {
    final item = _seen[id] ?? _seen.entries.where((e) => e.key.endsWith(':$id')).firstOrNull?.value;
    return switch (item) {
      FlipArtist x when x.thumbnailUrl != null =>
        SonarPicture(upscaleThumbnail(x.thumbnailUrl, 544)!, caption: x.name, round: true),
      FlipAlbum x when x.thumbnailUrl != null =>
        SonarPicture(upscaleThumbnail(x.thumbnailUrl, 544)!, caption: x.title),
      FlipPlaylist x when x.thumbnailUrl != null => SonarPicture(x.thumbnailUrl!, caption: x.title),
      FlipTrack x when (x.largeThumbnail ?? x.thumbnailUrl) != null =>
        SonarPicture((x.largeThumbnail ?? x.thumbnailUrl)!, caption: x.title),
      _ => null,
    };
  }

  String _ask(Map<String, Object?> a, void Function(SonarQuestion)? onQuestion) {
    final q = (a['question'] as String? ?? '').trim();
    final raw = a['options'];
    final options = [
      if (raw is List)
        for (final o in raw)
          if ('$o'.trim().isNotEmpty) '$o'.trim(),
    ].take(SonarTools.maxChoices).toList();
    if (q.isEmpty) return _error('Give the question.');
    if (options.length < 2) return _error('Give at least two choices.');
    onQuestion?.call(SonarQuestion(question: q, options: options, multiple: a['multiple'] == true));
    return jsonEncode({'asked': true, 'note': 'The listener answers in their next message.'});
  }

  static int _limit(Object? v, int fallback, int max) =>
      (v is num ? v.toInt() : int.tryParse('$v') ?? fallback).clamp(1, max);

  Future<String> run(
    SonarToolCall call, {
    required void Function(SonarCardGroup) onShow,
    required void Function(SonarDraft) onDraft,
    void Function(SonarPictureGroup)? onPictures,
    void Function(SonarQuestion)? onQuestion,
  }) async {
    try {
      return await switch (call.name) {
        SonarTools.news => _news(call.args),
        SonarTools.web => _web(call.args),
        SonarTools.releases => _releases(call.args),
        SonarTools.findImages => _findImages(call.args),
        SonarTools.showImages => Future.value(_showImages(call.args, onPictures)),
        SonarTools.ask => Future.value(_ask(call.args, onQuestion)),
        SonarTools.search => _search(call.args),
        SonarTools.details => _details(call.args),
        SonarTools.library => _library(call.args),
        SonarTools.wiki => _wikipedia(call.args),
        SonarTools.show => _knownSongs().then((k) => _show(call.args, onShow, k)),
        SonarTools.draft => Future.value(_draft(call.args, onDraft)),
        _ => Future.value(_error('There is no tool called ${call.name}.')),
      }
          .timeout(const Duration(seconds: 30));
    } on TimeoutException {
      return _error('YouTube Music took too long to answer.');
    } catch (e) {
      return _error('That did not work: $e');
    }
  }

  Future<String> _search(Map<String, Object?> a) async {
    final q = (a['query'] as String? ?? '').trim();
    if (q.isEmpty) return _error('Give a query.');
    final n = _limit(a['limit'], 6, 10);
    final List<Object> found = switch (a['type']) {
      'albums' => await _yt.searchAlbums(q, limit: n),
      'artists' => await _yt.searchArtists(q, limit: n),
      'playlists' => await _yt.searchPlaylists(q, limit: n),
      _ => await _yt.searchSongs(q, limit: n),
    };
    if (found.isEmpty) return jsonEncode({'results': [], 'note': 'Nothing found. Try other words.'});
    final known = await _knownSongs();
    return jsonEncode({
      'results': [
        for (final i in found)
          if (_remember(i) case final j?) i is FlipTrack && SonarTools.isKnown(i, known) ? {...j, 'known': true} : j,
      ],
    });
  }

  Future<String> _details(Map<String, Object?> a) async {
    final id = (a['id'] as String? ?? '').trim();
    final type = a['type'] as String? ?? '';
    if (id.isEmpty) return _error('Give an id.');
    final known = _seen['$type:$id'];
    final spotify = switch (known) {
      FlipAlbum x => x.source == FlipSource.spotify,
      FlipPlaylist x => x.source == FlipSource.spotify,
      FlipArtist x => x.source == FlipSource.spotify,
      _ => false,
    };
    if (spotify) {
      return _error('Spotify items can be shown but not opened here. '
          'Search YouTube Music for it instead.');
    }
    switch (type) {
      case 'album':
        final album = await _yt.getAlbum(id);
        if (album == null) return _error('No album with that id.');
        return jsonEncode({
          ...?_remember(album),
          'songs': _keep(album.tracks.take(40)),
        });
      case 'playlist':
        final p = await _yt.getPlaylist(id);
        if (p == null) return _error('No playlist with that id.');
        return jsonEncode({
          ...?_remember(p),
          'songs': _keep(p.tracks.take(40)),
          if (p.tracks.length > 40) 'more_songs': p.tracks.length - 40,
        });
      case 'artist':
        final r = await _yt.getArtist(id);
        if (r == null) return _error('No artist with that id.');
        return jsonEncode({
          ...?_remember(r),
          'top_songs': _keep(r.topTracks.take(10)),
          'albums': _keep(r.albums.take(12)),
          'singles': _keep(r.singles.take(8)),
          'related_artists': _keep(r.related.take(8)),
        });
      default:
        return _error('The type must be album, playlist or artist.');
    }
  }

  Future<String> _library(Map<String, Object?> a) async {
    if (!library) return _error('The listener has not shared their library.');
    final n = _limit(a['limit'], 30, 100);
    final List<Object> items = switch (a['section']) {
      'playlists' => await _ref.read(unifiedPlaylistsProvider.future),
      'albums' => await _ref.read(unifiedAlbumsProvider.future),
      'artists' => await _ref.read(unifiedArtistsProvider.future),
      _ => await _ref.read(likedSongsProvider.future),
    };
    final shown = items.take(n).toList();
    for (final p in shown.whereType<FlipPlaylist>()) {
      if (p.source == FlipSource.youtube && _canTakeSongs(p.id)) _own.add(p.id);
    }
    return jsonEncode({'total': items.length, 'items': _keep(shown)});
  }

  static bool _canTakeSongs(String id) => SonarTools.canTakeSongs(id);

  String _draft(Map<String, Object?> a, void Function(SonarDraft) onDraft) {
    final r = SonarTools.draftFrom(a, seen: _seen, own: _own);
    if (r.draft != null) onDraft(r.draft!);
    return r.result;
  }

  static Future<String> saveDraft(Ref ref, SonarDraft d) async {
    final yt = YouTubeMusicService.instance;
    if (!yt.isAuthenticated) {
      throw const SonarDraftException('Sign in to YouTube Music to save playlists.');
    }
    final ids = <String>[];
    for (final c in d.songs) {
      var t = SonarTools.itemOf(c) as FlipTrack;
      if (t.isSpotify) {
        final match = await SpotifyMatcher.instance.resolve(t).catchError((Object _) => null);
        if (match == null) continue;
        t = match;
      }
      if (!ids.contains(t.id)) ids.add(t.id);
    }
    if (ids.isEmpty) {
      throw const SonarDraftException('None of these songs could be found on YouTube Music.');
    }
    final String id;
    if (d.playlistId == null) {
      final created = await yt.createPlaylist(d.title, description: d.description, videoIds: ids);
      if (created == null) throw const SonarDraftException("Couldn't create the playlist.");
      id = created;
    } else {
      final ok = await yt.addToPlaylist(d.playlistId!, ids);
      if (!ok) throw SonarDraftException("Couldn't add the songs to ${d.title}.");
      id = d.playlistId!;
    }
    ref.invalidate(libraryPlaylistsProvider);
    forgetTaste();
    return id;
  }

  String _show(Map<String, Object?> a, void Function(SonarCardGroup) onShow, Set<String> known) {
    final raw = a['items'];
    if (raw is! List || raw.isEmpty) return _error('Give the items to show.');
    final cards = <SonarCard>[];
    final keys = <String>{};
    final missing = <String>[];
    final skipped = <String>[];
    final withKnown = a['include_known'] == true;
    for (final x in raw.take(SonarTools.maxCards)) {
      if (x is! Map) continue;
      final id = '${x['id'] ?? ''}'.trim();
      final type = '${x['type'] ?? 'song'}'.trim();
      // A wrong type with a right id still finds the item.
      final item = _seen['$type:$id'] ??
          _seen.entries.where((e) => e.key.endsWith(':$id')).firstOrNull?.value;
      if (item == null) {
        missing.add(id);
      } else if (!withKnown && item is FlipTrack && SonarTools.isKnown(item, known)) {
        skipped.add('${item.title} — ${item.artistName}');
      } else if (keys.add(SonarTools.keyOf(item))) {
        cards.add(SonarTools.cardOf(item));
      }
    }
    if (cards.isNotEmpty) {
      final title = a['title'];
      onShow(SonarCardGroup(title: title is String && title.trim().isNotEmpty ? title.trim() : null, items: cards));
    }
    return jsonEncode({
      'shown': cards.length,
      if (missing.isNotEmpty) 'not_found': missing,
      if (missing.isNotEmpty) 'note': 'Only ids returned by search_music, get_details or get_library work.',
      if (skipped.isNotEmpty) 'left_out_known': skipped,
      if (skipped.isNotEmpty && cards.isEmpty)
        'note': 'The listener already knows all of these. Show new songs instead.',
    });
  }

static String? _taste;
  static DateTime? _tasteAt;

  /// The listener's taste summary (see [SonarTools.taste]), kept for half
  /// an hour. Parts that fail to load are left out.
  static Future<String?> taste(Ref ref) async {
    final at = _tasteAt;
    if (at != null && DateTime.now().difference(at) < const Duration(minutes: 30)) return _taste;
    Future<List<T>> get<T>(Future<List<T>> f) =>
        f.timeout(const Duration(seconds: 8)).catchError((Object _) => <T>[]);
    final r = await Future.wait([
      get(ref.read(likedSongsProvider.future)),
      get(ref.read(unifiedArtistsProvider.future)),
      get(ref.read(unifiedAlbumsProvider.future)),
      get(ref.read(unifiedPlaylistsProvider.future)),
    ]);
    _taste = SonarTools.taste(
      liked: r[0].cast<FlipTrack>(),
      artists: r[1].cast<FlipArtist>(),
      albums: r[2].cast<FlipAlbum>(),
      playlists: r[3].cast<FlipPlaylist>(),
    );
    _tasteAt = DateTime.now();
    return _taste;
  }

  static void forgetTaste() => _tasteAt = null;
}
