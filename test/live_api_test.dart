// Live smoke test against YouTube Music (signed out).
//
// Skipped by default. Run with:
//   flutter test test/live_api_test.dart --dart-define=LIVE=true
//
// Prints a summary of what each parser extracts so missing metadata is
// easy to spot, and fails when a core field comes back empty.
import 'package:flutter_test/flutter_test.dart';

import 'package:flipside/core/api/youtube_music_service.dart';
import 'package:flipside/core/models/music_models.dart';

const _live = bool.fromEnvironment('LIVE');

void main() {
  final yt = YouTubeMusicService.instance;

  setUpAll(() async {
    if (_live) await yt.initialize();
  });

  String desc(Object o) {
    if (o is FlipTrack) {
      return 'T ${o.title} | ${o.artistName} [${o.artists.map((a) => a.id).join(',')}] '
          '| album=${o.albumName} | dur=${o.duration?.inSeconds} '
          '| thumb=${o.thumbnailUrl != null} | type=${o.videoType} '
          '| set=${o.setVideoId != null} | plays=${o.playsText}';
    }
    if (o is FlipAlbum) {
      return 'A ${o.title} | ${o.type} | ${o.artistName} [${o.artistId}] '
          '| ${o.year} | thumb=${o.thumbnailUrl != null}';
    }
    if (o is FlipPlaylist) {
      return 'P ${o.id} ${o.title} | ${o.author} | thumb=${o.thumbnailUrl != null}';
    }
    if (o is FlipArtist) {
      return 'R ${o.id} ${o.name} | ${o.subscribers} | thumb=${o.thumbnailUrl != null}';
    }
    return o.toString();
  }

  test('home', () async {
    final page = await yt.getHomePage();
    // ignore: avoid_print
    print('chips: ${page.chips.map((c) => c.title).join(', ')}');
    for (final s in page.shelves) {
      // ignore: avoid_print
      print('[${s.title}] ${s.items.length} items; first: ${desc(s.items.first)}');
    }
    expect(page.shelves, isNotEmpty);
    expect(page.chips, isNotEmpty);
    expect(page.continuation, isNotNull);

    final more = await yt.getHomeContinuation(page.continuation!);
    // ignore: avoid_print
    print('continuation: ${more.shelves.length} more shelves, '
        'next=${more.continuation != null}');
    for (final s in more.shelves) {
      // ignore: avoid_print
      print('[${s.title}] ${s.items.length} items; first: ${desc(s.items.first)}');
    }
    expect(more.shelves, isNotEmpty);

    final filtered = await yt.getHomePage(params: page.chips.first.params);
    // ignore: avoid_print
    print('chip "${page.chips.first.title}": ${filtered.shelves.length} shelves');
    expect(filtered.shelves, isNotEmpty);
  }, skip: !_live);

  test('album', () async {
    final a = (await yt.getAlbum('MPREb_yXhSI4FCUo6'))!;
    // ignore: avoid_print
    print('${a.title} | ${a.type} | ${a.year} | ${a.artistName} [${a.artistId}] '
        '| pl=${a.playlistId} | ${a.trackCountText} | ${a.durationText} '
        '| saved=${a.inLibrary} | other=${a.otherVersions.length} '
        '| desc=${a.description?.substring(0, 40)}');
    for (final t in a.tracks.take(3)) {
      // ignore: avoid_print
      print('  ${desc(t)}');
    }
    expect(a.tracks.length, 12);
    expect(a.playlistId, startsWith('OLAK'));
    expect(a.year, '1997');
    expect(a.type, 'Album');
    expect(a.tracks.every((t) => t.artistId != null), isTrue);
    expect(a.tracks.every((t) => t.thumbnailUrl != null), isTrue);
    expect(a.tracks.every((t) => t.duration != null), isTrue);
  }, skip: !_live);

  test('playlist (long, paged)', () async {
    // "Presenting Radiohead"-style editorial playlist from the artist page.
    final artist = (await yt.getArtist('UCr_iyUANcn9OX_yy9piYoLw'))!;
    final pid = artist.topSongsPlaylistId!;
    final p = (await yt.getPlaylist(pid))!;
    // ignore: avoid_print
    print('${p.title} | ${p.author} [${p.authorId}] | ${p.trackCount} tracks '
        '| loaded ${p.tracks.length} | ${p.viewsText} | ${p.durationText} '
        '| ${p.year} | editable=${p.isEditable}');
    for (final t in p.tracks.take(2)) {
      // ignore: avoid_print
      print('  ${desc(t)}');
    }
    expect(p.tracks.length, greaterThan(100), reason: 'continuations followed');
    expect(p.tracks.every((t) => t.setVideoId != null), isTrue);
  }, skip: !_live);

  test('artist', () async {
    final r = (await yt.getArtist('UCr_iyUANcn9OX_yy9piYoLw'))!;
    // ignore: avoid_print
    print('${r.name} | ${r.subscribers} | ${r.monthlyAudience} | ${r.viewsText} '
        '| sub=${r.subscribeChannelId} ${r.isSubscribed} | radio=${r.radioPlaylistId} '
        '| top=${r.topTracks.length} albums=${r.albums.length} singles=${r.singles.length} '
        'videos=${r.videos.length} playlists=${r.playlists.length} '
        'featured=${r.featuredOn.length} related=${r.related.length} '
        '| albumsLink=${r.albumsLink?.browseId}');
    expect(r.topTracks, isNotEmpty);
    expect(r.albums, isNotEmpty);
    expect(r.singles, isNotEmpty);
    expect(r.related, isNotEmpty);
    expect(r.description, isNotNull);
    expect(r.subscribeChannelId, isNotNull);

    expect(r.albums.every((a) => a.artistName == 'Radiohead'), isTrue);
    final all = await yt.getBrowseItems(r.albumsLink!,
        artistName: r.name, artistId: r.id);
    // ignore: avoid_print
    print('all albums: ${all.length}; first: ${desc(all.first)}');
    expect(all.whereType<FlipAlbum>().length, greaterThan(r.albums.length - 1));
  }, skip: !_live);

  test('radio', () async {
    final q = await yt.getRadio('jNY_wLukVW0');
    // ignore: avoid_print
    print('radio: ${q.tracks.length} tracks, pl=${q.playlistId}; '
        'first: ${desc(q.tracks.first)}');
    expect(q.tracks.length, greaterThan(20));
    final more = await yt.getRadioContinuation(q.continuation!,
        playlistId: q.playlistId);
    // ignore: avoid_print
    print('radio continuation: ${more.tracks.length}');
    expect(more.tracks, isNotEmpty);
  }, skip: !_live);

  test('song version of a music video', () async {
    const video = FlipTrack(
      id: 'LAUkisZLpnM',
      title: 'Bittersweet',
      artistName: 'Nippa',
      artists: [FlipArtistRef(name: 'Nippa')],
      videoType: 'MUSIC_VIDEO_TYPE_OMV',
    );
    final song = await yt.findSongVersion(video);
    // ignore: avoid_print
    print('song version: ${song == null ? 'none' : desc(song)}');
    expect(song, isNotNull);
    expect(song!.isMusicVideo, isFalse);
    expect(song.thumbnailUrl, contains('googleusercontent'));
  }, skip: !_live);

  test('search', () async {
    final s = await yt.search('daft punk');
    for (final t in s.tracks.take(4)) {
      // ignore: avoid_print
      print('  ${desc(t)}');
    }
    expect(s.tracks.where((t) => t.artistName == 'Unknown Artist'), isEmpty);
    // ignore: avoid_print
    print('search: ${s.tracks.length} tracks, ${s.albums.length} albums, '
        '${s.artists.length} artists, ${s.playlists.length} playlists');
    final songs = await yt.searchSongs('daft punk');
    final albums = await yt.searchAlbums('daft punk');
    final artists = await yt.searchArtists('daft punk');
    final playlists = await yt.searchPlaylists('daft punk');
    // ignore: avoid_print
    print('filtered: ${songs.length} songs (${desc(songs.first)}), '
        '${albums.length} albums, ${artists.length} artists, '
        '${playlists.length} playlists');
    expect(songs.every((t) => !t.isMusicVideo), isTrue);
    expect(albums, isNotEmpty);
    expect(artists, isNotEmpty);
    expect(playlists, isNotEmpty);
  }, skip: !_live);
}
