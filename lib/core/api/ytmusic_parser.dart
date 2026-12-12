import '../models/music_models.dart';
import 'package:flutter/foundation.dart';

/// Parser for YouTube Music API responses
class YTMusicParser {

  static FlipTrack? parseTrack(Map<String, dynamic>? data) {
    if (data == null) return null;
    
    try {
      // Try different structures
      String? videoId = _getVideoId(data);
      if (videoId == null) return null;

      String title = _getText(data['title']) ?? 'Unknown';
      String artistName = 'Unknown Artist';
      String? artistId;
      String? albumName;
      String? albumId;
      String? thumbnail = _getThumbnail(data);
      Duration? duration = _getDuration(data);
      bool isExplicit = data['isExplicit'] == true || 
          _getText(data['badges'])?.contains('Explicit') == true;

      final artists = data['artists'] ?? data['artistDetails'];
      if (artists is List && artists.isNotEmpty) {
        final first = artists.first;
        if (first is Map) {
          artistName = first['name']?.toString() ?? artistName;
          artistId = first['id']?.toString();
        }
      }

      final album = data['album'] ?? data['albumDetails'];
      if (album is Map) {
        albumName = album['name']?.toString();
        albumId = album['id']?.toString();
      }

      return FlipTrack(
        id: videoId,
        title: title,
        artistName: artistName,
        artistId: artistId,
        albumName: albumName,
        albumId: albumId,
        thumbnailUrl: thumbnail,
        duration: duration,
        isExplicit: isExplicit,
      );
    } catch (e) {
      debugPrint('YTMusicParser.parseTrack error: $e');
      return null;
    }
  }

  static List<FlipTrack> parseTrackList(dynamic contents) {
    if (contents is! List) return [];
    
    List<FlipTrack> tracks = [];
    
    for (final item in contents) {
      if (item is Map) {
        // Look for track data in various wrapper structures
        final trackData = item['musicRenderer'] ?? 
            item['track'] ?? 
            item['playlistItemRenderer'] ??
            item['videoRenderer'] ??
            item;
        
        if (trackData is Map) {
          final track = parseTrack(Map<String, dynamic>.from(trackData));
          if (track != null && track.id.isNotEmpty) {
            tracks.add(track);
          }
        }
      }
    }
    
    return tracks;
  }

static FlipAlbum? parseAlbum(Map<String, dynamic>? data) {
    if (data == null) return null;
    
    try {
      String? albumId = data['browseId'] ?? data['playlistId'];
      if (albumId == null) return null;

      String title = _getText(data['title']) ?? data['title']?.toString() ?? 'Unknown';
      String artistName = 'Unknown Artist';
      String? artistId;
      String? thumbnail = _getThumbnail(data);

      final artists = data['artists'];
      if (artists is List && artists.isNotEmpty) {
        final first = artists.first;
        if (first is Map) {
          artistName = first['name']?.toString() ?? artistName;
          artistId = first['id']?.toString();
        }
      } else if (data['artist'] is Map) {
        artistName = data['artist']['name']?.toString() ?? artistName;
        artistId = data['artist']['id']?.toString();
      }

      return FlipAlbum(
        id: albumId,
        title: title,
        artistName: artistName,
        artistId: artistId,
        thumbnailUrl: thumbnail,
        year: data['year']?.toString(),
        type: data['type']?.toString() ?? 'Album',
      );
    } catch (e) {
      debugPrint('YTMusicParser.parseAlbum error: $e');
      return null;
    }
  }

  static List<FlipAlbum> parseAlbumList(dynamic contents) {
    if (contents is! List) return [];
    
    List<FlipAlbum> albums = [];
    
    for (final item in contents) {
      if (item is Map) {
        final albumData = item['musicRenderer'] ?? 
            item['albumCardRenderer'] ??
            item;
        
        if (albumData is Map) {
          final album = parseAlbum(Map<String, dynamic>.from(albumData));
          if (album != null && album.id.isNotEmpty) {
            albums.add(album);
          }
        }
      }
    }
    
    return albums;
  }

static FlipArtist? parseArtist(Map<String, dynamic>? data) {
    if (data == null) return null;
    
    try {
      String? artistId = data['browseId'] ?? data['channelId'];
      if (artistId == null) return null;

      String name = _getText(data['title']) ?? data['title']?.toString() ?? 'Unknown';
      String? thumbnail = _getThumbnail(data);
      String? subscribers = _getText(data['subtitle']);

      return FlipArtist(
        id: artistId,
        name: name,
        thumbnailUrl: thumbnail,
        subscribers: subscribers,
      );
    } catch (e) {
      debugPrint('YTMusicParser.parseArtist error: $e');
      return null;
    }
  }

