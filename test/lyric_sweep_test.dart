import 'package:flipside/core/api/lyrics_service.dart';
import 'package:flipside/features/player/widgets/synced_lyric_line.dart';
import 'package:flutter_test/flutter_test.dart';

Duration _ms(int ms) => Duration(milliseconds: ms);

void main() {
  // "Hi there, you" with three timed words.
  final line = LyricLine(
    timestamp: _ms(1000),
    end: _ms(2200),
    text: 'Hi there, you',
    words: [
      LyricWord(startChar: 0, endChar: 2, start: _ms(1000), end: _ms(1400)),
      LyricWord(startChar: 3, endChar: 9, start: _ms(1400), end: _ms(1800)),
      LyricWord(startChar: 10, endChar: 13, start: _ms(1800), end: _ms(2200)),
    ],
  );

  group('wordProgress', () {
    final w = LyricWord(startChar: 0, endChar: 2, start: _ms(1000), end: _ms(1400));

    test('is 0 before the word and 1 after it', () {
      expect(SyncedLyricLine.wordProgress(w, _ms(900)), 0);
      expect(SyncedLyricLine.wordProgress(w, _ms(1400)), 1);
      expect(SyncedLyricLine.wordProgress(w, _ms(5000)), 1);
    });

    test('eases out: halfway in time is 87.5% lit', () {
      // 1 - (1 - 0.5)^3
      expect(SyncedLyricLine.wordProgress(w, _ms(1200)), closeTo(0.875, 1e-9));
    });

    test('very short words still take the minimum time', () {
      final quick = LyricWord(startChar: 0, endChar: 1, start: _ms(0), end: _ms(20));
      // 60 ms into a 120 ms minimum: t = 0.5.
      expect(SyncedLyricLine.wordProgress(quick, _ms(60)), closeTo(0.875, 1e-9));
    });
  });

  group('spans', () {
    test('cover the whole text, gaps going with the word before them', () {
      final spans = SyncedLyricLine.spans(line);
      expect([for (final s in spans) (s.from, s.to)], [(0, 3), (3, 10), (10, 13)]);
      expect(spans[1].word.start, _ms(1400));
    });

    test('are empty for line-synced lines', () {
      final plain = LyricLine(timestamp: _ms(0), text: 'No words here');
      expect(SyncedLyricLine.spans(plain), isEmpty);
    });
  });

  group('holdEmphasis', () {
    test('short words never swell', () {
      expect(SyncedLyricLine.holdEmphasis(line.words[0], _ms(1200)), 0);
    });

    test('held notes peak halfway and settle at the end', () {
      final held = LyricWord(startChar: 0, endChar: 2, start: _ms(0), end: _ms(2000));
      expect(SyncedLyricLine.holdEmphasis(held, _ms(1000)), closeTo(1, 1e-9));
      expect(SyncedLyricLine.holdEmphasis(held, _ms(2000)), closeTo(0, 1e-9));
      expect(SyncedLyricLine.holdEmphasis(held, _ms(500)), closeTo(0.7071, 1e-4));
    });
  });

  group('depthFor', () {
    test('the sung line is sharp and full size', () {
      final d = SyncedLyricLine.depthFor(0, browsing: false);
      expect(d.scale, 1);
      expect(d.blur, 0);
    });

    test('neighbors are sharp; further lines blur, up to a limit', () {
      expect(SyncedLyricLine.depthFor(1, browsing: false).blur, 0);
      expect(SyncedLyricLine.depthFor(-1, browsing: false).blur, 0);
      expect(SyncedLyricLine.depthFor(3, browsing: false).blur, closeTo(1.6, 1e-9));
      expect(SyncedLyricLine.depthFor(20, browsing: false).blur, 2.6);
    });

    test('sung lines fade faster than coming ones', () {
      expect(
        SyncedLyricLine.depthFor(-3, browsing: false).alpha,
        lessThan(SyncedLyricLine.depthFor(3, browsing: false).alpha),
      );
    });

    test('browsing shows every line clearly', () {
      final d = SyncedLyricLine.depthFor(-6, browsing: true);
      expect(d.blur, 0);
      expect(d.scale, 1);
    });
  });
}
