import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flipside/core/models/music_models.dart';
import 'package:flipside/core/recognize/mic_spectrum.dart';
import 'package:flipside/core/recognize/recognize_history.dart';
import 'package:flipside/core/recognize/shazam_client.dart';
import 'package:flutter_test/flutter_test.dart';

const _match = ShazamMatch(
  title: 'Heartless',
  artist: 'Kanye West',
  key: '43124789',
  album: '808s & Heartbreak',
  year: '2008',
  coverUrl: 'https://is1-ssl.mzstatic.com/image/thumb/x/800x800cc.jpg',
  isrc: 'USUM70824409',
);

Int16List _tone(double hz, {double amp = 16000}) => Int16List.fromList([
      for (var i = 0; i < MicSpectrum.size; i++) (amp * math.sin(2 * math.pi * hz * i / 16000)).round(),
    ]);

void main() {
  group('spectrum', () {
    test('bands are in order, with no gaps or overlaps', () {
      final r = MicSpectrum.ranges(48);
      expect(r, hasLength(48));
      for (var i = 0; i < r.length; i++) {
        expect(r[i].$2, greaterThan(r[i].$1));
        if (i > 0) expect(r[i].$1, r[i - 1].$2);
      }
      // 80 Hz is bin 5 at 15.625 Hz per bin; 6 kHz is bin 384.
      expect(r.first.$1, 5);
      expect(r.last.$2, greaterThanOrEqualTo(384));
    });

    test('a tone lights the band that holds its frequency', () {
      final s = MicSpectrum(count: 48);
      final bands = s.bands(_tone(1000));
      final loudest = List.generate(48, (i) => i).reduce((a, b) => bands[a] >= bands[b] ? a : b);
      final (first, last) = MicSpectrum.ranges(48)[loudest];
      const bin = 1000 / 15.625; // 64
      expect(bin, inInclusiveRange(first - 1, last));
      expect(bands[loudest], greaterThan(0.8));
    });

    test('silence is all zero, and short input is padded', () {
      final s = MicSpectrum(count: 16);
      expect(s.bands(Int16List(MicSpectrum.size)).every((v) => v == 0), isTrue);
      expect(s.bands(Int16List(10)), hasLength(16));
    });
  });

  group('history', () {
    test('a match survives JSON', () {
      final back = ShazamMatch.fromJson(jsonDecode(jsonEncode(_match.toJson())))!;
      expect((back.title, back.artist, back.key, back.album, back.year, back.isrc),
          ('Heartless', 'Kanye West', '43124789', '808s & Heartbreak', '2008', 'USUM70824409'));
      expect(back.coverUrl, _match.coverUrl);
      expect(ShazamMatch.fromJson({'title': 'x'}), isNull);
      expect(ShazamMatch.fromJson({'title': 'x', 'artist': 'y', 'cover': 'http://a'})!.coverUrl, isNull);
    });

    test('an entry with its YouTube match survives JSON', () {
      final at = DateTime(2026, 12, 10, 18, 12);
      const yt = FlipTrack(id: 'Co4WflKJNMk', title: 'Heartless', artistName: 'Kanye West');
      final song = RecognizedSong(match: _match, at: at, track: yt);
      final back = RecognizedSong.fromJson(jsonDecode(jsonEncode(song.toJson())))!;
      expect(back.at, at);
      expect(back.track!.id, 'Co4WflKJNMk');
      expect(back.match.title, 'Heartless');
      expect(RecognizedSong.fromJson({'match': _match.toJson()}), isNull);
    });

    test('the same song heard again soon replaces its entry', () {
      final t = DateTime(2026, 12, 10, 18);
      var list = RecognizeHistory.added(const [], RecognizedSong(match: _match, at: t));
      list = RecognizeHistory.added(list, RecognizedSong(match: _match, at: t.add(const Duration(minutes: 5))));
      expect(list, hasLength(1));
      expect(list.first.at, t.add(const Duration(minutes: 5)));
      list = RecognizeHistory.added(list, RecognizedSong(match: _match, at: t.add(const Duration(hours: 2))));
      expect(list, hasLength(2));
      const other = ShazamMatch(title: 'Levitating', artist: 'Dua Lipa', key: '511168713');
      list = RecognizeHistory.added(list, RecognizedSong(match: other, at: t.add(const Duration(hours: 2, minutes: 1))));
      expect(list.map((r) => r.match.title), ['Levitating', 'Heartless', 'Heartless']);
    });

    test('the list keeps at most the limit', () {
      var list = <RecognizedSong>[];
      for (var i = 0; i < RecognizeHistory.limit + 5; i++) {
        final m = ShazamMatch(title: 'Song $i', artist: 'A', key: '$i');
        list = RecognizeHistory.added(list, RecognizedSong(match: m, at: DateTime(2026).add(Duration(hours: i))));
      }
      expect(list, hasLength(RecognizeHistory.limit));
      expect(list.first.match.title, 'Song ${RecognizeHistory.limit + 4}');
    });

    test('when a song was heard', () {
      final now = DateTime(2026, 12, 10, 18, 30); // a Thursday
      String w(DateTime at) => RecognizedSong.when(at, now);
      expect(w(now.subtract(const Duration(seconds: 20))), 'Just now');
      expect(w(now.subtract(const Duration(minutes: 12))), '12 min ago');
      expect(w(DateTime(2026, 12, 10, 9, 5)), 'Today, 09:05');
      expect(w(DateTime(2026, 12, 9, 23, 40)), 'Yesterday, 23:40');
      expect(w(DateTime(2026, 12, 7, 14, 0)), 'Mon, 14:00');
      expect(w(DateTime(2026, 11, 2, 14, 0)), '2 Nov');
      expect(w(DateTime(2025, 3, 12, 14, 0)), '12 Mar 2025');
    });
  });
}
