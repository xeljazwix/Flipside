import 'package:flipside/core/api/apple_lyrics.dart';
import 'package:flipside/core/api/lyrics_service.dart';
import 'package:flutter_test/flutter_test.dart';

// The shape of Apple Music lyrics TTML as the Paxsenix proxy returns it
// (checked against real responses), with made-up words.
const _wordTtml = '<tt xmlns="http://www.w3.org/ns/ttml" '
    'xmlns:itunes="http://music.apple.com/lyric-ttml-internal" '
    'xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Word" xml:lang="en">'
    '<head><metadata><ttm:agent type="person" xml:id="v1"/></metadata></head>'
    '<body dur="3:20.690"><div begin="5.347" end="22.976">'
    '<p begin="5.347" end="7.502" itunes:key="L1" ttm:agent="v1">'
    '<span begin="5.347" end="5.711">Paper</span> '
    '<span begin="5.711" end="5.929">boats</span> '
    '<span begin="5.929" end="6.701">drift,</span> '
    '<span begin="6.701" end="7.502">away</span></p>'
    '<p begin="1:51.472" end="1:54.552" itunes:key="L2" ttm:agent="v1">'
    '<span begin="1:51.472" end="1:51.859">Rain</span> '
    '<span begin="1:51.859" end="1:52.103">and</span> '
    '<span begin="1:52.103" end="1:52.444">tea</span> '
    '<span ttm:role="x-bg"><span begin="1:52.636" end="1:53.123">(rain</span> '
    '<span begin="1:53.123" end="1:54.552">tea)</span></span></p>'
    '<p begin="2:00.000" end="2:01.000"><span begin="2:00.000" end="2:00.400">Beau</span>'
    '<span begin="2:00.400" end="2:01.000">ty &amp; you</span></p>'
    '</div></body></tt>';

const _lineTtml = '<tt itunes:timing="Line"><body dur="00:03:41.640">'
    '<div begin="00:00:25.790" end="00:02:15.650">'
    '<p begin="00:00:25.790" end="00:00:32.140">Hello there</p>'
    '<p begin="00:00:32.140" end="00:00:40.100">Second   line</p>'
    '</div></body></tt>';

const _plainTtml = '<tt itunes:timing="None"><body><div>'
    '<p>First line</p><p>Second line</p></div></body></tt>';

String _word(LyricLine l, LyricWord w) => l.text.substring(w.startChar, w.endChar);

