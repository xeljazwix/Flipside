/// App-level models for YouTube Music data, built from InnerTube responses
/// by `YouTubeMusicService`.
library;

class FlipArtistRef {
  final String name;
  final String? id;

  const FlipArtistRef({required this.name, this.id});
}

class FlipBrowseLink {
  final String browseId;
  final String? params;

  const FlipBrowseLink({required this.browseId, this.params});
}

enum FlipSource { youtube, spotify }

class FlipTrack {
  final String id; // YouTube video ID or Spotify track ID
  final String title;
  final String artistName;
  final String? artistId;
  final List<FlipArtistRef> artists;
  final String? albumName;
  final String? albumId;
  final String? thumbnailUrl;
  final Duration? duration;
  final bool isExplicit;

  /// `MUSIC_VIDEO_TYPE_ATV` (audio track), `_OMV` (official video), `_UGC`...
  final String? videoType;

  /// Playlist-item id (`playlistSetVideoId`). Needed to remove or move this
  /// entry inside an editable playlist. Only set for playlist rows.
  final String? setVideoId;

  final String? playsText;

  /// Which service this track came from. Defaults to YouTube for backward
  /// compatibility.
  final FlipSource source;

  /// International Standard Recording Code (Spotify tracks), used to find
  /// the exact recording on YouTube Music.
  final String? isrc;

  bool get isSpotify => source == FlipSource.spotify;

  const FlipTrack({
    required this.id,
    required this.title,
    required this.artistName,
    this.artistId,
    this.artists = const [],
    this.albumName,
    this.albumId,
    this.thumbnailUrl,
    this.duration,
    this.isExplicit = false,
    this.videoType,
    this.setVideoId,
    this.playsText,
    this.source = FlipSource.youtube,
    this.isrc,
  });

  bool get isMusicVideo =>
      videoType != null && videoType != 'MUSIC_VIDEO_TYPE_ATV';

  String? get largeThumbnail => upscaleThumbnail(thumbnailUrl, 544);

  FlipTrack copyWith({
    String? id,
    String? title,
    String? artistName,
    String? artistId,
    List<FlipArtistRef>? artists,
    String? albumName,
    String? albumId,
    String? thumbnailUrl,
    Duration? duration,
    bool? isExplicit,
    String? videoType,
    String? setVideoId,
    String? playsText,
    FlipSource? source,
    String? isrc,
  }) {
    return FlipTrack(
      id: id ?? this.id,
      title: title ?? this.title,
      artistName: artistName ?? this.artistName,
      artistId: artistId ?? this.artistId,
      artists: artists ?? this.artists,
      albumName: albumName ?? this.albumName,
      albumId: albumId ?? this.albumId,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      duration: duration ?? this.duration,
      isExplicit: isExplicit ?? this.isExplicit,
      videoType: videoType ?? this.videoType,
      setVideoId: setVideoId ?? this.setVideoId,
      playsText: playsText ?? this.playsText,
      source: source ?? this.source,
      isrc: isrc ?? this.isrc,
    );
  }

  /// Compact JSON for on-disk caches (song versions, saved session).
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artistName,
        if (artistId != null) 'artistId': artistId,
        if (artists.isNotEmpty) 'artists': [for (final a in artists) {'name': a.name, 'id': a.id}],
        if (albumName != null) 'album': albumName,
        if (albumId != null) 'albumId': albumId,
        if (thumbnailUrl != null) 'thumb': thumbnailUrl,
        if (duration != null) 'ms': duration!.inMilliseconds,
        if (isExplicit) 'explicit': true,
        if (videoType != null) 'type': videoType,
        if (setVideoId != null) 'set': setVideoId,
        if (source == FlipSource.spotify) 'source': 'spotify',
        if (isrc != null) 'isrc': isrc,
      };

  static FlipTrack fromJson(Map<String, dynamic> m) => FlipTrack(
        id: m['id'] as String,
        title: m['title'] as String? ?? '',
        artistName: m['artist'] as String? ?? '',
        artistId: m['artistId'] as String?,
        artists: [
          for (final a in (m['artists'] as List? ?? const []))
            FlipArtistRef(name: (a as Map)['name'] as String, id: a['id'] as String?),
        ],
        albumName: m['album'] as String?,
        albumId: m['albumId'] as String?,
        thumbnailUrl: m['thumb'] as String?,
        duration: m['ms'] == null ? null : Duration(milliseconds: m['ms'] as int),
        isExplicit: m['explicit'] == true,
        videoType: m['type'] as String?,
        setVideoId: m['set'] as String?,
        source: (m['source'] as String?) == 'spotify' ? FlipSource.spotify : FlipSource.youtube,
        isrc: m['isrc'] as String?,
      );

  @override
  String toString() => 'FlipTrack($id, "$title" by $artistName)';
}

String? upscaleThumbnail(String? url, int size) {
  if (url == null) return null;
  // lh3.googleusercontent.com/...=w120-h120-l90-rj
  final g = RegExp(r'=w\d+-h\d+');
  if (g.hasMatch(url)) return url.replaceFirst(g, '=w$size-h$size');
  final s = RegExp(r'=s\d+');
  if (s.hasMatch(url)) return url.replaceFirst(s, '=s$size');
  return url;
}

class FlipAlbum {
  final String id; // YouTube browse ID (MPREb_...)
  final String title;
  final String artistName;
  final String? artistId;
  final List<FlipArtistRef> artists;
  final String? thumbnailUrl;
  final String? year;
  final String? type; // "Album", "Single", "EP"
  final List<FlipTrack> tracks;

  /// The album's playlist id (`OLAK5uy_...`): used for playback, queueing and
  /// saving the album to the library.
  final String? playlistId;
  final String? description;

