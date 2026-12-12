import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Makes the audio fingerprint ("signature") Shazam matches songs with,
/// from 16 kHz mono 16-bit samples. Pure Dart, no I/O.
///
/// A port of the fingerprinting in shazamio-core
/// (https://github.com/shazamio/shazamio-core, MIT License, Copyright (c)
/// 2024 dotX12), which follows SongRec. The steps: a 2048-sample Hann
/// window moved 128 samples at a time, its power spectrum, each value
/// spread to its neighbours in frequency and time, then the bins that beat
/// their neighbourhood are kept as peaks in four frequency bands.
class ShazamSignature {
  ShazamSignature._();

  static const sampleRate = 16000;
  static const _frame = 2048;
  static const _hop = 128;
  static const _bins = _frame ~/ 2 + 1;
  static const _history = 256;
  static const _peakLag = 45;
  static const _referenceLag = 48;
  static const _frequencyNeighbours = [2, 3, 6, 9];
  static const _timeNeighbours = [4, 7, 14, 21, 28, 35, 42];
  static const _spreadBack = [1, 3, 6];
  static const _firstBin = 10;
  static const _lastBin = 1014;
  static const _minPower = 1.0 / 64.0;

  static Map<int, List<ShazamPeak>> peaks(Int16List samples) {
    final window = Float64List(_frame);
    for (var i = 0; i < _frame; i++) {
      final s = math.sin(math.pi * (i + 1) / (_frame + 1));
      window[i] = s * s;
    }
    final fft = RealFft(_frame);
    final buffer = Float64List(_frame);
    final power = List.generate(_history, (_) => Float64List(_bins));
    final spread = List.generate(_history, (_) => Float64List(_bins));
    var count = 0;
    int slot(int lag) => (count + _history - 1 - lag) % _history;
    final out = <int, List<ShazamPeak>>{};

    final hops = samples.length ~/ _hop;
    for (var h = 0; h < hops; h++) {
      final end = (h + 1) * _hop;
      for (var i = 0; i < _frame; i++) {
        final at = end - _frame + i;
        buffer[i] = at < 0 ? 0 : samples[at] * window[i];
      }
      final p = fft.power(buffer);
      for (var b = 0; b < _bins; b++) {
        p[b] = math.max(p[b] / 131072.0, 1e-10);
      }
      final s = Float64List.fromList(p);
      for (var b = 0; b < _bins - 2; b++) {
        s[b] = math.max(p[b], math.max(p[b + 1], p[b + 2]));
      }
      count++;
      for (final lag in _spreadBack) {
        final earlier = spread[slot(lag)];
        for (var b = 0; b < _bins; b++) {
          if (s[b] > earlier[b]) earlier[b] = s[b];
        }
      }
      power[slot(0)] = p;
      spread[slot(0)] = s;
      if (count > _peakLag) _pick(power, spread, count, slot, out);
    }
    return out;
  }

  static void _pick(
    List<Float64List> power,
    List<Float64List> spread,
    int count,
    int Function(int) slot,
    Map<int, List<ShazamPeak>> out,
  ) {
    final frame = count - 1 - _peakLag;
    final candidate = power[slot(_peakLag)];
    final reference = spread[slot(_referenceLag)];
    final around = [
      for (final d in _timeNeighbours) ...[spread[slot(_referenceLag - d)], spread[slot(_referenceLag + d)]],
    ];
    for (var bin = _firstBin; bin <= _lastBin; bin++) {
      final v = candidate[bin];
      final below = bin - 1;
      if (v < _minPower || v < reference[below]) continue;
      var beats = true;
      for (final d in _frequencyNeighbours) {
        if (!(v > reference[below - d] && v > reference[below + d])) {
          beats = false;
          break;
        }
      }
      if (!beats) continue;
      for (final f in around) {
        if (!(v > f[below])) {
          beats = false;
          break;
        }
      }
      if (!beats) continue;
      final magnitude = _logMagnitude(v);
      final before = _logMagnitude(candidate[bin - 1]);
      final after = _logMagnitude(candidate[bin + 1]);
      final curvature = magnitude * 2 - before - after;
      final shift = (after - before) * 32 / curvature;
      final offset = shift.isFinite ? shift.truncate() : 0;
      final refined = (bin * 64 + offset) & 0xffff;
      final hz = refined * 125 ~/ 1024;
      final band = _band(hz);
      if (band == null) continue;
      (out[band] ??= []).add(ShazamPeak(frame, magnitude.truncate() & 0xffff, refined));
    }
  }

  static double _logMagnitude(double power) => math.max(math.log(power), 1.0 / 64.0) * 1477.3 + 6144.0;

