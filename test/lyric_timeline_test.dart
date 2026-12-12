import 'package:flipside/core/api/lyrics_service.dart';
import 'package:flutter_test/flutter_test.dart';

Duration _s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

LyricLine _line(num at, String text, {num? end}) =>
    LyricLine(timestamp: _s(at), text: text, end: end == null ? null : _s(end));

void main() {
  group('LRC', () {
    // Shaped like an LRCLib response: an empty line marks a break.
    const lrc = '[00:12.40] First line\n'
        '[00:15.90] Second line\n'
        '[00:19.25]\n'
        '[00:41.00] After the solo\n'
        '[00:44.50] Short centiseconds\n';

    test('empty lines end the line before them and are not shown', () {
      final lines = LyricsService.parseLrc(lrc);
      expect([for (final l in lines) l.text],
          ['First line', 'Second line', 'After the solo', 'Short centiseconds']);
      expect(lines[0].end, isNull);
      expect(lines[1].end, const Duration(seconds: 19, milliseconds: 250));
      expect(lines[2].timestamp, const Duration(seconds: 41));
    });

    test('two-digit fractions are centiseconds', () {
      final lines = LyricsService.parseLrc('[01:02.05] x\n');
      expect(lines.single.timestamp, const Duration(minutes: 1, seconds: 2, milliseconds: 50));
    });
  });

  group('timeline', () {
    test('a long intro and a long break become gaps', () {
      final entries = LyricTimeline.build([
        _line(12.4, 'a', end: 15.9),
        _line(15.9, 'b', end: 19.25),
        _line(41, 'c', end: 43),
        _line(44.5, 'd'),
      ]);
      expect(entries.map((e) => e.isGap ? 'gap' : e.line!.text), ['gap', 'a', 'b', 'gap', 'c', 'd']);
      expect(entries[0].start, Duration.zero);
      expect(entries[0].end, _s(12.4));
      expect(entries[3].start, _s(19.25));
      expect(entries[3].end, _s(41));
    });

    test('short pauses, unknown ends and a short intro make no gaps', () {
      final entries = LyricTimeline.build([
        _line(3, 'a', end: 6),
        // 4.9 s pause: under the minimum.
        _line(10.9, 'b'),
        // No end known: no break after it, however long until the next.
        _line(40, 'c', end: 50),
      ]);
      expect(entries.every((e) => !e.isGap), isTrue);
      expect(entries, hasLength(3));
    });

    test('a line that runs into the next makes no gap', () {
      final entries = LyricTimeline.build([_line(0, 'a', end: 9), _line(8, 'b')]);
      expect(entries.where((e) => e.isGap), isEmpty);
    });

    test('nothing after the last line', () {
      expect(LyricTimeline.build([_line(1, 'a', end: 2)]), hasLength(1));
      expect(LyricTimeline.build(const []), isEmpty);
    });

    test('the playing row: the last one started', () {
      final entries = LyricTimeline.build([
        _line(12, 'a', end: 14),
        _line(30, 'b'),
      ]);
      // gap 0-12, a, gap 14-30, b
      expect(LyricTimeline.indexAt(entries, Duration.zero), 0);
      expect(LyricTimeline.indexAt(entries, _s(12)), 1);
      expect(LyricTimeline.indexAt(entries, _s(13.9)), 1);
      expect(LyricTimeline.indexAt(entries, _s(14)), 2);
      expect(LyricTimeline.indexAt(entries, _s(31)), 3);
      final noIntro = LyricTimeline.build([_line(2, 'a')]);
      expect(LyricTimeline.indexAt(noIntro, _s(1)), -1);
    });

    test('a gap fills from its start to the next line', () {
      final gap = LyricEntry.gap(_s(10), _s(20));
      expect(gap.progressAt(_s(5)), 0);
      expect(gap.progressAt(_s(10)), 0);
      expect(gap.progressAt(_s(15)), closeTo(0.5, 1e-9));
      expect(gap.progressAt(_s(25)), 1);
    });
  });
}
