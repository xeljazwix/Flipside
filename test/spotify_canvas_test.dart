import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flipside/core/api/animated_artwork.dart';
import 'package:flipside/core/api/spotify_canvas_codec.dart';

void main() {
  group('SpotifyCanvasCodec', () {
    test('parses Pathfinder GraphQL canvas response', () {
      final url = SpotifyCanvasCodec.parseGraphqlUrl({
        'data': {
          'trackUnion': {
            '__typename': 'Track',
            'uri': 'spotify:track:2HRqTpkrJO5ggZyyK6NPWz',
            'canvas': {
              'url': 'https://canvaz.scdn.co/upload/artist/abc/video/def.cnvs.mp4',
            },
          },
        },
      });
      expect(url, 'https://canvaz.scdn.co/upload/artist/abc/video/def.cnvs.mp4');

      expect(
        SpotifyCanvasCodec.parseGraphqlUrl({
          'data': {
            'trackUnion': {'canvas': null},
          },
        }),
        isNull,
      );
    });

    test('rejects untrusted hosts and non-https URLs', () {
      expect(
        SpotifyCanvasCodec.isTrustedCanvasUrl(
          'http://canvaz.scdn.co/upload/video/test.cnvs.mp4',
        ),
        isFalse,
      );
      expect(
        SpotifyCanvasCodec.isTrustedCanvasUrl(
          'https://evil.example.com/video/test.mp4',
        ),
        isFalse,
      );
      expect(
        SpotifyCanvasCodec.isTrustedCanvasUrl(
          'https://canvaz.scdn.co/upload/licensor/123/video/456.cnvs.mp4',
        ),
        isTrue,
      );
    });

    test('encodes EntityCanvazRequest protobuf payload', () {
      final encoded = SpotifyCanvasCodec.encodeCanvazRequest('0VjIjW4GlUZAMYd2vXMi3b');
      // Outer field 1 (len 38) -> inner field 1 (len 36) -> "spotify:track:0VjIjW4GlUZAMYd2vXMi3b"
      expect(encoded[0], 0x0A);
      expect(encoded[2], 0x0A);
      expect(encoded[3], 36);
      expect(
        utf8.decode(encoded.sublist(4)),
        'spotify:track:0VjIjW4GlUZAMYd2vXMi3b',
      );
    });

    test('decodes nested EntityCanvazResponse protobuf URL', () {
      const targetUrl =
          'https://canvaz.scdn.co/upload/artist/xyz/video/sample.cnvs.mp4';
      final urlBytes = utf8.encode(targetUrl);
      // Inner Canvas message: field 2 (url) = tag 0x12, length, utf8 bytes
      final canvasMsg = <int>[0x12, urlBytes.length, ...urlBytes];
      // Outer Response: field 2 (varint TTL 3600) + field 1 (Canvas)
      final response = Uint8List.fromList([
        0x10, 0x90, 0x1C, // field 2 varint 3600
        0x0A, canvasMsg.length, ...canvasMsg, // field 1 Canvas message
      ]);

      expect(SpotifyCanvasCodec.decodeCanvazResponseUrl(response), targetUrl);
      expect(
        SpotifyCanvasCodec.decodeCanvazResponseUrl(Uint8List.fromList([0x10, 0x90, 0x1C])),
        isNull,
      );
    });
  });

  group('AnimatedArtwork model', () {
    test('supports direct MP4 flag for Spotify Canvas fallback', () {
      const apple = AnimatedArtwork('https://mvod.itunes.apple.com/1.m3u8', null);
      const canvas = AnimatedArtwork(
        'https://canvaz.scdn.co/upload/artist/a/video/b.cnvs.mp4',
        'https://canvaz.scdn.co/upload/artist/a/video/b.cnvs.mp4',
        isDirectMp4: true,
      );
      expect(apple.isDirectMp4, isFalse);
      expect(canvas.isDirectMp4, isTrue);
      expect(canvas.tall, canvas.square);
    });
  });
}
