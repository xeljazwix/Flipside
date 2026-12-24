import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_service.dart';
import '../models/music_models.dart';
import 'play_log.dart';
import 'play_tracker.dart';
import 'recap.dart';

final playLogProvider = Provider<PlayLog>((ref) => PlayLog(() async =>
    Directory('${(await getApplicationSupportDirectory()).path}/stats')));

/// Goes up with every counted play, so open recaps and Home shelves refresh.
final playLogRevisionProvider = StateProvider<int>((_) => 0);

/// "Keep a listening history" (Settings, Storage). On unless turned off.
class KeepHistoryNotifier extends StateNotifier<bool> {
  KeepHistoryNotifier() : super(true) {
    loaded = SharedPreferences.getInstance().then((p) {
      if (mounted) state = p.getBool(_key) ?? true;
      isLoaded = true;
    });
  }

  bool isLoaded = false;

  /// Done once the saved choice is in [state].
  late final Future<void> loaded;

  static const _key = 'recap.keepHistory';

  Future<void> set(bool on) async {
    state = on;
    await (await SharedPreferences.getInstance()).setBool(_key, on);
  }
}

final keepHistoryProvider =
    StateNotifierProvider<KeepHistoryNotifier, bool>((ref) => KeepHistoryNotifier());

/// Watches the player and fills the play log. Plays are written 15 seconds
/// after they end, and at once when the app leaves the screen (iOS may end it
/// there without another word).
class PlayHistory {
  PlayHistory(this._ref) {
    tracker = PlayTracker(onPlay: _add);
  }

  final Ref _ref;
  late final PlayTracker tracker;
  Timer? _timer;

  void _add(PlayEvent play) {
    final choice = _ref.read(keepHistoryProvider.notifier);
    if (!choice.isLoaded) {
      choice.loaded.then((_) => _add(play));
      return;
    }
    if (!_ref.read(keepHistoryProvider)) return;
    _ref.read(playLogProvider).add(play);
    _ref.read(playLogRevisionProvider.notifier).state++;
    _timer ??= Timer(const Duration(seconds: 15), () {
      _timer = null;
      unawaited(flush());
    });
  }

  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    await _ref.read(playLogProvider).flush();
  }

  Future<void> clear() async {
    await _ref.read(playLogProvider).clear();
    await _ref.read(recentSongsProvider.notifier).clear();
    _ref.read(playLogRevisionProvider.notifier).state++;
  }
}

final playHistoryProvider = Provider<PlayHistory>((ref) => PlayHistory(ref));

final recapProvider = FutureProvider.autoDispose.family<Recap, RecapPeriod>((ref, period) {
  ref.watch(playLogRevisionProvider);
  return Recap.fromLog(ref.watch(playLogProvider), period);
});

final firstRecapMonthProvider = FutureProvider.autoDispose<DateTime?>((ref) {
  ref.watch(playLogRevisionProvider);
  return ref.watch(playLogProvider).firstMonth();
});

final tasteShelvesProvider = FutureProvider<List<FlipShelf>>((ref) async {
  ref.watch(playLogRevisionProvider);
  final signedIn = ref.watch(authProvider.select((s) => s.isSignedIn));
  final plays = await ref
      .watch(playLogProvider)
      .read(from: DateTime.now().subtract(const Duration(days: 30)));
  return tasteShelves(plays, signedIn: signedIn);
});

/// The last 50 songs started on this device, newest first (no account
/// needed). Unlike the play log a song is here as soon as it starts.
class RecentSongsNotifier extends StateNotifier<List<FlipTrack>> {
  RecentSongsNotifier(this._ref) : super(const []) {
    _loaded = _load();
  }

  final Ref _ref;
  late final Future<void> _loaded;
  static const _limit = 50;

  Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/recent.json');

  Future<void> _load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final list = [
        for (final m in jsonDecode(await f.readAsString()) as List)
          FlipTrack.fromJson((m as Map).cast<String, dynamic>()),
      ];
      if (mounted) state = list;
    } catch (e) {
      debugPrint('[Recent] not loaded: $e');
    }
  }

  Future<void> add(FlipTrack track) async {
    await _loaded;
    await _ref.read(keepHistoryProvider.notifier).loaded;
    if (!mounted || !_ref.read(keepHistoryProvider)) return;
    if (state.firstOrNull?.id == track.id) return;
    state = [track, ...state.where((t) => t.id != track.id)].take(_limit).toList();
    await _save();
  }

  Future<void> clear() async {
    await _loaded;
    if (mounted) state = const [];
    await _save();
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode([for (final t in state) t.toJson()]));
    } catch (e) {
      debugPrint('[Recent] not saved: $e');
    }
  }
}

final recentSongsProvider =
    StateNotifierProvider<RecentSongsNotifier, List<FlipTrack>>((ref) => RecentSongsNotifier(ref));