  /// "12 songs"
  final String? trackCountText;

  /// "53 minutes"
  final String? durationText;

  final bool? inLibrary;
  final List<FlipAlbum> otherVersions;

  /// Which service the album comes from (its [id] is that service's id).
  final FlipSource source;

  const FlipAlbum({
    required this.id,
    required this.title,
    required this.artistName,
    this.artistId,
    this.artists = const [],
    this.thumbnailUrl,
    this.year,
    this.type,
    this.tracks = const [],
    this.playlistId,
    this.description,
    this.trackCountText,
    this.durationText,
    this.inLibrary,
    this.otherVersions = const [],
    this.source = FlipSource.youtube,
  });

  @override
  String toString() => 'FlipAlbum($id, "$title" by $artistName)';
}

class FlipArtist {
  final String id; // YouTube channel ID (browse id)
  final String name;
  final String? thumbnailUrl;
  final String? subscribers;
  final List<FlipTrack> topTracks;
  final List<FlipAlbum> albums;

  final String? description;

  /// "207M monthly audience"
  final String? monthlyAudience;

  /// "5,409,889,352 views"
  final String? viewsText;

  /// Channel id to (un)subscribe with. Differs from [id] for topic artists.
  final String? subscribeChannelId;
  final bool? isSubscribed;

  /// Playlist of all top songs (`Top songs`, then "See all").
  final String? topSongsPlaylistId;

  /// Artist radio / shuffle playlist ids from the header buttons.
  final String? radioPlaylistId;
  final String? shufflePlaylistId;

  final List<FlipAlbum> singles;
  final List<FlipTrack> videos;
  final List<FlipPlaylist> playlists;
  final List<FlipPlaylist> featuredOn;
  final List<FlipArtist> related;

  final FlipBrowseLink? albumsLink;
  final FlipBrowseLink? singlesLink;

  /// Which service the artist comes from (its [id] is that service's id).
  final FlipSource source;

  const FlipArtist({
    required this.id,
    required this.name,
    this.thumbnailUrl,
    this.subscribers,
    this.topTracks = const [],
    this.albums = const [],
    this.description,
    this.monthlyAudience,
    this.viewsText,
    this.subscribeChannelId,
    this.isSubscribed,
    this.topSongsPlaylistId,
    this.radioPlaylistId,
    this.shufflePlaylistId,
    this.singles = const [],
    this.videos = const [],
    this.playlists = const [],
    this.featuredOn = const [],
    this.related = const [],
    this.albumsLink,
    this.singlesLink,
    this.source = FlipSource.youtube,
  });

  @override
  String toString() => 'FlipArtist($id, "$name")';
}

class FlipPlaylist {
  final String id; // YouTube playlist ID (without the VL prefix)
  final String title;
  final String? author;
  final String? authorId;
  final String? thumbnailUrl;
  final int? trackCount;
  final List<FlipTrack> tracks;
  final String? description;

  /// "Playlist • 2022" style first subtitle, split into parts.
  final String? year;

  /// "8.8K views"
  final String? viewsText;

  /// "1 hour"
  final String? durationText;

  final bool isEditable;

  final bool? inLibrary;

  /// Which service the playlist comes from (its [id] is that service's id).
  final FlipSource source;

  const FlipPlaylist({
    required this.id,
    required this.title,
    this.author,
    this.authorId,
    this.thumbnailUrl,
    this.trackCount,
    this.tracks = const [],
    this.description,
    this.year,
    this.viewsText,
    this.durationText,
    this.isEditable = false,
    this.inLibrary,
    this.source = FlipSource.youtube,
  });

  @override
  String toString() => 'FlipPlaylist($id, "$title")';
}

/// A mood/genre chip on Home. Selecting it re-browses Home with [params].
class FlipChip {
  final String title;
  final String browseId;
  final String? params;
  final bool isSelected;

  const FlipChip({
    required this.title,
    required this.browseId,
    this.params,
    this.isSelected = false,
  });
}

class FlipShelf {
  final String title;

  /// Small line above the title ("Similar to", "Your favorites"...).
  final String? strapline;
  final List<Object> items;
  final FlipBrowseLink? moreLink;

  const FlipShelf({
    required this.title,
    required this.items,
    this.strapline,
    this.moreLink,
  });
}

class FlipHomePage {
  final List<FlipChip> chips;
  final List<FlipShelf> shelves;

  /// Token for the next batch of shelves, or null when Home is complete.
  final String? continuation;

  const FlipHomePage({
    this.chips = const [],
    this.shelves = const [],
    this.continuation,
  });
}

class FlipQueuePage {
  final List<FlipTrack> tracks;
  final String? continuation;

  /// Playlist id the queue belongs to (`RDAMVM...`).
  final String? playlistId;

  const FlipQueuePage({
    this.tracks = const [],
    this.continuation,
    this.playlistId,
  });
}

class FlipSearchResults {
  final List<FlipTrack> tracks;

  final List<FlipTrack> videos;
  final List<FlipAlbum> albums;
  final List<FlipArtist> artists;
  final List<FlipPlaylist> playlists;

  final Object? topResult;

  /// When YouTube corrected a typo: the query it actually searched.
  final String? correctedQuery;

  const FlipSearchResults({
    this.tracks = const [],
    this.videos = const [],
    this.albums = const [],
    this.artists = const [],
    this.playlists = const [],
    this.topResult,
    this.correctedQuery,
  });

  bool get isEmpty =>
      topResult == null &&
      tracks.isEmpty &&
      videos.isEmpty &&
      albums.isEmpty &&
      artists.isEmpty &&
      playlists.isEmpty;
}
