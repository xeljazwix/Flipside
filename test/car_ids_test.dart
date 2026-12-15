import 'package:flipside/core/car/car_ids.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('song ids round trip, including list keys with bars and colons', () {
    final id = CarSong.id('search:AC/DC | live', 7);
    final parsed = CarId.parse(id);
    expect(parsed, isA<CarSong>());
    parsed as CarSong;
    expect(parsed.list, 'search:AC/DC | live');
    expect(parsed.index, 7);
  });

  test('shuffle, queue and folder ids', () {
    expect((CarId.parse(CarShuffle.id('pl:yt:PL123')) as CarShuffle).list, 'pl:yt:PL123');
    expect((CarId.parse(CarQueueSong.id(3)) as CarQueueSong).index, 3);
    expect((CarId.parse('al:sp:abc') as CarFolder).id, 'al:sp:abc');
  });

  test('bad ids are rejected', () {
    expect(CarId.parse(''), isNull);
    expect(CarId.parse('t:liked|x'), isNull);
    expect(CarId.parse('t:liked|-1'), isNull);
    expect(CarId.parse('q:'), isNull);
  });

  test('artwork goes through the content provider, https only', () {
    final uri = carArt('https://lh3.googleusercontent.com/abc=w320-h320')!;
    expect(uri.scheme, 'content');
    expect(uri.host, 'com.flipside.flipside.carart');
    expect(uri.queryParameters['u'], 'https://lh3.googleusercontent.com/abc=w320-h320');
    expect(carArt('http://example.com/a.jpg'), isNull);
    expect(carArt(null), isNull);
  });

  test('icons point at app drawables', () {
    expect(carIcon('ic_auto_home').toString(), 'android.resource://com.flipside.flipside/drawable/ic_auto_home');
  });

  test('car covers ask for the largest size each host offers', () {
    expect(carCover('https://lh3.googleusercontent.com/abc=w60-h60-l90-rj'),
        'https://lh3.googleusercontent.com/abc=w720-h720-l90-rj');
    expect(carCover('https://yt3.ggpht.com/abc=s88-c-k'), 'https://yt3.ggpht.com/abc=s720-c-k');
    // Size codes checked against real Spotify images: b273 and e5eb are 640 px.
    expect(carCover('https://i.scdn.co/image/ab67616d00001e028863bc11d2aa12b54f5aeb36'),
        'https://i.scdn.co/image/ab67616d0000b2738863bc11d2aa12b54f5aeb36');
    expect(carCover('https://image-cdn-fa.spotifycdn.com/image/ab6761610000517489d3ba07127dd8c954bcb70f'),
        'https://image-cdn-fa.spotifycdn.com/image/ab6761610000e5eb89d3ba07127dd8c954bcb70f');
    expect(carCover('https://mosaic.scdn.co/300/ab67616d0000b273aaa'), 'https://mosaic.scdn.co/640/ab67616d0000b273aaa');
    expect(carCover('https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg?sqp=abc&rs=def'),
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/sddefault.jpg');
    expect(carCover('https://example.com/a.jpg'), 'https://example.com/a.jpg');
    expect(carCover(null), isNull);
  });

  test('a car cover keeps the original address as the fallback', () {
    final uri = carCoverArt('https://lh3.googleusercontent.com/abc=w60-h60')!;
    expect(uri.queryParameters['u'], 'https://lh3.googleusercontent.com/abc=w720-h720');
    expect(uri.queryParameters['f'], 'https://lh3.googleusercontent.com/abc=w60-h60');
    expect(carCoverArt('https://example.com/a.jpg')!.queryParameters.containsKey('f'), isFalse);
  });
}
