import 'dart:async';
import 'dart:convert';
import 'dart:io' show exit;

import 'package:flipside_car/flipside_car.dart';

import 'audio_output.dart';
import 'dart:math' as math;

import 'package:audio_session/audio_session.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:palette_generator/palette_generator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/settings/providers/settings_provider.dart';
import '../api/animated_artwork.dart';
import '../api/audio_addon_service.dart';
import '../api/jiosaavn_service.dart';
import '../api/music_cache.dart';
import '../api/playback_reporter.dart';
import '../api/stream_service.dart';
import '../api/spotify_matcher.dart';
import '../api/youtube_music_service.dart';
import '../library/library_actions.dart';
import '../models/music_models.dart';
import '../recap/recap_provider.dart';
import '../support/platform.dart';
import '../theme/appearance_provider.dart';
import '../theme/theme_provider.dart';
import 'audio_fx.dart';
import 'audio_handler.dart';
import 'audio_native.dart';
import 'playback_settings.dart';

enum RepeatMode { off, one, all }

/// Shuffle off, plain shuffle, or smart shuffle (spreads artists and mixes
/// in suggestions that fit the queue).
enum ShuffleMode { off, on, smart }

class PlayerState {
  final FlipTrack? currentTrack;
  final List<FlipTrack> queue;
  final int queueIndex;
  final bool isPlaying;
  final bool isLoading;
  final bool isBuffering;
  final Duration position;
  final Duration duration;
  final double volume;
  final ShuffleMode shuffleMode;
  final RepeatMode repeatMode;
  final String? error;

  final Set<String> suggested;

  final StreamResult? activeStream;

  const PlayerState({
    this.currentTrack,
    this.queue = const [],
    this.queueIndex = 0,
    this.isPlaying = false,
    this.isLoading = false,
    this.isBuffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 1.0,
    this.shuffleMode = ShuffleMode.off,
    this.repeatMode = RepeatMode.off,
    this.error,
    this.suggested = const {},
    this.activeStream,
  });

  PlayerState copyWith({
    FlipTrack? currentTrack,
    List<FlipTrack>? queue,
    int? queueIndex,
    bool? isPlaying,
    bool? isLoading,
    bool? isBuffering,
    Duration? position,
    Duration? duration,
    double? volume,
    ShuffleMode? shuffleMode,
    RepeatMode? repeatMode,
    String? error,
    Set<String>? suggested,
    StreamResult? activeStream,
    bool clearStream = false,
  }) {
    return PlayerState(
      currentTrack: currentTrack ?? this.currentTrack,
      queue: queue ?? this.queue,
      queueIndex: queueIndex ?? this.queueIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      isLoading: isLoading ?? this.isLoading,
      isBuffering: isBuffering ?? this.isBuffering,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      volume: volume ?? this.volume,
      shuffleMode: shuffleMode ?? this.shuffleMode,
      repeatMode: repeatMode ?? this.repeatMode,
      error: error,
      suggested: suggested ?? this.suggested,
      activeStream: clearStream ? null : (activeStream ?? this.activeStream),
    );
  }

  double get progress {
    if (duration.inMilliseconds == 0) return 0.0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  bool get isShuffle => shuffleMode != ShuffleMode.off;
  bool get hasTrack => currentTrack != null;
  bool get hasQueue => queue.isNotEmpty;
  bool get canSkipNext =>
      queueIndex < queue.length - 1 || repeatMode == RepeatMode.all;
  bool get canSkipPrevious => queueIndex > 0 || repeatMode == RepeatMode.all;
}

/// One of the two players (ExoPlayer, or AVPlayer on iOS). One deck plays; the other preloads
/// the next track, and both play at once while they crossfade.
class _Deck {
  _Deck(this.id)
      : player = ja.AudioPlayer(
          // The notifier manages audio focus and interruptions itself.
          handleInterruptions: false,
          handleAudioSessionActivation: false,
          // Stream headers go straight to ExoPlayer's HTTP stack.
          useProxyForRequestHeaders: false,
        );

  final int id;
  final ja.AudioPlayer player;

  /// Android audio session of this deck, which the effect chain attaches to.
  /// On iOS the chain is part of the player and there is nothing to wait for.
  late int? session = onIPhone ? id + 1 : null;

  bool fxOn = false;
  int? fxSession;
  int fxVersion = -1;
  double fxGainDb = 0;

  bool get buffering {
    final s = player.processingState;
    return s == ja.ProcessingState.loading || s == ja.ProcessingState.buffering;
  }

  String? trackId;
  bool ready = false;
  StreamResult? stream;

  /// Play generation this deck is playing for; events from a deck whose
  /// generation is stale are ignored.
  int gen = -1;

  /// Bumped whenever the deck loads or starts a track, so a delayed pause
  /// scheduled for its previous use never hits the new one.
  int epoch = 0;

  bool fadedOut = false;

  Duration duration = Duration.zero;

  double fade = 1;
  double norm = 1;
  Timer? fadeTimer;

  Duration? trimStart;
  Duration? trimEnd;

  Future<void> openChain = Future.value();
}

class PlayerNotifier extends StateNotifier<PlayerState> {
  final Ref _ref;
  final _subscriptions = <StreamSubscription>[];
  FlipsideAudioHandler? _audioHandler;

  late final List<_Deck> _decks;
  int _active = 0;
  _Deck get _cur => _decks[_active];
  _Deck get _other => _decks[1 - _active];

  PlayerNotifier(this._ref) : super(const PlayerState()) {
    _decks = [_Deck(0), _Deck(1)];
    _buildCurve(_pb);
    for (final d in _decks) {
      _listen(d);
    }
    unawaited(_initAudioSession());
    unawaited(_restoreSession());
    if (_ref.read(appearanceProvider).animatedArtwork) {
      unawaited(AnimatedArtworkService.instance.warmUpToken());
    }
    _subscriptions.add(AudioNative.musicVolume.listen(_onMusicVolume, onError: (_) {}));
  }

  PlaybackSettings get _pb => _ref.read(playbackSettingsProvider);

  void attachAudioHandler(FlipsideAudioHandler handler) {
    _audioHandler = handler;
    // Map system media intents to explicit transport actions. Hardware media
    // buttons / Bluetooth headsets emit dedicated PLAY and PAUSE intents
    // (not generic toggles), so wiring both to togglePlayPause would behave
    // incorrectly when, for example, the headset emits PLAY while the
    // engine is already playing.
    handler.callbacks.onPlay = () => resume();
    handler.callbacks.onPause = () => pause();
    handler.callbacks.onSkipNext = () => skipNext();
    handler.callbacks.onSkipPrevious = () => skipPrevious();
    handler.callbacks.onSeek = (pos) => seekTo(pos);
    handler.callbacks.onToggleLike = _toggleLikeFromNotification;
    handler.callbacks.onToggleShuffle = toggleShuffle;
    handler.callbacks.onCycleRepeat = cycleRepeatMode;
    handler.callbacks.onSeekStep = seekStep;
    handler.callbacks.onClose = _closeFromNotification;
    handler.callbacks.onTaskRemoved = _onTaskRemoved;
    handler.callbacks.onSkipToQueueItem = (i) => skipToQueueItem(i);
    FlipsideCar.listen((connected) {
      if (_carConnected == connected) return;
      _carConnected = connected;
      _ref.read(carConnectedProvider.notifier).state = connected;
      _updateAudioHandler();
    });
    _updateAudioHandler();
  }

  /// Android Auto is connected: the car always gets Like and Shuffle as its
  /// side buttons (Close would end the app from the car), whatever the
  /// notification is set to.
  bool _carConnected = false;

  bool get _currentLiked {
    final t = state.currentTrack;
    return t != null && _ref.read(isSongLikedProvider(t.id));
  }

  Future<void> _toggleLikeFromNotification() async {
    final t = state.currentTrack;
    if (t == null ||
        (!YouTubeMusicService.instance.isAuthenticated && !_ref.read(likesOnSpotifyProvider))) {
      return;
    }
    await _ref
        .read(libraryActionsProvider.notifier)
        .toggleSongLike(t, currentlyLiked: _currentLiked);
    _updateAudioHandler();
  }

  void refreshNotification() => _updateAudioHandler();

  void _updateAudioHandler() {
    final handler = _audioHandler;
    if (handler == null) return;
    if (state.currentTrack == null) {
      handler.setIdle();
      return;
    }
    final pb = _pb;
    handler.setMediaItem(state.currentTrack, duration: state.duration);
    handler.setQueue(state.queue, state.queueIndex);
    handler.setPlaybackState(
      isPlaying: state.isPlaying,
      position: state.position,
      duration: state.duration,
      isBuffering: state.isBuffering || state.isLoading,
      canSkipNext: state.canSkipNext,
      canSkipPrevious: state.canSkipPrevious,
      liked: _currentLiked,
      shuffle: state.isShuffle,
      repeat: state.repeatMode.name,
      queueIndex: state.queueIndex < 0 ? null : state.queueIndex,
      left: _carConnected ? NotiButton.like : pb.notiLeft,
      right: _carConnected ? NotiButton.shuffle : pb.notiRight,
    );
  }

  static final _accentCache = <String, Color>{};

  Future<void> _extractAccentColor(String? imageUrl) async {
    if (imageUrl == null) return;
    try {
      var color = _accentCache[imageUrl];
      if (color == null) {
        // Quantize a 40x40 decode: palette_generator runs on the UI isolate
        // and scales with pixel count (a full-size artwork took tens of ms).
        final palette = await PaletteGenerator.fromImageProvider(
          ResizeImage(CachedNetworkImageProvider(imageUrl), width: 40, height: 40),
          maximumColorCount: 5,
        );
        color = palette.dominantColor?.color;
        if (color == null) return;
        if (_accentCache.length > 64) _accentCache.remove(_accentCache.keys.first);
        _accentCache[imageUrl] = color;
      }
      final accent = _ref.read(accentProvider.notifier);
      if (accent.state != color) accent.state = color;
      // The launch intro's Living color starts from it next time.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('player.lastAccent', color.toARGB32());
    } catch (e) {
      debugPrint('[PlayerNotifier] Failed to extract accent color: $e');
    }
  }

/// The playing deck, and still playing for the current generation (not a
  /// deck being replaced while the next track loads).
  bool _isLive(_Deck d) => identical(d, _cur) && d.gen == _playGeneration;

