import 'dart:math' as math;

import '../models/music_models.dart';
import 'play_log.dart';

enum RecapKind {
  week('week', 'Week'),
  month('month', 'Month'),
  year('year', 'Year');

  const RecapKind(this.noun, this.label);
  final String noun;
  final String label;
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];
const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// A week (from Monday), month or year in the device's own time.
class RecapPeriod {
  final RecapKind kind;

  /// The first day, as wall clock time (see [wallOf]).
  final DateTime start;

  const RecapPeriod(this.kind, this.start);

  factory RecapPeriod.containing(RecapKind kind, DateTime wall) => RecapPeriod(
        kind,
        switch (kind) {
          RecapKind.week => DateTime.utc(wall.year, wall.month, wall.day - (wall.weekday - 1)),
          RecapKind.month => DateTime.utc(wall.year, wall.month),
          RecapKind.year => DateTime.utc(wall.year),
        },
      );

  DateTime get end => switch (kind) {
        RecapKind.week => DateTime.utc(start.year, start.month, start.day + 7),
        RecapKind.month => DateTime.utc(start.year, start.month + 1),
        RecapKind.year => DateTime.utc(start.year + 1),
      };

  RecapPeriod get previous =>
      RecapPeriod.containing(kind, DateTime.utc(start.year, start.month, start.day - 1));
  RecapPeriod get next => RecapPeriod(kind, end);

  bool contains(DateTime wall) => !wall.isBefore(start) && wall.isBefore(end);
  bool isFinished(DateTime nowWall) => !nowWall.isBefore(end);

  String get label => switch (kind) {
        RecapKind.week =>
          'Week of ${start.day} ${_months[start.month - 1].substring(0, 3)} ${start.year}',
        RecapKind.month => '${_months[start.month - 1]} ${start.year}',
        RecapKind.year => '${start.year}',
      };

  /// "this week", "last week", or the label.
  String name(DateTime nowWall) {
    final current = RecapPeriod.containing(kind, nowWall);
    if (current == this) return 'this ${kind.noun}';
    if (current.previous == this) return 'last ${kind.noun}';
    return label;
  }

  @override
  bool operator ==(Object other) =>
      other is RecapPeriod && other.kind == kind && other.start == start;

  @override
  int get hashCode => Object.hash(kind, start);
}

class SongStat {
  final String id;
  final String title;
  final String artist;
  final String? artistId;
  final String? album;
  final String? albumId;
  final String? thumbnail;

  /// Seconds, when a play knew it.
  final double? duration;
  final int plays;
  final double listened;

  const SongStat({
    required this.id,
    required this.title,
    required this.artist,
    this.artistId,
    this.album,
    this.albumId,
    this.thumbnail,
    this.duration,
    this.plays = 0,
    this.listened = 0,
  });

  FlipTrack toTrack() => FlipTrack(
        id: id,
        title: title,
        artistName: artist,
        artistId: artistId,
        artists: [FlipArtistRef(name: artist, id: artistId)],
        albumName: album,
        albumId: albumId,
        thumbnailUrl: thumbnail,
        duration: _seconds(duration),
      );
}

Duration? _seconds(double? s) =>
    s == null || s <= 0 ? null : Duration(milliseconds: (s * 1000).round());

class ArtistStat {
  final String name;
  final String? id;

  /// The cover of their most played song.
  final String? thumbnail;
  final int plays;
  final double listened;
  final int songs;

  const ArtistStat({
    required this.name,
    this.id,
    this.thumbnail,
    this.plays = 0,
    this.listened = 0,
    this.songs = 0,
  });
}

class AlbumStat {
  final String title;
  final String? id;
  final String artist;
  final String? thumbnail;
  final int plays;
  final double listened;

  const AlbumStat({
    required this.title,
    this.id,
    required this.artist,
    this.thumbnail,
    this.plays = 0,
    this.listened = 0,
  });
}

class ListenerType {
  final String name;
  final String line;
  const ListenerType(this.name, this.line);

