// Live check of the Apple Music motion artwork lookup.
//
// Skipped by default. Run with:
//   flutter test test/live_artwork_test.dart --dart-define=LIVE=true
import 'package:flipside/core/api/animated_artwork.dart';
import 'package:flipside/core/api/motion_source.dart';
import 'package:flipside/core/models/music_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _live = bool.fromEnvironment('LIVE');
const _apple = [MotionSource.appleMusic];

FlipTrack _track(String title, String artist, String? album) => FlipTrack(
      id: '$artist-$title',
      title: title,
      artistName: artist,
      albumName: album,
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('finds motion artwork for an album that has it', () async {
    final art = await AnimatedArtworkService.instance
        .lookup(_track('Hotline Bling', 'Drake', 'Views'), sources: _apple);
    // ignore: avoid_print
    print('Views: ${art?.square} | tall: ${art?.tall}');
    expect(art, isNotNull);
    expect(art!.square, contains('.m3u8'));
    final wifi = await AnimatedArtworkService.instance.playable(art.square, lite: false);
    final mobile = await AnimatedArtworkService.instance.playable(art.square, lite: true);
    // ignore: avoid_print
    print('wifi: $wifi | mobile: $mobile');
    expect(wifi, contains('1080x1080'));
    expect(mobile, isNot(contains('1080x1080')));
  }, skip: !_live, timeout: const Timeout(Duration(minutes: 4)));

  test('finds it for a single-less album name with symbols', () async {
    final art = await AnimatedArtworkService.instance
        .lookup(_track('Anti-Hero', 'Taylor Swift', 'Midnights'), sources: _apple);
    // ignore: avoid_print
    print('Midnights: ${art?.square}');
    expect(art, isNotNull);
  }, skip: !_live, timeout: const Timeout(Duration(minutes: 4)));

  test('NOKIA falls back to the artist video when asked', () async {
    final art = await AnimatedArtworkService.instance
        .lookup(_track('NOKIA', 'Drake', r'$ome $exy $ongs 4 U'), sources: _apple, artistFallback: true);
    // ignore: avoid_print
    print('NOKIA artist fallback: ${art?.square}');
    expect(art, isNotNull);
    expect(art!.tall, isNull);
  }, skip: !_live, timeout: const Timeout(Duration(minutes: 4)));

  test('NOKIA: Apple has no motion artwork for this album', () async {
    final art = await AnimatedArtworkService.instance
        .lookup(_track('NOKIA', 'Drake', r'$ome $exy $ongs 4 U'), sources: _apple);
    // ignore: avoid_print
    print('NOKIA: $art');
    expect(art, isNull);
  }, skip: !_live, timeout: const Timeout(Duration(minutes: 4)));

  // Apple's "Today's Hits: January 2024 (DJ Mix)" contains this song and has
  // motion artwork; JID's own releases have none. The mix's video must not
  // be used, so the artist's motion video is the fallback.
  test('Surround Sound ignores DJ mixes and falls back to the artist', () async {
    final track = FlipTrack(
      id: 'jid-surround-sound',
      title: 'Surround Sound (feat. 21 Savage & Baby Tate)',
      artistName: 'JID',
      artists: const [FlipArtistRef(name: 'JID')],
      albumName: 'The Forever Story',
    );
    final album = await AnimatedArtworkService.instance.lookup(track, sources: _apple);
    // ignore: avoid_print
    print('Surround Sound album: ${album?.square}');
    expect(album, isNull);
    final fallback = await AnimatedArtworkService.instance.lookup(track, sources: _apple, artistFallback: true);
    // ignore: avoid_print
    print('Surround Sound artist fallback: ${fallback?.square}');
    expect(fallback, isNotNull);
    expect(fallback!.tall, isNull);
  }, skip: !_live, timeout: const Timeout(Duration(minutes: 4)));
}
