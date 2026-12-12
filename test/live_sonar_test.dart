// Live checks of Sonar's free lookups (Google News, Deezer, Wikipedia
// pictures). Skipped unless run with --dart-define=LIVE=true.
//
// No TestWidgetsFlutterBinding here: it fakes every HTTP request.
import 'dart:convert';
import 'dart:io';

import 'package:flipside/core/sonar/sonar_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const _live = bool.fromEnvironment('LIVE');
const _agent = {'User-Agent': 'Flipside/1.0 (music player app)'};

void main() {
  test('news headlines', () async {
    final r = await http.get(SonarTools.newsUri('Taylor Swift', within: 'month'), headers: _agent);
    expect(r.statusCode, 200);
    final results = (jsonDecode(SonarTools.newsResults(utf8.decode(r.bodyBytes))) as Map)['results'] as List;
    stdout.writeln(results.take(3).join('\n'));
    expect(results, isNotEmpty);
    expect(results.first['headline'], isNotEmpty);
  }, skip: !_live);

  test('latest releases and artist photo from Deezer', () async {
    final s = await http.get(SonarTools.deezerArtistUri('Drake'), headers: _agent);
    final artist = SonarTools.deezerArtist(jsonDecode(utf8.decode(s.bodyBytes)), 'Drake');
    stdout.writeln(artist);
    expect(artist?.name, 'Drake');
    expect(artist?.picture, startsWith('https://'));
    final a = await http.get(SonarTools.deezerAlbumsUri(artist!.id), headers: _agent);
    final releases = (jsonDecode(SonarTools.releasesResults(jsonDecode(utf8.decode(a.bodyBytes)), 'Drake')) as Map)['releases'] as List;
    stdout.writeln(releases.take(3).join('\n'));
    expect(releases, isNotEmpty);
  }, skip: !_live);

  test('wikipedia articles with pictures', () async {
    final r = await http.get(SonarTools.wikiUri('Drake rapper'), headers: _agent);
    final pics = <String>[];
    final out = jsonDecode(SonarTools.wikiResults(jsonDecode(utf8.decode(r.bodyBytes)), picture: (p) {
      pics.add(p.url);
      return 'pic${pics.length}';
    })) as Map;
    stdout.writeln(pics);
    expect(out['results'], isNotEmpty);
    expect(pics, isNotEmpty);
  }, skip: !_live);
}
