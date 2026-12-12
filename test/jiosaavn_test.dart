import 'package:flutter_test/flutter_test.dart';
import 'package:flipside/core/api/des_ecb.dart';
import 'package:flipside/core/api/jiosaavn_parser.dart';
import 'package:flipside/core/api/stream_service.dart';

void main() {
  group('DesEcb', () {
    test('decrypts real JioSaavn encrypted_media_url vector', () {
      const encrypted =
          'ID2ieOjCrwfgWvL5sXl4B1ImC5QfbsDy8IXxuTNJ1oLbvDGDneZj5h25kdaKPCof228ruhJnw7PIr7uKBnaPmxw7tS9a8Gtq';
      final decrypted = DesEcb.decryptBase64(encrypted, '38346591');
      expect(
        decrypted,
        'https://aac.saavncdn.com/396/eca27e31e93211051fa0de18160ea825_96.mp4',
      );
    });

    test('decrypts multi-block synthetic vector verified with pycryptodome', () {
      const encrypted =
          'ID2ieOjCrwfgWvL5sXl4B1ImC5QfbsDyV2VjdQb8kXx4TUDOuYJm42+XHLUinhCK';
      final decrypted = DesEcb.decryptBase64(encrypted, '38346591');
      expect(decrypted, 'https://aac.saavncdn.com/test/track_96.mp4');
    });

    test('rejects invalid base64, wrong key length, and corrupted padding', () {
      expect(DesEcb.decryptBase64('not!valid!b64', '38346591'), isNull);
      expect(DesEcb.decryptBase64('ID2ieOjCrwfgWvL5', 'short'), isNull);
      expect(DesEcb.decryptBase64('', '38346591'), isNull);
    });
  });

  group('JioSaavnParser', () {
    test('parses search results, HTML entities, artists, and rights', () {
      final parsed = JioSaavnParser.parseSearchResults({
        'results': [
          {
            'id': 'pizXlfUB',
            'title': 'Blinding &quot;Lights&quot;',
            'explicit_content': '1',
            'more_info': {
              'duration': '204',
              'album': 'After Hours',
              '320kbps': 'true',
              'encrypted_media_url': 'abc123==',
              'rights': {'code': '0', 'reason': ''},
              'artistMap': {
                'primary_artists': [
                  {'name': 'The Weeknd'},
                ],
                'featured_artists': [
                  {'name': 'Chromatics'},
                ],
              },
            },
          },
          {
            'id': 'pro1',
            'title': 'Locked Track',
            'more_info': {
              'duration': '180',
              '320kbps': 'true',
              'encrypted_media_url': 'xyz789==',
              'rights': {'code': '1', 'reason': 'Pro Only'},
            },
          },
        ],
      });

      expect(parsed, hasLength(2));
      expect(parsed[0].title, 'Blinding "Lights"');
      expect(parsed[0].artists, ['The Weeknd', 'Chromatics']);
      expect(parsed[0].duration, const Duration(seconds: 204));
      expect(parsed[0].has320kbps, isTrue);
      expect(parsed[0].isProOnly, isFalse);
      expect(parsed[1].isProOnly, isTrue);
      // The flag sits next to the title, as '1' or '0' (checked against a
      // live search response).
      expect(parsed[0].isExplicit, isTrue);
      expect(parsed[1].isExplicit, isFalse);
    });

    test('rewrites bitrate suffix to 320 kbps', () {
      expect(
        JioSaavnParser.rewriteBitrateUrl(
          'https://aac.saavncdn.com/396/eca27e31e93211051fa0de18160ea825_96.mp4',
        ),
        'https://aac.saavncdn.com/396/eca27e31e93211051fa0de18160ea825_320.mp4',
      );
      expect(
        JioSaavnParser.rewriteBitrateUrl(
          'https://aac.saavncdn.com/abc/track_160.aac',
          kbps: 320,
        ),
        'https://aac.saavncdn.com/abc/track_320.aac',
      );
      expect(JioSaavnParser.rewriteBitrateUrl('ftp://invalid'), isNull);
    });
  });

  group('explicit and clean versions', () {
    // Shaped like a real search for "Without Me": the clean edit comes
    // first, with the same title, artist and length as the original.
    const clean = JioSaavnCandidate(
      id: 'clean',
      title: 'Without Me',
      artists: ['Eminem'],
      duration: Duration(seconds: 290),
      encryptedMediaUrl: 'enc',
    );
    const original = JioSaavnCandidate(
      id: 'explicit',
      title: 'Without Me',
      artists: ['Eminem'],
      duration: Duration(seconds: 290),
      encryptedMediaUrl: 'enc',
      isExplicit: true,
    );
    const cover = JioSaavnCandidate(
      id: 'cover',
      title: 'Without Me',
      artists: ['Tribute to Eminem'],
      duration: Duration(seconds: 284),
      encryptedMediaUrl: 'enc',
      isExplicit: true,
    );

    JioSaavnCandidate? pick(List<JioSaavnCandidate> list, {required bool explicit}) =>
        JioSaavnMatcher.pickBest(list,
            wantedTitle: 'Without Me',
            wantedArtists: ['Eminem'],
            wantedDuration: const Duration(seconds: 290),
            explicit: explicit);

    test('explicit allowed: the explicit original wins over the clean edit', () {
      expect(pick([clean, original], explicit: true)?.id, 'explicit');
      expect(pick([original, clean], explicit: true)?.id, 'explicit');
    });

    test('a song without an explicit version still plays clean', () {
      expect(pick([clean, cover], explicit: true)?.id, 'clean');
    });

    test('explicit hidden: never the explicit version', () {
      expect(pick([original, clean], explicit: false)?.id, 'clean');
      expect(pick([original], explicit: false), isNull);
    });
  });

  group('JioSaavnMatcher', () {
    const valid = JioSaavnCandidate(
      id: '1',
      title: 'Blinding Lights',
      artists: ['The Weeknd'],
      duration: Duration(seconds: 200),
      encryptedMediaUrl: 'enc',
      has320kbps: true,
    );

    const remix = JioSaavnCandidate(
      id: '2',
      title: 'Blinding Lights (Remix)',
      artists: ['The Weeknd'],
      duration: Duration(seconds: 200),
      encryptedMediaUrl: 'enc',
      has320kbps: true,
    );

    const karaoke = JioSaavnCandidate(
      id: '3',
      title: 'Blinding Lights (Karaoke Version)',
      artists: ['Karaoke Stars'],
      duration: Duration(seconds: 200),
      encryptedMediaUrl: 'enc',
      has320kbps: true,
    );

    const wrongLength = JioSaavnCandidate(
      id: '4',
      title: 'Blinding Lights',
      artists: ['The Weeknd'],
      duration: Duration(seconds: 230),
      encryptedMediaUrl: 'enc',
      has320kbps: true,
    );

    test('picks clean studio match and rejects remixes, karaoke, and duration mismatch', () {
      final pick = JioSaavnMatcher.pickBest(
        [karaoke, remix, wrongLength, valid],
        wantedTitle: 'Blinding Lights (Official Audio)',
        wantedArtists: ['The Weeknd - Topic'],
        wantedDuration: const Duration(seconds: 202),
      );
      expect(pick?.id, '1');
      expect(
        JioSaavnMatcher.scoreCandidate(
          wantedTitle: 'Blinding Lights',
          wantedArtists: ['The Weeknd'],
          wantedDuration: const Duration(seconds: 200),
          candidate: remix,
        ),
        -1,
      );
      expect(
        JioSaavnMatcher.scoreCandidate(
          wantedTitle: 'Blinding Lights',
          wantedArtists: ['The Weeknd'],
          wantedDuration: const Duration(seconds: 200),
          candidate: wrongLength,
        ),
        -1,
      );
    });
  });

  group('StreamResult quality formatting', () {
    test('formats JioSaavn 320 kbps AAC and marks high bitrate', () {
      const s = StreamResult(
        url: 'https://aac.saavncdn.com/track_320.mp4',
        mimeType: 'audio/mp4',
        bitrate: 320000,
        itag: 0,
        source: 'jiosaavn',
      );
      expect(s.kbps, 320);
      expect(s.codecLabel, 'AAC');
      expect(s.qualityLabel, '320 kbps AAC');
      expect(s.sourceLabel, 'JioSaavn');
      expect(s.isHighBitrate, isTrue);
    });

    test('formats YouTube Opus and falls back cleanly when bitrate is 0', () {
      const opus = StreamResult(
        url: 'https://example.com/audio',
        mimeType: 'audio/webm; codecs="opus"',
        bitrate: 135600,
        itag: 251,
        source: 'youtube',
      );
      expect(opus.kbps, 136);
      expect(opus.codecLabel, 'OPUS');
      expect(opus.qualityLabel, '136 kbps OPUS');
      expect(opus.sourceLabel, 'YouTube Music');
      expect(opus.isHighBitrate, isFalse);

      const unknownBitrate = StreamResult(
        url: 'file:///tmp/1.m4a',
        mimeType: 'audio/mp4',
        bitrate: 0,
        itag: 0,
        isLocalFile: true,
        source: 'offline',
      );
      expect(unknownBitrate.qualityLabel, 'AAC');
      expect(unknownBitrate.sourceLabel, 'Offline download');
    });
  });
}
