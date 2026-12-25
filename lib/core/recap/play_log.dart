import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// The wall clock time of [t] on this device, kept in a UTC [DateTime] so
/// days and weeks can be counted without daylight saving getting in the way.
DateTime wallOf(DateTime t) {
  final l = t.toLocal();
  return DateTime.utc(l.year, l.month, l.day, l.hour, l.minute, l.second, l.millisecond);
}

/// The moment a wall clock time stands for on this device.
DateTime momentOf(DateTime wall) => DateTime(
      wall.year,
      wall.month,
      wall.day,
      wall.hour,
      wall.minute,
      wall.second,
      wall.millisecond,
    ).toUtc();

DateTime dayOf(DateTime wall) => DateTime.utc(wall.year, wall.month, wall.day);

/// One listened song. The same fields, names and time format as Flipside for
/// Windows, so a play log can move between the two.
class PlayEvent {
  final String id;
  final String title;
  final String artist;
  final String? artistId;
  final String? album;
  final String? albumId;
  final String? thumbnail;

  /// When the song started (UTC).
  final DateTime at;

  /// The time zone it was played in, minutes from UTC.
  final int offsetMinutes;

  final double listened;
  final double? duration;

  const PlayEvent({
    required this.id,
    required this.title,
    required this.artist,
    required this.at,
    this.artistId,
    this.album,
    this.albumId,
    this.thumbnail,
    this.offsetMinutes = 0,
    this.listened = 0,
    this.duration,
  });

  DateTime get wall => wallOf(at);

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'at': isoTime(at, offsetMinutes),
        'listened': listened.round(),
        'artistId': ?artistId,
        'album': ?album,
        'albumId': ?albumId,
        'thumb': ?thumbnail,
        if (duration != null) 'duration': duration!.round(),
      };

  /// Null when a required field is missing or the time cannot be read.
  static PlayEvent? fromJson(Object? raw) {
    if (raw is! Map) return null;
    String? str(String key) => raw[key] is String ? raw[key] as String : null;
    final id = str('id'), title = str('title'), artist = str('artist'), at = str('at');
    if (id == null || title == null || artist == null || at == null) return null;
    final when = parseIsoTime(at);
    if (when == null) return null;
    return PlayEvent(
      id: id,
      title: title,
      artist: artist,
      at: when.at,
      offsetMinutes: when.offsetMinutes,
      artistId: str('artistId'),
      album: str('album'),
      albumId: str('albumId'),
      thumbnail: str('thumb'),
      listened: raw['listened'] is num ? (raw['listened'] as num).toDouble() : 0,
      duration: raw['duration'] is num ? (raw['duration'] as num).toDouble() : null,
    );
  }
}

/// `2026-12-14T10:50:05.1230000+02:00`
String isoTime(DateTime at, int offsetMinutes) {
  final w = at.toUtc().add(Duration(minutes: offsetMinutes));
  String two(int n) => n.toString().padLeft(2, '0');
  final off = offsetMinutes.abs();
  return '${w.year.toString().padLeft(4, '0')}-${two(w.month)}-${two(w.day)}'
      'T${two(w.hour)}:${two(w.minute)}:${two(w.second)}'
      '.${w.millisecond.toString().padLeft(3, '0')}0000'
      '${offsetMinutes < 0 ? '-' : '+'}${two(off ~/ 60)}:${two(off % 60)}';
}

/// Reads a time with `Z`, an offset, or none (this device's time).
({DateTime at, int offsetMinutes})? parseIsoTime(String text) {
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  final at = DateTime.fromMillisecondsSinceEpoch(parsed.millisecondsSinceEpoch, isUtc: true);
  final zone = RegExp(r'([+-])(\d{2}):?(\d{2})?$').firstMatch(text.length > 10 ? text.substring(10) : '');
  if (zone != null) {
    final minutes = int.parse(zone.group(2)!) * 60 + int.parse(zone.group(3) ?? '0');
    return (at: at, offsetMinutes: zone.group(1) == '-' ? -minutes : minutes);
  }
  return (at: at, offsetMinutes: text.endsWith('Z') ? 0 : at.toLocal().timeZoneOffset.inMinutes);
}

/// Whether a play counts: 30 seconds, or half of a song shorter than a minute.
bool playCounts(double listened, double? duration) {
  final needed = duration != null && duration > 0 && duration < 60 ? duration / 2 : 30.0;
  return listened >= needed;
}

/// The listening history behind Recap: one JSON line per play, one file per
/// month (`plays-2026-12.jsonl`). Plays wait in memory until [flush], and
/// reads include the waiting ones.
class PlayLog {
  PlayLog(this._directory);