  Duration _lastSavedPosition = Duration.zero;

  void _safePlay(_Deck d) {
    unawaited(d.player.play().catchError((Object e) {
      debugPrint('[Player] deck ${d.id} play error: $e');
    }));
  }

  void _safePause(_Deck d) {
    unawaited(d.player.pause().catchError((Object e) {
      debugPrint('[Player] deck ${d.id} pause error: $e');
    }));
  }

  void _safeSeek(_Deck d, Duration pos) {
    unawaited(d.player.seek(pos).catchError((Object e) {
      debugPrint('[Player] deck ${d.id} seek error: $e');
    }));
  }

  void _safeSetVolume(_Deck d, double v) {
    unawaited(d.player.setVolume(v).catchError((Object e) {
      debugPrint('[Player] deck ${d.id} setVolume error: $e');
    }));
  }

  void _listen(_Deck d) {
    final p = d.player;
    var lastRaw = Duration.zero;
    _subscriptions.addAll([
      p
          .createPositionStream(
            minPeriod: const Duration(milliseconds: 50),
            maxPeriod: const Duration(milliseconds: 100),
          )
          .listen((position) {
        if (!mounted) return;
        final step = position - lastRaw;
        lastRaw = position;
        if (!_isLive(d)) return;
        // Audio is moving forward at normal speed, so nothing is loading.
        // A deck that was preloaded (already buffered) or already playing
        // does not always report a state change after a switch, which would
        // leave the spinner on while the song plays fine.
        if ((state.isLoading || state.isBuffering) &&
            p.playing &&
            !d.buffering &&
            step > Duration.zero &&
            step < const Duration(seconds: 1)) {
          state = state.copyWith(isLoading: false, isBuffering: false, isPlaying: true);
          _updateAudioHandler();
        }
        // Each state change notifies every player listener and re-runs
        // their selectors, so UI-facing position moves in 250 ms steps;
        // jumps (seek, new track) go through at once.
        final heard = state.currentTrack;
        if (heard != null && heard.id == d.trackId) {
          _ref.read(playHistoryProvider).tracker.onPosition(
                heard,
                position: position,
                duration: d.duration > Duration.zero ? d.duration : state.duration,
                playing: state.isPlaying,
              );
        }
        final delta = (position - state.position).inMilliseconds;
        if (delta < 0 || delta >= 250) {
          state = state.copyWith(position: position);
          _updateAudioHandler();
        }
        if ((position - _lastSavedPosition).inSeconds.abs() >= 15) {
          _lastSavedPosition = position;
          _saveSession();
        }
        _checkTransition(d, position);
      }, onError: (Object e) {
        debugPrint('[Player] position stream error: $e');
      }),
      p.durationStream.listen((duration) {
        if (!mounted || duration == null) return;
        d.duration = duration;
        if (!_isLive(d) || duration <= Duration.zero) return;
        state = state.copyWith(duration: duration);
        _updateAudioHandler();
      }, onError: (Object e) {
        debugPrint('[Player] duration stream error: $e');
      }),
      p.playingStream.listen((playing) {
        if (!mounted || !_isLive(d)) return;
        state = state.copyWith(isPlaying: playing, isLoading: false);
        _updateAudioHandler();
        if (!playing) _saveSession();
        _armIdle(playing);
      }, onError: (Object e) {
        debugPrint('[Player] playing stream error: $e');
      }),
      p.processingStateStream.listen((processing) {
        if (!mounted) return;
        if (processing == ja.ProcessingState.completed) {
          _onCompleted(d);
          return;
        }
        if (!_isLive(d)) return;
        final buffering = d.buffering;
        if (buffering == state.isBuffering) return;
        state = state.copyWith(isBuffering: buffering);
        _updateAudioHandler();
      }, onError: (Object e) {
        debugPrint('[Player] processing stream error: $e');
      }),
      p.androidAudioSessionIdStream.listen((session) {
        if (!mounted || onIPhone) return;
        d.session = session;
        _applyVolume(d);
      }, onError: (Object e) {
        debugPrint('[Player] session id stream error: $e');
      }),
      p.errorStream.listen((error) {
        if (!mounted || !_isLive(d)) return;
        final failed = d.stream;
        final track = state.currentTrack;
        if (failed != null &&
            track != null &&
            track.id == d.trackId &&
            !_failedSources.contains(failed.source)) {
          unawaited(_fallbackFromSource(d, track, failed));
          return;
        }
        state = state.copyWith(isLoading: false, error: 'Playback error: ${error.message ?? error.code}');
        _updateAudioHandler();
      }, onError: (Object e) {
        debugPrint('[Player] error stream error: $e');
      }),
    ]);
  }

  void _onCompleted(_Deck d) {
    if (!mounted || !_isLive(d)) return; // a deck that was faded out or replaced
    if (sleepAfterSong) {
      _sleepAtEnd(d);
      return;
    }
    if (state.repeatMode == RepeatMode.one) {
      _safeSeek(d, _trimmedStart(d));
      _safePlay(d);
      return;
    }
    unawaited(skipNext(auto: true));
  }

  Duration _trimmedStart(_Deck d) {
    final s = d.trimStart;
    return _pb.trimSilence && s != null && s > const Duration(milliseconds: 300)
        ? s
        : Duration.zero;
  }

  void _checkTransition(_Deck d, Duration position) {
    if (!state.isPlaying) return;
    final pb = _pb;
    if (pb.preloadNext && position > const Duration(seconds: 3)) {
      unawaited(_preloadNext());
    }
    final total = d.duration > Duration.zero ? d.duration : state.duration;
    if (total <= Duration.zero) return;
    final trimmed = pb.trimSilence && d.trimEnd != null && d.trimEnd! < total;
    final end = trimmed ? d.trimEnd! : total;
    final remaining = end - position;

    if (sleepAfterSong) {
      // Sleep timer set to the end of this song: no crossfade into the
      // next one; fade out over the last seconds instead.
      if (pb.sleepFade &&
          remaining <= _sleepSongFade &&
          _sleepFadeTimer == null &&
          _sleepGain >= 0.999) {
        sleepFade(remaining);
      }
      if (trimmed && remaining <= const Duration(milliseconds: 150)) _sleepAtEnd(d);
      return;
    }

    if (state.repeatMode == RepeatMode.one) {
      if (trimmed && remaining <= const Duration(milliseconds: 150)) {
        _safeSeek(d, _trimmedStart(d));
      }
      return;
    }
    final blend = _crossfadeFor(end);
    if (blend > Duration.zero) {
      if (remaining <= blend) unawaited(skipNext(auto: true, blend: remaining));
    } else if (trimmed && remaining <= const Duration(milliseconds: 150)) {
      unawaited(skipNext(auto: true));
    }
  }

  Duration _crossfadeFor(Duration trackLength) {
    final secs = _pb.crossfade;
    if (secs <= 0) return Duration.zero;
    final next = _nextIndex();
    if (next == null) return Duration.zero;
    final cur = state.currentTrack;
    final upcoming = state.queue[next];
    // Smart crossfade: consecutive tracks of one album often flow into each
    // other (live albums, DJ mixes); play those gapless.
    if (_pb.smartCrossfade &&
        cur?.albumId != null &&
        cur!.albumId == upcoming.albumId) {
      return Duration.zero;
    }
    final ms = math.min(secs * 1000, trackLength.inMilliseconds / 3).round();
    return Duration(milliseconds: ms);
  }

  int? _nextIndex() {
    final i = state.queueIndex + 1;
    if (i < state.queue.length) return i;
    if (state.repeatMode == RepeatMode.all && state.queue.isNotEmpty) return 0;
    return null;
  }

  bool _usbActive = false;
  bool _dolbySupportedOnDevice = false;

  bool get _usbBypassFxActive =>
      _usbActive && (_pb.usbBypassFx || _pb.usbBitPerfect);

  bool get _usbFixedVolActive =>
      _usbActive && (_pb.usbFixedVolume || _pb.usbBitPerfect);

  bool _dolbyBypassFor(_Deck d) {
    final isDolbyStream = d.stream?.isDolby == true;
    return _dolbySupportedOnDevice && (_pb.dolbyEnabled || isDolbyStream);
  }

  /// Pushes a deck's effective gain to the player. What moves (user volume,
  /// ducking, fades, the sleep fade) is the player's linear volume. What
  /// stays put for a track (normalization, effect headroom, audio boost) is
  /// the native effect chain's input gain when the chain runs, since the
  /// player's volume cannot go above 1; otherwise it joins the volume.
  void _applyVolume(_Deck d) {
    if (!mounted) return;
    final userVol = _usbFixedVolActive ? 1.0 : state.volume;
    final moving = (userVol * _duck * d.fade * _sleepGain).clamp(0.0, 1.0);
    if (_usbBypassFxActive || _dolbyBypassFor(d)) {
      _syncFx(d, 0, forceBypass: true);
      _safeSetVolume(d, moving.toDouble());
      return;
    }
    final fixedDb = _fixedGainDb(d);
    final v = _syncFx(d, fixedDb)
        ? moving
        : (moving * math.pow(10, fixedDb / 20)).clamp(0.0, 1.0);
    _safeSetVolume(d, v.toDouble());
  }

  double _fixedGainDb(_Deck d) {
    final boost = _pb.boostDb;
    return 20 * math.log(d.norm) / math.ln10 +
        FxCurve.headroomDb(_pb) +
        (boost > 0 ? boost : 0);
  }

  void _applyVolumes() {
    for (final d in _decks) {
      _applyVolume(d);
    }
  }