void main() {
  group('parseTime', () {
    test('reads seconds, minutes and hours', () {
      expect(AppleLyrics.parseTime('5.347'), const Duration(milliseconds: 5347));
      expect(AppleLyrics.parseTime('3:20.690'), const Duration(minutes: 3, milliseconds: 20690));
      expect(AppleLyrics.parseTime('00:01:02.5'), const Duration(minutes: 1, milliseconds: 2500));
      expect(AppleLyrics.parseTime(null), isNull);
      expect(AppleLyrics.parseTime('x'), isNull);
    });
  });

  group('parseTtml word-synced', () {
    final r = AppleLyrics.parseTtml(_wordTtml)!;
    final lines = r.syncedLines!;

    test('one line per paragraph, with its start and end', () {
      expect(r.source, 'Apple Music');
      expect(lines, hasLength(3));
      expect(lines[0].text, 'Paper boats drift, away');
      expect(lines[0].timestamp, const Duration(milliseconds: 5347));
      expect(lines[0].end, const Duration(milliseconds: 7502));
    });

    test('every word knows its characters and timing', () {
      final l = lines[0];
      expect([for (final w in l.words) _word(l, w)], ['Paper', 'boats', 'drift,', 'away']);
      expect(l.words[2].start, const Duration(milliseconds: 5929));
      expect(l.words[2].end, const Duration(milliseconds: 6701));
    });

    test('background vocals become their own line, without parentheses', () {
      final l = lines[1];
      expect(l.text, 'Rain and tea');
      expect([for (final w in l.words) _word(l, w)], ['Rain', 'and', 'tea']);
      expect(l.timestamp, const Duration(minutes: 1, milliseconds: 51472));
      final bg = l.background!;
      expect(bg.text, 'rain tea');
      expect([for (final w in bg.words) _word(bg, w)], ['rain', 'tea']);
      expect(bg.words[1].start, const Duration(minutes: 1, milliseconds: 53123));
      // The background starts with its first word, and ends with the line.
      expect(bg.timestamp, const Duration(minutes: 1, milliseconds: 52636));
      expect(bg.end, const Duration(minutes: 1, milliseconds: 54552));
      expect(lines[0].background, isNull);
    });

    test('plain text keeps the background vocals in parentheses', () {
      expect(AppleLyrics.parseTtml(_wordTtml)!.plainLyrics!.split('\n')[1], 'Rain and tea (rain tea)');
    });

    test('a line of only background vocals is shown as a main line', () {
      final r = AppleLyrics.parseTtml('<tt itunes:timing="Word"><body><div>'
          '<p begin="1.000" end="2.000"><span ttm:role="x-bg">'
          '<span begin="1.000" end="1.500">(Ooh</span> <span begin="1.500" end="2.000">yeah)</span>'
          '</span></p></div></body></tt>')!;
      final l = r.syncedLines!.single;
      expect(l.text, 'Ooh yeah');
      expect([for (final w in l.words) _word(l, w)], ['Ooh', 'yeah']);
      expect(l.background, isNull);
    });

    test('syllables without a space join into one word, entities are decoded', () {
      final l = lines[2];
      expect(l.text, 'Beauty & you');
      expect([for (final w in l.words) _word(l, w)], ['Beau', 'ty & you']);
    });
  });

  test('line-synced TTML has lines without word timings', () {
    final r = AppleLyrics.parseTtml(_lineTtml)!;
    expect(r.syncedLines!.map((l) => l.text), ['Hello there', 'Second line']);
    expect(r.syncedLines!.every((l) => !l.isWordSynced), isTrue);
    expect(r.syncedLines![1].timestamp, const Duration(milliseconds: 32140));
  });

  test('unsynced TTML is plain lyrics', () {
    final r = AppleLyrics.parseTtml(_plainTtml)!;
    expect(r.hasSyncedLyrics, isFalse);
    expect(r.plainLyrics, 'First line\nSecond line');
  });

  test('a document without lyrics is null', () {
    expect(AppleLyrics.parseTtml('{"error":true}'), isNull);
    expect(AppleLyrics.parseTtml('<tt><body></body></tt>'), isNull);
  });

  group('pickSong', () {
    final results = <Map>[
      {'trackId': 1, 'trackName': 'Paper Boats (Live)', 'artistName': 'The Tides', 'trackTimeMillis': 250000},
      {'trackId': 2, 'trackName': 'Paper Boats', 'artistName': 'Someone Else', 'trackTimeMillis': 200000},
      {'trackId': 3, 'trackName': 'Paper Boats', 'artistName': 'The Tides', 'trackTimeMillis': 201000},
    ];

    test('takes the exact title and artist with the right length', () {
      expect(
        AppleLyrics.pickSong(results,
            title: 'Paper Boats', artist: 'The Tides', duration: const Duration(seconds: 200)),
        3,
      );
    });

    test('ignores notes like (feat. ...) in the title', () {
      expect(AppleLyrics.pickSong(results, title: 'Paper Boats (feat. X)', artist: 'The Tides'), 3);
    });

    test('a song credited to several artists matches however they are joined', () {
      final shared = <Map>[
        {'trackId': 7, 'trackName': 'Rich Flex', 'artistName': 'Drake & 21 Savage', 'trackTimeMillis': 239000},
      ];
      expect(AppleLyrics.pickSong(shared, title: 'Rich Flex', artist: 'Drake, 21 Savage'), 7);
      expect(
        AppleLyrics.pickSong(shared, title: 'Rich Flex', artist: '21 Savage', artists: ['21 Savage', 'Drake']),
        7,
      );
      // A name inside another word is not a match.
      expect(AppleLyrics.pickSong(shared, title: 'Rich Flex', artist: 'Dra'), isNull);
    });

    test('rejects other artists and lengths far off', () {
      expect(AppleLyrics.pickSong(results, title: 'Paper Boats', artist: 'Nobody'), isNull);
      expect(
        AppleLyrics.pickSong(results.sublist(2),
            title: 'Paper Boats', artist: 'The Tides', duration: const Duration(seconds: 260)),
        isNull,
      );
    });
  });
}
