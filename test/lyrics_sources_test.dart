import 'package:flipside/core/api/lyrics_service.dart';
import 'package:flipside/core/api/lyrics_sources.dart';
import 'package:flipside/core/player/lyrics_provider.dart';
import 'package:flutter_test/flutter_test.dart';

// Samples are trimmed from real responses for "Blinding Lights" by The
// Weeknd (December 2026).

const _lyricsPlus = {
  'type': 'Word',
  'lyrics': [
    {
      'time': 30189,
      'duration': 2340,
      'text': "I've been on my own for long enough",
      'syllabus': [
        {'time': 30189, 'duration': 207, 'text': "I've "},
        {'time': 30396, 'duration': 246, 'text': 'been '},
        {'time': 30642, 'duration': 157, 'text': 'on '},
        {'time': 30799, 'duration': 185, 'text': 'my '},
        {'time': 30984, 'duration': 261, 'text': 'own '},
        {'time': 31245, 'duration': 253, 'text': 'for '},
        {'time': 31498, 'duration': 341, 'text': 'long '},
        {'time': 31839, 'duration': 157, 'text': 'e'},
        {'time': 31996, 'duration': 533, 'text': 'nough'},
      ],
    },
    {
      'time': 139610,
      'duration': 4199,
      'text': "I'm just calling back to let you know (Back to let you know)",
      'syllabus': [
        {'time': 139610, 'duration': 289, 'text': "I'm "},
        {'time': 139899, 'duration': 160, 'text': 'just '},
        {'time': 140059, 'duration': 294, 'text': 'calling '},
        {'time': 140353, 'duration': 373, 'text': 'back '},
        {'time': 140726, 'duration': 180, 'text': 'to '},
        {'time': 140906, 'duration': 322, 'text': 'let '},
        {'time': 141228, 'duration': 217, 'text': 'you '},
        {'time': 141445, 'duration': 816, 'text': 'know '},
        {'time': 141720, 'duration': 434, 'text': '(Back ', 'isBackground': true},
        {'time': 142154, 'duration': 141, 'text': 'to ', 'isBackground': true},
        {'time': 142295, 'duration': 411, 'text': 'let ', 'isBackground': true},
        {'time': 142706, 'duration': 183, 'text': 'you ', 'isBackground': true},
        {'time': 142889, 'duration': 920, 'text': 'know)', 'isBackground': true},
      ],
    },
  ],
};

const _lrcMux = {
  'meta': {'level': 'word'},
  'lines': [
    {
      'text': "I've been tryna call",
      'start': 27672,
      'end': 28824,
      'words': [
        {'text': "I've ", 'start': 27672, 'end': 27872},
        {'text': 'been ', 'start': 27872, 'end': 28016},
        {'text': 'tryna ', 'start': 28016, 'end': 28192},
        {'text': 'call', 'start': 28192, 'end': 28824},
      ],
    },
    {'text': 'A line without words', 'start': 30000, 'end': 31000},
  ],
};

const _lyricsfile = 'version: "1.0"\n'
    'metadata:\n'
    '  title: Blinding Lights\n'
    '  artist: The Weeknd\n'
    '  duration_ms: 200040\n'
    'lines:\n'
    '- text: "I been tryna call "\n'
    '  start_ms: 27395\n'
    '  end_ms: 28960\n'
    '  words:\n'
    '  - text: "I "\n'
    '    start_ms: 27395\n'
    '    end_ms: 27549\n'
    '  - text: "been "\n'
    '    start_ms: 27549\n'
    '    end_ms: 27740\n'
    '  - text: "tryna "\n'
    '    start_ms: 27740\n'
    '    end_ms: 28077\n'
    '  - text: "call "\n'
    '    start_ms: 28077\n'
    '    end_ms: 28960\n'
    '- text: "Say \\"hi\\" "\n'
    '  start_ms: 30189\n'
    '  end_ms: 32529\n';

String _word(LyricLine l, int i) => l.text.substring(l.words[i].startChar, l.words[i].endChar);