  /// The first pattern that fits.
  static ListenerType of({
    required int plays,
    required int artists,
    required int peakHour,
    SongStat? top,
  }) {
    if (plays == 0) {
      return const ListenerType(
          'Just getting started', 'Play some music and your recap fills up as you go.');
    }
    if (plays >= 10 && top != null && top.plays >= plays * 0.25) {
      return ListenerType(
          'On repeat', '"${isolated(top.title)}" played ${top.plays} times. Some songs just stay.');
    }
    if (plays >= 20 && artists >= plays * 0.6) {
      return ListenerType(
          'The explorer', '$artists different artists. You go looking for new sounds.');
    }
    if (plays >= 20 && artists <= math.max(3, plays ~/ 12)) {
      return const ListenerType('The loyal fan', 'A few artists you keep coming back to.');
    }
    if (peakHour >= 22 || peakHour < 4) {
      return const ListenerType('Night owl', 'Most of your listening happens after dark.');
    }
    if (peakHour < 9) return const ListenerType('Early bird', 'You start the day with music.');
    if (peakHour < 17) {
      return const ListenerType('Daytime listener', 'Music keeps you company through the day.');
    }
    return const ListenerType('Evening unwinder', 'Evenings are when you press play.');
  }
}

class Recap {
  final RecapPeriod period;
  final bool finished;

  /// Seconds.
  final double listened;
  final int plays;
  final int songs;
  final int artistCount;
  final List<SongStat> topSongs;
  final List<ArtistStat> topArtists;
  final List<AlbumStat> topAlbums;

  /// Minutes per hour of the day, and per weekday from Monday.
  final List<double> byHour;
  final List<double> byWeekday;

  /// -1 without plays.
  final int peakHour;
  final DateTime? busiestDay;
  final double busiestDayListened;
  final int daysListened;
  final int longestStreak;
  final int newArtists;

  /// Listening time against the period before (0.5 is half as much again).
  final double? change;
  final ListenerType type;

  const Recap({
    required this.period,
    required this.finished,
    required this.listened,
    required this.plays,
    required this.songs,
    required this.artistCount,
    required this.topSongs,
    required this.topArtists,
    required this.topAlbums,
    required this.byHour,
    required this.byWeekday,
    required this.peakHour,
    required this.busiestDay,
    required this.busiestDayListened,
    required this.daysListened,
    required this.longestStreak,
    required this.newArtists,
    required this.change,
    required this.type,
  });

  bool get isEmpty => plays == 0;

  List<FlipTrack> get topTracks => [for (final s in topSongs) s.toTrack()];

