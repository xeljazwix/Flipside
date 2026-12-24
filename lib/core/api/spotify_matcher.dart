import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/music_models.dart';
import 'spotify_service.dart';
import 'youtube_music_service.dart';

/// Finds the YouTube Music recording of a Spotify track, so Spotify songs
/// play through the normal YouTube stream path (Spotify audio is DRM
/// protected and not available to other apps).
///
/// Candidates come from a YouTube Music song search by ISRC (often the exact
/// recording) and by "title artist"; music videos are the last resort (the
/// player then swaps them for their song version). Each candidate is scored
/// on title, artists and duration ([score]); the best one above the bar
/// wins. Matches are cached on disk, misses for the session only.
class SpotifyMatcher {
  SpotifyMatcher._();
  static final instance = SpotifyMatcher._();

  static const _maxEntries = 3000;

  final Map<String, FlipTrack> _hits = {};
  final Set<String> _misses = {};
  final Map<String, Future<FlipTrack?>> _inFlight = {};
  Future<void>? _loaded;
  Timer? _saveTimer;

  YouTubeMusicService get _yt => YouTubeMusicService.instance;

  String? cachedYoutubeId(String spotifyId) => _hits[spotifyId]?.id;

  String? cachedSpotifyIdForYoutube(String youtubeId) {
    for (final entry in _hits.entries) {
      if (entry.value.id == youtubeId) return entry.key;
    }
    return null;
  }

  /// Spotify ids found for YouTube songs in this session.
  final Map<String, String> _reverse = {};

  /// The Spotify id of [track]: its own, the one it was matched from, or the
  /// best search result. Null when Spotify has no confident match.
  Future<String?> spotifyIdFor(FlipTrack track) async {
    if (track.isSpotify) return track.id;
    await _load();
    final known = _reverse[track.id] ?? cachedSpotifyIdForYoutube(track.id);
    if (known != null) return known;
    final artist = track.artists.isNotEmpty ? track.artists.first.name : track.artistName;
    final found = await SpotifyService.instance
        .searchType('${baseTitle(track.title)} $artist'.trim(), 'track');
    String? best;
    var bestScore = 0;
    for (final c in found.tracks) {
      final s = score(c, track);
      if (s > bestScore) {
        best = c.id;
        bestScore = s;
      }
    }
    if (best != null) _reverse[track.id] = best;
    return best;
  }

  /// The Spotify id of a song known only by [id], without asking Spotify.
  String? knownSpotifyId(String id) =>
      isSpotifyId(id) ? id : _reverse[id] ?? cachedSpotifyIdForYoutube(id);

  /// Spotify ids have 22 characters, YouTube's 11.
  static bool isSpotifyId(String id) => id.length == 22;

  /// The YouTube Music track for [track]. YouTube tracks come back as is;
  /// null when a Spotify track has no confident match.
  Future<FlipTrack?> resolve(FlipTrack track) async {
    if (!track.isSpotify) return track;
    await _load();
    final hit = _hits[track.id];
    if (hit != null) return hit;
    if (_misses.contains(track.id)) return null;
    return _inFlight[track.id] ??= () async {
      try {
        final match = await _find(track);
        if (match == null) {
          _misses.add(track.id);
        } else {
          final resolved = match.copyWith(
            albumName: match.albumName ?? track.albumName,
            isExplicit: match.isExplicit || track.isExplicit,
            isrc: track.isrc,
          );
          _hits[track.id] = resolved;
          _scheduleSave();
        }
        debugPrint('[SpotifyMatch] ${track.title} / ${track.artistName}: ${match?.id ?? 'no match'}');
        return _hits[track.id];
      } catch (e) {
        // Network trouble: not cached, tried again next time.
        debugPrint('[SpotifyMatch] lookup failed: $e');
        return null;
      } finally {
        _inFlight.remove(track.id);
      }
    }();
  }

  Future<FlipTrack?> _find(FlipTrack sp) async {
    final artist = sp.artists.isNotEmpty ? sp.artists.first.name : sp.artistName;
    final byIsrc = sp.isrc == null || sp.isrc!.isEmpty
        ? Future.value(const <FlipTrack>[])
        : _yt.searchSongs(sp.isrc!, limit: 5).catchError((_) => const <FlipTrack>[]);
    final byText = _yt.searchSongs('${baseTitle(sp.title)} $artist', limit: 10);
    final isrcResults = await byIsrc;
    final textResults = await byText;

    FlipTrack? best;
    var bestScore = 0;
    void consider(FlipTrack c, {bool isrc = false}) {
      // Only match official YouTube Music audio tracks (never music videos).
      if (YouTubeMusicService.isVideoTrack(c)) return;
      final s = score(sp, c, fromIsrc: isrc);
      if (s > bestScore) {
        best = c;
        bestScore = s;
      }
    }

    for (final c in isrcResults) {
      consider(c, isrc: true);
    }
    for (final c in textResults) {
      consider(c);
    }
    if (best != null) return best;

    // Some songs exist on YouTube Music only as the artist's official music
    // video (Drake's "Hotline Bling", for one). Fan uploads are never used.
    final videos = await _yt.searchVideos('${baseTitle(sp.title)} $artist', limit: 8);
    for (final c in videos) {
      if (c.videoType != 'MUSIC_VIDEO_TYPE_OMV') continue;
      final s = score(sp, c, video: true);
      if (s > bestScore) {
        best = c;
        bestScore = s;
      }
    }
    return best;
  }

/// Words that make a different recording of the same song.
  static const _variantWords = [
    'live',
    'remix',
    'acoustic',
    'instrumental',
    'karaoke',
    'cover',
    'sped up',
    'slowed',
    'reverb',
    'nightcore',
    '8d',
    'demo',
  ];

