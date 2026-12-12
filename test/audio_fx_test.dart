import 'package:flipside/core/player/audio_fx.dart';
import 'package:flipside/core/player/playback_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('peak filter', () {
    // Reference values computed separately with Python (complex biquad
    // response, Audio EQ Cookbook coefficients, 48 kHz).
    test('full gain at its center, half at the band edges', () {
      const p = FxPeak(1000, 6, 1);
      expect(FxCurve.peakDb(1000, p), closeTo(6, 1e-9));
      expect(FxCurve.peakDb(1414.2135623730951, p), closeTo(2.9962, 1e-3));
      expect(FxCurve.peakDb(707.1067811865476, p), closeTo(3.0024, 1e-3));
      expect(FxCurve.peakDb(100, p), closeTo(0.0330, 1e-3));
    });

    test('cuts work the same way, up to the top band', () {
      expect(FxCurve.peakDb(16000, const FxPeak(16000, -12, 1)), closeTo(-12, 1e-9));
    });

    test('a flat peak changes nothing', () {
      expect(FxCurve.peakDb(500, const FxPeak(500, 0, 1)), 0);
    });
  });

  group('bands', () {
    test('cover 20 Hz to 20 kHz, each center inside its band', () {
      expect(FxCurve.cutoffs, hasLength(FxCurve.count));
      expect(FxCurve.cutoffs.last, closeTo(20000, 1e-6));
      var low = 20.0;
      for (var i = 0; i < FxCurve.count; i++) {
        expect(FxCurve.centers[i], greaterThan(low));
        expect(FxCurve.centers[i], lessThan(FxCurve.cutoffs[i]));
        low = FxCurve.cutoffs[i];
      }
    });

    test('flat settings give a flat curve on both channels', () {
      const s = PlaybackSettings();
      expect(FxCurve.left(s).every((g) => g.abs() < 1e-9), isTrue);
      expect(FxCurve.right(s).every((g) => g.abs() < 1e-9), isTrue);
      expect(FxCurve.headroomDb(s), 0);
    });

    test('bass lifts the low bands only, the same on both channels', () {
      const s = PlaybackSettings(bass: 1);
      final left = FxCurve.left(s);
      final near70 = FxCurve.centers.indexWhere((c) => c > 60);
      expect(left[near70], greaterThan(8));
      expect(left.last.abs(), lessThan(0.1));
      expect(FxCurve.right(s), left);
      expect(FxCurve.headroomDb(s), closeTo(-6, 1e-9));
    });

    test('width boosts one channel where it cuts the other', () {
      const s = PlaybackSettings(width: 1);
      final left = FxCurve.left(s);
      final right = FxCurve.right(s);
      final at320 = FxCurve.centers.indexWhere((c) => c > 300);
      expect(left[at320], greaterThan(2));
      expect(right[at320], lessThan(-2));
      expect(FxCurve.headroomDb(s), 0);
    });

    test('an equalizer band shows up around its frequency', () {
      final bands = List<double>.filled(kEqBands.length, 0)..[5] = 9; // 1 kHz
      final s = PlaybackSettings(eqEnabled: true, eqBands: bands);
      final left = FxCurve.left(s);
      final at1k = FxCurve.centers.indexWhere((c) => c > 900);
      expect(left[at1k], greaterThan(7));
      expect(left.first.abs(), lessThan(0.1));
      expect(FxCurve.headroomDb(s), closeTo(-5.4, 1e-9));
    });
  });
}
