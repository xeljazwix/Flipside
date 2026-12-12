import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flipside/core/recognize/shazam_client.dart';
import 'package:flipside/core/recognize/shazam_signature.dart';
import 'package:flutter_test/flutter_test.dart';

/// [seconds] of 16 kHz audio: 20 ms blips of [hz] every 0.4 s. Peaks are
/// sounds that stand out in time as well as in frequency, so a steady tone
/// gives none.
Int16List _bursts(double hz, double seconds) {
  final n = (seconds * ShazamSignature.sampleRate).round();
  final out = Int16List(n);
  const every = 6400, length = 320;
  for (var i = 0; i < n; i++) {
    final inBlip = i % every;
    if (inBlip >= length) continue;
    final t = i / ShazamSignature.sampleRate;
    final env = math.sin(math.pi * inBlip / length);
    out[i] = (20000 * env * math.sin(2 * math.pi * hz * t)).round();
  }
  return out;
}

int _u32(Uint8List b, int at) => ByteData.sublistView(b).getUint32(at, Endian.little);

void main() {
  group('signature', () {
    test('CRC-32 matches zlib', () {
      // Values from Python's zlib.crc32.
      expect(ShazamSignature.crc32(Uint8List.fromList(utf8.encode('123456789'))), 0xcbf43926);
      expect(ShazamSignature.crc32(Uint8List(0)), 0);
      expect(ShazamSignature.crc32(Uint8List.fromList(List.generate(256, (i) => i))), 0x29058c73);
    });

    test('a tone gives peaks at its frequency, in its band', () {
      // Short blips spread a little to other frequencies; the strongest
      // peaks are the tone's.
      (int, double) strongest(Map<int, List<ShazamPeak>> peaks) {
        final all = [
          for (final e in peaks.entries)
            for (final p in e.value) (e.key, p),
        ]..sort((a, b) => b.$2.magnitude.compareTo(a.$2.magnitude));
        return (all.first.$1, all.first.$2.refinedBin * 125 / 1024);
      }

      final (band, hz) = strongest(ShazamSignature.peaks(_bursts(1000, 4)));
      expect(band, 1); // 520 to 1450 Hz
      expect(hz, closeTo(1000, 10));
      final (highBand, highHz) = strongest(ShazamSignature.peaks(_bursts(3000, 4)));
      expect(highBand, 2); // 1450 to 3500 Hz
      expect(highHz, closeTo(3000, 10));
    });

    test('silence gives no peaks', () {
      expect(ShazamSignature.peaks(Int16List(16000 * 3)), isEmpty);
    });

    test('the header, bands and checksum follow the format', () {
      final bytes = ShazamSignature.encode({
        2: const [ShazamPeak(10, 7000, 30000)],
        0: const [ShazamPeak(5, 6500, 4000), ShazamPeak(300, 6600, 4100)],
      }, 32000);
      expect(_u32(bytes, 0), 0xcafe2580);
      expect(_u32(bytes, 12), 0x94119c00);
      expect(_u32(bytes, 28), 3 << 27); // 16 kHz
      expect(_u32(bytes, 40), 32000 + 3840); // samples plus 0.24 s
      expect(_u32(bytes, 48), 0x40000000);
      expect(_u32(bytes, 8), bytes.length - 48);
      expect(_u32(bytes, 4), ShazamSignature.crc32(Uint8List.sublistView(bytes, 8)));
      // Band 0 first: frame 5 as a delta, then frame 300 escaped (delta 295).
      expect(_u32(bytes, 56), 0x60030040);
      expect(_u32(bytes, 60), 5 + 1 + 4 + 5);
      expect(bytes.sublist(64, 69), [5, 0x64, 0x19, 0xa0, 0x0f]);
      expect(bytes[69], 0xff);
      expect(_u32(bytes, 70), 300);
      expect(bytes[74], 0);
      // 15 bytes padded to 16, then band 2.
      expect(_u32(bytes, 80), 0x60030042);
    });

    test('the data URI carries the signature in base64', () {
      final uri = ShazamSignature.dataUri(_bursts(1000, 3));
      expect(uri, startsWith('data:audio/vnd.shazam.sig;base64,'));
      final bytes = base64.decode(uri.split(',').last);
      expect(_u32(bytes, 0), 0xcafe2580);
    });
  });

  group('client', () {
    test('the request body gives the length in milliseconds', () {
      final b = ShazamClient.body('data:x', 16000 * 5, DateTime.utc(2026, 12, 10));
      expect((b['signature'] as Map)['samplems'], 5000);
      expect(b['timestamp'], DateTime.utc(2026, 12, 10).millisecondsSinceEpoch);
      expect(ShazamClient.uri().host, 'amp.shazam.com');
    });

    test('reads the song from a real answer (shortened)', () {
      final answer = {
        'matches': [
          {'id': '511219478', 'offset': 50.96},
        ],
        'track': {
          'key': '511168713',
          'title': 'Levitating',
          'subtitle': 'Dua Lipa',
          'isrc': 'GBAHT1901299',
          'genres': {'primary': 'Pop'},
          'images': {
            'coverart': 'https://is1-ssl.mzstatic.com/image/thumb/Music116/v4/6c/11/d6/x/190295092665.jpg/400x400cc.jpg',
            'coverarthq': 'https://is1-ssl.mzstatic.com/image/thumb/Music116/v4/6c/11/d6/x/190295092665.jpg/400x400cc.jpg',
          },
          'sections': [
            {
              'type': 'SONG',
              'metadata': [
                {'title': 'Album', 'text': 'Future Nostalgia'},
                {'title': 'Label', 'text': 'Warner Records'},
                {'title': 'Released', 'text': '2020'},
              ],
            },
            {'type': 'RELATED'},
          ],
        },
      };
      final m = ShazamClient.parse(answer)!;
      expect((m.title, m.artist, m.key), ('Levitating', 'Dua Lipa', '511168713'));
      expect((m.album, m.year, m.genre, m.isrc), ('Future Nostalgia', '2020', 'Pop', 'GBAHT1901299'));
      expect(m.coverUrl, endsWith('/800x800cc.jpg'));
    });

    test('no match is null', () {
      expect(ShazamClient.parse({'matches': [], 'timestamp': 1}), isNull);
      expect(ShazamClient.parse('nope'), isNull);
    });
  });
}
