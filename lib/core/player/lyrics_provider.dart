import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../api/lyrics_service.dart';
import '../api/lyrics_sources.dart';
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

  /// Every source that found the song so far, best first
  /// ([LyricsNotifier.compare]). [result] is one of them.
  final List<LyricsResult> options;

  /// True while some sources have not answered yet.
  final bool searching;

  /// True when the listener picked [result] themselves.
  final bool picked;

  const LyricsState({
    this.result,
    this.isLoading = false,
    this.currentLineIndex = -1,
    this.entries = const [],
    this.currentEntryIndex = -1,
    this.error,
    this.options = const [],
    this.searching = false,
    this.picked = false,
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
      options: options,
      searching: searching,
      picked: picked,
    );
  }

  bool get hasSyncedLyrics => result?.hasSyncedLyrics ?? false;
  bool get hasAnyLyrics => result?.hasAnyLyrics ?? false;
}

class LyricsNotifier extends StateNotifier<LyricsState> {
  final Ref _ref;
  String? _lastTrackId;
  StreamSubscription<LyricsResult>? _sub;
  Timer? _grace;

  /// Sources the listener chose, by track id, for this session.
  final Map<String, String> _picks = {};

  /// How long to wait for a word-timed source before showing the best one
  /// found so far.
  static const grace = Duration(seconds: 3);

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

  @override
  void dispose() {
    _sub?.cancel();
    _grace?.cancel();
    super.dispose();
  }

  void _fetchLyrics(FlipTrack track) {
    _sub?.cancel();
    _grace?.cancel();
    state = const LyricsState(isLoading: true, searching: true);
    final options = <LyricsResult>[];
    var waited = false;
    _grace = Timer(grace, () {
      waited = true;
      if (mounted && track.id == _lastTrackId && state.result == null && options.isNotEmpty) {
        _show(options.first, options, searching: true);
      }
    });
    _sub = LyricsService.instance
        .fetchAll(LyricsQuery(
          title: track.title,
          artist: track.artistName,
          artists: [for (final a in track.artists) a.name],
          album: track.albumName,
          // The length picks the right version of the song.
          duration: track.duration,
          videoId: track.id,
          isrc: track.isrc,
        ))
        .listen(
      (r) {
        if (!mounted || track.id != _lastTrackId) return;
        options
          ..add(r)
          ..sort(compare);
        final pick = _picks[track.id];
        final shown = state.result;
        final LyricsResult? next;
        if (pick != null) {
          next = options.where((o) => o.source == pick).firstOrNull ?? shown;
        } else if (shown == null) {
          // A word-timed result is as good as it gets; otherwise wait for
          // the grace period in case a better one is on its way.
          next = waited || LyricsTiming.of(r) == LyricsTiming.word ? options.first : null;
        } else {
          next = better(options.first, shown) ? options.first : shown;
        }
        if (next != null && !identical(next, shown)) {
          _show(next, options, searching: true, picked: pick != null && next.source == pick);
        } else {
          state = _with(options: List.of(options));
        }
      },
      onDone: () {
        _grace?.cancel();
        if (!mounted || track.id != _lastTrackId) return;
        if (state.result == null) {
          if (options.isEmpty) {
            state = const LyricsState(result: LyricsResult(source: 'none'));
          } else {
            _show(options.first, options, searching: false);
          }
        } else {
          state = _with(options: List.of(options), searching: false);
        }
      },
    );
  }

  /// A result's place among the sources: its [LyricsSource] position.
  @visibleForTesting
  static int rank(LyricsResult r) => LyricsSource.byLabel(r.source)?.index ?? LyricsSource.values.length;

  /// Best first: word-timed lyrics before synced lines before plain text,
  /// and within each, the better source first (LRCLib last).
  @visibleForTesting
  static int compare(LyricsResult a, LyricsResult b) {
    final t = LyricsTiming.of(a).index.compareTo(LyricsTiming.of(b).index);
    return t != 0 ? t : rank(a).compareTo(rank(b));
  }

  /// Whether [candidate] should replace [shown] without the listener asking.
  @visibleForTesting
  static bool better(LyricsResult candidate, LyricsResult shown) => compare(candidate, shown) < 0;

  /// Shows the lyrics from [source], which must be one of the found
  /// options, and keeps that choice for this song.
  void choose(String source) {
    final r = state.options.where((o) => o.source == source).firstOrNull;
    final id = _lastTrackId;
    if (r == null || id == null) return;
    _picks[id] = source;
    _show(r, state.options, searching: state.searching, picked: true);
  }

  LyricsState _with({List<LyricsResult>? options, bool? searching}) => LyricsState(
        result: state.result,
        isLoading: state.isLoading,
        currentLineIndex: state.currentLineIndex,
        entries: state.entries,
        currentEntryIndex: state.currentEntryIndex,
        error: state.error,
        options: options ?? state.options,
        searching: searching ?? state.searching,
        picked: state.picked,
      );

  void _show(LyricsResult result, List<LyricsResult> options, {required bool searching, bool picked = false}) {
    state = LyricsState(
      result: result,
      isLoading: false,
      currentLineIndex: -1,
      entries: LyricTimeline.build(result.syncedLines ?? const []),
      options: List.of(options),
      searching: searching,
      picked: picked,
    );
    if (state.hasSyncedLyrics) _updateCurrentLine(_ref.read(playerProvider).position);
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
      _picks.remove(track.id);
      _fetchLyrics(track);
    }
  }
}

final lyricsProvider = StateNotifierProvider<LyricsNotifier, LyricsState>((
  ref,
) {
  return LyricsNotifier(ref);
});
