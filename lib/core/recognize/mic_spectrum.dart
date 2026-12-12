import 'dart:math' as math;
import 'dart:typed_data';

import 'shazam_signature.dart';

class MicSpectrum {
  /// Samples per analysis (64 ms at 16 kHz).
  static const size = 1024;

  static const low = 80.0;
  static const high = 6000.0;

  final int count;
  final RealFft _fft = RealFft(size);
  final Float64List _window = Float64List(size);
  final Float64List _frame = Float64List(size);
  final List<(int, int)> _ranges;

  MicSpectrum({this.count = 48}) : _ranges = ranges(count) {
    for (var i = 0; i < size; i++) {
      final s = math.sin(math.pi * (i + 0.5) / size);
      _window[i] = s * s;
    }
  }

  static List<(int, int)> ranges(int count) {
    const binHz = ShazamSignature.sampleRate / size;
    final out = <(int, int)>[];
    var previous = 0;
    for (var b = 0; b < count; b++) {
      final f0 = low * math.pow(high / low, b / count);
      final f1 = low * math.pow(high / low, (b + 1) / count);
      final first = math.max(previous, (f0 / binHz).floor());
      final last = math.max(first + 1, (f1 / binHz).ceil());
      out.add((first, last));
      previous = last;
    }
    return out;
  }

  Float64List bands(Int16List samples) {
    final start = samples.length - size;
    for (var i = 0; i < size; i++) {
      final at = start + i;
      _frame[i] = at < 0 ? 0 : samples[at] / 32768.0 * _window[i];
    }
    final power = _fft.power(_frame);
    final out = Float64List(count);
    for (var b = 0; b < count; b++) {
      final (first, last) = _ranges[b];
      var peak = 0.0;
      for (var k = first; k < last && k < power.length; k++) {
        if (power[k] > peak) peak = power[k];
      }
      // A full-scale sine gives about (size / 4)^2. A phone's microphone
      // hears music across a room around 30 to 50 dB below that, and a
      // quiet room about 85 dB below.
      final db = 10 * math.log(peak / ((size / 4) * (size / 4)) + 1e-12) / math.ln10;
      out[b] = ((db + 85) / 55).clamp(0.0, 1.0);
    }
    return out;
  }
}
