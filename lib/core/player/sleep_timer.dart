import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'playback_settings.dart';
import 'player_provider.dart';

class SleepTimerState {
  final DateTime? endsAt;

  final bool endOfSong;

  const SleepTimerState({this.endsAt, this.endOfSong = false});

  bool get active => endsAt != null || endOfSong;

  Duration get remaining {
    final e = endsAt;
    if (e == null) return Duration.zero;
    final left = e.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }
}

/// Runs the sleep timer. The player does the fading and pausing
/// ([PlayerNotifier.sleepFade], [PlayerNotifier.sleepNow],
/// [PlayerNotifier.sleepAfterSong]); this only keeps time.
class SleepTimerNotifier extends StateNotifier<SleepTimerState> {
  final Ref _ref;
  Timer? _fadeTimer;
  Timer? _endTimer;

  SleepTimerNotifier(this._ref) : super(const SleepTimerState()) {
    _player.onSleptAfterSong = () {
      if (mounted && state.endOfSong) state = const SleepTimerState();
    };
  }

  static const fadeLength = Duration(seconds: 30);

  PlayerNotifier get _player => _ref.read(playerProvider.notifier);

  bool get _fade => _ref.read(playbackSettingsProvider).sleepFade;

  void start(Duration length) => _countTo(DateTime.now().add(length));

  void extend(Duration by) {
    final now = DateTime.now();
    final base = state.endsAt;
    _countTo((base == null || base.isBefore(now) ? now : base).add(by));
  }

  void endOfSong() {
    _cancelTimers();
    _player.cancelSleepFade();
    _player.sleepAfterSong = true;
    state = const SleepTimerState(endOfSong: true);
  }

  void cancel() {
    _cancelTimers();
    _player.sleepAfterSong = false;
    _player.cancelSleepFade();
    state = const SleepTimerState();
  }

  void _countTo(DateTime endsAt) {
    _cancelTimers();
    _player.sleepAfterSong = false;
    _player.cancelSleepFade();
    state = SleepTimerState(endsAt: endsAt);
    final left = endsAt.difference(DateTime.now());
    _endTimer = Timer(left, _finish);
    // The fade ends exactly when the timer does. Whether to fade is read
    // when it is due, so the setting can change meanwhile.
    final fade = left < fadeLength ? left : fadeLength;
    _fadeTimer = Timer(left - fade, () {
      if (_fade) _player.sleepFade(fade);
    });
  }

  void _finish() {
    _cancelTimers();
    unawaited(_player.sleepNow());
    if (mounted) state = const SleepTimerState();
  }

  void _cancelTimers() {
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _endTimer?.cancel();
    _endTimer = null;
  }

  @override
  void dispose() {
    _cancelTimers();
    super.dispose();
  }
}

final sleepTimerProvider =
    StateNotifierProvider<SleepTimerNotifier, SleepTimerState>((ref) => SleepTimerNotifier(ref));
