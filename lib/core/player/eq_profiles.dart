import 'dart:convert';
import 'dart:math' as math;

const kEqBands = <int>[31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];

const kEqMaxDb = 12.0;

class EqProfile {
  final String name;

  final List<double> bands;

  /// Bass boost 0..1 and 3D width 0..1; null leaves the knob as it is when
  /// the profile is applied (imported curves have no knobs).
  final double? bass;
  final double? width;

  const EqProfile({required this.name, required this.bands, this.bass, this.width});

  EqProfile copyWith({String? name}) =>
      EqProfile(name: name ?? this.name, bands: bands, bass: bass, width: width);

  Map<String, dynamic> toJson() => {
        'name': name,
        'bands': [for (final g in bands) double.parse(g.toStringAsFixed(1))],
        'bass': ?bass,
        'width': ?width,
      };

  static EqProfile? fromJson(Object? j) {
    if (j is! Map) return null;
    final name = j['name'];
    final bands = j['bands'];
    if (name is! String || name.trim().isEmpty || bands is! List || bands.length != kEqBands.length) {
      return null;
    }
    if (bands.any((b) => b is! num)) return null;
    double? knob(Object? v) => v is num ? v.toDouble().clamp(0.0, 1.0) : null;
    return EqProfile(
      name: name.trim(),
      bands: [for (final b in bands) _clampDb((b as num).toDouble())],
      bass: knob(j['bass']),
      width: knob(j['width']),
    );
  }

  static String encodeList(List<EqProfile> profiles) =>
      jsonEncode([for (final p in profiles) p.toJson()]);

  static List<EqProfile> decodeList(String? s) {
    if (s == null || s.isEmpty) return const [];
    try {
      final j = jsonDecode(s);
      if (j is! List) return const [];
      return [for (final e in j) ?EqProfile.fromJson(e)];
    } catch (_) {
      return const [];
    }
  }
}

double _clampDb(double db) => (db.clamp(-kEqMaxDb, kEqMaxDb) * 10).roundToDouble() / 10;

const kEqExportType = 'flipside-eq-profiles';

String exportEqProfiles(List<EqProfile> profiles) => const JsonEncoder.withIndent('  ').convert({
      'type': kEqExportType,
      'version': 1,
      'profiles': [for (final p in profiles) p.toJson()],
    });

/// Reads equalizer profiles from a file's text.
///
/// Understands:
/// - Flipside's own export (one or many profiles),
/// - `GraphicEQ:` curves (AutoEq, Wavelet, Equalizer APO's graphic EQ),
/// - Equalizer APO parametric filters (`Filter 1: ON PK Fc 105 Hz Gain 3.4 dB
///   Q 0.70`, also low/high shelves), the format AutoEq's ParametricEQ.txt
///   and FixedBandEQ.txt use,
/// - ten plain numbers, one gain per band.
///
/// Curves are sampled at the ten band frequencies and clamped to ±12 dB.
/// [fileName] names a profile that has no name of its own. Throws a
/// [FormatException] with a readable message when nothing usable is found.
List<EqProfile> parseEqProfiles(String text, {String? fileName}) {
  final t = text.trim().replaceFirst('﻿', '');
  if (t.isEmpty) throw const FormatException('The file is empty');
  final name = _nameFromFile(fileName);

  if (t.startsWith('{') || t.startsWith('[')) return _fromJson(t, name);

  final graphic = RegExp(r'^\s*GraphicEQ\s*:(.*)$', multiLine: true, caseSensitive: false)
      .firstMatch(t);
  if (graphic != null) {
    return [EqProfile(name: name, bands: _normalize(_fromGraphic(graphic.group(1)!)))];
  }

  if (RegExp(r'^\s*Filter\s*\d*\s*:', multiLine: true, caseSensitive: false).hasMatch(t)) {
    return [EqProfile(name: name, bands: _normalize(_fromParametric(t)))];
  }

  final numbers = RegExp(r'-?\d+(?:\.\d+)?').allMatches(t).map((m) => double.parse(m.group(0)!));
  final letters = RegExp(r'[A-Za-z]').hasMatch(t);
  if (!letters && numbers.length == kEqBands.length) {
    return [EqProfile(name: name, bands: [for (final g in numbers) _clampDb(g)])];
  }
  throw const FormatException('Not an equalizer profile this app can read');
}

String _nameFromFile(String? fileName) {
  var n = (fileName ?? '').trim();
  final dot = n.lastIndexOf('.');
  if (dot > 0) n = n.substring(0, dot);
  // AutoEq names files "<Headphone> GraphicEQ.txt" and so on.
  n = n
      .replaceAll(RegExp(r'\s*(GraphicEQ|ParametricEQ|FixedBandEQ)\s*$', caseSensitive: false), '')
      .replaceAll(RegExp(r'^flipside-eq-?', caseSensitive: false), '')
      .replaceAll('_', ' ')
      .trim();
  return n.isEmpty ? 'Imported' : n;
}

List<EqProfile> _fromJson(String t, String fallbackName) {
  final Object? j;
  try {
    j = jsonDecode(t);
  } catch (_) {
    throw const FormatException('The file is not valid JSON');
  }
  if (j is Map && j['type'] == 'flipside-backup') {
    throw const FormatException(
        'This is a settings backup. Restore it from Settings → Backup instead');
  }
  final list = j is Map && j['profiles'] is List
      ? j['profiles'] as List
      : j is List
          ? j
          : [j];
  final out = <EqProfile>[];
  for (final e in list) {
    final p = EqProfile.fromJson(e is Map && e['name'] == null ? {...e, 'name': fallbackName} : e);
    if (p != null) out.add(p);
  }
  if (out.isEmpty) throw const FormatException('No equalizer profiles in this file');
  return out;
}