  /// [previous] are plays of the period before (others are ignored).
  /// [artistsBefore] are the [artistKey]s heard before [period]; null when
  /// there is no earlier history to compare with.
  static Recap build(
    RecapPeriod period,
    List<PlayEvent> plays, {
    List<PlayEvent>? previous,
    Set<String>? artistsBefore,
    required DateTime nowWall,
  }) {
    final inside = [
      for (final p in plays)
        if (period.contains(p.wall)) p,
    ];
    final finished = period.isFinished(nowWall);
    final listened = _sum(inside);

    final songs = [
      for (final g in _group(inside, (p) => p.id).values)
        SongStat(
          id: g.last.id,
          title: g.last.title,
          artist: g.last.artist,
          artistId: g.last.artistId,
          album: g.last.album,
          albumId: g.last.albumId,
          thumbnail: _last(g, (p) => p.thumbnail),
          duration: g.last.duration,
          plays: g.length,
          listened: _sum(g),
        ),
    ]..sort((a, b) {
        if (a.plays != b.plays) return b.plays - a.plays;
        final t = b.listened.compareTo(a.listened);
        return t != 0 ? t : a.title.compareTo(b.title);
      });

    final artists = <ArtistStat>[];
    for (final g in _group(inside, artistKey).values) {
      final bySong = _group(g, (p) => p.id).values.toList();
      var most = bySong.first;
      for (final s in bySong) {
        if (s.length > most.length) most = s;
      }
      artists.add(ArtistStat(
        name: g.last.artist,
        id: _last(g, (p) => p.artistId),
        thumbnail: most.last.thumbnail,
        plays: g.length,
        listened: _sum(g),
        songs: bySong.length,
      ));
    }
    artists.sort((a, b) {
      final t = b.listened.compareTo(a.listened);
      if (t != 0) return t;
      return a.plays != b.plays ? b.plays - a.plays : a.name.compareTo(b.name);
    });

    final withAlbum = [
      for (final p in inside)
        if ((p.album ?? '').trim().isNotEmpty) p,
    ];
    final albums = [
      for (final g in _group(withAlbum, (p) => p.albumId ?? p.album!.toLowerCase()).values)
        AlbumStat(
          title: g.last.album!,
          id: _last(g, (p) => p.albumId),
          artist: g.last.artist,
          thumbnail: _last(g, (p) => p.thumbnail),
          plays: g.length,
          listened: _sum(g),
        ),
    ]..sort((a, b) {
        final t = b.listened.compareTo(a.listened);
        return t != 0 ? t : a.title.compareTo(b.title);
      });

    final byHour = List<double>.filled(24, 0);
    final byWeekday = List<double>.filled(7, 0);
    final byDay = <DateTime, double>{};
    for (final p in inside) {
      final w = p.wall;
      final minutes = p.listened / 60;
      byHour[w.hour] += minutes;
      byWeekday[w.weekday - 1] += minutes;
      byDay[dayOf(w)] = (byDay[dayOf(w)] ?? 0) + minutes;
    }
    var peak = 0;
    for (var h = 1; h < 24; h++) {
      if (byHour[h] > byHour[peak]) peak = h;
    }
    final days = byDay.keys.toList()..sort();
    DateTime? busiest;
    for (final d in days) {
      if (busiest == null || byDay[d]! > byDay[busiest]!) busiest = d;
    }

    // A running period is compared with the same stretch of the one before.
    final before = period.previous;
    var cutoff = before.end;
    if (!finished) {
      final sameStretch = before.start.add(nowWall.difference(period.start));
      if (sameStretch.isBefore(cutoff)) cutoff = sameStretch;
    }
    var earlier = 0.0;
    for (final p in previous ?? const <PlayEvent>[]) {
      final w = p.wall;
      if (!w.isBefore(before.start) && w.isBefore(cutoff)) earlier += p.listened;
    }

    final fresh = artistsBefore == null
        ? 0
        : {
            for (final p in inside)
              if (!artistsBefore.contains(artistKey(p))) artistKey(p),
          }.length;

    return Recap(
      period: period,
      finished: finished,
      listened: listened,
      plays: inside.length,
      songs: songs.length,
      artistCount: artists.length,
      topSongs: songs.take(10).toList(),
      topArtists: artists.take(10).toList(),
      topAlbums: albums.take(5).toList(),
      byHour: byHour,
      byWeekday: byWeekday,
      peakHour: inside.isEmpty ? -1 : peak,
      busiestDay: busiest,
      busiestDayListened: busiest == null ? 0 : byDay[busiest]! * 60,
      daysListened: days.length,
      longestStreak: streakOf(days),
      newArtists: fresh,
      change: earlier > 0 ? (listened - earlier) / earlier : null,
      type: ListenerType.of(
        plays: inside.length,
        artists: artists.length,
        peakHour: peak,
        top: songs.firstOrNull,
      ),
    );
  }

  static Future<Recap> fromLog(PlayLog log, RecapPeriod period) async {
    final plays =
        await log.read(from: momentOf(period.previous.start), to: momentOf(period.end));
    final earlier = await log.read(to: momentOf(period.start));
    return build(
      period,
      plays,
      previous: plays,
      artistsBefore: earlier.isEmpty ? null : {for (final p in earlier) artistKey(p)},
      nowWall: wallOf(DateTime.now()),
    );
  }

