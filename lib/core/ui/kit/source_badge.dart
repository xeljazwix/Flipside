import 'package:flutter/material.dart';

import '../../models/music_models.dart';
import '../../theme/neumorphic_theme.dart';

Color sourceColor(FlipSource s) => switch (s) {
  FlipSource.youtube => const Color(0xFFFF0033),
  FlipSource.spotify => const Color(0xFF1ED760),
};

String sourceName(FlipSource s) => switch (s) {
  FlipSource.youtube => 'YouTube Music',
  FlipSource.spotify => 'Spotify',
};

FlipSource sourceOf(Object item) => switch (item) {
  FlipTrack t => t.source,
  FlipAlbum a => a.source,
  FlipPlaylist p => p.source,
  FlipArtist r => r.source,
  _ => FlipSource.youtube,
};

/// A service's round logo mark, drawn from its official icon path (no
/// bitmap assets).
class ServiceLogo extends StatelessWidget {
  final FlipSource source;
  final double size;

  final bool muted;

  const ServiceLogo({super.key, required this.source, this.size = 28, this.muted = false});

  @override
  Widget build(BuildContext context) {
    final base = muted ? NeuTheme.onSurfaceVariant(context) : sourceColor(source);
    final inner = muted
        ? null
        : switch (source) {
            FlipSource.spotify => Colors.black,
            FlipSource.youtube => Colors.white,
          };
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _LogoPainter(source, base, inner)),
    );
  }
}

/// The services' official icon shapes (24×24 single paths, as published by
/// Simple Icons). The marks are holes in the colored disc.
const _spotifyPath =
    'M12 0C5.4 0 0 5.4 0 12s5.4 12 12 12 12-5.4 12-12S18.66 0 12 0zm5.521 17.34c-.24.359-.66.48-1.021.24-2.82-1.74-6.36-2.101-10.561-1.141-.418.122-.779-.179-.899-.539-.12-.421.18-.78.54-.9 4.56-1.021 8.52-.6 11.64 1.32.42.18.479.659.301 1.02zm1.44-3.3c-.301.42-.841.6-1.262.3-3.239-1.98-8.159-2.58-11.939-1.38-.479.12-1.02-.12-1.14-.6-.12-.48.12-1.021.6-1.141C9.6 9.9 15 10.561 18.72 12.84c.361.181.54.78.241 1.2zm.12-3.36C15.24 8.4 8.82 8.16 5.16 9.301c-.6.179-1.2-.181-1.38-.721-.18-.601.18-1.2.72-1.381 4.26-1.26 11.28-1.02 15.721 1.621.539.3.719 1.02.419 1.56-.299.421-1.02.599-1.559.3z';
const _youtubeMusicPath =
    'M12 0C5.376 0 0 5.376 0 12s5.376 12 12 12 12-5.376 12-12S18.624 0 12 0zm0 19.104c-3.924 0-7.104-3.18-7.104-7.104S8.076 4.896 12 4.896s7.104 3.18 7.104 7.104-3.18 7.104-7.104 7.104zm0-13.332c-3.432 0-6.228 2.796-6.228 6.228S8.568 18.228 12 18.228s6.228-2.796 6.228-6.228S15.432 5.772 12 5.772zM9.684 15.54V8.46L15.816 12l-6.132 3.54z';

final Map<FlipSource, Path> _logoPaths = {
  FlipSource.spotify: parseSvgPath(_spotifyPath),
  FlipSource.youtube: parseSvgPath(_youtubeMusicPath),
};

class _LogoPainter extends CustomPainter {
  final FlipSource source;
  final Color color;

  /// Color showing through the mark's holes (Spotify's black waves,
  /// YouTube Music's white ring and triangle); null leaves them clear.
  final Color? inner;
  _LogoPainter(this.source, this.color, this.inner);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 24;
    canvas.save();
    canvas.translate((size.width - 24 * s) / 2, (size.height - 24 * s) / 2);
    canvas.scale(s);
    if (inner != null) {
      canvas.drawCircle(const Offset(12, 12), 11.4, Paint()..color = inner!);
    }
    canvas.drawPath(
      _logoPaths[source]!,
      Paint()
        ..color = color
        ..isAntiAlias = true,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LogoPainter old) =>
      old.source != source || old.color != color || old.inner != inner;
}

