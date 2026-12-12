import 'package:flipside/core/api/animated_artwork.dart';
import 'package:flutter_test/flutter_test.dart';

// Shape of Apple's motion artwork variants: one fragmented MP4 read in
// byte ranges.
const _apple = '''
#EXTM3U
#EXT-X-TARGETDURATION:5
#EXT-X-VERSION:7
#EXT-X-MEDIA-SEQUENCE:0
#EXT-X-PLAYLIST-TYPE:VOD
#EXT-X-INDEPENDENT-SEGMENTS
#EXT-X-MAP:URI="P1_video_1080x1080-.mp4",BYTERANGE="898@0"
#EXTINF:4.76667,
#EXT-X-BYTERANGE:5906741@898
P1_video_1080x1080-.mp4
#EXTINF:4.63333,
#EXT-X-BYTERANGE:5589153
P1_video_1080x1080-.mp4
#EXT-X-ENDLIST
''';

void main() {
  final base = Uri.parse('https://mvod.itunes.apple.com/a/b/P1_video_1080x1080.m3u8');

  test('reads the init section and byte-range fragments in order', () {
    final p = AnimatedArtworkService.parseMediaPlaylist(_apple, base)!;
    expect(p.fragmentedMp4, isTrue);
    expect(p.parts, hasLength(3));
    expect(p.parts[0].url, 'https://mvod.itunes.apple.com/a/b/P1_video_1080x1080-.mp4');
    expect((p.parts[0].offset, p.parts[0].length), (0, 898));
    expect((p.parts[1].offset, p.parts[1].length), (898, 5906741));
    // No "@offset": continues right after the previous range.
    expect((p.parts[2].offset, p.parts[2].length), (898 + 5906741, 5589153));
  });

  test('plain segment files without ranges', () {
    final p = AnimatedArtworkService.parseMediaPlaylist(
        '#EXTM3U\n#EXTINF:4,\nseg0.ts\n#EXTINF:4,\nseg1.ts\n#EXT-X-ENDLIST', base)!;
    expect(p.fragmentedMp4, isFalse);
    expect(p.parts.map((x) => x.url.split('/').last), ['seg0.ts', 'seg1.ts']);
    expect(p.parts.every((x) => x.length == null), isTrue);
  });

  test('a master playlist is not a media playlist', () {
    expect(
        AnimatedArtworkService.parseMediaPlaylist(
            '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=10x10\nv.m3u8', base),
        isNull);
  });
}