  /// "12% more than the week before"; null with nothing to compare.
  String? get changeText {
    final c = change;
    if (c == null) return null;
    final percent = (c.abs() * 100).round();
    final noun = period.kind.noun;
    if (percent < 1) return 'About the same as the $noun before';
    return '${formatCount(percent)}% ${c > 0 ? 'more' : 'less'} than the $noun before';
  }
}

/// Artists are the same by id, else by name whatever its case.
String artistKey(PlayEvent p) => p.artistId ?? p.artist.trim().toLowerCase();

/// The longest run of consecutive days.
int streakOf(Iterable<DateTime> days) {
  final sorted = days.toSet().toList()..sort();
  var best = 0, run = 0;
  for (var i = 0; i < sorted.length; i++) {
    run = i > 0 && sorted[i].difference(sorted[i - 1]).inDays == 1 ? run + 1 : 1;
    best = math.max(best, run);
  }
  return best;
}

double _sum(Iterable<PlayEvent> plays) => plays.fold(0, (t, p) => t + p.listened);

String? _last(List<PlayEvent> plays, String? Function(PlayEvent) field) {
  for (final p in plays.reversed) {
    final v = field(p);
    if (v != null) return v;
  }
  return null;
}

Map<String, List<PlayEvent>> _group(Iterable<PlayEvent> plays, String Function(PlayEvent) key) {
  final out = <String, List<PlayEvent>>{};
  for (final p in plays) {
    (out[key(p)] ??= []).add(p);
  }
  return out;
}

/// 12345 as "12,345".
String formatCount(num value) => value
    .round()
    .toString()
    .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

String formatMinutes(double seconds) => formatCount((seconds / 60).floor());

/// Keeps a name in one piece inside a line of text: without it an Arabic name
/// pulls the numbers beside it to its other side.
String isolated(String name) => '\u2068$name\u2069';

String playsText(int n) => n == 1 ? '1 play' : '${formatCount(n)} plays';

String countText(int n, String noun) => n == 1 ? '1 $noun' : '${formatCount(n)} ${noun}s';

String hourName(int hour) => switch (hour) {
      0 => 'Midnight',
      12 => 'Noon',
      < 12 => '$hour AM',
      _ => '${hour - 12} PM',
    };

/// "Monday 14 December"
String dayName(DateTime day) =>
    '${_weekdays[day.weekday - 1]} ${day.day} ${_months[day.month - 1]}';

/// Home shelves made from the last month of plays: the songs on repeat, and
/// (signed out only, YouTube Music has its own) the ones played lately.
List<FlipShelf> tasteShelves(List<PlayEvent> plays, {required bool signedIn}) {
  FlipTrack track(PlayEvent p) => FlipTrack(
        id: p.id,
        title: p.title,
        artistName: p.artist,
        artistId: p.artistId,
        artists: [FlipArtistRef(name: p.artist, id: p.artistId)],
        albumName: p.album,
        albumId: p.albumId,
        thumbnailUrl: p.thumbnail,
        duration: _seconds(p.duration),
      );
  PlayEvent latest(List<PlayEvent> g) => g.reduce((a, b) => b.at.isAfter(a.at) ? b : a);

  final shelves = <FlipShelf>[];
  final groups = _group(plays, (p) => p.id).values.toList();
  final order = [
    for (var i = 0; i < groups.length; i++)
      if (groups[i].length >= 2) i,
  ]..sort((a, b) {
      final c = groups[b].length - groups[a].length;
      return c != 0 ? c : a - b;
    });
  if (order.length >= 4) {
    shelves.add(FlipShelf(
      title: 'On repeat',
      strapline: 'Your most played this month',
      items: [for (final i in order.take(12)) track(latest(groups[i]))],
    ));
  }
  if (!signedIn) {
    final recent = [for (final g in groups) latest(g)]..sort((a, b) => b.at.compareTo(a.at));
    if (recent.length >= 6) {
      shelves.add(FlipShelf(
        title: 'Played lately',
        strapline: 'On this iPhone',
        items: [for (final p in recent.take(12)) track(p)],
      ));
    }
  }
  return shelves;
}