  /// Ramps a deck's fade amplitude to [to]. [shape] maps progress (0..1) to
  /// the blend between start and target; crossfades use equal-power curves
  /// so the overall loudness stays even.
  void _ramp(
    _Deck d,
    double to,
    Duration duration, {
    double Function(double t)? shape,
    VoidCallback? done,
  }) {
    d.fadeTimer?.cancel();
    d.fadeTimer = null;
    final from = d.fade;
    if (duration <= Duration.zero || (from - to).abs() < 0.001) {
      d.fade = to;
      _applyVolume(d);
      done?.call();
      return;
    }
    final sw = Stopwatch()..start();
    final f = shape ?? (t) => t;
    d.fadeTimer = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final t = (sw.elapsedMicroseconds / duration.inMicroseconds).clamp(0.0, 1.0);
      d.fade = from + (to - from) * f(t);
      _applyVolume(d);
      if (t >= 1) {
        timer.cancel();
        if (identical(d.fadeTimer, timer)) d.fadeTimer = null;
        done?.call();
      }
    });
  }

  static double _easeIn(double t) => math.sin(t * math.pi / 2);
  static double _easeOut(double t) => 1 - math.cos(t * math.pi / 2);

  /// Time from Android's mixer, where the player's volume applies, to the
  /// speaker. A fade must play out for this long before pausing, or its
  /// end is never heard.
  static const _outputLatency = Duration(milliseconds: 80);

  void _retire(_Deck d, {Duration fade = Duration.zero}) {
    d.ready = false;
    if (fade <= Duration.zero) {
      d.fadeTimer?.cancel();
      d.fadeTimer = null;
      d.fade = 0;
      _applyVolume(d);
      _safePause(d);
      return;
    }
    final epoch = d.epoch;
    _ramp(d, 0, fade, shape: _easeOut, done: () {
      Future.delayed(_outputLatency, () {
        // Not if the deck was loaded or started again meanwhile.
        if (mounted && d.epoch == epoch && !_isLive(d)) _safePause(d);
      });
    });
  }

  double _normGain(double? loudnessDb) {
    final mode = _pb.normalization;
    if (mode == Normalization.off || loudnessDb == null) return 1;
    final target = switch (mode) {
      Normalization.quiet => -6.0,
      Normalization.loud => 3.0,
      _ => 0.0,
    };
    final maxBoost = mode == Normalization.loud ? 6.0 : 3.0;
    final db = (target - loudnessDb).clamp(-15.0, maxBoost);
    return math.pow(10, db / 20).toDouble();
  }

  /// Set when the equalizer screen opens: the effect chain stays installed
  /// (even when flat) so edits apply at once, with no chain to create.
  bool _fxArmed = false;

  bool _chainOn(PlaybackSettings s) => s.hasEffects || _fxArmed;

  bool _fxSupported = true;

  List<double> _fxLeft = const [];
  List<double> _fxRight = const [];

  /// The same curve as filters, for the iOS chain (see [FxCurve.peaks]).
  List<double> _peaksLeft = const [];
  List<double> _peaksRight = const [];
  int _fxVersion = 0;

  void _buildCurve(PlaybackSettings s) {
    final left = FxCurve.left(s);
    final right = FxCurve.right(s);
    bool same(List<double> a, List<double> b) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if ((a[i] - b[i]).abs() > 0.005) return false;
      }
      return true;
    }

    if (same(left, _fxLeft) && same(right, _fxRight)) return;
    _fxLeft = left;
    _fxRight = right;
    _peaksLeft = FxCurve.peaks(s, left: true);
    _peaksRight = FxCurve.peaks(s, left: false);
    _fxVersion++;
  }

  bool _syncFx(_Deck d, double fixedDb, {bool forceBypass = false}) {
    final session = d.session;
    final want = !forceBypass &&
        _fxSupported &&
        session != null &&
        session > 0 &&
        (_chainOn(_pb) || fixedDb > 0.05);
    if (!want) {
      if (d.fxOn) {
        d.fxOn = false;
        d.fxSession = null;
        unawaited(onIPhone ? d.player.setFlipsideFx(enabled: false) : AudioFx.release(d.id));
      }
      return false;
    }
    if (d.fxOn &&
        d.fxSession == session &&
        d.fxVersion == _fxVersion &&
        (d.fxGainDb - fixedDb).abs() < 0.01) {
      return true;
    }
    d.fxOn = true;
    d.fxSession = session;
    d.fxVersion = _fxVersion;
    d.fxGainDb = fixedDb;
    if (onIPhone) {
      unawaited(d.player
          .setFlipsideFx(
            enabled: true,
            gainDb: fixedDb,
            left: _peaksLeft,
            right: _peaksRight,
          )
          .catchError((Object e) => debugPrint('[Player] effects failed: $e')));
      return true;
    }
    unawaited(AudioFx.apply(
      deck: d.id,
      session: session,
      left: _fxLeft,
      right: _fxRight,
      gainDb: fixedDb,
    ).then((ok) {
      if (ok || !mounted) return;
      // No effects on this device: the fixed gain goes back into the
      // volume (without the room above 1).
      _fxSupported = false;
      for (final deck in _decks) {
        deck.fxOn = false;
        deck.fxSession = null;
        _applyVolume(deck);
      }
    }));
    return true;
  }

  void armEffects() {
    if (_fxArmed) return;
    _fxArmed = true;
    _applyVolumes();
  }

  void onPlaybackSettings(PlaybackSettings? prev, PlaybackSettings next) {
    if (prev == null) return;
    // New band gains reach the effect chains through _applyVolume below.
    _buildCurve(next);
    if (prev.normalization != next.normalization) {
      for (final d in _decks) {
        d.norm = _normGain(d.stream?.loudnessDb);
      }
    }
    for (final d in _decks) {
      _applyVolume(d);
    }
    if (prev.notiLeft != next.notiLeft || prev.notiRight != next.notiRight) {
      _updateAudioHandler();
    }
    if (prev.usbBitPerfect != next.usbBitPerfect ||
        prev.usbSampleRateMode != next.usbSampleRateMode) {
      _syncUsbDac();
    }
    if (!prev.hideExplicit && next.hideExplicit) _dropExplicitUpcoming();
    if (!next.resumeSession) unawaited(_clearSession());
  }

  void onAudioOutput(AudioOutputState? prev, AudioOutputState next) {
    final usbNow = next.isUsbActive;
    final dolbyNow = next.dolby.supported;
    final usbChanged = usbNow != _usbActive;
    final dolbyChanged = dolbyNow != _dolbySupportedOnDevice;
    _usbActive = usbNow;
    _dolbySupportedOnDevice = dolbyNow;
    if (usbChanged || dolbyChanged) {
      _applyVolumes();
    }
    if (usbChanged) {
      _syncUsbDac();
    }
  }

  /// Puts the output back at the rate the settings ask for (none, usually).
  void syncSampleRate() => _syncUsbDac();

  void _syncUsbDac([StreamResult? stream]) {
    final active = stream ?? state.activeStream;
    unawaited(AudioOutputActions.configureUsbDac(
      enabled: _pb.usbBitPerfect,
      matchSampleRate: _pb.usbSampleRateMode == UsbSampleRateMode.matchTrack,
      targetSampleRate: active?.sampleRate,
      targetBitDepth: active?.bitDepth,
    ));
  }

  /// Incremented on every [playTrack]; a stream that resolves after the
  /// user already moved on to another track is discarded.
  int _playGeneration = 0;

  /// Sources that have already failed for the current [_playGeneration], so
  /// mid-playback fallbacks walk the priority list without looping back.
  final Set<String> _failedSources = {};

  String? _radioContinuation;
  String? _radioPlaylistId;
  bool _fetchingRadio = false;

  /// A restored session waits for play to load its track at this position.
  Duration? _restorePending;

  /// With a [queue] (album, playlist, shelf) the queue plays as given and a
  /// radio continues after it ends. Without one, a radio seeded from
  /// [track] becomes the queue, like YouTube Music. [auto] marks a track
  /// that follows the previous one on its own, mixed in over [blend].
  Future<void> playTrack(
    FlipTrack requested, {
    List<FlipTrack>? queue,
    int? queueIndex,
    Duration? startAt,
    bool auto = false,
    Duration blend = Duration.zero,
  }) async {
    var track = requested;
    final gen = ++_playGeneration;
    _failedSources.clear();
    _restorePending = null;
    // Skipped while an end-of-song sleep fade was running: the next song
    // starts at full volume (it is the one the timer now waits for).
    if (!auto && sleepAfterSong && _sleepGain < 0.999) cancelSleepFade();
    if (state.currentTrack != null) {
      unawaited(PlaybackReporter.instance.finish(state.position));
    }
    final startsRadio = queue == null && !_isInCurrentQueue(track, queueIndex);
    final newQueue = queue != null && !identical(queue, state.queue);
    if (startsRadio || newQueue) {
      _radioContinuation = null;
      _radioPlaylistId = null;
      _unshuffled = null;
    }
    var q = startsRadio ? [track] : (queue ?? state.queue);
    var index = startsRadio ? 0 : (queueIndex ?? state.queueIndex);
    if (newQueue && _pb.hideExplicit) {
      q = q.where((t) => !t.isExplicit || t.id == track.id).toList();
      index = math.max(0, q.indexWhere((t) => t.id == track.id));
    }

    state = state.copyWith(
      currentTrack: track,
      queue: q,
      queueIndex: index,
      isLoading: true,
      position: startAt ?? Duration.zero,
      duration: track.duration ?? Duration.zero,
      suggested: startsRadio || newQueue ? const {} : null,
      error: null,
      clearStream: true,
    );
    _updateAudioHandler();

    final outgoing = _cur;
    final incoming = _other;
    final fades = _pb.fades;
    if (!auto) {
      _retire(outgoing, fade: fades ? const Duration(milliseconds: 280) : Duration.zero);
    } else if (blend <= Duration.zero) {
      _retire(outgoing);
    }
    if ((incoming.trackId != track.id || !incoming.ready) && incoming.fadeTimer != null) {
      incoming.fadeTimer!.cancel();
      incoming.fadeTimer = null;
      _safePause(incoming);
    }

    // Spotify tracks play as their YouTube Music match (Spotify audio is
    // DRM protected). The match replaces the entry in the queue, so radio,
    // likes, lyrics and history all work on a YouTube id.
    if (track.isSpotify) {
      final match = await SpotifyMatcher.instance.resolve(track);
      if (!mounted || gen != _playGeneration) return;
      if (match == null) {
        state = state.copyWith(isLoading: false, error: 'Not found on YouTube Music');
        // Move on instead of stopping a whole Spotify playlist, but stop
        // once every entry has failed (repeat-all would loop forever).
        _unmatchedStreak++;
        if (_unmatchedStreak < state.queue.length) {
          unawaited(Future.delayed(const Duration(seconds: 1), () {
            if (mounted && gen == _playGeneration && _nextIndex() != null) unawaited(skipNext());
          }));
        }
        return;
      }
      _unmatchedStreak = 0;
      final original = track;
      track = match;
      state = state.copyWith(currentTrack: track, queue: _replaceInQueue(original, track));
      _updateAudioHandler();
    }

    // Music videos play as their song version, like YouTube Music in audio
    // mode: album artwork, studio audio, and a radio of songs (a radio
    // seeded from a video is almost all videos).
    if (YouTubeMusicService.isVideoTrack(track)) {
      final requestedVideo = track;
      final song = await _songVersion(track);
      if (!mounted || gen != _playGeneration) return;
      if (song != null) {
        track = song;
        state = state.copyWith(currentTrack: track, queue: _replaceInQueue(requestedVideo, track));
        _updateAudioHandler();
      }
    }

    _extractAccentColor(track.largeThumbnail ?? track.thumbnailUrl);
    if (startsRadio) unawaited(_startRadio(track));

    try {
      final preloaded = incoming.ready && incoming.trackId == track.id && incoming.stream != null;
      if (!preloaded) {
        // Debounce bursts of skips: only the track the user lands on is
        // resolved and handed to the player.
        if (!auto) await Future.delayed(const Duration(milliseconds: 200));
        if (!mounted || gen != _playGeneration) return;
        final stream = await _extract(track);
        if (!mounted || gen != _playGeneration) return; // user skipped meanwhile
        if (stream == null) {
          state = state.copyWith(isLoading: false, error: 'Could not load this track');
          return;
        }
        if (!await _load(incoming, track, stream, gen)) return;
        unawaited(_analyze(incoming, track, incoming.stream ?? stream, late: true));
      }
      if (!mounted || gen != _playGeneration) return;
      await _start(
        incoming,
        outgoing: auto && blend > Duration.zero ? outgoing : null,
        blend: blend,
        fadeIn: auto
            ? blend
            : (fades ? const Duration(milliseconds: 240) : Duration.zero),
        startAt: startAt,
      );
    } catch (e) {
      if (!mounted || gen != _playGeneration) return;
      state = state.copyWith(isLoading: false, error: 'Playback error: $e');
    }

    if (!mounted) return;
    _prefetchRadioIfNeeded();
    _saveSession();
  }

  Future<void> _start(
    _Deck d, {
    _Deck? outgoing,
    Duration blend = Duration.zero,
    Duration fadeIn = Duration.zero,
    Duration? startAt,
  }) async {
    if (!mounted) return;
    final gen = _playGeneration;
    _active = d.id;
    d.gen = gen;
    d.epoch++;
    d.fadedOut = false;
    unawaited(_activateSession());
    // The buffering flag belongs to the deck that is now live, not to the
    // one it replaces.
    final buffering = d.buffering;
    if (d.duration > Duration.zero) {
      state = state.copyWith(
        duration: d.duration,
        isLoading: true,
        isBuffering: buffering,
        activeStream: d.stream,
      );
    } else {
      state = state.copyWith(
        isBuffering: buffering,
        activeStream: d.stream,
      );
    }
    d.fadeTimer?.cancel();
    d.fadeTimer = null;
    d.fade = fadeIn > Duration.zero ? 0 : 1;
    _applyVolume(d);
    final at = startAt ?? _trimmedStart(d);
    if (at > Duration.zero) {
      try {
        await d.player.seek(at);
      } catch (e) {
        debugPrint('[Player] seek on start failed: $e');
      }
    }
    if (!mounted || gen != _playGeneration) return;
    // just_audio's play() completes only when playback stops.
    _safePlay(d);
    if (fadeIn > Duration.zero) _ramp(d, 1, fadeIn, shape: _easeIn);
    if (outgoing != null) _retire(outgoing, fade: blend);

    final started = state.currentTrack;
    if (started != null) unawaited(_ref.read(recentSongsProvider.notifier).add(started));

    final stream = d.stream;
    if (_pb.usbBitPerfect && _usbActive) _syncUsbDac(stream);
    if (stream != null && (!stream.isLocalFile || stream.isCached)) {
      unawaited(PlaybackReporter.instance.start(d.trackId!, playlistId: _radioPlaylistId));
    }
    if (stream != null && !stream.isLocalFile) _cache(d.trackId!, stream);
  }

  Future<bool> _load(
    _Deck d,
    FlipTrack track,
    StreamResult stream,
    int? gen, {
    Set<String> skipSources = const {},
    bool allowFallback = true,
    bool isPreload = false,
  }) async {
    d.epoch++;
    d.fadedOut = false;
    d.ready = false;
    d.trackId = track.id;
    d.stream = stream;
    d.trimStart = null;
    d.trimEnd = null;
    d.duration = Duration.zero;
    d.norm = _normGain(stream.loudnessDb);
    _applyVolume(d);

    Future<bool> tryNextSource() async {
      if (!mounted || (gen != null && gen != _playGeneration)) return false;
      if (stream.source == 'jiosaavn') {
        JioSaavnService.instance.markFailed(stream.url);
      } else if (stream.isAddon) {
        AudioAddonService.instance.markFailed(stream.url);
      }
      final nextSkip = {...skipSources, stream.source};
      if (!isPreload && gen == _playGeneration) _failedSources.add(stream.source);
      final fallback = await _extract(track, skipSources: nextSkip);
      if (!mounted || (gen != null && gen != _playGeneration)) return false;
      if (fallback == null) {
        if (!isPreload && gen == _playGeneration) {
          state = state.copyWith(isLoading: false, error: 'Could not load this track');
          _updateAudioHandler();
        }
        return false;
      }
      return _load(
        d,
        track,
        fallback,
        gen,
        skipSources: nextSkip,
        allowFallback: allowFallback,
        isPreload: isPreload,
      );
    }

    // Attach the extraction headers (User-Agent / Referer / Cookie).
    // googlevideo.com answers 403 when the media request headers do not
    // match the identity that was used to mint the stream URL.
    final url = stream.url;
    final uri = url.startsWith('file://') ? Uri.file(url.substring(7)) : Uri.tryParse(url);
    if (uri == null) {
      return allowFallback ? tryNextSource() : false;
    }
    final source = ja.AudioSource.uri(
      uri,
      headers: stream.isLocalFile || stream.headers.isEmpty ? null : stream.headers,
    );
    try {
      final ok = await _openSerial(d, source, gen, known: stream.duration ?? track.duration);
      if (ok && d.trackId == track.id) d.ready = true;
      return ok && d.ready;
    } on ja.PlayerException catch (e) {
      debugPrint('[Player] source ${stream.source} failed to open: $e');
      if (!mounted || (gen != null && gen != _playGeneration)) return false;
      if (allowFallback) return tryNextSource();
      rethrow;
    }
  }

  /// [known] is the length the song should have. AVPlayer reads some of
  /// YouTube's fragmented AAC files as twice as long, with silence after the
  /// song; those are cut to their real length.
  Future<bool> _openSerial(
    _Deck d,
    ja.UriAudioSource source,
    int? gen, {
    Duration? known,
  }) async {
    final previous = d.openChain;
    final done = Completer<void>();
    d.openChain = done.future;
    try {
      await previous;
      if ((gen != null && gen != _playGeneration) || !mounted) return false;
      final length = await d.player.setAudioSource(source);
      if (onIPhone && isDoubled(length, known) && (gen == null || gen == _playGeneration)) {
        await d.player.setAudioSource(ja.ClippingAudioSource(child: source, end: length! ~/ 2));
      }
      return gen == null || gen == _playGeneration;
    } on ja.PlayerInterruptedException {
      return false;
    } finally {
      done.complete();
    }
  }

  /// Whether a player's [length] is about twice the [known] one.
  @visibleForTesting
  static bool isDoubled(Duration? length, Duration? known) {
    if (length == null || known == null || known < const Duration(seconds: 10)) return false;
    final ratio = length.inMilliseconds / known.inMilliseconds;
    return ratio > 1.9 && ratio < 2.1;
  }

  /// Finds where sound starts and ends in [track]. With [late], the track is
  /// already playing: skip its leading silence if playback has not got past it
  /// yet.
  Future<void> _analyze(_Deck d, FlipTrack track, StreamResult stream, {bool late = false}) async {
    if (!_pb.trimSilence) return;
    final duration = stream.duration ?? track.duration;
    if (duration == null || duration < const Duration(seconds: 20)) return;
    var url = stream.url;
    if (onIPhone && !stream.isLocalFile) {
      // iOS only decodes files ahead of playback. The song is going into the
      // cache anyway; without the cache its silence stays.
      if (!_mayCache) return;
      final cached = await MusicCache.instance
          .storeAndWait(track.id, stream, limitMb: _ref.read(settingsProvider).maxCacheSizeMb);
      if (cached == null || !mounted || d.trackId != track.id) return;
      url = cached;
    }
    final bounds = await AudioNative.analyzeSilence(
      url,
      duration: duration,
      headers: stream.headers,
    );
    if (bounds == null || d.trackId != track.id) return;
    d.trimStart = bounds.start - const Duration(milliseconds: 150);
    d.trimEnd = bounds.end + const Duration(milliseconds: 250);
    if (late && _isLive(d)) {
      final start = _trimmedStart(d);
      if (start > Duration.zero &&
          state.position < start - const Duration(milliseconds: 200)) {
        _safeSeek(d, start);
      }
    }
  }

  String? _preloading;

  Future<void> _preloadNext() async {
    final next = _nextIndex();
    if (next == null) return;
    var track = state.queue[next];
    final d = _other;
    if (_preloading != null || d.fadeTimer != null) return;
    if (d.trackId == track.id && d.ready) return;
    final gen = _playGeneration;
    _preloading = track.id;
    try {
      if (track.isSpotify) {
        final match = await SpotifyMatcher.instance.resolve(track);
        if (match == null || gen != _playGeneration) return;
        final original = track;
        track = match;
        state = state.copyWith(queue: _replaceInQueue(original, match));
      }
      if (YouTubeMusicService.isVideoTrack(track)) {
        final song = await _songVersion(track);
        if (gen != _playGeneration) return;
        if (song != null) {
          final original = track;
          track = song;
          state = state.copyWith(queue: _replaceInQueue(original, song));
        }
      }
      final stream = await _extract(track);
      if (stream == null || gen != _playGeneration || !identical(d, _other)) return;
      d.fade = 0;
      _applyVolume(d);
      if (!await _load(d, track, stream, gen, isPreload: true)) return;
      final look = _ref.read(appearanceProvider);
      if (look.animatedArtwork && (_metered != true || look.animatedArtworkOnMobile)) {
        unawaited(AnimatedArtworkService.instance.prefetch(
          track,
          tall: look.playerStyle == PlayerStyle.immersive ||
              (look.playerStyle == PlayerStyle.custom &&
                  look.customPlayer.artworkStyle == CustomArtworkStyle.fullBleed),
          lite: _metered == true,
          sources: look.motionSources,
          artistFallback: look.artistMotionFallback,
        ));
      }
      await _analyze(d, track, stream);
    } catch (e) {
      debugPrint('[Player] preload failed: $e');
    } finally {
      _preloading = null;
    }
  }

  Future<FlipTrack?> _songVersion(FlipTrack track) async {
    final song = await YouTubeMusicService.instance
        .findSongVersion(track)
        .timeout(const Duration(seconds: 6), onTimeout: () => null);
    return song?.copyWith(
      albumName: song.albumName ?? track.albumName,
      albumId: song.albumId ?? track.albumId,
    );
  }

  List<FlipTrack> _replaceInQueue(FlipTrack from, FlipTrack to) {
    final q = List<FlipTrack>.from(state.queue);
    final i = q.indexWhere((t) => t.id == from.id);
    if (i >= 0) q[i] = to;
    return q;
  }

  bool get _mayCache => _pb.cacheMusic && (_metered != true || _pb.cacheOnMobile);

  void _cache(String id, StreamResult stream) {
    if (!_mayCache) return;
    MusicCache.instance.store(id, stream, limitMb: _ref.read(settingsProvider).maxCacheSizeMb);
  }

  bool? _metered;
  DateTime? _meteredAt;

  Future<AudioQuality> _quality() async {
    final now = DateTime.now();
    if (_meteredAt == null || now.difference(_meteredAt!) > const Duration(seconds: 30)) {
      _metered = await AudioNative.isMetered();
      _meteredAt = now;
    }
    return _metered == true ? _pb.mobileQuality : _ref.read(settingsProvider).audioQuality;
  }

  Future<StreamResult?> _extract(
    FlipTrack track, {
    bool allowJioSaavn = true,
    Set<String> skipSources = const {},
  }) async {
    final pb = _pb;
    return StreamService.instance.extractStream(
      track.id,
      quality: await _quality(),
      title: track.title,
      artist: track.artistName,
      artists: track.artists.map((a) => a.name).toList(),
      duration: track.duration,
      explicit: !pb.hideExplicit,
      jiosaavnEnabled: allowJioSaavn && pb.jiosaavnEnabled,
      audioAddons: pb.audioAddons,
      sourceOrder: pb.normalizedSourceOrder,
      skipSources: skipSources,
    );
  }

  /// Resolves every configured source that has the currently playing track
  /// for the session-only source switcher inside the audio pipeline sheet.
  Future<List<StreamResult>> findCurrentTrackSources() async {
    final track = state.currentTrack;
    if (track == null) return const [];
    final pb = _pb;
    final q = await _quality();
    final ytQuality = (q == AudioQuality.lossless || q == AudioQuality.max)
        ? AudioQuality.best
        : q;
    return StreamService.instance.findAvailableSources(
      track.id,
      youtubeQuality: ytQuality,
      title: track.title,
      artist: track.artistName,
      artists: track.artists.map((a) => a.name).toList(),
      duration: track.duration,
      explicit: !pb.hideExplicit,
      audioAddons: pb.audioAddons,
      sourceOrder: pb.normalizedSourceOrder,
    );
  }

  /// Switches the currently playing track to [chosen] at the current position
  /// without modifying any default quality or source priority settings.
  Future<bool> switchSessionSource(StreamResult chosen) async {
    final track = state.currentTrack;
    if (track == null || !mounted) return false;
    final gen = ++_playGeneration;
    _failedSources.clear();
    final resumeAt = state.position;
    final wasPlaying = state.isPlaying;
    final outgoing = _cur;
    final incoming = _other;

    state = state.copyWith(isLoading: true, error: null);
    try {
      if (!await _load(incoming, track, chosen, gen, allowFallback: false)) {
        if (mounted && gen == _playGeneration) {
          state = state.copyWith(isLoading: false);
        }
        return false;
      }
      if (!mounted || gen != _playGeneration) return false;

      if (wasPlaying) {
        await _start(
          incoming,
          outgoing: outgoing,
          blend: const Duration(milliseconds: 220),
          fadeIn: const Duration(milliseconds: 220),
          startAt: resumeAt,
        );
      } else {
        _active = incoming.id;
        incoming.gen = gen;
        incoming.epoch++;
        incoming.fade = 1;
        _applyVolume(incoming);
        if (resumeAt > Duration.zero) {
          try {
            await incoming.player.seek(resumeAt);
          } catch (_) {}
        }
        _retire(outgoing);
        if (!mounted || gen != _playGeneration) return false;
        state = state.copyWith(
          isLoading: false,
          isBuffering: false,
          activeStream: chosen,
          duration: incoming.duration > Duration.zero ? incoming.duration : state.duration,
        );
        _updateAudioHandler();
        if (_pb.usbBitPerfect && _usbActive) _syncUsbDac(chosen);
      }
      return true;
    } catch (e) {
      debugPrint('[Player] session source switch failed: $e');
      if (mounted && gen == _playGeneration) {
        state = state.copyWith(isLoading: false);
      }
      return false;
    }
  }

  Future<void> _fallbackFromSource(
    _Deck d,
    FlipTrack track,
    StreamResult failed,
  ) async {
    if (failed.source == 'jiosaavn') {
      JioSaavnService.instance.markFailed(failed.url);
    } else if (failed.isAddon) {
      AudioAddonService.instance.markFailed(failed.url);
    }
    final gen = d.gen;
    if (gen != _playGeneration || !mounted) return;
    _failedSources.add(failed.source);
    final resumeAt = state.position;
    state = state.copyWith(isLoading: true, error: null);
    try {
      final skip = Set<String>.from(_failedSources);
      final fallback = await _extract(track, skipSources: skip);
      if (gen != _playGeneration || !mounted) return;
      if (fallback == null) {
        state = state.copyWith(isLoading: false, error: 'Could not load this track');
        _updateAudioHandler();
        return;
      }
      if (!await _load(d, track, fallback, gen, skipSources: skip)) return;
      await _start(d, startAt: resumeAt);
    } catch (e) {
      if (gen != _playGeneration || !mounted) return;
      state = state.copyWith(isLoading: false, error: 'Playback error: $e');
      _updateAudioHandler();
    }
  }

  bool _isInCurrentQueue(FlipTrack track, int? index) =>
      index != null &&
      index >= 0 &&
      index < state.queue.length &&
      state.queue[index].id == track.id;

  List<FlipTrack> _clean(Iterable<FlipTrack> tracks) => _pb.hideExplicit
      ? tracks.where((t) => !t.isExplicit).toList()
      : tracks.toList();

  Future<void> _startRadio(FlipTrack seed) async {
    try {
      final page = await YouTubeMusicService.instance.getRadio(seed.id);
      if (state.currentTrack?.id != seed.id || state.queue.length > 1) return;
      final audioOnly =
          page.tracks.where((t) => !YouTubeMusicService.isVideoTrack(t)).toList();
      final source = audioOnly.isNotEmpty ? audioOnly : page.tracks;
      final rest = _clean(source.where((t) => t.id != seed.id));
      _radioContinuation = page.continuation;
      _radioPlaylistId = page.playlistId;
      state = state.copyWith(queue: [state.currentTrack!, ...rest]);
      _updateAudioHandler();
      debugPrint('[Player] radio started: ${rest.length} tracks');
    } catch (e) {
      debugPrint('[Player] radio failed: $e');
    }
  }

  /// Turn what comes after the playing song into a radio seeded from it,
  /// without interrupting playback. Songs already played stay in the
  /// queue's history. False when the radio could not be loaded.
  Future<bool> startRadioFromCurrent() async {
    final seed = state.currentTrack;
    if (seed == null) return false;
    try {
      final page = await YouTubeMusicService.instance.getRadio(seed.id);
      if (!mounted || state.currentTrack?.id != seed.id) return false;
      final audioOnly =
          page.tracks.where((t) => !YouTubeMusicService.isVideoTrack(t)).toList();
      final source = audioOnly.isNotEmpty ? audioOnly : page.tracks;
      final rest = _clean(source.where((t) => t.id != seed.id));
      if (rest.isEmpty) return false;
      _radioContinuation = page.continuation;
      _radioPlaylistId = page.playlistId;
      final played = state.queue.sublist(0, (state.queueIndex + 1).clamp(0, state.queue.length));
      state = state.copyWith(queue: [...played, ...rest], suggested: const {});
      _updateAudioHandler();
      _saveSession();
      return true;
    } catch (e) {
      debugPrint('[Player] radio from current failed: $e');
      return false;
    }
  }

  void _prefetchRadioIfNeeded() {
    if (state.queue.length - state.queueIndex > 3) return;
    unawaited(_extendQueue());
  }

  /// Spotify tracks in a row that had no YouTube Music match.
  int _unmatchedStreak = 0;

  Future<String?> _youtubeSeed(FlipTrack t) async =>
      t.isSpotify ? (await SpotifyMatcher.instance.resolve(t))?.id : t.id;

  Future<bool> _extendQueue() async {
    if (_fetchingRadio || state.queue.isEmpty) return false;
    _fetchingRadio = true;
    try {
      final FlipQueuePage page;
      final token = _radioContinuation;
      if (token != null) {
        page = await YouTubeMusicService.instance
            .getRadioContinuation(token, playlistId: _radioPlaylistId);
      } else {
        final seed = await _youtubeSeed(state.queue.last);
        if (seed == null) return false;
        page = await YouTubeMusicService.instance.getRadio(seed);
      }
      final existing = state.queue.map((t) => t.id).toSet();
      final audioOnly =
          page.tracks.where((t) => !YouTubeMusicService.isVideoTrack(t)).toList();
      final source = audioOnly.isNotEmpty ? audioOnly : page.tracks;
      final fresh = _clean(source.where((t) => existing.add(t.id)));
      _radioContinuation = page.continuation;
      _radioPlaylistId = page.playlistId ?? _radioPlaylistId;
      if (fresh.isEmpty) return false;
      state = state.copyWith(queue: [...state.queue, ...fresh]);
      _updateAudioHandler();
      debugPrint('[Player] queue extended by ${fresh.length}');
      return true;
    } catch (e) {
      debugPrint('[Player] queue extension failed: $e');
      return false;
    } finally {
      _fetchingRadio = false;
    }
  }

  void _dropExplicitUpcoming() {
    final q = state.queue;
    final keep = <FlipTrack>[
      ...q.take(state.queueIndex + 1),
      ...q.skip(state.queueIndex + 1).where((t) => !t.isExplicit),
    ];
    if (keep.length != q.length) state = state.copyWith(queue: keep);
  }

