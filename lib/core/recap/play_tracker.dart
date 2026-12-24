import '../models/music_models.dart';
import 'play_log.dart';

/// Turns the player's position updates into plays. Only sound that was really
/// heard counts: small forward steps add up, seeks and pauses add nothing.
class PlayTracker {
  PlayTracker({required this.onPlay, DateTime Function()? now}) : _now = now ?? DateTime.now;

  final void Function(PlayEvent play) onPlay;
  final DateTime Function() _now;

  FlipTrack? _track;
  DateTime? _startedAt;
  double _heard = 0;
  double? _last;
  double _duration = 0;

  static const _maxStep = 3.0;

  void onPosition(
    FlipTrack track, {
    required Duration position,
    required Duration duration,
    required bool playing,
  }) {
    if (_track?.id != track.id) {
      commit();
      _begin(track);
    } else {
      // Details that arrive later (the album, a better cover).
      _track = track;
    }
    if (duration > Duration.zero) _duration = duration.inMilliseconds / 1000;
    if (!playing) {
      _last = null;
      return;
    }
    final at = position.inMilliseconds / 1000;
    final last = _last;
    if (last != null) {
      final step = at - last;
      if (step > 0 && step <= _maxStep) {
        _heard += step;
      } else if (step < -_maxStep && _duration > 0 && last >= _duration * 0.9 && at < 10) {
        // It ended and started over (repeat one).
        commit();
        _begin(track);
      }
    }
    _last = at;
  }

  void _begin(FlipTrack track) {
    _track = track;
    _startedAt = _now().toUtc();
    _heard = 0;
    _last = null;
    _duration = 0;
  }

  /// Ends the current play and reports it when enough was heard. Called when
  /// the song changes or playback stops for good.
  void commit() {
    final track = _track;
    final started = _startedAt;
    final heard = _heard;
    _track = null;
    _heard = 0;
    _last = null;
    if (track == null || started == null) return;
    final known = track.duration;
    final duration =
        _duration > 0 ? _duration : (known == null ? null : known.inMilliseconds / 1000);
    if (!playCounts(heard, duration)) return;
    final first = track.artists.firstOrNull;
    onPlay(PlayEvent(
      id: track.id,
      title: track.title,
      artist: first?.name ?? track.artistName,
      artistId: first?.id ?? track.artistId,
      album: track.albumName,
      albumId: track.albumId,
      thumbnail: track.thumbnailUrl,
      at: started,
      offsetMinutes: started.toLocal().timeZoneOffset.inMinutes,
      listened: heard,
      duration: duration,
    ));
  }
}
