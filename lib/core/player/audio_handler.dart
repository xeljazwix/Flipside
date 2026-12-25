import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import '../car/car_browser.dart';
import '../car/car_ids.dart';
import '../models/music_models.dart';
import '../support/platform.dart';
import 'playback_settings.dart';

FlipsideAudioHandler? flipsideAudioHandler;

class AudioHandlerCallbacks {
  VoidCallback? onPlay;
  VoidCallback? onPause;
  VoidCallback? onSkipNext;
  VoidCallback? onSkipPrevious;
  void Function(Duration position)? onSeek;
  VoidCallback? onToggleLike;
  VoidCallback? onToggleShuffle;
  VoidCallback? onCycleRepeat;
  /// Rewind (false) or forward (true) by the seek step setting.
  void Function(bool forward)? onSeekStep;
  VoidCallback? onClose;
  void Function(int index)? onSkipToQueueItem;

  VoidCallback? onTaskRemoved;
}

class FlipsideAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  final callbacks = AudioHandlerCallbacks();

  /// Android Auto's menus, search and voice requests (set in main).
  CarBrowser? car;
  String? _queueKey;

  // Last values pushed to the platform. The player calls the setters on
  // every state change; only real changes are forwarded, because each push
  // crosses the platform channel and redraws the system notification.
  String? _itemKey;
  String? _stateKey;
  Duration _lastPosition = Duration.zero;
  DateTime _lastPositionAt = DateTime.now();
  bool _lastPlaying = false;

  void setMediaItem(FlipTrack? track, {Duration? duration}) {
    final key = track == null
        ? null
        : '${track.id}|${track.title}|${track.artistName}|'
              '${track.largeThumbnail ?? track.thumbnailUrl}|'
              '${duration?.inSeconds}';
    if (key == _itemKey && (key != null || mediaItem.value == null)) return;
    _itemKey = key;
    if (track == null) {
      mediaItem.add(null);
      return;
    }

    final rawArt = track.largeThumbnail ?? track.thumbnailUrl;
    final artUri = rawArt != null && rawArt.isNotEmpty ? Uri.tryParse(rawArt) : null;
    mediaItem.add(
      MediaItem(
        id: track.id,
        title: track.title,
        artist: track.artistName,
        duration: duration,
        artUri: artUri,
      ),
    );
  }

  /// The play queue for Android Auto's queue screen. At most 100 songs
  /// around the current one are sent; [setPlaybackState] marks the current
  /// one. Sent again only when the queue itself changes.
  int _queueOffset = 0;

  void setQueue(List<FlipTrack> tracks, int index) {
    final from = (index - 20).clamp(0, tracks.isEmpty ? 0 : tracks.length - 1);
    final window = tracks.skip(from).take(100).toList();
    final key = '${identityHashCode(tracks)}|${tracks.length}|$from';
    if (key == _queueKey) return;
    _queueKey = key;
    _queueOffset = from;
    queue.add([
      for (final (i, t) in window.indexed)
        MediaItem(
          id: CarQueueSong.id(from + i),
          title: t.title,
          artist: t.artistName,
          duration: t.duration,
          artUri: carCoverArt(t.thumbnailUrl),
        ),
    ]);
  }

  /// Nothing loaded (closed or stopped): an idle state lets audio_service
  /// drop the foreground service and its notification.
  void setIdle() {
    if (_stateKey == 'idle') return;
    _stateKey = 'idle';
    _itemKey = null;
    mediaItem.add(null);
    playbackState.add(PlaybackState(
      processingState: AudioProcessingState.idle,
      playing: false,
    ));
  }

  void setPlaybackState({
    required bool isPlaying,
    required Duration position,
    required Duration duration,
    required bool isBuffering,
    required bool canSkipNext,
    required bool canSkipPrevious,
    bool liked = false,
    bool shuffle = false,
    int? queueIndex,
    String repeat = 'off',
    NotiButton left = NotiButton.like,
    NotiButton right = NotiButton.shuffle,
  }) {
    // Android extrapolates the notification's progress from the last
    // position and the playing flag, so position only needs re-sending when
    // it drifts from that extrapolation (a seek, a stall, a new track).
    final key = '$isPlaying|$isBuffering|$canSkipNext|$canSkipPrevious|$liked|$shuffle|$queueIndex|'
        '$repeat|${left.index}|${right.index}';
    final now = DateTime.now();
    final expected = _lastPlaying
        ? _lastPosition + now.difference(_lastPositionAt)
        : _lastPosition;
    final drift = (position - expected).inMilliseconds.abs();
    if (key == _stateKey && drift < 1500) return;
    _stateKey = key;
    _lastPosition = position;
    _lastPositionAt = now;
    _lastPlaying = isPlaying && !isBuffering;

    MediaControl? slot(NotiButton b) => switch (b) {
          NotiButton.none => null,
          NotiButton.like => MediaControl.custom(
              androidIcon: liked ? 'drawable/ic_noti_liked' : 'drawable/ic_noti_like',
              label: liked ? 'Remove like' : 'Like',
              name: 'like',
            ),
          NotiButton.shuffle => MediaControl.custom(
              androidIcon: shuffle ? 'drawable/ic_noti_shuffle_on' : 'drawable/ic_noti_shuffle',
              label: shuffle ? 'Shuffle off' : 'Shuffle on',
              name: 'shuffle',
            ),
          NotiButton.repeat => MediaControl.custom(
              androidIcon: switch (repeat) {
                'one' => 'drawable/ic_noti_repeat_one',
                'all' => 'drawable/ic_noti_repeat_on',
                _ => 'drawable/ic_noti_repeat',
              },
              label: 'Repeat',
              name: 'repeat',
            ),
          // Custom actions, not MediaAction.rewind / fastForward: Android
          // 13+ media controls only show custom actions in the side slots.
          NotiButton.rewind => MediaControl.custom(
              androidIcon: 'drawable/ic_noti_rewind',
              label: 'Back 10 seconds',
              name: 'rewind',
            ),
          NotiButton.forward => MediaControl.custom(
              androidIcon: 'drawable/ic_noti_forward',
              label: 'Forward 10 seconds',
              name: 'forward',
            ),
          NotiButton.close => MediaControl.custom(
              androidIcon: 'drawable/ic_noti_close',
              label: 'Close',
              name: 'close',
            ),
        };
    // iOS has its own lock screen buttons and no room for custom ones.
    final l = onIPhone ? null : slot(left);
    final r = onIPhone ? null : slot(right);
    final playIndex = l == null ? 1 : 2;

    playbackState.add(
      PlaybackState(
        // The two side buttons are chosen in Settings, Playback. Android
        // 13+ shows them beside previous / play / next in the media
        // controls, older versions in the expanded notification. Icons live
        // in android/app/src/main/res/drawable (kept from shrinking by
        // res/raw/keep.xml).
        controls: [
          ?l,
          MediaControl.skipToPrevious,
          if (isPlaying) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
          ?r,
        ],
        systemActions: {
          MediaAction.play,
          MediaAction.pause,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
          MediaAction.seek,
          // On the iOS lock screen these would take the places of the
          // previous and next buttons.
          if (!onIPhone) ...{MediaAction.rewind, MediaAction.fastForward},
        },
        // Compact view (lock screen, collapsed): previous, play, next.
        androidCompactActionIndices: [playIndex - 1, playIndex, playIndex + 1],
        processingState: isBuffering
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
        playing: isPlaying,
        updatePosition: position,
        bufferedPosition: position,
        speed: 1.0,
        queueIndex: queueIndex == null ? null : queueIndex - _queueOffset,
      ),
    );
  }

  @override
  Future<void> play() async {
    callbacks.onPlay?.call();
  }

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) async {
    switch (name) {
      case 'like':
        callbacks.onToggleLike?.call();
      case 'shuffle':
        callbacks.onToggleShuffle?.call();
      case 'repeat':
        callbacks.onCycleRepeat?.call();
      case 'rewind':
        callbacks.onSeekStep?.call(false);
      case 'forward':
        callbacks.onSeekStep?.call(true);
      case 'close':
        callbacks.onClose?.call();
    }
    return null;
  }

  @override
  Future<void> pause() async {
    callbacks.onPause?.call();
  }

  @override
  Future<void> skipToNext() async {
    callbacks.onSkipNext?.call();
  }

  @override
  Future<void> skipToPrevious() async {
    callbacks.onSkipPrevious?.call();
  }

  @override
  Future<void> seek(Duration position) async {
    callbacks.onSeek?.call(position);
  }

  @override
  Future<void> rewind() async {
    callbacks.onSeekStep?.call(false);
  }

  @override
  Future<void> fastForward() async {
    callbacks.onSeekStep?.call(true);
  }

  @override
  Future<void> stop() async {
    callbacks.onClose?.call();
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    // Queue screen rows count from the start of the sent window.
    callbacks.onSkipToQueueItem?.call(index + _queueOffset);
  }

  @override
  Future<List<MediaItem>> getChildren(String parentMediaId, [Map<String, dynamic>? options]) async =>
      await car?.children(parentMediaId) ?? const [];

  @override
  Future<List<MediaItem>> search(String query, [Map<String, dynamic>? extras]) async =>
      await car?.search(query) ?? const [];

  @override
  Future<void> playFromMediaId(String mediaId, [Map<String, dynamic>? extras]) async =>
      car?.play(mediaId);

  @override
  Future<void> playFromSearch(String query, [Map<String, dynamic>? extras]) async =>
      car?.playFromSearch(query);

  @override
  Future<void> onTaskRemoved() async {
    callbacks.onTaskRemoved?.call();
  }
}