  static List<FlipArtist> parseArtistList(dynamic contents) {
    if (contents is! List) return [];
    
    List<FlipArtist> artists = [];
    
    for (final item in contents) {
      if (item is Map) {
        final artistData = item['musicRenderer'] ?? 
            item['artistCardRenderer'] ??
            item;
        
        if (artistData is Map) {
          final artist = parseArtist(Map<String, dynamic>.from(artistData));
          if (artist != null && artist.id.isNotEmpty) {
            artists.add(artist);
          }
        }
      }
    }
    
    return artists;
  }

static FlipPlaylist? parsePlaylist(Map<String, dynamic>? data) {
    if (data == null) return null;
    
    try {
      String? playlistId = data['playlistId'] ?? data['browseId'];
      if (playlistId == null) return null;

      String title = _getText(data['title']) ?? data['title']?.toString() ?? 'Unknown';
      String? author = _getText(data['subtitle']) ?? data['author']?['name'];
      String? thumbnail = _getThumbnail(data);
      int? trackCount = data['count'] as int? ?? 
          int.tryParse(data['count']?.toString() ?? '');

      return FlipPlaylist(
        id: playlistId,
        title: title,
        author: author,
        thumbnailUrl: thumbnail,
        trackCount: trackCount,
      );
    } catch (e) {
      debugPrint('YTMusicParser.parsePlaylist error: $e');
      return null;
    }
  }

  static List<FlipPlaylist> parsePlaylistList(dynamic contents) {
    if (contents is! List) return [];
    
    List<FlipPlaylist> playlists = [];
    
    for (final item in contents) {
      if (item is Map) {
        final playlistData = item['musicRenderer'] ?? 
            item['playlistCardRenderer'] ??
            item;
        
        if (playlistData is Map) {
          final playlist = parsePlaylist(Map<String, dynamic>.from(playlistData));
          if (playlist != null && playlist.id.isNotEmpty) {
            playlists.add(playlist);
          }
        }
      }
    }
    
    return playlists;
  }

static List<Map<String, dynamic>> parseHomeSections(Map<String, dynamic> data) {
    List<Map<String, dynamic>> sections = [];
    
    // Try different response structures
    final contents = data['contents'] ?? data['sectionListRenderer']?['contents'];
    
    if (contents is! List) return sections;
    
    for (final item in contents) {
      if (item is! Map) continue;
      
      if (item.containsKey('musicCarouselShelfRenderer')) {
        final shelf = item['musicCarouselShelfRenderer'];
        sections.add({
          'type': 'carousel',
          'title': _getText(shelf['title']),
          'contents': shelf['contents'],
        });
      }
      else if (item.containsKey('musicShelfRenderer')) {
        final shelf = item['musicShelfRenderer'];
        sections.add({
          'type': 'shelf',
          'title': _getText(shelf['title']),
          'contents': shelf['contents'],
        });
      }
    }
    
    debugPrint('YTMusicParser: Parsed ${sections.length} home sections');
    return sections;
  }

static String? _getText(dynamic textObj) {
    if (textObj == null) return null;
    if (textObj is String) return textObj;
    
    if (textObj is Map && textObj['runs'] is List) {
      final runs = textObj['runs'] as List;
      if (runs.isNotEmpty) {
        return runs.first['text']?.toString();
      }
    }
    
    return null;
  }

  static String? _getVideoId(Map<String, dynamic> data) {
    // Try different video ID locations
    return data['videoId'] ?? 
        data['videoId'] ??
        data['id'];
  }

  static String? _getThumbnail(Map<String, dynamic> data) {
    // Try different thumbnail paths
    final thumbs = data['thumbnails'] ?? 
        data['thumbnail'] ??
        data['thumbnailRenderer']?['thumbnail'] ?? 
        data['image'];
    
    if (thumbs is List && thumbs.isNotEmpty) {
      return thumbs.last['url']?.toString() ?? thumbs.first['url']?.toString();
    }
    return null;
  }

  static Duration? _getDuration(Map<String, dynamic> data) {
    final durStr = data['length'] ?? 
        data['duration'] ?? 
        data['lengthText'];
    
    if (durStr is String) {
      return _parseDuration(durStr);
    }
    
    final seconds = data['lengthSeconds'] ?? data['durationSeconds'];
    if (seconds is int || seconds is String) {
      return Duration(seconds: int.tryParse(seconds.toString()) ?? 0);
    }
    
    return null;
  }

  static Duration? _parseDuration(String durStr) {
    try {
      final parts = durStr.split(':').map(int.parse).toList();
      if (parts.length == 2) {
        return Duration(minutes: parts[0], seconds: parts[1]);
      } else if (parts.length == 3) {
        return Duration(hours: parts[0], minutes: parts[1], seconds: parts[2]);
      }
    } catch (_) {}
    return null;
  }
}
