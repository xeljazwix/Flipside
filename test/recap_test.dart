import 'dart:io';

import 'package:flipside/core/models/music_models.dart';
import 'package:flipside/core/recap/play_log.dart';
import 'package:flipside/core/recap/play_tracker.dart';
import 'package:flipside/core/recap/recap.dart';
import 'package:flutter_test/flutter_test.dart';

// The cases and expected values of Flipside for Windows (recap_smoke.cpp).

DateTime wall(int y, int mo, int d, [int h = 0, int mi = 0]) => DateTime.utc(y, mo, d, h, mi);

PlayEvent play(String id, String artist, DateTime at,
    {double minutes = 3, String? album, String? artistId}) {
  final moment = momentOf(at);
  return PlayEvent(
    id: id,
    title: 'Song $id',
    artist: artist,
    artistId: artistId,
    album: album,
    at: moment,
    offsetMinutes: at.difference(moment).inMinutes,
    listened: minutes * 60,
    duration: minutes * 60,
  );
}

const day = Duration(days: 1);

void main() {
  test('weeks start on Monday', () {
    final week = RecapPeriod.containing(RecapKind.week, wall(2026, 12, 13, 22));
    expect(week.start, wall(2026, 12, 7));
    expect(week.end, wall(2026, 12, 14));
    expect(week.previous.start, wall(2026, 11, 30));
    expect(week.label, 'Week of 7 Dec 2026');
  });

  test('months and years follow the calendar', () {
    final month = RecapPeriod.containing(RecapKind.month, wall(2026, 3, 31));
    expect(month.start, wall(2026, 3, 1));
    expect(month.end, wall(2026, 4, 1));
    expect(month.previous.start, wall(2026, 2, 1));
    expect(month.label, 'March 2026');
    final year = RecapPeriod.containing(RecapKind.year, wall(2026, 7, 4));
    expect(year.end, wall(2027, 1, 1));
    expect(year.next.start, wall(2027, 1, 1));
    expect(year.label, '2026');
    expect(RecapPeriod.containing(RecapKind.month, wall(2026, 12, 5)).end, wall(2027, 1, 1));
  });

  test('periods are named from today', () {
    final now = wall(2026, 12, 14, 9);
    final week = RecapPeriod.containing(RecapKind.week, now);
    expect(week.name(now), 'this week');
    expect(week.previous.name(now), 'last week');
    expect(week.previous.previous.name(now), 'Week of 30 Nov 2026');
    expect(week.isFinished(now), isFalse);
    expect(week.previous.isFinished(now), isTrue);
  });

  test('a play counts after 30 seconds, or half of a short song', () {
    expect(playCounts(29, 240), isFalse);
    expect(playCounts(30, 240), isTrue);
    expect(playCounts(20, 40), isTrue);
    expect(playCounts(19, 40), isFalse);
    expect(playCounts(30, null), isTrue);
  });

  test('the streak is the longest run of days', () {
    expect(streakOf([for (final d in [1, 2, 3, 5, 6, 8, 9, 10, 11]) wall(2026, 5, d)]), 4);
    expect(streakOf([]), 0);
  });

  test('top songs go by plays, top artists by time', () {
    final d = wall(2026, 12, 8, 21);
    final r = Recap.build(
      RecapPeriod.containing(RecapKind.week, d),
      [
        play('a', 'Alpha', d),
        play('a', 'Alpha', d.add(const Duration(hours: 1))),
        play('b', 'Beta', d.add(day), minutes: 12),
        play('c', 'Gamma', d.add(day * 2), minutes: 2, album: 'Gamma Hits'),
      ],
      nowWall: d.add(day * 10),
    );
    expect(r.finished, isTrue);
    expect((r.plays, r.songs), (4, 3));
    expect(r.listened, closeTo(1200, 0.001));
    expect((r.topSongs[0].id, r.topSongs[0].plays), ('a', 2));
    expect(r.topArtists[0].name, 'Beta');
    expect(r.topAlbums.single.title, 'Gamma Hits');
    expect((r.daysListened, r.longestStreak), (3, 3));
    expect(r.busiestDay, wall(2026, 12, 9));
    expect(r.byHour[21], closeTo(17, 0.001));
    expect(r.byHour[22], closeTo(3, 0.001));
    expect(r.peakHour, 21);
    expect(r.byWeekday[1], closeTo(6, 0.001));
  });

  test('plays outside the period are left out', () {
    final d = wall(2026, 12, 8, 12);
    final r = Recap.build(RecapPeriod.containing(RecapKind.week, d),
        [play('a', 'A', d), play('b', 'B', d.subtract(day * 7))],
        nowWall: d);
    expect(r.plays, 1);
    expect(r.finished, isFalse);
  });

  test('change and new artists compare with earlier listening', () {
    final d = wall(2026, 12, 8, 12);
    final week = RecapPeriod.containing(RecapKind.week, d);
    final before = [play('x', 'Old', d.subtract(day * 7), minutes: 10)];
    final now = [play('y', 'Old', d, minutes: 10), play('z', 'Fresh', d, minutes: 5)];
    final known = {for (final p in before) artistKey(p)};
    final r = Recap.build(week, now,
        previous: before, artistsBefore: known, nowWall: d.add(const Duration(hours: 1)));
    expect(r.change, closeTo(0.5, 0.001));
    expect(r.changeText, '50% more than the week before');
    expect(r.newArtists, 1);
    expect(Recap.build(week, now, previous: const [], artistsBefore: known, nowWall: d).change,
        isNull);
  });

  test('a running period is compared with the same stretch before', () {
    final now = wall(2026, 12, 9, 12);
    final r = Recap.build(
      RecapPeriod.containing(RecapKind.week, now),
      [play('z', 'A', now.subtract(const Duration(hours: 1)), minutes: 20)],
      previous: [
        play('x', 'A', wall(2026, 11, 30, 10), minutes: 10),
        play('y', 'A', wall(2026, 12, 4, 10), minutes: 30),
      ],
      nowWall: now,
    );
    expect(r.change, closeTo(1, 0.001));
  });

  test('artists are told apart by id, else by name', () {
    final d = wall(2026, 12, 8, 12);
    final week = RecapPeriod.containing(RecapKind.week, d);
    final r = Recap.build(
        week,
        [
          play('a', 'The Band', d, artistId: 'UC1'),
          play('b', 'the band ', d, artistId: 'UC1'),
          play('c', 'Other', d),
        ],
        nowWall: d);
    expect(r.artistCount, 2);
    expect(r.topArtists[0].songs, 2);
    expect(
        Recap.build(week, [play('a', 'Ünder', d), play('b', ' ünder', d)], nowWall: d).artistCount,
        1);
  });

  test('the listener type reads the pattern', () {
    const top = SongStat(id: 'a', title: 'Loop', artist: 'A', plays: 6);
    final repeat = ListenerType.of(plays: 20, artists: 5, peakHour: 12, top: top);
    expect(repeat.name, 'On repeat');
    expect(repeat.line, '"${isolated('Loop')}" played 6 times. Some songs just stay.');
    expect(ListenerType.of(plays: 30, artists: 25, peakHour: 12).name, 'The explorer');
    expect(ListenerType.of(plays: 12, artists: 6, peakHour: 23).name, 'Night owl');
    expect(ListenerType.of(plays: 12, artists: 6, peakHour: 7).name, 'Early bird');
    expect(ListenerType.of(plays: 0, artists: 0, peakHour: -1).name, 'Just getting started');
  });

  test('an empty recap', () {
    final now = wall(2026, 12, 9, 12);
    final r = Recap.build(RecapPeriod.containing(RecapKind.month, now), const [], nowWall: now);
    expect(r.isEmpty, isTrue);
    expect(r.peakHour, -1);
    expect(r.busiestDay, isNull);
    expect(r.type.name, 'Just getting started');
  });

  test('times round trip', () {
    final t = parseIsoTime('2026-12-14T10:50:05.1234567+02:00')!;
    expect(t.offsetMinutes, 120);
    expect(t.at, DateTime.utc(2026, 12, 14, 8, 50, 5, 123));
    expect(isoTime(t.at, 120), '2026-12-14T10:50:05.1230000+02:00');
    expect(parseIsoTime('2026-12-14T08:50:05Z')!.at, DateTime.utc(2026, 12, 14, 8, 50, 5));
    expect(parseIsoTime('2026-01-01T00:00:00-05:30')!.at, DateTime.utc(2026, 1, 1, 5, 30));
    expect(parseIsoTime('2026-01-01T00:00:00-05:30')!.offsetMinutes, -330);
    expect(isoTime(DateTime.utc(1970), -330), '1969-12-31T18:30:00.0000000-05:30');
    expect(parseIsoTime('yesterday'), isNull);
    final l = wall(2026, 7, 4, 15, 30);
    expect(wallOf(momentOf(l)), l);
  });

  test('plays read back as written, and Windows lines are understood', () {
    final p = play('vid1', 'Artist', wall(2026, 12, 8, 21, 15),
        minutes: 3.5, album: 'Album', artistId: 'UCx');
    final back = PlayEvent.fromJson(p.toJson())!;
    expect((back.id, back.title, back.artist, back.artistId, back.album),
        ('vid1', 'Song vid1', 'Artist', 'UCx', 'Album'));
    expect(back.at, p.at);
    expect((back.listened, back.duration), (210, 210));
    final windows = PlayEvent.fromJson({
      'id': 'x',
      'title': 'T',
      'artist': 'A',
      'at': '2026-12-14T10:50:05.1234567+02:00',
      'listened': 181,
      'duration': 200,
    })!;
    expect((windows.listened, windows.album), (181, null));
    expect(PlayEvent.fromJson({'id': 'x', 'title': 'T', 'at': '2026-12-14T10:50:05Z'}), isNull);
  });

  group('the log', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('flipside-playlog-'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('keeps plays by month and skips damaged lines', () async {
      final log = PlayLog(() async => dir);
      final dec = wall(2026, 12, 2, 10);
      log.add(play('a', 'A', dec));
      log.add(play('b', 'B', wall(2026, 11, 2, 10)));
      expect(await log.flush(), isTrue);
      File('${dir.path}/plays-2026-12.jsonl').writeAsStringSync('{"id":\n', mode: FileMode.append);
      log.add(play('c', 'C', dec.add(day * 3)));
      expect(await log.flush(), isTrue);
      expect(dir.listSync().length, 2);
      final december =
          await log.read(from: momentOf(wall(2026, 12, 1)), to: momentOf(wall(2027, 1, 1)));
      expect([for (final p in december) p.id], ['a', 'c']);
      expect((await log.read()).length, 3);
      expect(await log.firstMonth(), wall(2026, 11, 1));
      await log.clear();
      expect(await log.read(), isEmpty);
      expect(await log.firstMonth(), isNull);
    });

    test('reads waiting plays before they are written', () async {
      final log = PlayLog(() async => dir);
      log.add(play('a', 'A', wall(2026, 12, 8, 12)));
      expect(log.hasPending, isTrue);
      expect(dir.listSync(), isEmpty);
      expect((await log.read()).length, 1);
      expect(await log.firstMonth(), wall(2026, 12, 1));
      await log.flush();
      expect(log.hasPending, isFalse);
      expect((await log.read()).length, 1);
    });
  });

  test('taste shelves', () {
    final d = wall(2026, 12, 8, 12);
    DateTime at(int minutes) => d.add(Duration(minutes: minutes));
    final plays = [
      for (var i = 0; i < 4; i++)
        for (var k = 0; k < 2 + (i == 2 ? 1 : 0); k++) play('r$i', 'A', at(i * 10 + k)),
      for (var i = 0; i < 3; i++) play('o$i', 'B', at(100 + i)),
    ];
    final shelves = tasteShelves(plays, signedIn: false);
    expect([for (final s in shelves) (s.title, s.items.length)],
        [('On repeat', 4), ('Played lately', 7)]);
    expect((shelves[0].items[0] as FlipTrack).id, 'r2');
    expect((shelves[1].items[0] as FlipTrack).id, 'o2');
    expect(tasteShelves(plays, signedIn: true).length, 1);
    expect(tasteShelves(const [], signedIn: false), isEmpty);
    expect(tasteShelves([play('a', 'A', d)], signedIn: false), isEmpty);
  });

  group('the tracker', () {
    const song = FlipTrack(id: 's1', title: 'One', artistName: 'A');
    const other = FlipTrack(id: 's2', title: 'Two', artistName: 'B');
    late List<PlayEvent> got;
    late PlayTracker tracker;
    setUp(() {
      got = [];
      tracker = PlayTracker(onPlay: got.add);
    });

    void run(FlipTrack t, int from, int to, {int length = 200}) {
      for (var s = from; s <= to; s++) {
        tracker.onPosition(t,
            position: Duration(seconds: s), duration: Duration(seconds: length), playing: true);
      }
    }

    test('counts what was heard once the song changes', () {
      run(song, 0, 45);
      expect(got, isEmpty);
      run(other, 0, 5);
      expect((got.single.id, got.single.listened, got.single.duration), ('s1', 45, 200));
      tracker.commit();
      expect(got.length, 1, reason: 'five seconds do not count');
    });

    test('a seek adds nothing', () {
      run(song, 0, 10);
      run(song, 150, 160);
      tracker.commit();
      expect(got, isEmpty);
    });

    test('a song that starts over is a second play', () {
      run(song, 0, 199);
      run(song, 0, 40);
      tracker.commit();
      expect([for (final p in got) p.listened], [199, 40]);
    });
  });

  test('numbers read naturally', () {
    expect(formatCount(1234567), '1,234,567');
    expect(formatMinutes(3599), '59');
    expect([hourName(0), hourName(9), hourName(12), hourName(21)],
        ['Midnight', '9 AM', 'Noon', '9 PM']);
    expect(dayName(wall(2026, 12, 14)), 'Monday 14 December');
    expect([playsText(1), countText(2, 'song')], ['1 play', '2 songs']);
  });
}