bool _pausedByUnplug = false;

  /// Paused because another app took audio focus for a while (a call, a
  /// voice note); resumed when it gives focus back.
  bool _pausedByFocus = false;

  double _duck = 1;

  Future<void> togglePlayPause() => state.isPlaying ? pause() : resume();

  /// Bumped by every pause and resume, so a fade-out's delayed pause is
  /// dropped when the user resumes before it lands.
  int _pauseToken = 0;

  Future<void> pause({bool fade = true}) async {
    final token = ++_pauseToken;
    final d = _cur;
    final tail = _other;
    if (tail.fadeTimer != null) {
      tail.fadeTimer!.cancel();
      tail.fadeTimer = null;
      tail.ready = false;
      _safePause(tail);
    }
    if (fade && _pb.fades && state.isPlaying) {
      // Show "paused" at once. The volume ramps down, then the player keeps
      // playing (silently) until the end of the fade has left the output;
      // pausing earlier would cut the fade off before it is heard.
      state = state.copyWith(isPlaying: false);
      _updateAudioHandler();
      _ramp(d, 0, const Duration(milliseconds: 300), shape: _easeOut, done: () {
        Future.delayed(_outputLatency, () {
          if (!mounted || token != _pauseToken || state.isPlaying || !identical(d, _cur)) return;
          d.fadedOut = true;
          _safePause(d);
        });
      });
    } else {
      d.fadeTimer?.cancel();
      d.fadeTimer = null;
      d.fadedOut = false;
      try {
        await d.player.pause();
      } catch (e) {
        debugPrint('[Player] pause failed: $e');
      }
    }
  }

  Future<void> resume() async {
    ++_pauseToken;
    _pausedByUnplug = false;
    _pausedByFocus = false;
    _pausedByMute = false;
    final pending = _restorePending;
    final track = state.currentTrack;
    if (pending != null && track != null) {
      await playTrack(track,
          queue: state.queue,
          queueIndex: state.queueIndex,
          startAt: pending > Duration.zero ? pending : null);
      return;
    }
    unawaited(_activateSession());
    final d = _cur;
    final stillPlaying = d.fadeTimer != null || (d.fade < 1 && !d.fadedOut && d.player.playing);
    d.fadeTimer?.cancel();
    d.fadeTimer = null;
    if (_pb.fades) {
      state = state.copyWith(isPlaying: true);
      _updateAudioHandler();
      if (!stillPlaying) {
        d.fade = 0;
        _applyVolume(d);
        d.fadedOut = false;
      }
      _safePlay(d);
      _ramp(d, 1, const Duration(milliseconds: 320), shape: _easeIn);
    } else {
      d.fade = 1;
      d.fadedOut = false;
      _applyVolume(d);
      _safePlay(d);
    }
  }

  Future<void> seekTo(Duration position) async {
    if (_restorePending != null) {
      _restorePending = position;
      state = state.copyWith(position: position);
      return;
    }
    try {
      await _cur.player.seek(position);
    } catch (e) {
      debugPrint('[Player] seekTo failed: $e');
    }
  }

  Future<void> seekStep(bool forward) {
    final s = _pb.seekStep;
    return seekRelative(Duration(seconds: forward ? s : -s));
  }

  Future<void> seekRelative(Duration offset) async {
    var target = state.position + offset;
    if (target < Duration.zero) target = Duration.zero;
    if (state.duration > Duration.zero && target > state.duration) target = state.duration;
    await seekTo(target);
  }

  Future<void> skipNext({bool auto = false, Duration blend = Duration.zero}) async {
    if (state.queue.isEmpty) return;
    var nextIndex = state.queueIndex + 1;
    if (nextIndex >= state.queue.length) {
      if (state.repeatMode == RepeatMode.all) {
        nextIndex = 0;
      } else if (!await _extendQueue() || nextIndex >= state.queue.length) {
        return;
      }
    }
    await playTrack(
      state.queue[nextIndex],
      queue: state.queue,
      queueIndex: nextIndex,
      auto: auto,
      blend: blend,
    );
  }

  Future<void> skipPrevious() async {
    if (state.position.inSeconds > 3) {
      await seekTo(Duration.zero);
      return;
    }
    if (state.queue.isEmpty) return;
    var prevIndex = state.queueIndex - 1;
    if (prevIndex < 0) {
      if (state.repeatMode == RepeatMode.all) {
        prevIndex = state.queue.length - 1;
      } else {
        await seekTo(Duration.zero);
        return;
      }
    }
    await playTrack(state.queue[prevIndex], queue: state.queue, queueIndex: prevIndex);
  }

  Future<void> skipToQueueItem(int index) async {
    if (index >= 0 && index < state.queue.length) {
      await playTrack(state.queue[index], queue: state.queue, queueIndex: index);
    }
  }

  Future<void> loadQueue(List<FlipTrack> newQueue, int startIndex) async {
    if (newQueue.isEmpty) return;
    final index = startIndex.clamp(0, newQueue.length - 1);
    await playTrack(newQueue[index], queue: newQueue, queueIndex: index);
  }

  Future<void> setVolume(double volume) async {
    state = state.copyWith(volume: volume.clamp(0.0, 1.0));
    _applyVolume(_cur);
  }

