import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AudioNative {
  AudioNative._();

  static const _channel = MethodChannel('com.flipside/audio');

  /// Whether the active network is metered (mobile data). Defaults to false
  /// (Wi-Fi quality) when the platform cannot tell.
  static Future<bool> isMetered() async {
    try {
      return await _channel.invokeMethod<bool>('isMetered') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Where sound starts and ends in a track, found by decoding its first
  /// and last seconds. Null when the stream cannot be analyzed.
  static Future<({Duration start, Duration end})?> analyzeSilence(
    String url, {
    required Duration duration,
    Map<String, String> headers = const {},
  }) async {
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('analyzeSilence', {
        'url': url,
        'durationMs': duration.inMilliseconds,
        'headers': headers,
      });
      if (r == null) return null;
      return (
        start: Duration(milliseconds: (r['start'] as num).toInt()),
        end: Duration(milliseconds: (r['end'] as num).toInt()),
      );
    } catch (e) {
      debugPrint('[AudioNative] silence analysis failed: $e');
      return null;
    }
  }

  static const _volumeEvents = EventChannel('com.flipside/volume');

  /// The media (music stream) volume, in the system's steps: the current
  /// value on listen, then every change (volume keys, the system slider).
  static Stream<int> get musicVolume =>
      _volumeEvents.receiveBroadcastStream().map((v) => (v as num).toInt());

  static Future<({int value, int min, int max})?> getVolume() async {
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('getVolume');
      if (r == null) return null;
      return (
        value: (r['value'] as num).toInt(),
        min: (r['min'] as num).toInt(),
        max: (r['max'] as num).toInt(),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<int?> setVolume(double ratio) async {
    try {
      return await _channel.invokeMethod<int>('setVolume', {
        'ratio': ratio.clamp(0.0, 1.0),
      });
    } catch (_) {
      return null;
    }
  }
}
