import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'audio_native.dart';

class MediaVolumeState {
  final int current;
  final int min;
  final int max;
  final double ratio;
  final bool loaded;

  const MediaVolumeState({
    this.current = 10,
    this.min = 0,
    this.max = 15,
    this.ratio = 0.67,
    this.loaded = false,
  });

  static double stepToRatio(int value, int min, int max) {
    final span = max - min;
    if (span <= 0) return 0.0;
    return ((value - min) / span).clamp(0.0, 1.0);
  }

  static int ratioToStep(double ratio, int min, int max) {
    final span = max - min;
    if (span <= 0) return min;
    return (min + ratio.clamp(0.0, 1.0) * span).round().clamp(min, max);
  }

  MediaVolumeState copyWith({
    int? current,
    int? min,
    int? max,
    double? ratio,
    bool? loaded,
  }) =>
      MediaVolumeState(
        current: current ?? this.current,
        min: min ?? this.min,
        max: max ?? this.max,
        ratio: ratio ?? this.ratio,
        loaded: loaded ?? this.loaded,
      );
}

/// Live Android media stream volume kept in sync with hardware volume buttons.
class MediaVolumeNotifier extends StateNotifier<MediaVolumeState> {
  MediaVolumeNotifier() : super(const MediaVolumeState()) {
    _init();
  }

  StreamSubscription<int>? _sub;
  double _lastNonZero = 0.5;
  DateTime _lastLocalWrite = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _init() async {
    final initial = await AudioNative.getVolume();
    if (!mounted) return;
    if (initial != null) {
      final ratio = MediaVolumeState.stepToRatio(initial.value, initial.min, initial.max);
      if (ratio > 0.02) _lastNonZero = ratio;
      state = MediaVolumeState(
        current: initial.value,
        min: initial.min,
        max: initial.max,
        ratio: ratio,
        loaded: true,
      );
    }
    _sub = AudioNative.musicVolume.listen(_onPlatformVolume, onError: (_) {});
  }

  void _onPlatformVolume(int step) {
    if (!mounted) return;
    // Ignore echoed broadcasts right after our own drag so the thumb never jitters.
    if (DateTime.now().difference(_lastLocalWrite).inMilliseconds < 180) {
      state = state.copyWith(current: step, loaded: true);
      return;
    }
    final ratio = MediaVolumeState.stepToRatio(step, state.min, state.max);
    if (ratio > 0.02) _lastNonZero = ratio;
    state = state.copyWith(current: step, ratio: ratio, loaded: true);
  }

  void setRatio(double ratio, {bool forceWrite = false}) {
    final clamped = ratio.clamp(0.0, 1.0);
    if (clamped > 0.02) _lastNonZero = clamped;
    final nextStep = MediaVolumeState.ratioToStep(clamped, state.min, state.max);
    final stepChanged = nextStep != state.current;
    state = state.copyWith(current: nextStep, ratio: clamped, loaded: true);
    if (stepChanged || forceWrite) {
      _lastLocalWrite = DateTime.now();
      unawaited(AudioNative.setVolume(clamped));
    }
  }

  void nudge(int deltaSteps) {
    final nextStep = (state.current + deltaSteps).clamp(state.min, state.max);
    final nextRatio = MediaVolumeState.stepToRatio(nextStep, state.min, state.max);
    setRatio(nextRatio, forceWrite: true);
  }

  void toggleMute() {
    if (state.ratio <= 0.01) {
      setRatio(_lastNonZero.clamp(0.15, 1.0), forceWrite: true);
    } else {
      _lastNonZero = state.ratio;
      setRatio(0.0, forceWrite: true);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

final mediaVolumeProvider = StateNotifierProvider<MediaVolumeNotifier, MediaVolumeState>(
  (ref) => MediaVolumeNotifier(),
);