bool sleepAfterSong = false;

  VoidCallback? onSleptAfterSong;

  double _sleepGain = 1;
  Timer? _sleepFadeTimer;

  static const _sleepSongFade = Duration(seconds: 8);

  /// Fades the music out over [over] (the sleep timer is about to stop it).
  /// Even in decibels, so it sounds like a steady dimming rather than a
  /// sudden drop at the end.
  void sleepFade(Duration over) {
    _sleepFadeTimer?.cancel();
    final from = _sleepGain;
    final ms = math.max(1, over.inMilliseconds);
    final sw = Stopwatch()..start();
    _sleepFadeTimer = Timer.periodic(const Duration(milliseconds: 50), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final p = (sw.elapsedMilliseconds / ms).clamp(0.0, 1.0);
      _sleepGain = p >= 1 ? 0 : from * math.pow(10, -3 * p).toDouble();
      _applyVolumes();
      if (p >= 1) t.cancel();
    });
  }

  void cancelSleepFade() {
    _sleepFadeTimer?.cancel();
    _sleepFadeTimer = null;
    if (_sleepGain >= 0.999) return;
    final from = _sleepGain;
    final sw = Stopwatch()..start();
    _sleepFadeTimer = Timer.periodic(const Duration(milliseconds: 16), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final p = (sw.elapsedMilliseconds / 700).clamp(0.0, 1.0);
      _sleepGain = from + (1 - from) * _easeIn(p);
      _applyVolumes();
      if (p >= 1) {
        t.cancel();
        if (identical(_sleepFadeTimer, t)) _sleepFadeTimer = null;
        _sleepGain = 1;
      }
    });
  }

  Future<void> sleepNow() async {
    _sleepFadeTimer?.cancel();
    _sleepFadeTimer = null;
    sleepAfterSong = false;
    // Already faded out: a pause fade would be inaudible anyway.
    if (state.isPlaying) await pause(fade: _sleepGain >= 0.999);
    _sleepGain = 1;
    _applyVolumes();
  }

  void _sleepAtEnd(_Deck d) {
    if (!sleepAfterSong) return;
    sleepAfterSong = false;
    _sleepFadeTimer?.cancel();
    _sleepFadeTimer = null;
    _playGeneration++;
    _safePause(d);
    _sleepGain = 1;
    final idx = _nextIndex() ?? state.queueIndex;
    final track = state.queue.isEmpty ? state.currentTrack : state.queue[idx];
    if (track != null) {
      state = state.copyWith(
        currentTrack: track,
        queueIndex: state.queue.isEmpty ? state.queueIndex : idx,
        position: Duration.zero,
        duration: track.duration ?? Duration.zero,
        isPlaying: false,
        isLoading: false,
        isBuffering: false,
      );
      _restorePending = Duration.zero;
    }
    _updateAudioHandler();
    _saveSession();
    onSleptAfterSong?.call();
  }

  bool _pausedByMute = false;
  int? _musicVolume;

  void _onMusicVolume(int v) {
    final was = _musicVolume;
    _musicVolume = v;
    if (!_pb.pauseOnMute || was == null) return;
    if (v == 0 && was > 0 && state.isPlaying) {
      unawaited(pause(fade: false));
      _pausedByMute = true;
    } else if (v > 0 && _pausedByMute && !state.isPlaying) {
      unawaited(resume());
    }
  }

  /// The app was swiped away from the recent apps. Music that is playing
  /// keeps going unless *Stop when swiped away* is on; otherwise the player
  /// stops and the app shuts down completely, so nothing is left running in
  /// the background. The queue is saved first, so it comes back next launch.
  Future<void> _onTaskRemoved() async {
    if (state.isPlaying && !_pb.stopOnSwipe) return;
    _saveTimer?.cancel();
    await _writeSession();
    await _halt();
    await _exitApp();
  }

  /// The notification's close button. With no screen left (the app was
  /// swiped away earlier), the app shuts down as well.
  Future<void> _closeFromNotification() async {
    await stop();
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.detached) {
      await _exitApp();
    }
  }

  /// Ends the process once the media service has let go, so no engine,
  /// timer or player stays alive in the background.
  Future<void> _exitApp() async {
    if (onIPhone) return;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    exit(0);
  }

  /// How long a paused player keeps its notification while the app is in
  /// the background. The media service holds the phone awake while it is
  /// up, so a long pause lets it go.
  static const _idleRelease = Duration(minutes: 10);
  Timer? _idleTimer;

  void _armIdle(bool playing) {
    _idleTimer?.cancel();
    // iOS suspends a paused app by itself; ending it would look like a crash
    // when it is opened again.
    if (onIPhone) return;
    _idleTimer = playing ? null : Timer(_idleRelease, () => unawaited(_releaseIdle()));
  }

  /// A long pause in the background: the queue is saved (it comes back on
  /// the next launch) and the app shuts down, which ends the media service
  /// and the wake lock it holds while paused.
  Future<void> _releaseIdle() async {
    if (!mounted || state.isPlaying || state.currentTrack == null) return;
    final life = WidgetsBinding.instance.lifecycleState;
    if (life == AppLifecycleState.resumed) {
      _armIdle(false);
      return;
    }
    _saveTimer?.cancel();
    await _writeSession();
    await _halt();
    await _exitApp();
  }

  Future<void> _halt() async {
    _ref.read(playHistoryProvider).tracker.commit();
    await _ref.read(playHistoryProvider).flush();
    _playGeneration++;
    _restorePending = null;
    if (state.currentTrack != null) {
      unawaited(PlaybackReporter.instance.finish(state.position));
    }
    for (final d in _decks) {
      d.fadeTimer?.cancel();
      d.fadeTimer = null;
      d.ready = false;
      d.trackId = null;
      await d.player.stop();
    }
    state = const PlayerState();
    _updateAudioHandler();
    unawaited(_session?.setActive(false));
  }

  Future<void> stop() async {
    _saveTimer?.cancel();
    unawaited(_clearSession());
    await _halt();
    _idleTimer?.cancel();
  }

