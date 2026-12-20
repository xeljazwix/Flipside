import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/api/download_service.dart';
import '../../../core/models/music_models.dart';
import '../../../core/player/playback_settings.dart';
import 'settings_provider.dart';

class DownloadState {
  final bool isDownloaded;
  final bool isDownloading;
  final double progress;
  final String? error;

  const DownloadState({
    this.isDownloaded = false,
    this.isDownloading = false,
    this.progress = 0.0,
    this.error,
  });
}

class DownloadNotifier extends StateNotifier<Map<String, DownloadState>> {
  final Ref _ref;

  DownloadNotifier(this._ref) : super({}) {
    DownloadService.instance.onProgress = _handleProgress;
    _loadExisting();
  }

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
    if (progress == 1.0) {
      state = {...state, videoId: const DownloadState(isDownloaded: true)};
    } else if (progress < 0.0) {
      state = {
        ...state,
        videoId: const DownloadState(error: 'Download failed'),
      };
    } else {
      state = {
        ...state,
        videoId: DownloadState(isDownloading: true, progress: progress),
      };
    }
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
    final currentState = state[track.id] ?? const DownloadState();

    if (currentState.isDownloaded) {
      await DownloadService.instance.deleteDownload(track.id);
      state = {...state, track.id: const DownloadState(isDownloaded: false)};
    } else if (!currentState.isDownloading) {
      state = {
        ...state,
        track.id: const DownloadState(isDownloading: true, progress: 0.0),
      };

      final quality = _ref.read(settingsProvider).downloadQuality;
      final pb = _ref.read(playbackSettingsProvider);
      DownloadService.instance.downloadTrack(
        track,
        quality,
        explicit: !pb.hideExplicit,
        jiosaavnEnabled: pb.jiosaavnEnabled,
        audioAddons: pb.audioAddons,
        sourceOrder: pb.audioSourceOrder,
      );
    }
  }

  Future<void> downloadTracks(List<FlipTrack> tracks) async {
    final todo = tracks.where((t) {
      final s = state[t.id] ?? const DownloadState();
      return !s.isDownloaded && !s.isDownloading;
    }).toList();
    if (todo.isEmpty) return;
    state = {
      ...state,
      for (final t in todo) t.id: const DownloadState(isDownloading: true),
    };
    final quality = _ref.read(settingsProvider).downloadQuality;
    final pb = _ref.read(playbackSettingsProvider);
    await DownloadService.instance.downloadMany(
      todo,
      quality,
      explicit: !pb.hideExplicit,
      jiosaavnEnabled: pb.jiosaavnEnabled,
      audioAddons: pb.audioAddons,
      sourceOrder: pb.audioSourceOrder,
    );
    _ref.invalidate(downloadedTracksProvider);
  }

  Future<void> downloadAlbum(FlipAlbum album) async {
    if (album.tracks.isEmpty) return;
    final quality = _ref.read(settingsProvider).downloadQuality;
    final pb = _ref.read(playbackSettingsProvider);

    final newState = Map<String, DownloadState>.from(state);
    for (final track in album.tracks) {
      final current = newState[track.id] ?? const DownloadState();
      if (!current.isDownloaded && !current.isDownloading) {
        newState[track.id] = const DownloadState(
          isDownloading: true,
          progress: 0.0,
        );
      }
    }
    state = newState;

    await DownloadService.instance.downloadAlbum(
      album,
      quality,
      explicit: !pb.hideExplicit,
      jiosaavnEnabled: pb.jiosaavnEnabled,
      audioAddons: pb.audioAddons,
      sourceOrder: pb.audioSourceOrder,
    );
  }

  Future<void> downloadPlaylist(FlipPlaylist playlist) async {
    if (playlist.tracks.isEmpty) return;
    final quality = _ref.read(settingsProvider).downloadQuality;
    final pb = _ref.read(playbackSettingsProvider);

    final newState = Map<String, DownloadState>.from(state);
    for (final track in playlist.tracks) {
      final current = newState[track.id] ?? const DownloadState();
      if (!current.isDownloaded && !current.isDownloading) {
        newState[track.id] = const DownloadState(
          isDownloading: true,
          progress: 0.0,
        );
      }
    }
    state = newState;

    await DownloadService.instance.downloadPlaylist(
      playlist,
      quality,
      explicit: !pb.hideExplicit,
      jiosaavnEnabled: pb.jiosaavnEnabled,
      audioAddons: pb.audioAddons,
      sourceOrder: pb.audioSourceOrder,
    );
  }
}

final downloadProvider =
    StateNotifierProvider<DownloadNotifier, Map<String, DownloadState>>((ref) {
      return DownloadNotifier(ref);
    });

final downloadedTracksProvider = FutureProvider<List<FlipTrack>>((ref) async {
  ref.watch(downloadProvider.select(
      (m) => m.values.where((s) => s.isDownloaded).length));
  return DownloadService.instance.listDownloads();
});