/// Parses SVG path data (M L H V C S Q T A Z, absolute and relative) into a
/// [Path]. Enough for icon paths.
Path parseSvgPath(String d) {
  final path = Path();
  final tokens = RegExp(
    r'[MmLlHhVvCcSsQqTtAaZz]|[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?',
  ).allMatches(d).map((m) => m.group(0)!).toList();
  var i = 0;
  var cmd = '';
  double x = 0, y = 0, startX = 0, startY = 0;
  double? lastCx, lastCy; // last control point, for S / T
  String prev = '';

  bool isCmd(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
  double n() => double.parse(tokens[i++]);

  // Arc flags are single digits and minified paths run them together with
  // the next number ("0 01.07" is flags 0, 1 and then .07).
  bool flag() {
    final t = tokens[i];
    if (t.length == 1) {
      i++;
      return t == '1';
    }
    tokens[i] = t.substring(1);
    return t[0] == '1';
  }

  while (i < tokens.length) {
    if (isCmd(tokens[i])) {
      cmd = tokens[i++];
    } else if (cmd == 'M') {
      cmd = 'L'; // extra pairs after a moveto are linetos
    } else if (cmd == 'm') {
      cmd = 'l';
    }
    final rel = cmd == cmd.toLowerCase();
    final ox = rel ? x : 0.0, oy = rel ? y : 0.0;
    switch (cmd.toUpperCase()) {
      case 'M':
        x = ox + n();
        y = oy + n();
        startX = x;
        startY = y;
        path.moveTo(x, y);
      case 'L':
        x = ox + n();
        y = oy + n();
        path.lineTo(x, y);
      case 'H':
        x = (rel ? x : 0) + n();
        path.lineTo(x, y);
      case 'V':
        y = (rel ? y : 0) + n();
        path.lineTo(x, y);
      case 'C':
        final x1 = ox + n(), y1 = oy + n(), x2 = ox + n(), y2 = oy + n();
        x = ox + n();
        y = oy + n();
        path.cubicTo(x1, y1, x2, y2, x, y);
        lastCx = x2;
        lastCy = y2;
      case 'S':
        final smooth = 'CS'.contains(prev.toUpperCase()) && lastCx != null;
        final x1 = smooth ? 2 * x - lastCx : x, y1 = smooth ? 2 * y - lastCy! : y;
        final x2 = ox + n(), y2 = oy + n();
        x = ox + n();
        y = oy + n();
        path.cubicTo(x1, y1, x2, y2, x, y);
        lastCx = x2;
        lastCy = y2;
      case 'Q':
        final x1 = ox + n(), y1 = oy + n();
        x = ox + n();
        y = oy + n();
        path.quadraticBezierTo(x1, y1, x, y);
        lastCx = x1;
        lastCy = y1;
      case 'T':
        final smooth = 'QT'.contains(prev.toUpperCase()) && lastCx != null;
        final x1 = smooth ? 2 * x - lastCx : x, y1 = smooth ? 2 * y - lastCy! : y;
        x = ox + n();
        y = oy + n();
        path.quadraticBezierTo(x1, y1, x, y);
        lastCx = x1;
        lastCy = y1;
      case 'A':
        final rx = n(), ry = n(), rotation = n();
        final large = flag(), sweep = flag();
        x = ox + n();
        y = oy + n();
        path.arcToPoint(
          Offset(x, y),
          radius: Radius.elliptical(rx, ry),
          rotation: rotation,
          largeArc: large,
          clockwise: sweep,
        );
      case 'Z':
        path.close();
        x = startX;
        y = startY;
      default:
        i++; // unsupported command: skip its number
    }
    prev = cmd;
  }
  return path;
}

/// Small corner badge marking an item from Spotify (YouTube is the default
/// and has none).
class SourceBadge extends StatelessWidget {
  final FlipSource source;
  final double size;

  final bool always;
  const SourceBadge({super.key, required this.source, this.size = 20, this.always = false});

  @override
  Widget build(BuildContext context) {
    if (source == FlipSource.youtube && !always) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: NeuTheme.surface(context),
        shape: BoxShape.circle,
        boxShadow: NeuTheme.raisedOn(NeuTheme.surface(context), intensity: 0.6, distance: 2),
      ),
      child: Tooltip(
        message: 'From ${sourceName(source)}',
        child: ServiceLogo(source: source, size: size),
      ),
    );
  }
}