List<FlipTrack>? _unshuffled;
  ShuffleMode _lastShuffle = ShuffleMode.on;
  int _smartToken = 0;

  void toggleShuffle() {
    setShuffle(switch (state.shuffleMode) {
      ShuffleMode.off => ShuffleMode.on,
      ShuffleMode.on => ShuffleMode.smart,
      ShuffleMode.smart => ShuffleMode.off,
    });
  }

  void setShuffle(ShuffleMode mode) {
    final cur = state.currentTrack;
    if (mode == ShuffleMode.off) {
      _smartToken++;
      final base = _unshuffled ??
          state.queue.where((t) => !state.suggested.contains(t.id)).toList();
      final i = base.indexWhere((t) => t.id == cur?.id);
      state = state.copyWith(
        shuffleMode: mode,
        queue: base,
        queueIndex: math.max(0, i),
        suggested: const {},
      );
      _unshuffled = null;
    } else {
      _lastShuffle = mode;
      if (state.shuffleMode == ShuffleMode.off && state.queue.length > 1) {
        final idx = state.queueIndex.clamp(0, state.queue.length - 1);
        _unshuffled = List<FlipTrack>.from(state.queue);
        final current = state.queue[idx];
        final rest = List<FlipTrack>.from(state.queue)..removeAt(idx);
        state = state.copyWith(
          shuffleMode: mode,
          queue: [current, ..._spreadShuffle(rest, after: current)],
          queueIndex: 0,
        );
      } else if (mode == ShuffleMode.on && state.suggested.isNotEmpty) {
        _smartToken++;
        final q = state.queue;
        final keep = <FlipTrack>[
          ...q.take(state.queueIndex + 1),
          ...q.skip(state.queueIndex + 1).where((t) => !state.suggested.contains(t.id)),
        ];
        state = state.copyWith(shuffleMode: mode, queue: keep, suggested: const {});
      } else {
        state = state.copyWith(shuffleMode: mode);
      }
      if (mode == ShuffleMode.smart) unawaited(_mixInSuggestions());
    }
    _updateAudioHandler();
    _saveSession();
  }

  static List<FlipTrack> _spreadShuffle(List<FlipTrack> tracks, {FlipTrack? after}) {
    String artist(FlipTrack t) => t.artistId ?? t.artistName;
    final list = List<FlipTrack>.from(tracks)..shuffle();
    for (var i = 0; i < list.length; i++) {
      final prev = i == 0 ? after : list[i - 1];
      if (prev == null || artist(list[i]) != artist(prev)) continue;
      for (var j = i + 1; j < list.length; j++) {
        if (artist(list[j]) != artist(prev)) {
          final t = list[i];
          list[i] = list[j];
          list[j] = t;
          break;
        }
      }
    }
    return list;
  }

  /// Smart shuffle: mixes one suggestion in after every three upcoming
  /// tracks, from radios seeded by tracks of the queue. A radio queue is
  /// suggestions already and only gets the artist spreading.
  Future<void> _mixInSuggestions() async {
    if (_radioPlaylistId != null || state.queue.length < 3) return;
    final token = ++_smartToken;
    final q = state.queue;
    final seeds = (List<FlipTrack>.from(q)..shuffle()).take(3).toList();
    final pages = await Future.wait(seeds.map((s) async {
      try {
        final id = await _youtubeSeed(s);
        return id == null ? null : await YouTubeMusicService.instance.getRadio(id);
      } catch (_) {
        return null;
      }
    }));
    if (token != _smartToken || state.shuffleMode != ShuffleMode.smart) return;

    final known = state.queue.map((t) => t.id).toSet();
    final pool = _clean([
      for (final p in pages)
        if (p != null) ...p.tracks.where((t) => known.add(t.id)),
    ])
      ..shuffle();
    if (pool.isEmpty) return;

    final now = state.queue;
    final head = now.take(state.queueIndex + 1).toList();
    final upcoming = now.skip(state.queueIndex + 1).toList();
    final mixed = <FlipTrack>[];
    final ids = <String>{};
    var p = 0;
    for (var i = 0; i < upcoming.length; i++) {
      mixed.add(upcoming[i]);
      if ((i + 1) % 3 == 0 && p < pool.length && ids.length < 40) {
        ids.add(pool[p].id);
        mixed.add(pool[p++]);
      }
    }
    state = state.copyWith(queue: [...head, ...mixed], suggested: ids);
    _updateAudioHandler();
    _saveSession();
  }

  void cycleRepeatMode() {
    state = state.copyWith(
      repeatMode: switch (state.repeatMode) {
        RepeatMode.off => RepeatMode.all,
        RepeatMode.all => RepeatMode.one,
        RepeatMode.one => RepeatMode.off,
      },
    );
    _updateAudioHandler();
    _saveSession();
  }

  /// Inserts [tracks] right after the playing song, in their order.
  void playNextAll(List<FlipTrack> tracks) {
    final list = _clean(tracks);
    if (list.isEmpty) return;
    if (!state.hasTrack) {
      playTrack(list.first, queue: list, queueIndex: 0);
      return;
    }
    final q = List<FlipTrack>.from(state.queue)
      ..insertAll((state.queueIndex + 1).clamp(0, state.queue.length), list);
    state = state.copyWith(queue: q);
    _updateAudioHandler();
    _saveSession();
  }

  void addToQueue(FlipTrack track) {
    if (!state.hasTrack) {
      playTrack(track, queue: [track], queueIndex: 0);
      return;
    }
    state = state.copyWith(queue: [...state.queue, track]);
    _updateAudioHandler();
    _saveSession();
  }

  void playNext(FlipTrack track) {
    if (!state.hasTrack) {
      playTrack(track, queue: [track], queueIndex: 0);
      return;
    }
    final q = List<FlipTrack>.from(state.queue)
      ..insert((state.queueIndex + 1).clamp(0, state.queue.length), track);
    state = state.copyWith(queue: q);
    _updateAudioHandler();
    _saveSession();
  }

  void addAllToQueue(List<FlipTrack> tracks) {
    final list = _clean(tracks);
    if (list.isEmpty) return;
    if (!state.hasTrack) {
      playTrack(list.first, queue: list, queueIndex: 0);
      return;
    }
    state = state.copyWith(queue: [...state.queue, ...list]);
    _updateAudioHandler();
    _saveSession();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= state.queue.length || index == state.queueIndex) {
      return;
    }
    final q = List<FlipTrack>.from(state.queue)..removeAt(index);
    state = state.copyWith(
      queue: q,
      queueIndex: index < state.queueIndex ? state.queueIndex - 1 : state.queueIndex,
    );
    _updateAudioHandler();
    _saveSession();
  }

  /// Drops everything after the playing song, the radio that would refill the
  /// queue and smart shuffle's suggestions included.
  void clearUpcoming() {
    _smartToken++;
    _radioContinuation = null;
    _radioPlaylistId = null;
    _unshuffled = null;
    final keep = (state.queueIndex + 1).clamp(0, state.queue.length);
    state = state.copyWith(queue: state.queue.sublist(0, keep), suggested: const {});
    _updateAudioHandler();
    _saveSession();
  }

  /// Move a queue entry (ReorderableListView semantics: [newIndex] is the
  /// index before removal).
  void moveQueueItem(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= state.queue.length) return;
    if (newIndex > oldIndex) newIndex -= 1;
    newIndex = newIndex.clamp(0, state.queue.length - 1);
    final q = List<FlipTrack>.from(state.queue);
    final item = q.removeAt(oldIndex);
    q.insert(newIndex, item);
    var current = state.queueIndex;
    if (oldIndex == current) {
      current = newIndex;
    } else if (oldIndex < current && newIndex >= current) {
      current -= 1;
    } else if (oldIndex > current && newIndex <= current) {
      current += 1;
    }
    state = state.copyWith(queue: q, queueIndex: current);
    _saveSession();
  }

  Future<void> playCollection(
    List<FlipTrack> tracks, {
    int startIndex = 0,
    bool shuffle = false,
  }) async {
    var list = _clean(tracks);
    if (list.isEmpty) return;
    var index = startIndex.clamp(0, list.length - 1);
    if (startIndex < tracks.length) {
      final wanted = list.indexWhere((t) => t.id == tracks[startIndex].id);
      if (wanted >= 0) index = wanted;
    }
    final mode = shuffle ? _lastShuffle : ShuffleMode.off;
    final original = list;
    if (shuffle) {
      list = _spreadShuffle(list);
      index = 0;
    }
    state = state.copyWith(shuffleMode: mode);
    final play = playTrack(list[index], queue: list, queueIndex: index);
    _unshuffled = shuffle ? original : null;
    if (mode == ShuffleMode.smart) unawaited(_mixInSuggestions());
    await play;
  }

