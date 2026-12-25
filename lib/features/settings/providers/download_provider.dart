import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/download_service.dart';
import '../../../core/api/spotify_matcher.dart';
import '../../../core/models/music_models.dart';
import '../../../core/player/playback_settings.dart';
import 'settings_provider.dart';

class DownloadState {
  final bool isDownloaded;

  /// Downloading now, or in line for it ([isWaiting]).
  final bool isDownloading;
  final bool isWaiting;
  final double progress;
  final String? error;

  /// The song, for the list of running and failed downloads. Null for songs
  /// that were downloaded earlier.
  final FlipTrack? track;

  const DownloadState({
    this.isDownloaded = false,
    this.isDownloading = false,
    this.isWaiting = false,
    this.progress = 0.0,
    this.error,
    this.track,
  });

  /// Shown under "Downloading" in the library.
  bool get listed => track != null && (isDownloading || error != null);
}

/// Downloads songs two at a time, in the order they were asked for.
class DownloadNotifier extends StateNotifier<Map<String, DownloadState>> {
  final Ref _ref;

  DownloadNotifier(this._ref) : super({}) {
    DownloadService.instance.onProgress = _handleProgress;
    _loadExisting();
  }

  static const _atOnce = 2;

  final _queue = <FlipTrack>[];
  final _running = <String, CancelToken>{};

  Future<void> _loadExisting() async {
    try {
      final ids = await DownloadService.instance.downloadedIds();
      if (!mounted || ids.isEmpty) return;
      state = {
        for (final id in ids) id: const DownloadState(isDownloaded: true),
        ...state,
      };
    } catch (_) {}
  }

  void _handleProgress(String videoId, double progress) {
    if (!mounted) return;
    final track = state[videoId]?.track;
    // A last report from a download that was just cancelled.
    if ((_running[videoId]?.isCancelled ?? true) && progress != 1.0) return;
    state = {
      ...state,
      videoId: progress == 1.0
          ? const DownloadState(isDownloaded: true)
          : progress < 0
              ? DownloadState(error: 'Download failed', track: track)
              : DownloadState(isDownloading: true, progress: progress, track: track),
    };
  }

  final _checked = <String>{};

  /// Re-check one track's file. Each id is checked at most once, and the
  /// state only changes when the file exists: writing a "not downloaded"
  /// entry used to rebuild every indicator, which re-ran this check, in an
  /// endless loop that kept the UI thread busy.
  Future<void> checkStatus(String videoId) async {
    if (state.containsKey(videoId) || !_checked.add(videoId)) return;
    final isDownloaded = await DownloadService.instance.isDownloaded(videoId);
    if (!mounted || !isDownloaded || state[videoId]?.isDownloaded == true) return;
    state = {...state, videoId: const DownloadState(isDownloaded: true)};
  }

  Future<void> toggleDownload(FlipTrack track) async {
    final current = state[track.id] ?? const DownloadState();
    if (current.isDownloaded) {
      await DownloadService.instance.deleteDownload(track.id);
      if (mounted) state = {...state, track.id: const DownloadState()};
    } else if (!current.isDownloading) {
      await downloadTracks([track]);
    }
  }

  Future<void> downloadTracks(List<FlipTrack> tracks) async {
    final todo = <String, FlipTrack>{
      for (final t in tracks)
        if (!(state[t.id]?.isDownloaded ?? false) && !(state[t.id]?.isDownloading ?? false)) t.id: t,
    };
    if (todo.isEmpty) return;
    state = {
      ...state,
      for (final t in todo.values)
        t.id: DownloadState(isDownloading: true, isWaiting: true, track: t),
    };
    _queue.addAll(todo.values);
    _pump();
  }

  Future<void> downloadAlbum(FlipAlbum album) => downloadTracks(album.tracks);

  Future<void> downloadPlaylist(FlipPlaylist playlist) => downloadTracks(playlist.tracks);

  /// Downloads Spotify songs through their YouTube Music matches, each as soon
  /// as it is found. Returns how many had none.
  Future<int> downloadMatched(List<FlipTrack> tracks) async {
    var missing = 0;
    for (final t in tracks) {
      final match = await SpotifyMatcher.instance.resolve(t);
      if (!mounted) return missing;
      if (match == null) {
        missing++;
      } else {
        await downloadTracks([match]);
      }
    }
    return missing;
  }

  void _pump() {
    while (_running.length < _atOnce) {
      // A song cancelled and asked for again waits until its first run has
      // let go; that run's end pumps the queue again.
      final i = _queue.indexWhere((t) => !_running.containsKey(t.id));
      if (i < 0) return;
      unawaited(_download(_queue.removeAt(i)));
    }
  }

  Future<void> _download(FlipTrack track) async {
    final token = CancelToken();
    _running[track.id] = token;
    final pb = _ref.read(playbackSettingsProvider);
    try {
      await DownloadService.instance.downloadTrack(
        track,
        _ref.read(settingsProvider).downloadQuality,
        explicit: !pb.hideExplicit,
        jiosaavnEnabled: pb.jiosaavnEnabled,
        audioAddons: pb.audioAddons,
        sourceOrder: pb.audioSourceOrder,
        cancel: token,
      );
    } finally {
      _running.remove(track.id);
      if (mounted) _pump();
    }
  }

  void _forget(Iterable<String> ids) {
    final next = {...state};
    ids.forEach(next.remove);
    state = next;
  }

  void cancel(String id) {
    _queue.removeWhere((t) => t.id == id);
    final token = _running[id];
    _forget([id]);
    token?.cancel();
  }

  void cancelAll() {
    _queue.clear();
    final tokens = _running.values.toList();
    _forget([
      for (final e in state.entries)
        if (e.value.isDownloading) e.key,
    ]);
    for (final t in tokens) {
      t.cancel();
    }
  }

  Future<void> retry(String id) async {
    final track = state[id]?.track;
    if (track != null) await downloadTracks([track]);
  }

  /// Takes a failed download off the list.
  void dismiss(String id) => _forget([id]);
}

final downloadProvider =
    StateNotifierProvider<DownloadNotifier, Map<String, DownloadState>>((ref) {
  return DownloadNotifier(ref);
});

final downloadedTracksProvider = FutureProvider<List<FlipTrack>>((ref) async {
  ref.watch(downloadProvider.select((m) => m.values.where((s) => s.isDownloaded).length));
  return DownloadService.instance.listDownloads();
});
