import 'dart:math' as math;

import 'package:flipside/core/api/lyrics_service.dart';
import 'package:flipside/core/api/offline_covers.dart';
import 'package:flipside/core/api/spotify_matcher.dart';
import 'package:flipside/core/api/stream_service.dart';
import 'package:flipside/core/models/music_models.dart';
import 'package:flipside/core/player/audio_fx.dart';
import 'package:flipside/core/player/audio_output.dart';
import 'package:flipside/core/player/playback_settings.dart';
import 'package:flipside/core/player/player_provider.dart';
import 'package:flipside/core/support/app_info.dart';
import 'package:flipside/core/support/platform.dart';
import 'package:flipside/features/player/lyric_share.dart';
import 'package:flipside/features/recap/recap_story.dart';
import 'package:flipside/features/recap/share_card.dart';
import 'package:flipside/features/spotify/spotify_providers.dart';
import 'package:flutter/widgets.dart' show TextDirection;
import 'package:flutter_test/flutter_test.dart';

Map<String, Object> format(int itag, String mime, int bitrate) =>
    {'itag': itag, 'mimeType': mime, 'bitrate': bitrate, 'approxDurationMs': '215432'};

void main() {
  tearDown(() => debugOnIPhone = null);

  group('streams on an iPhone', () {
    final formats = [
      format(249, 'audio/webm; codecs="opus"', 50000),
      format(139, 'audio/mp4; codecs="mp4a.40.5"', 49000),
      format(140, 'audio/mp4; codecs="mp4a.40.2"', 130000),
      format(251, 'audio/webm; codecs="opus"', 150000),
    ];

    test('are AAC, never Opus', () {
      debugOnIPhone = true;
      final playable =
          formats.where((f) => StreamService.canPlay(f['mimeType']! as String)).toList();
      expect([for (final f in playable) f['itag']], [139, 140]);
      for (final q in AudioQuality.values) {
        final pick = StreamService.pickAudioFormat(playable, q);
        expect(pick['itag'], q == AudioQuality.low ? 139 : 140, reason: q.name);
      }
      expect(StreamService.canPlay('audio/flac'), isTrue);
    });

    test('Android keeps its Opus', () {
      debugOnIPhone = false;
      expect(StreamService.canPlay('audio/webm; codecs="opus"'), isTrue);
      expect(StreamService.pickAudioFormat(formats, AudioQuality.best)['itag'], 251);
    });

    test('know their exact length', () {
      expect(StreamService.exactDuration(formats.first), const Duration(milliseconds: 215432));
      expect(StreamService.exactDuration({}), isNull);
    });

    test('that read as twice as long are noticed', () {
      const song = Duration(seconds: 215);
      expect(PlayerNotifier.isDoubled(const Duration(seconds: 430), song), isTrue);
      expect(PlayerNotifier.isDoubled(const Duration(seconds: 216), song), isFalse);
      expect(PlayerNotifier.isDoubled(const Duration(seconds: 700), song), isFalse);
      expect(PlayerNotifier.isDoubled(null, song), isFalse);
    });
  });

  test('the iPhone filters give the same curve as the Android bands', () {
    const s = PlaybackSettings(
        eqEnabled: true, eqBands: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0], bass: 0.5, width: 0.4);
    for (final left in [true, false]) {
      final flat = FxCurve.peaks(s, left: left);
      expect(flat.length % 3, 0);
      expect(flat.length ~/ 3, lessThanOrEqualTo(16), reason: 'FlipsideFx.m runs at most 16');
      final bands = left ? FxCurve.left(s) : FxCurve.right(s);
      for (var b = 0; b < FxCurve.count; b++) {
        var sum = 0.0;
        for (var i = 0; i < flat.length; i += 3) {
          sum += FxCurve.peakDb(
              FxCurve.centers[b], FxPeak(flat[i], flat[i + 1], flat[i + 2]));
        }
        expect(sum, closeTo(bands[b], 1e-9));
      }
    }
  });

  test('the biquad in FlipsideFx.m has the gain the curve promises', () {
    // The same coefficients and difference equation as the native code, run on
    // a sine at the filter's centre.
    const freq = 1000.0, gainDb = 6.0, octaves = 1.0, rate = 44100.0;
    final a = math.pow(10, gainDb / 40).toDouble();
    final w0 = 2 * math.pi * freq / rate;
    double sinh(double x) => (math.exp(x) - math.exp(-x)) / 2;
    final alpha = math.sin(w0) * sinh(math.ln2 / 2 * octaves * w0 / math.sin(w0));
    final a0 = 1 + alpha / a;
    final b0 = (1 + alpha * a) / a0, b1 = -2 * math.cos(w0) / a0, b2 = (1 - alpha * a) / a0;
    final a1 = b1, a2 = (1 - alpha / a) / a0;
    var z1 = 0.0, z2 = 0.0, peak = 0.0;
    for (var n = 0; n < 44100; n++) {
      final x = 0.1 * math.sin(w0 * n);
      final y = b0 * x + z1;
      z1 = b1 * x - a1 * y + z2;
      z2 = b2 * x - a2 * y;
      if (n > 22050) peak = math.max(peak, y.abs());
    }
    expect(20 * math.log(peak / 0.1) / math.ln10, closeTo(gainDb, 0.05));
  });

  test('outputs an iPhone reports', () {
    final airplay = AudioOutputState.fromMap({
      'kind': 'airplay',
      'name': 'Living room',
      'devices': [
        {'kind': 'airplay', 'name': 'Living room'},
      ],
      'systemSampleRate': 44100,
    });
    expect(airplay.current.kind, OutputKind.airplay);
    expect(airplay.current.name, 'Living room');
    expect(airplay.others, isEmpty);
    debugOnIPhone = true;
    expect(AudioOutputState.fromMap({'kind': 'phone'}).current.name, 'This iPhone');
  });

  test('bug reports name the iOS version', () {
    const info = AppInfo(
        version: '1.0.3', build: '1', manufacturer: 'Apple', model: 'iPhone17,1', ios: '26.2');
    expect(info.describe(), contains('iOS: 26.2'));
    expect(info.describe(), isNot(contains('Android')));
  });

  group('lyric cards', () {
    LyricLine line(int s, String text) =>
        LyricLine(timestamp: Duration(seconds: s), text: text);

    test('start at the line being sung and leave out breaks', () {
      final r = LyricsResult(source: 'Test', syncedLines: [
        line(1, 'One'),
        line(5, ''),
        line(8, '♪'),
        line(10, ' Two '),
        line(15, 'Three'),
      ]);
      final (:lines, :start) = shareableLines(r, at: const Duration(seconds: 12));
      expect(lines, ['One', 'Two', 'Three']);
      expect(start, 1);
      expect(shareableLines(r, at: Duration.zero).start, 0);
    });

    test('work with plain lyrics', () {
      final r = LyricsResult(source: 'Test', plainLyrics: 'One\n\n  Two  \n');
      expect(shareableLines(r).lines, ['One', 'Two']);
    });

    test('keep one run of at most five lines', () {
      expect(pickLine(4, first: 3, last: 3), (first: 3, last: 4));
      expect(pickLine(2, first: 3, last: 4), (first: 2, last: 4));
      expect(pickLine(2, first: 2, last: 4), (first: 3, last: 4), reason: 'an end lets go');
      expect(pickLine(4, first: 2, last: 4), (first: 2, last: 3));
      expect(pickLine(3, first: 2, last: 4), (first: 2, last: 4), reason: 'the middle stays');
      expect(pickLine(9, first: 2, last: 4), (first: 9, last: 9));
      expect(pickLine(5, first: 0, last: 4), (first: 5, last: 5), reason: 'five is the most');
    });

    test('set Arabic from right to left', () {
      expect(textDirectionOf('حبيبي يا نور العين'), TextDirection.rtl);
      expect(textDirectionOf('Hello'), TextDirection.ltr);
      expect(textDirectionOf('"حبيبي" remix'), TextDirection.rtl);
    });
  });

  group('Spotify', () {
    FlipTrack song(int i) => FlipTrack(id: '$i', title: 'S$i', artistName: 'A');

    test('the liked songs shelf changes by the day', () {
      final liked = [for (var i = 0; i < 400; i++) song(i)];
      List<String> ids(DateTime d) => [for (final t in dailyLiked(liked, d)) t.id];
      expect(ids(DateTime(2026, 12, 24, 8)), ids(DateTime(2026, 12, 24, 22)));
      expect(ids(DateTime(2026, 12, 24)), isNot(ids(DateTime(2026, 12, 25))));
      expect(ids(DateTime(2026, 12, 24)).length, 12);
      expect(ids(DateTime(2026, 12, 24)).every((i) => int.parse(i) < 300), isTrue);
    });

    test('shelves from followed artists', () {
      FlipAlbum album(String id, String year) =>
          FlipAlbum(id: id, title: id, artistName: 'A', year: year);
      final shelves = followedShelves([
        FlipArtist(
          id: 'a',
          name: 'Alpha',
          related: const [FlipArtist(id: 'r', name: 'R')],
          singles: [album('s1', '2024')],
          albums: [album('a1', '2026'), album('s1', '2024')],
        ),
        FlipArtist(
          id: 'b',
          name: 'Beta',
          albums: [album('b1', '2025')],
          topTracks: [for (var i = 0; i < 4; i++) song(i)],
        ),
      ]);
      expect([for (final s in shelves) s.title],
          ['More like Alpha', 'New from artists you follow', 'Beta essentials']);
      expect([for (final a in shelves[1].items) (a as FlipAlbum).id], ['a1', 'b1', 's1']);
      expect(followedShelves(const []), isEmpty);
    });

    test('ids are told apart from YouTube ids', () {
      expect(SpotifyMatcher.isSpotifyId('4uLU6hMCjMI75M1A2tKUQC'), isTrue);
      expect(SpotifyMatcher.isSpotifyId('dQw4w9WgXcQ'), isFalse);
    });
  });

  test('offline covers are found in any size', () {
    OfflineCovers.add('https://lh3.googleusercontent.com/abc=w544-h544-l90-rj', '/x/1.jpg');
    expect(OfflineCovers.of('https://lh3.googleusercontent.com/abc=w120-h120-l90-rj')?.path,
        '/x/1.jpg');
    expect(OfflineCovers.of('https://lh3.googleusercontent.com/other=w120-h120'), isNull);
  });
}