static const _sessionKey = 'player.session';
  Timer? _saveTimer;

  void _saveSession() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 1), () => unawaited(_writeSession()));
  }

  Future<void> _writeSession() async {
    final t = state.currentTrack;
    if (t == null || !_pb.resumeSession) return;
    try {
      final q = state.queue;
      final i = state.queueIndex.clamp(0, math.max(0, q.length - 1)).toInt();
      final from = math.max(0, i - 50);
      final to = math.min(q.length, i + 150);
      final data = {
        'v': 1,
        'queue': [for (final x in q.sublist(from, to)) _trackToJson(x)],
        'index': i - from,
        'position': state.position.inMilliseconds,
        'shuffle': state.shuffleMode.index,
        'repeat': state.repeatMode.index,
        'suggested': state.suggested.toList(),
        'radio': _radioContinuation,
        'radioPlaylist': _radioPlaylistId,
      };
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sessionKey, jsonEncode(data));
    } catch (e) {
      debugPrint('[Player] session save failed: $e');
    }
  }

  Future<void> _clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionKey);
  }

  Future<void> _restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('playback.resumeSession') == false) return;
      final raw = prefs.getString(_sessionKey);
      if (raw == null) return;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final queue = [
        for (final m in data['queue'] as List) _trackFromJson(m as Map<String, dynamic>),
      ];
      if (queue.isEmpty || state.currentTrack != null || !mounted) return;
      final index = (data['index'] as int).clamp(0, queue.length - 1);
      final position = Duration(milliseconds: data['position'] as int? ?? 0);
      _radioContinuation = data['radio'] as String?;
      _radioPlaylistId = data['radioPlaylist'] as String?;
      final shuffle = ShuffleMode.values[(data['shuffle'] as int? ?? 0).clamp(0, 2)];
      if (shuffle != ShuffleMode.off) _lastShuffle = shuffle;
      state = PlayerState(
        currentTrack: queue[index],
        queue: queue,
        queueIndex: index,
        position: position,
        duration: queue[index].duration ?? Duration.zero,
        shuffleMode: shuffle,
        repeatMode: RepeatMode.values[(data['repeat'] as int? ?? 0).clamp(0, 2)],
        suggested: {for (final s in (data['suggested'] as List? ?? const [])) s as String},
      );
      _restorePending = position;
      _extractAccentColor(queue[index].largeThumbnail ?? queue[index].thumbnailUrl);
      _updateAudioHandler();
    } catch (e) {
      debugPrint('[Player] session restore failed: $e');
    }
  }

  static Map<String, dynamic> _trackToJson(FlipTrack t) => {
        'id': t.id,
        'title': t.title,
        'artist': t.artistName,
        if (t.artistId != null) 'artistId': t.artistId,
        if (t.artists.isNotEmpty)
          'artists': [for (final a in t.artists) {'name': a.name, 'id': a.id}],
        if (t.albumName != null) 'album': t.albumName,
        if (t.albumId != null) 'albumId': t.albumId,
        if (t.thumbnailUrl != null) 'thumb': t.thumbnailUrl,
        if (t.duration != null) 'ms': t.duration!.inMilliseconds,
        if (t.isExplicit) 'explicit': true,
        if (t.videoType != null) 'type': t.videoType,
        if (t.setVideoId != null) 'set': t.setVideoId,
        if (t.isSpotify) 'source': 'spotify',
        if (t.isrc != null) 'isrc': t.isrc,
      };

  static FlipTrack _trackFromJson(Map<String, dynamic> m) => FlipTrack(
        id: m['id'] as String,
        title: m['title'] as String? ?? '',
        artistName: m['artist'] as String? ?? '',
        artistId: m['artistId'] as String?,
        artists: [
          for (final a in (m['artists'] as List? ?? const []))
            FlipArtistRef(name: (a as Map)['name'] as String, id: a['id'] as String?),
        ],
        albumName: m['album'] as String?,
        albumId: m['albumId'] as String?,
        thumbnailUrl: m['thumb'] as String?,
        duration: m['ms'] == null ? null : Duration(milliseconds: m['ms'] as int),
        isExplicit: m['explicit'] == true,
        videoType: m['type'] as String?,
        setVideoId: m['set'] as String?,
        source: m['source'] == 'spotify' ? FlipSource.spotify : FlipSource.youtube,
        isrc: m['isrc'] as String?,
      );