  static int? _band(int hz) => hz >= 250 && hz <= 519
      ? 0
      : hz >= 520 && hz <= 1449
          ? 1
          : hz >= 1450 && hz <= 3499
              ? 2
              : hz >= 3500 && hz <= 5500
                  ? 3
                  : null;

  static Uint8List encode(Map<int, List<ShazamPeak>> peaks, int sampleCount) {
    final body = BytesBuilder();
    void u32(BytesBuilder b, int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
    for (final band in (peaks.keys.toList()..sort())) {
      final enc = BytesBuilder();
      var previous = 0;
      for (final p in peaks[band]!) {
        var delta = p.frame - previous;
        if (delta >= 0xff) {
          enc.addByte(0xff);
          u32(enc, p.frame);
          delta = 0;
        }
        enc.addByte(delta);
        enc.add((ByteData(4)
              ..setUint16(0, p.magnitude, Endian.little)
              ..setUint16(2, p.refinedBin, Endian.little))
            .buffer
            .asUint8List());
        previous = p.frame;
      }
      final bytes = enc.takeBytes();
      u32(body, 0x60030040 + band);
      u32(body, bytes.length);
      body.add(bytes);
      final pad = (4 - bytes.length % 4) % 4;
      for (var i = 0; i < pad; i++) {
        body.addByte(0);
      }
    }
    final bodyBytes = body.takeBytes();
    final bodyLength = bodyBytes.length + 8;
    final header = BytesBuilder();
    for (final w in [
      0xcafe2580,
      0,
      bodyLength,
      0x94119c00,
      0,
      0,
      0,
      3 << 27, // 16 kHz
      0,
      0,
      sampleCount + sampleRate * 24 ~/ 100,
      0x007c0000,
      0x40000000,
      bodyLength,
    ]) {
      u32(header, w);
    }
    final out = Uint8List.fromList([...header.takeBytes(), ...bodyBytes]);
    final crc = crc32(Uint8List.sublistView(out, 8));
    ByteData.sublistView(out).setUint32(4, crc, Endian.little);
    return out;
  }

  static String dataUri(Int16List samples) =>
      'data:audio/vnd.shazam.sig;base64,${base64.encode(encode(peaks(samples), samples.length))}';

  static final _crcTable = List<int>.generate(256, (n) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    }
    return c;
  });

  static int crc32(Uint8List data) {
    var c = 0xffffffff;
    for (final b in data) {
      c = _crcTable[(c ^ b) & 0xff] ^ (c >>> 8);
    }
    return (c ^ 0xffffffff) & 0xffffffff;
  }
}

class ShazamPeak {
  final int frame;
  final int magnitude;
  final int refinedBin;
  const ShazamPeak(this.frame, this.magnitude, this.refinedBin);
}

/// [n] must be a power of two.
class RealFft {
  final int n;
  final Float64List _re;
  final Float64List _im;
  final Float64List _cos;
  final Float64List _sin;
  final Int32List _rev;

  RealFft(this.n)
      : _re = Float64List(n),
        _im = Float64List(n),
        _cos = Float64List(n ~/ 2),
        _sin = Float64List(n ~/ 2),
        _rev = Int32List(n) {
    for (var i = 0; i < n ~/ 2; i++) {
      _cos[i] = math.cos(-2 * math.pi * i / n);
      _sin[i] = math.sin(-2 * math.pi * i / n);
    }
    final bits = (math.log(n) / math.ln2).round();
    for (var i = 0; i < n; i++) {
      var r = 0;
      for (var b = 0; b < bits; b++) {
        r |= ((i >> b) & 1) << (bits - 1 - b);
      }
      _rev[i] = r;
    }
  }

  Float64List power(Float64List input) {
    for (var i = 0; i < n; i++) {
      _re[_rev[i]] = input[i];
      _im[_rev[i]] = 0;
    }
    for (var size = 2; size <= n; size <<= 1) {
      final half = size >> 1;
      final step = n ~/ size;
      for (var start = 0; start < n; start += size) {
        for (var k = 0; k < half; k++) {
          final wr = _cos[k * step];
          final wi = _sin[k * step];
          final a = start + k;
          final b = a + half;
          final tr = _re[b] * wr - _im[b] * wi;
          final ti = _re[b] * wi + _im[b] * wr;
          _re[b] = _re[a] - tr;
          _im[b] = _im[a] - ti;
          _re[a] += tr;
          _im[a] += ti;
        }
      }
    }
    final out = Float64List(n ~/ 2 + 1);
    for (var i = 0; i <= n ~/ 2; i++) {
      out[i] = _re[i] * _re[i] + _im[i] * _im[i];
    }
    return out;
  }
}