  /// How well YouTube track [yt] matches Spotify track [sp]; 0 = reject.
  /// Title and artist must agree; duration and ISRC raise the score.
  @visibleForTesting
  ///
  /// With [video], [yt] is an official music video, which often runs longer
  /// than the song (an intro or an outro): up to two minutes more is fine.
  static int score(FlipTrack sp, FlipTrack yt, {bool fromIsrc = false, bool video = false}) {
    final spBase = baseTitle(sp.title);
    final ytBase = baseTitle(_dropArtistPrefix(yt.title, yt.artists));
    if (spBase.isEmpty || ytBase.isEmpty) return 0;

    var s = 0;
    if (spBase == ytBase) {
      s += 50;
    } else if (spBase.contains(ytBase) || ytBase.contains(spBase)) {
      s += 25;
    } else if (!fromIsrc) {
      return 0;
    }

    // Live / remix / cover on one side only: another recording.
    final spFull = norm(sp.title);
    final ytFull = norm(yt.title);
    for (final w in _variantWords) {
      if (_hasWord(spFull, w) != _hasWord(ytFull, w)) return 0;
    }

    final spArtists = {
      for (final a in sp.artists) norm(a.name),
      if (sp.artists.isEmpty) norm(sp.artistName),
    }..remove('');
    final ytArtists = {
      for (final a in yt.artists) norm(a.name),
      norm(yt.artistName),
    }..remove('');
    final ytJoined = ytArtists.join(' ');
    final sharesArtist = spArtists.any((a) =>
        ytArtists.contains(a) || ytJoined.contains(a) || ytArtists.any((y) => a.contains(y)));
    if (sharesArtist) {
      s += 30;
    } else if (!fromIsrc) {
      return 0;
    }

    final sd = sp.duration, yd = yt.duration;
    if (sd != null && yd != null) {
      if (video) {
        final extra = (yd - sd).inSeconds;
        if (extra < -15 || extra > 120) return 0;
      } else {
        final diff = (sd - yd).inSeconds.abs();
        if (diff > 30) return 0;
        s += diff <= 3 ? 20 : (diff <= 10 ? 10 : 0);
      }
    }
    if (fromIsrc) s += 15;
    if (!yt.isMusicVideo) s += 5;
    // An ISRC hit still needs some agreement beyond the search itself.
    return s >= (fromIsrc ? 45 : 60) ? s : 0;
  }

  static bool _hasWord(String s, String w) =>
      RegExp('(^|\\s)${RegExp.escape(w)}(\\s|\$)').hasMatch(s);

  static String norm(String s) => s
      .toLowerCase()
      .replaceAll('&', ' and ')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  /// The title without "(feat. X)", "[Remastered]", " - 2011 Remaster",
  /// "- Radio Edit" and similar notes.
  static String baseTitle(String title) {
    var t = title;
    t = t.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '');
    t = t.replaceAll(RegExp(r'\s+-\s+.*$'), '');
    t = t.replaceAll(RegExp(r'\s+(feat|ft)\.?\s.*$', caseSensitive: false), '');
    return norm(t);
  }

  static String _dropArtistPrefix(String title, List<FlipArtistRef> artists) {
    final lower = title.toLowerCase();
    for (final a in artists) {
      final p = '${a.name.toLowerCase()} - ';
      if (lower.startsWith(p)) return title.substring(p.length);
    }
    return title;
  }

Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/spotify_matches.json');

  Future<void> _load() => _loaded ??= () async {
        try {
          final f = await _file();
          if (!await f.exists()) return;
          final j = jsonDecode(await f.readAsString());
          if (j is! Map) return;
          j.forEach((k, v) {
            if (k is String && v is Map) {
              final track = FlipTrack.fromJson(v.cast<String, dynamic>());
              // Drop stale cached video matches so they resolve cleanly to
              // YouTube Music audio tracks.
              if (!YouTubeMusicService.isVideoTrack(track)) {
                _hits[k] = track;
              }
            }
          });
        } catch (e) {
          debugPrint('[SpotifyMatch] cache load failed: $e');
        }
      }();

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () async {
      try {
        while (_hits.length > _maxEntries) {
          _hits.remove(_hits.keys.first);
        }
        final f = await _file();
        await f.writeAsString(jsonEncode({for (final e in _hits.entries) e.key: e.value.toJson()}));
      } catch (e) {
        debugPrint('[SpotifyMatch] cache save failed: $e');
      }
    });
  }

  Future<void> clearCache() async {
    await _load();
    _hits.clear();
    _misses.clear();
    _scheduleSave();
  }
}