static const _headphoneTypes = {
    AudioDeviceType.wiredHeadset,
    AudioDeviceType.wiredHeadphones,
    AudioDeviceType.bluetoothA2dp,
    AudioDeviceType.bluetoothLe,
    AudioDeviceType.usbAudio,
  };

  AudioSession? _session;

  /// Requests audio focus. Android only delivers the "becoming noisy"
  /// broadcast (headphones unplugged) to a session holding focus, and
  /// focus makes other players pause for us and tells us when to pause.
  Future<void> _activateSession() async {
    try {
      await _session?.setActive(true);
    } catch (e) {
      debugPrint('[Player] audio focus request failed: $e');
    }
  }

  Future<void> _initAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      _session = session;
      _subscriptions.add(session.becomingNoisyEventStream.listen((_) {
        // Headphones unplugged or Bluetooth dropped: stop at once, without a
        // fade on the speaker.
        if (!state.isPlaying) return;
        if (!_pb.pauseOnDisconnect) {
          // iOS stops the sound by itself here; the listener wants it to go on.
          if (onIPhone) {
            Future.delayed(const Duration(milliseconds: 300), () {
              if (mounted && state.isPlaying) _safePlay(_cur);
            });
          }
          return;
        }
        _pausedByUnplug = true;
        unawaited(pause(fade: false));
      }));
      _subscriptions.add(session.devicesChangedEventStream.listen((event) {
        final back = event.devicesAdded
            .any((d) => d.isOutput && _headphoneTypes.contains(d.type));
        if (back && _pausedByUnplug && _pb.resumeOnReconnect && !state.isPlaying) {
          unawaited(resume());
        }
      }));
      _subscriptions.add(session.interruptionEventStream.listen((event) {
        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _duck = 0.3;
              _applyVolume(_cur);
            case AudioInterruptionType.pause:
              if (state.isPlaying) {
                unawaited(pause());
                _pausedByFocus = true;
              }
            case AudioInterruptionType.unknown:
              if (state.isPlaying) {
                // iOS does not say why. It has already stopped the sound, so
                // there is nothing to fade, and it says at the end whether
                // to go on (a call) or not (another player).
                unawaited(pause(fade: !onIPhone));
                _pausedByFocus = onIPhone;
              }
          }
        } else {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _duck = 1;
              _applyVolume(_cur);
            case AudioInterruptionType.pause:
              if (_pausedByFocus && !state.isPlaying) unawaited(resume());
            case AudioInterruptionType.unknown:
              _pausedByFocus = false;
          }
        }
      }));
    } catch (e) {
      debugPrint('[Player] audio session setup failed: $e');
    }
  }

@override
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    _saveTimer?.cancel();
    _idleTimer?.cancel();
    _sleepFadeTimer?.cancel();
    for (final d in _decks) {
      d.fadeTimer?.cancel();
      unawaited(AudioFx.release(d.id));
      d.player.dispose();
    }
    super.dispose();
  }
}

final playerProvider = StateNotifierProvider<PlayerNotifier, PlayerState>((
  ref,
) {
  final notifier = PlayerNotifier(ref);
  ref.listen(libraryActionsProvider, (_, _) => notifier.refreshNotification());
  ref.listen(likedSongIdsProvider, (_, _) => notifier.refreshNotification());
  ref.listen(playbackSettingsProvider, notifier.onPlaybackSettings);
  ref.listen(audioOutputProvider, notifier.onAudioOutput);
  return notifier;
});

final currentTrackProvider = Provider<FlipTrack?>((ref) {
  return ref.watch(playerProvider.select((s) => s.currentTrack));
});

final isPlayingProvider = Provider<bool>((ref) {
  return ref.watch(playerProvider.select((s) => s.isPlaying));
});

final playerPositionProvider = Provider<Duration>((ref) {
  return ref.watch(playerProvider.select((s) => s.position));
});

final playerDurationProvider = Provider<Duration>((ref) {
  return ref.watch(playerProvider.select((s) => s.duration));
});

final playerProgressProvider = Provider<double>((ref) {
  return ref.watch(playerProvider.select((s) => s.progress));
});
