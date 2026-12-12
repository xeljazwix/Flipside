import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../api/apple_lyrics.dart';
import '../api/lyrics_service.dart';
import '../models/music_models.dart';
import 'player_provider.dart';

class LyricsState {
  final LyricsResult? result;
  final bool isLoading;
  final int currentLineIndex;

  /// The synced lines with the breaks between them (see [LyricTimeline]),
  /// and the row playing now in it (-1 before the first).
  final List<LyricEntry> entries;
  final int currentEntryIndex;
  final String? error;

  const LyricsState({
    this.result,
    this.isLoading = false,
    this.currentLineIndex = -1,
    this.entries = const [],
    this.currentEntryIndex = -1,
    this.error,
  });

  LyricsState copyWith({
    LyricsResult? result,
    bool? isLoading,
    int? currentLineIndex,
    int? currentEntryIndex,
    String? error,
  }) {
    return LyricsState(
      result: result ?? this.result,
      isLoading: isLoading ?? this.isLoading,
      currentLineIndex: currentLineIndex ?? this.currentLineIndex,
      entries: entries,
      currentEntryIndex: currentEntryIndex ?? this.currentEntryIndex,
      error: error,
    );
  }

  bool get hasSyncedLyrics => result?.hasSyncedLyrics ?? false;
  bool get hasAnyLyrics => result?.hasAnyLyrics ?? false;
}

class LyricsNotifier extends StateNotifier<LyricsState> {
  final Ref _ref;
  String? _lastTrackId;

  LyricsNotifier(this._ref) : super(const LyricsState()) {
    // Seed: a track may already be loaded when this is constructed (e.g. the
    // lyrics sheet opens on a paused track) and no player state change may
    // follow. Fetch now so the sheet shows loading and then resolves.
    final initial = _ref.read(playerProvider).currentTrack;
    if (initial != null) {
      _lastTrackId = initial.id;
      _fetchLyrics(initial);
    }

    _ref.listen(playerProvider, (prev, next) {
      final newTrack = next.currentTrack;
      if (newTrack != null && newTrack.id != _lastTrackId) {
        _lastTrackId = newTrack.id;
        _fetchLyrics(newTrack);
      }

      if (state.hasSyncedLyrics && next.position != prev?.position) {
        _updateCurrentLine(next.position);
      }
    });
  }

  Future<void> _fetchLyrics(FlipTrack track) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await LyricsService.instance.fetchLyrics(
        trackName: track.title,
        artistName: track.artistName,
        albumName: track.albumName,
        // The length picks the right Apple Music version of the song.
        duration: track.duration,
        videoId: track.id,
        artists: [for (final a in track.artists) a.name],
      );
      // The user may have skipped while this was loading.
      if (!mounted || track.id != _lastTrackId) return;
      _show(result);
      if (result.source != 'Apple Music') unawaited(_appleLate(track));
    } catch (e) {
      if (!mounted || track.id != _lastTrackId) return;
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to load lyrics: $e',
      );
    }
  }

  void _show(LyricsResult result) {
    state = LyricsState(
      result: result,
      isLoading: false,
      currentLineIndex: -1,
      entries: LyricTimeline.build(result.syncedLines ?? const []),
    );
    if (state.hasSyncedLyrics) _updateCurrentLine(_ref.read(playerProvider).position);
  }

  /// Apple Music lyrics that were too slow for the first answer: they
  /// replace the other source's lyrics when they arrive, unless those are
  /// already as good (synced while Apple's are not).
  Future<void> _appleLate(FlipTrack track) async {
    final apple = await AppleLyrics.instance.fetch(
      title: track.title,
      artist: track.artistName,
      artists: [for (final a in track.artists) a.name],
      duration: track.duration,
    );
    if (apple == null || !mounted || track.id != _lastTrackId) return;
    if (!apple.hasSyncedLyrics && state.hasSyncedLyrics) return;
    _show(apple);
  }

  void _updateCurrentLine(Duration position) {
    final lines = state.result?.syncedLines;
    if (lines == null || lines.isEmpty) return;

    int newIndex = -1;
    for (int i = lines.length - 1; i >= 0; i--) {
      if (position >= lines[i].timestamp) {
        newIndex = i;
        break;
      }
    }

    final entry = LyricTimeline.indexAt(state.entries, position);
    if (newIndex != state.currentLineIndex || entry != state.currentEntryIndex) {
      state = state.copyWith(currentLineIndex: newIndex, currentEntryIndex: entry);
    }
  }

  Future<void> refresh() async {
    final track = _ref.read(playerProvider).currentTrack;
    if (track != null) {
      _lastTrackId = track.id;
      _fetchLyrics(track);
    }
  }
}

final lyricsProvider = StateNotifierProvider<LyricsNotifier, LyricsState>((
  ref,
) {
  return LyricsNotifier(ref);
});