void main() {
  group('LyricsPlus', () {
    final r = LyricsSources.parseLyricsPlus(_lyricsPlus)!;

    test('reads word timings and joins split words', () {
      expect(r.source, 'LyricsPlus');
      final l = r.syncedLines!.first;
      expect(l.text, "I've been on my own for long enough");
      expect(l.timestamp, const Duration(milliseconds: 30189));
      expect(l.end, const Duration(milliseconds: 32529));
      expect(l.words, hasLength(9));
      expect(_word(l, 0), "I've");
      expect(_word(l, 7), 'e');
      expect(_word(l, 8), 'nough');
      expect(l.words[8].end, const Duration(milliseconds: 32529));
      expect(LyricsTiming.of(r), LyricsTiming.word);
    });

    test('puts background vocals under the line without parentheses', () {
      final l = r.syncedLines![1];
      expect(l.text, "I'm just calling back to let you know");
      expect(l.background!.text, 'Back to let you know');
      expect(_word(l.background!, 0), 'Back');
      expect(l.background!.timestamp, const Duration(milliseconds: 141720));
      expect(r.plainLyrics!.split('\n')[1], "I'm just calling back to let you know (Back to let you know)");
    });

    test('rejects other shapes', () {
      expect(LyricsSources.parseLyricsPlus({'error': 'not found'}), isNull);
      expect(LyricsSources.parseLyricsPlus(null), isNull);
    });
  });

  group('LRCMux', () {
    test('reads word and line timings', () {
      final r = LyricsSources.parseLrcMux(_lrcMux)!;
      expect(r.source, 'LRCMux');
      final first = r.syncedLines!.first;
      expect(first.text, "I've been tryna call");
      expect(first.words.map((w) => _word(first, first.words.indexOf(w))), ["I've", 'been', 'tryna', 'call']);
      expect(first.end, const Duration(milliseconds: 28824));
      final second = r.syncedLines![1];
      expect(second.isWordSynced, isFalse);
      expect(second.timestamp, const Duration(seconds: 30));
    });
  });

  group('LRCLib lyricsfile', () {
    test('reads lines and their words from the YAML', () {
      final lines = LyricsSources.parseLyricsfile(_lyricsfile)!;
      expect(lines, hasLength(2));
      expect(lines.first.text, 'I been tryna call');
      expect(lines.first.words, hasLength(4));
      expect(_word(lines.first, 3), 'call');
      expect(lines.first.words[3].start, const Duration(milliseconds: 28077));
      expect(lines[1].text, 'Say "hi"');
      expect(lines[1].isWordSynced, isFalse);
      expect(lines[1].end, const Duration(milliseconds: 32529));
    });

    test('prefers the word file, falls back to LRC', () {
      final words = LyricsService.lrcLibResult({
        'hasWordSync': true,
        'lyricsfile': _lyricsfile,
        'syncedLyrics': '[00:27.39]I been tryna call',
        'plainLyrics': 'I been tryna call',
      })!;
      expect(LyricsTiming.of(words), LyricsTiming.word);
      expect(words.source, 'LRCLib');
      final lines = LyricsService.lrcLibResult({
        'hasWordSync': false,
        'syncedLyrics': '[00:27.39]I been tryna call',
        'plainLyrics': 'I been tryna call',
      })!;
      expect(LyricsTiming.of(lines), LyricsTiming.line);
      expect(LyricsService.lrcLibResult({'plainLyrics': ''}), isNull);
    });
  });

  group('lrc.red search', () {
    const hits = {
      'hits': [
        {'isrc': 'XX1', 'title': 'Blinding Lights (Remix)', 'duration': 260.0},
        {'isrc': 'USUG11904206', 'title': 'Blinding Lights', 'duration': 200.046},
      ],
    };

    test('picks the hit with the same title and length', () {
      expect(
        LyricsSources.pickLrcRedHit(hits, title: 'Blinding Lights', duration: const Duration(seconds: 200)),
        'USUG11904206',
      );
    });

    test('rejects a hit of another length', () {
      expect(LyricsSources.pickLrcRedHit(hits, title: 'Blinding Lights', duration: const Duration(seconds: 230)), isNull);
    });
  });

  group('ranking', () {
    LyricsResult res(LyricsSource s, {bool words = false, bool synced = true}) => LyricsResult(
          source: s.label,
          plainLyrics: 'x',
          syncedLines: synced
              ? [
                  LyricLine(
                    timestamp: Duration.zero,
                    text: 'x',
                    words: words
                        ? const [LyricWord(startChar: 0, endChar: 1, start: Duration.zero, end: Duration(seconds: 1))]
                        : const [],
                  ),
                ]
              : null,
        );

    test('lists sources best first with LRCLib last', () {
      final all = [
        res(LyricsSource.lrcLib),
        res(LyricsSource.lrcMux),
        res(LyricsSource.apple),
        res(LyricsSource.unison),
        res(LyricsSource.lyricsPlus),
        res(LyricsSource.lrcRed),
      ]..sort(LyricsNotifier.compare);
      expect(all.map((r) => r.source), ['Apple Music', 'LyricsPlus', 'lrc.red', 'Unison', 'LRCMux', 'LRCLib']);
    });

    test('word timing wins over the source, then synced lines over plain text', () {
      final all = [
        res(LyricsSource.apple, synced: false),
        res(LyricsSource.lrcLib),
        res(LyricsSource.lrcMux, words: true),
        res(LyricsSource.apple),
      ]..sort(LyricsNotifier.compare);
      expect(all.map((r) => '${r.source} ${LyricsTiming.of(r).name}'),
          ['LRCMux word', 'Apple Music line', 'LRCLib line', 'Apple Music plain']);
    });

    test('a result replaces the shown one only when it sorts before it', () {
      final lrcLibWords = res(LyricsSource.lrcLib, words: true);
      expect(LyricsNotifier.better(res(LyricsSource.lyricsPlus, words: true), lrcLibWords), isTrue);
      expect(LyricsNotifier.better(res(LyricsSource.apple), lrcLibWords), isFalse);
      expect(LyricsNotifier.better(res(LyricsSource.lrcLib), res(LyricsSource.apple, synced: false)), isTrue);
    });
  });
}