/// `GraphicEQ: 20 -1.2; 21 -1.3; ...` sampled at each band (linear between
/// points on a log-frequency axis).
List<double> _fromGraphic(String data) {
  final points = <(double, double)>[];
  for (final pair in data.split(';')) {
    final parts = pair.trim().split(RegExp(r'\s+'));
    if (parts.length < 2) continue;
    final f = double.tryParse(parts[0]);
    final g = double.tryParse(parts[1]);
    if (f != null && g != null && f > 0) points.add((f, g));
  }
  if (points.length < 2) throw const FormatException('The GraphicEQ curve has too few points');
  points.sort((a, b) => a.$1.compareTo(b.$1));
  double at(double f) {
    if (f <= points.first.$1) return points.first.$2;
    if (f >= points.last.$1) return points.last.$2;
    for (var i = 1; i < points.length; i++) {
      final (f1, g1) = points[i];
      if (f <= f1) {
        final (f0, g0) = points[i - 1];
        final x = (math.log(f) - math.log(f0)) / (math.log(f1) - math.log(f0));
        return g0 + (g1 - g0) * x;
      }
    }
    return points.last.$2;
  }

  return [for (final f in kEqBands) at(f.toDouble())];
}

/// Equalizer APO filters: the summed response of every enabled peak and
/// shelf filter, measured at each band.
List<double> _fromParametric(String t) {
  final filter = RegExp(
    r'^\s*Filter\s*\d*\s*:\s*ON\s+(\w+)\s+Fc\s+([\d.]+)\s*Hz(?:\s+Gain\s+(-?[\d.]+)\s*dB)?(?:\s+Q\s+([\d.]+))?',
    multiLine: true,
    caseSensitive: false,
  );
  final response = List<double>.filled(kEqBands.length, 0);
  var used = 0;
  for (final m in filter.allMatches(t)) {
    final type = m.group(1)!.toUpperCase();
    final fc = double.tryParse(m.group(2)!) ?? 0;
    final gain = double.tryParse(m.group(3) ?? '') ?? 0;
    final q = double.tryParse(m.group(4) ?? '') ?? 0.707;
    final kind = switch (type) {
      'PK' || 'PEQ' || 'MODAL' => _Biquad.peak,
      'LS' || 'LSC' || 'LSQ' => _Biquad.lowShelf,
      'HS' || 'HSC' || 'HSQ' => _Biquad.highShelf,
      _ => null, // pass filters, notches: no gain to carry over
    };
    if (kind == null || fc <= 0 || gain == 0) continue;
    used++;
    for (var i = 0; i < kEqBands.length; i++) {
      response[i] += _biquadDb(kind, fc, gain, q, kEqBands[i].toDouble());
    }
  }
  if (used == 0) throw const FormatException('No usable filters in this file');
  return response;
}

enum _Biquad { peak, lowShelf, highShelf }

/// Gain in dB at [f] of an RBJ-cookbook biquad at 48 kHz.
double _biquadDb(_Biquad kind, double fc, double gainDb, double q, double f) {
  const fs = 48000.0;
  final a = math.pow(10, gainDb / 40).toDouble();
  final w0 = 2 * math.pi * fc / fs;
  final alpha = math.sin(w0) / (2 * q);
  final cw = math.cos(w0);
  double b0, b1, b2, a0, a1, a2;
  switch (kind) {
    case _Biquad.peak:
      b0 = 1 + alpha * a;
      b1 = -2 * cw;
      b2 = 1 - alpha * a;
      a0 = 1 + alpha / a;
      a1 = -2 * cw;
      a2 = 1 - alpha / a;
    case _Biquad.lowShelf:
      final s = 2 * math.sqrt(a) * alpha;
      b0 = a * ((a + 1) - (a - 1) * cw + s);
      b1 = 2 * a * ((a - 1) - (a + 1) * cw);
      b2 = a * ((a + 1) - (a - 1) * cw - s);
      a0 = (a + 1) + (a - 1) * cw + s;
      a1 = -2 * ((a - 1) + (a + 1) * cw);
      a2 = (a + 1) + (a - 1) * cw - s;
    case _Biquad.highShelf:
      final s = 2 * math.sqrt(a) * alpha;
      b0 = a * ((a + 1) + (a - 1) * cw + s);
      b1 = -2 * a * ((a - 1) + (a + 1) * cw);
      b2 = a * ((a + 1) + (a - 1) * cw - s);
      a0 = (a + 1) - (a - 1) * cw + s;
      a1 = 2 * ((a - 1) - (a + 1) * cw);
      a2 = (a + 1) - (a - 1) * cw - s;
  }
  // |H(e^jw)| at the measured frequency.
  final w = 2 * math.pi * f / fs;
  double mag(double c0, double c1, double c2) {
    final re = c0 + c1 * math.cos(w) + c2 * math.cos(2 * w);
    final im = -(c1 * math.sin(w) + c2 * math.sin(2 * w));
    return math.sqrt(re * re + im * im);
  }

  return 20 * math.log(mag(b0, b1, b2) / mag(a0, a1, a2)) / math.ln10;
}

/// Clamps to the fader range. A curve that sits entirely below 0 dB (files
/// made for players without headroom handling) is lifted so its top is at
/// 0 dB: the shape is what matters, and the player adds its own headroom.
List<double> _normalize(List<double> gains) {
  final top = gains.reduce(math.max);
  final lift = top < 0 ? -top : 0.0;
  return [for (final g in gains) _clampDb(g + lift)];
}
