import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import 'shazam_client.dart';

class RecognizedSong {
  final ShazamMatch match;
  final FlipTrack? track;
  final DateTime at;

  const RecognizedSong({required this.match, required this.at, this.track});

  RecognizedSong withTrack(FlipTrack? t) => RecognizedSong(match: match, at: at, track: t);

  Map<String, Object?> toJson() => {
        'match': match.toJson(),
        'at': at.millisecondsSinceEpoch,
        if (track != null) 'track': track!.toJson(),
      };

  static RecognizedSong? fromJson(Object? j) {
    if (j is! Map || j['at'] is! int) return null;
    final m = ShazamMatch.fromJson(j['match']);
    if (m == null) return null;
    FlipTrack? t;
    final tj = j['track'];
    if (tj is Map<String, dynamic> && tj['id'] is String) {
      try {
        t = FlipTrack.fromJson(tj);
      } catch (_) {}
    }
    return RecognizedSong(match: m, track: t, at: DateTime.fromMillisecondsSinceEpoch(j['at'] as int));
  }

  /// When it was heard, for the list: "Just now", "5 min ago", "Today,
  /// 18:12", "Yesterday, 18:12", "Mon, 18:12" within a week, else the date.
  static String when(DateTime at, DateTime now) {
    final ago = now.difference(at);
    if (ago.inSeconds < 60) return 'Just now';
    if (ago.inMinutes < 60) return '${ago.inMinutes} min ago';
    final time = '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    final day = DateTime(at.year, at.month, at.day);
    final today = DateTime(now.year, now.month, now.day);
    final days = today.difference(day).inDays;
    if (days == 0) return 'Today, $time';
    if (days == 1) return 'Yesterday, $time';
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    if (days < 7) return '${weekdays[at.weekday - 1]}, $time';
    final date = '${at.day} ${months[at.month - 1]}';
    return at.year == now.year ? date : '$date ${at.year}';
  }
}

/// The songs recognized so far, newest first (at most [limit]). Saved in
/// shared_preferences, so settings backups include it like search history.
class RecognizeHistory extends StateNotifier<List<RecognizedSong>> {
  RecognizeHistory() : super(const []) {
    _load();
  }

  static const key = 'recognize.history';
  static const limit = 200;

  /// The same song heard again within this time replaces its entry.
  static const repeatWindow = Duration(minutes: 15);

  Future<void> reload() => _load();

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final list = <RecognizedSong>[];
    for (final s in p.getStringList(key) ?? const <String>[]) {
      try {
        final r = RecognizedSong.fromJson(jsonDecode(s));
        if (r != null) list.add(r);
      } on FormatException {
        // A damaged entry is skipped.
      }
    }
    if (mounted) state = list;
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(key, [for (final r in state) jsonEncode(r.toJson())]);
  }

  static List<RecognizedSong> added(List<RecognizedSong> list, RecognizedSong song) {
    bool same(RecognizedSong r) =>
        (r.match.key.isNotEmpty && r.match.key == song.match.key ||
            r.match.title.toLowerCase() == song.match.title.toLowerCase() &&
                r.match.artist.toLowerCase() == song.match.artist.toLowerCase()) &&
        song.at.difference(r.at).abs() < repeatWindow;
    final keep = list.where((r) => !same(r)).toList();
    return [song, ...keep].take(limit).toList();
  }

  void add(ShazamMatch m, {DateTime? at}) {
    state = added(state, RecognizedSong(match: m, at: at ?? DateTime.now()));
    _save();
  }

  void setTrack(ShazamMatch m, FlipTrack? track) {
    if (track == null) return;
    final i = state.indexWhere((r) => r.match.key == m.key && r.match.title == m.title);
    if (i < 0) return;
    state = [...state]..[i] = state[i].withTrack(track);
    _save();
  }

  void remove(RecognizedSong song) {
    state = state.where((r) => !identical(r, song)).toList();
    _save();
  }

  void clear() {
    state = const [];
    _save();
  }
}

final recognizeHistoryProvider =
    StateNotifierProvider<RecognizeHistory, List<RecognizedSong>>((ref) => RecognizeHistory());
