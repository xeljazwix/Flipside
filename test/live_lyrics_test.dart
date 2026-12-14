import 'package:flipside/core/api/lyrics_service.dart';
import 'package:flipside/core/api/lyrics_sources.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

const _live = bool.fromEnvironment('LIVE');

void main() {
  for (final (title, artist, seconds) in [
    ('Blinding Lights', 'The Weeknd', 200),
    ('Kesariya', 'Arijit Singh', 268),
  ]) {
    test('every lyrics source for $title', () async {
      final found = await LyricsService.instance
          .fetchAll(LyricsQuery(title: title, artist: artist, duration: Duration(seconds: seconds)))
          .toList();
      for (final r in found) {
        debugPrint('$title: ${r.source} - ${LyricsTiming.of(r).label}, ${r.syncedLines?.length ?? 0} lines');
      }
      expect(found, isNotEmpty);
    }, skip: !_live, timeout: const Timeout(Duration(seconds: 60)));
  }
}
