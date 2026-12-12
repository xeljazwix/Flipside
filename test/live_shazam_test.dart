// Live check of song recognition. Skipped unless run with
// --dart-define=LIVE=true and --dart-define=CLIP=<path>, where the clip is
// raw 16 kHz mono 16-bit audio of a known song, for example:
//   ffmpeg -i song.m4a -ss 8 -t 10 -ac 1 -ar 16000 -f s16le clip.raw
// Set TITLE to the song's title to check the match.
//
// No TestWidgetsFlutterBinding here: it fakes every HTTP request.
import 'dart:io';
import 'dart:typed_data';

import 'package:flipside/core/recognize/shazam_client.dart';
import 'package:flutter_test/flutter_test.dart';

const _live = bool.fromEnvironment('LIVE');
const _clip = String.fromEnvironment('CLIP');
const _title = String.fromEnvironment('TITLE');

void main() {
  test('a clip of a known song is recognized', () async {
    final raw = File(_clip).readAsBytesSync();
    final samples = Int16List.view(Uint8List.fromList(raw).buffer, 0, raw.length ~/ 2);
    final m = await ShazamClient.recognize(samples);
    stdout.writeln('$m · ${m?.album} · ${m?.year} · ${m?.coverUrl}');
    expect(m, isNotNull);
    if (_title.isNotEmpty) expect(m!.title.toLowerCase(), contains(_title.toLowerCase()));
  }, skip: !_live || _clip.isEmpty);
}
