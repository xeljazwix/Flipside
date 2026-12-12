import 'package:flipside/core/ui/kit/sheets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The queue: a (played), b (playing), c, d.
  const ids = ['a', 'b', 'c', 'd'];
  ({QueueSpot spot, int index}) spotOf(String id) =>
      queueSpotOf(ids, 1, currentId: 'b', id: id);

  test('the playing song', () {
    expect(spotOf('b'), (spot: QueueSpot.playing, index: 1));
  });

  test('the next song is up next', () {
    expect(spotOf('c'), (spot: QueueSpot.upNext, index: 2));
  });

  test('a song further down is queued, with its position', () {
    expect(spotOf('d'), (spot: QueueSpot.queued, index: 3));
  });

  test('played and unknown songs are not coming up', () {
    expect(spotOf('a').spot, QueueSpot.none);
    expect(spotOf('z').spot, QueueSpot.none);
  });
}
