import 'dart:math';

import 'package:flutter/foundation.dart';

import 'ytmusic_http_client.dart';

/// Reports plays to YouTube Music, like the official clients do.
/// Flow, same as the web client:
///  1. `player` request as `WEB_REMIX` returns `playbackTracking` URLs.
///  2. Once playback has really started, GET the `videostatsPlaybackUrl`
///     with a client playback nonce (`cpn`).
///  3. When the track ends or the user moves on, GET the
///     `videostatsWatchtimeUrl` with the played segment (`st`/`et`).
///
/// Only runs for signed-in sessions. Failures are logged and ignored.
class PlaybackReporter {
  PlaybackReporter._();
  static final PlaybackReporter instance = PlaybackReporter._();

  static const _cpnAlphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
  final _rand = Random.secure();

  _Report? _current;

  String _newCpn() =>
      List.generate(16, (_) => _cpnAlphabet[_rand.nextInt(64)]).join();

  Future<void> start(String videoId, {String? playlistId}) async {
    final http = YTMHttpClient.instance;
    if (!http.isAuthenticated) return;
    final report = _Report(videoId, _newCpn());
    _current = report;
    try {
      final res = await http.post('/player', {
        'videoId': videoId,
        'playlistId': ?playlistId,
        'playbackContext': {
          'contentPlaybackContext': {'html5Preference': 'HTML5_PREF_WANTS'},
        },
      });
      final tracking = res['playbackTracking'];
      report.playbackUrl =
          tracking?['videostatsPlaybackUrl']?['baseUrl']?.toString();
      report.watchtimeUrl =
          tracking?['videostatsWatchtimeUrl']?['baseUrl']?.toString();
      if (report.playbackUrl == null) {
        debugPrint('[PlaybackReporter] no tracking url for $videoId');
        return;
      }
      if (_current != report) return;
      final ok = await http.pingStats(report.playbackUrl!, {
        'cpn': report.cpn,
        'cmt': '0',
        'list': ?playlistId,
      });
      report.registered = ok;
      debugPrint('[PlaybackReporter] playback registered=$ok for $videoId');
    } catch (e) {
      debugPrint('[PlaybackReporter] start failed: $e');
    }
  }

  Future<void> finish(Duration position) async {
    final report = _current;
    _current = null;
    if (report == null || !report.registered || report.watchtimeUrl == null) {
      return;
    }
    final secs = (position.inMilliseconds / 1000).toStringAsFixed(3);
    final real = (DateTime.now().difference(report.startedAt).inMilliseconds /
            1000)
        .toStringAsFixed(3);
    try {
      await YTMHttpClient.instance.pingStats(report.watchtimeUrl!, {
        'cpn': report.cpn,
        'st': '0',
        'et': secs,
        'cmt': secs,
        'rt': real,
        'final': '1',
        'state': 'paused',
      });
    } catch (e) {
      debugPrint('[PlaybackReporter] finish failed: $e');
    }
  }
}

class _Report {
  final String videoId;
  final String cpn;
  final DateTime startedAt = DateTime.now();
  String? playbackUrl;
  String? watchtimeUrl;
  bool registered = false;

  _Report(this.videoId, this.cpn);
}
