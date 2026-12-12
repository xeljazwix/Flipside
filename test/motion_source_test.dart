import 'package:flipside/core/api/motion_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const apple = MotionSource.appleMusic;
  const canvas = MotionSource.spotifyCanvas;

  group('parseMotionOrder', () {
    test('nothing saved gives Apple Music first', () {
      expect(parseMotionOrder(null), [apple, canvas]);
    });

    test('keeps the saved order', () {
      expect(parseMotionOrder(['spotifyCanvas', 'appleMusic']), [canvas, apple]);
    });

    test('drops unknown and repeated names and appends missing ones', () {
      expect(parseMotionOrder(['tidal', 'spotifyCanvas', 'spotifyCanvas']), [canvas, apple]);
    });
  });

  group('activeMotionSources', () {
    test('keeps the priority order', () {
      expect(
        activeMotionSources([canvas, apple], appleMusic: true, spotifyCanvas: true),
        [canvas, apple],
      );
    });

    test('leaves out sources that are off', () {
      expect(
        activeMotionSources([canvas, apple], appleMusic: true, spotifyCanvas: false),
        [apple],
      );
      expect(
        activeMotionSources([apple, canvas], appleMusic: false, spotifyCanvas: false),
        isEmpty,
      );
    });
  });
}
