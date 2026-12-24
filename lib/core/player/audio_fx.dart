import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'playback_settings.dart';

class FxPeak {
  final double freq;
  final double gainDb;
  final double octaves;

  const FxPeak(this.freq, this.gainDb, this.octaves);
}

/// The effect curve sent to the native equalizer (`AudioFx.kt`).
///
/// Android's DynamicsProcessing equalizer has bands with a flat gain between
/// cutoff frequencies. The equalizer sliders, bass and stereo width are
/// described as peaking filters; their combined response is sampled at the
/// center of each of [count] narrow bands (about a third of an octave).
class FxCurve {
  FxCurve._();

  static const count = 32;
  static const _low = 20.0;
  static const _span = 1000.0; // 20 Hz to 20 kHz

  static final List<double> cutoffs = [
    for (var k = 1; k <= count; k++) _low * math.pow(_span, k / count),
  ];

  static final List<double> centers = [
    for (var k = 1; k <= count; k++) _low * math.pow(_span, (k - 0.5) / count),
  ];

  static const bassMaxDb = 10.0;
  static const widthMaxDb = 4.0;
  static const widthBands = [320, 900, 2600, 7000];

  /// Response in dB of a peaking biquad (Audio EQ Cookbook) at [f], for a
  /// 48 kHz stream.
  static double peakDb(double f, FxPeak p, {double rate = 48000}) {
    if (p.gainDb.abs() < 1e-6) return 0;
    final a = math.pow(10, p.gainDb / 40).toDouble();
    final w0 = 2 * math.pi * p.freq / rate;
    final sinW0 = math.sin(w0);
    final alpha = sinW0 * _sinh(math.ln2 / 2 * p.octaves * w0 / sinW0);
    final cosW0 = math.cos(w0);
    final b0 = 1 + alpha * a, b1 = -2 * cosW0, b2 = 1 - alpha * a;
    final a0 = 1 + alpha / a, a1 = -2 * cosW0, a2 = 1 - alpha / a;
    final w = 2 * math.pi * f / rate;
    double mag(double c0, double c1, double c2) {
      final re = c0 + c1 * math.cos(w) + c2 * math.cos(2 * w);
      final im = -c1 * math.sin(w) - c2 * math.sin(2 * w);
      return math.sqrt(re * re + im * im);
    }

    return 20 * math.log(mag(b0, b1, b2) / mag(a0, a1, a2)) / math.ln10;
  }

  static double _sinh(double x) => (math.exp(x) - math.exp(-x)) / 2;

  static List<double> curve(List<FxPeak> peaks) => [
        for (final c in centers) peaks.fold(0.0, (sum, p) => sum + peakDb(c, p)),
      ];

  static List<FxPeak> _common(PlaybackSettings s) => [
        if (s.eqEnabled)
          for (var i = 0; i < kEqBands.length; i++)
            FxPeak(kEqBands[i].toDouble(), s.eqBands[i], 1),
        FxPeak(70, s.bass * bassMaxDb, 1.8),
      ];

  /// Stereo "3D": complementary boosts and cuts on the left and right
  /// channels decorrelate them and widen the image.
  static List<FxPeak> _width(PlaybackSettings s, {required bool left}) => [
        for (var j = 0; j < widthBands.length; j++)
          FxPeak(
            widthBands[j].toDouble(),
            s.width * widthMaxDb * ((j.isEven == left) ? 1 : -1),
            0.9,
          ),
      ];

  /// The filters of one channel as flat triples (frequency, gain in dB,
  /// octaves). The iPhone's chain runs them as they are, without sampling
  /// them into bands first.
  static List<double> peaks(PlaybackSettings s, {required bool left}) => [
        for (final p in [..._common(s), ..._width(s, left: left)]) ...[p.freq, p.gainDb, p.octaves],
      ];

  static List<double> left(PlaybackSettings s) => curve([..._common(s), ..._width(s, left: true)]);
  static List<double> right(PlaybackSettings s) => curve([..._common(s), ..._width(s, left: false)]);

  /// Gain taken off before the equalizer so its boosts keep some headroom
  /// (the limiter catches the rest), in dB.
  static double headroomDb(PlaybackSettings s) {
    if (!s.hasEffects) return 0;
    var peak = s.bass * bassMaxDb;
    if (s.eqEnabled) peak = math.max(peak, s.eqBands.reduce(math.max));
    return peak <= 0 ? 0 : -peak * 0.6;
  }
}

class AudioFx {
  AudioFx._();

  static const _channel = MethodChannel('com.flipside/fx');

  /// Sets the chain of [deck] on audio [session]. False when effects are not
  /// available (Android 8 and older, or the session refused them).
  static Future<bool> apply({
    required int deck,
    required int session,
    required List<double> left,
    required List<double> right,
    required double gainDb,
  }) async {
    try {
      return await _channel.invokeMethod<bool>('apply', {
            'deck': deck,
            'session': session,
            'cutoffs': FxCurve.cutoffs,
            'left': left,
            'right': right,
            'gain': gainDb,
          }) ??
          false;
    } catch (e) {
      debugPrint('AudioFx.apply failed: $e');
      return false;
    }
  }

  static Future<void> release(int deck) async {
    try {
      await _channel.invokeMethod<void>('release', {'deck': deck});
    } catch (_) {}
  }
}
