/// Media ids of Flipside's Android Auto menus, and the Android Auto extras
/// that shape how the car draws them. Pure, so the id round trips are
/// unit-tested (`car_ids_test.dart`).
library;

import '../models/music_models.dart';

/// Extras keys Android Auto reads (androidx.media.utils.MediaConstants).
class CarStyle {
  CarStyle._();

  static const supported = 'android.media.browse.CONTENT_STYLE_SUPPORTED';
  static const searchSupported = 'android.media.browse.SEARCH_SUPPORTED';

  /// How the children of a folder are drawn.
  static const browsableHint = 'android.media.browse.CONTENT_STYLE_BROWSABLE_HINT';
  static const playableHint = 'android.media.browse.CONTENT_STYLE_PLAYABLE_HINT';

  /// How this one item is drawn. [categoryList] draws its icon as a
  /// vector (sharp); the list style treats it as artwork and scales a
  /// small bitmap up.
  static const singleItem = 'android.media.browse.CONTENT_STYLE_SINGLE_ITEM_HINT';

  /// Rows that share this title are drawn under one heading.
  static const groupTitle = 'android.media.browse.CONTENT_STYLE_GROUP_TITLE_HINT';
  static const explicit = 'android.media.IS_EXPLICIT';

  static const list = 1;
  static const grid = 2;
  static const categoryList = 3;

  /// Folders as cards, songs as rows: the same split as the app's shelves
  /// and track lists.
  static const Map<String, dynamic> root = {
    supported: true,
    searchSupported: true,
    browsableHint: grid,
    playableHint: list,
  };
}

/// What a car menu entry stands for. Folders are browsed, songs are played:
///
/// - `home`, `library`, `liked`, `history`: the four tabs.
/// - `lib:yt`, `lib:sp`: one service's library; `lib:<yt|sp>:playlists`,
///   `:albums`, `:artists`: its folders; `liked:yt`, `liked:sp`: its liked
///   songs.
/// - `pl:yt:<id>`, `pl:sp:<id>`, `al:yt:<id>`, `al:sp:<id>`, `ar:yt:<id>`,
///   `ar:sp:<name>`: a playlist, album or artist (YouTube Music or Spotify).
/// - `search:<query>`: songs found by a car search.
/// - `t:<list>|<index>`: the song at that place of a list, played with the
///   list as the queue; `s:<list>`: the list shuffled; `q:<index>`: a song
///   of the current queue.
sealed class CarId {
  const CarId();

  static CarId? parse(String id) {
    if (id.startsWith('t:')) {
      final bar = id.lastIndexOf('|');
      if (bar < 2) return null;
      final index = int.tryParse(id.substring(bar + 1));
      return index == null || index < 0 ? null : CarSong(id.substring(2, bar), index);
    }
    if (id.startsWith('s:') && id.length > 2) return CarShuffle(id.substring(2));
    if (id.startsWith('q:')) {
      final index = int.tryParse(id.substring(2));
      return index == null || index < 0 ? null : CarQueueSong(index);
    }
    return id.isEmpty ? null : CarFolder(id);
  }
}

class CarFolder extends CarId {
  final String id;
  const CarFolder(this.id);
}

class CarSong extends CarId {
  final String list;
  final int index;
  const CarSong(this.list, this.index);

  static String id(String list, int index) => 't:$list|$index';
}

class CarShuffle extends CarId {
  final String list;
  const CarShuffle(this.list);

  static String id(String list) => 's:$list';
}

class CarQueueSong extends CarId {
  final int index;
  const CarQueueSong(this.index);

  static String id(int index) => 'q:$index';
}

/// The address Android Auto loads a picture from: the app's
/// `CarArtProvider`, which fetches [url] once and serves the cached file.
/// The car cannot load web addresses itself.
Uri? carArt(String? url, {String? fallback, String authority = 'com.flipside.flipside.carart'}) {
  if (url == null || !url.startsWith('https://')) return null;
  return Uri(scheme: 'content', host: authority, path: '/a', queryParameters: {
    'u': url,
    if (fallback != null && fallback != url && fallback.startsWith('https://')) 'f': fallback,
  });
}

/// Pixel size asked for covers shown in the car.
const carArtSize = 720;

/// A cover at its sharpest for the car, served through the provider with
/// the original address as the fallback (a bigger size can be missing).
Uri? carCoverArt(String? url) => carArt(carCover(url), fallback: url);

/// The largest version of a cover the image host offers, up to
/// [carArtSize]: Google image sizes are free-form, Spotify has fixed size
/// codes (640 px is the biggest), YouTube video stills come in named sizes.
String? carCover(String? url) {
  if (url == null) return null;
  final google = upscaleThumbnail(url, carArtSize);
  if (google != url) return google;
  final spotify = RegExp(r'^(https://(?:i\.scdn\.co|image-cdn-[a-z]+\.spotifycdn\.com)/image/)([0-9a-f]{16})([0-9a-f]+)$')
      .firstMatch(url);
  if (spotify != null) {
    final code = spotify.group(2)!;
    final big = switch (code) {
      'ab67616d00001e02' || 'ab67616d00004851' => 'ab67616d0000b273', // albums
      'ab67616100005174' || 'ab6761610000f178' => 'ab6761610000e5eb', // artists
      _ => code,
    };
    return '${spotify.group(1)}$big${spotify.group(3)}';
  }
  final mosaic = RegExp(r'^https://mosaic\.scdn\.co/\d+/').firstMatch(url);
  if (mosaic != null) return url.replaceFirst(RegExp(r'/\d+/'), '/640/');
  final still = RegExp(r'^https://i\d*\.ytimg\.com/vi/([\w-]+)/').firstMatch(url);
  if (still != null) return 'https://i.ytimg.com/vi/${still.group(1)}/sddefault.jpg';
  return url;
}

/// One of the app's `ic_auto_*` vector icons, which Android Auto draws
/// itself (sharper than any picture: it shrinks bitmaps it is given).
Uri carIcon(String name) => Uri.parse('android.resource://com.flipside.flipside/drawable/$name');