  final Future<Directory> Function() _directory;
  final _pending = <PlayEvent>[];
  Future<void> _chain = Future.value();

  static final _name = RegExp(r'^plays-(\d{4})-(\d{2})\.jsonl$');

  static String fileName(int year, int month) =>
      'plays-${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}.jsonl';

  bool get hasPending => _pending.isNotEmpty;

  void add(PlayEvent play) => _pending.add(play);

  /// Runs file work one at a time, so a read never sees half a write.
  Future<T> _serial<T>(Future<T> Function() work) {
    final done = _chain.then((_) => work());
    _chain = done.then((_) {}, onError: (_) {});
    return done;
  }

  /// Writes the waiting plays. They stay in memory when that fails.
  Future<bool> flush() => _serial(() async {
        if (_pending.isEmpty) return true;
        final batch = List<PlayEvent>.of(_pending);
        final byMonth = <String, List<PlayEvent>>{};
        for (final p in batch) {
          final w = p.at.add(Duration(minutes: p.offsetMinutes));
          (byMonth[fileName(w.year, w.month)] ??= []).add(p);
        }
        try {
          final dir = await _directory();
          await dir.create(recursive: true);
          for (final MapEntry(key: name, value: plays) in byMonth.entries) {
            final text = [for (final p in plays) '${jsonEncode(p.toJson())}\n'].join();
            await File('${dir.path}/$name').writeAsString(text, mode: FileMode.append, flush: true);
            // Written plays leave the queue month by month, so a later
            // failure never writes them twice.
            _pending.removeWhere(plays.contains);
          }
          return true;
        } catch (e) {
          debugPrint('[Recap] play log not written: $e');
          return false;
        }
      });

  Future<List<({int year, int month, File file})>> _months() async {
    final dir = await _directory();
    if (!await dir.exists()) return const [];
    final out = <({int year, int month, File file})>[];
    await for (final f in dir.list()) {
      if (f is! File) continue;
      final m = _name.firstMatch(f.uri.pathSegments.last);
      if (m == null) continue;
      final month = int.parse(m.group(2)!);
      if (month < 1 || month > 12) continue;
      out.add((year: int.parse(m.group(1)!), month: month, file: f));
    }
    out.sort((a, b) => (a.year * 12 + a.month).compareTo(b.year * 12 + b.month));
    return out;
  }

  /// The plays from [from] up to (not including) [to], oldest first. Null
  /// means no limit on that side. Damaged lines are skipped.
  Future<List<PlayEvent>> read({DateTime? from, DateTime? to}) => _serial(() async {
        bool inside(PlayEvent p) =>
            (from == null || !p.at.isBefore(from)) && (to == null || p.at.isBefore(to));
        int index(DateTime t) => wallOf(t).year * 12 + wallOf(t).month;
        final plays = <PlayEvent>[];
        for (final m in await _months()) {
          final i = m.year * 12 + m.month;
          // A month of slack each way: files are named in the zone of the play.
          if (from != null && i < index(from) - 1) continue;
          if (to != null && i > index(to) + 1) continue;
          String text;
          try {
            text = utf8.decode(await m.file.readAsBytes(), allowMalformed: true);
          } catch (_) {
            continue;
          }
          for (var line in const LineSplitter().convert(text)) {
            if (line.startsWith('\uFEFF')) line = line.substring(1);
            if (line.trim().isEmpty) continue;
            try {
              final p = PlayEvent.fromJson(jsonDecode(line));
              if (p != null && inside(p)) plays.add(p);
            } on FormatException {
              continue;
            }
          }
        }
        plays.addAll(_pending.where(inside));
        final order = [for (var i = 0; i < plays.length; i++) i]
          ..sort((a, b) {
            final c = plays[a].at.compareTo(plays[b].at);
            return c != 0 ? c : a - b;
          });
        return [for (final i in order) plays[i]];
      });

  /// The first day of the first month with plays; null when there are none.
  Future<DateTime?> firstMonth() => _serial(() async {
        final months = await _months();
        DateTime? first =
            months.isEmpty ? null : DateTime.utc(months.first.year, months.first.month);
        for (final p in _pending) {
          final w = p.at.add(Duration(minutes: p.offsetMinutes));
          final m = DateTime.utc(w.year, w.month);
          if (first == null || m.isBefore(first)) first = m;
        }
        return first;
      });

  Future<void> clear() => _serial(() async {
        _pending.clear();
        for (final m in await _months()) {
          await m.file.delete();
        }
      });
}
