import 'package:flutter/material.dart';

import '../../theme/neumorphic_theme.dart';
import 'source_badge.dart';

/// Official Dolby double-D mark (Simple Icons geometry, 24 x 16.872 bounds).
class DolbyIcon extends StatelessWidget {
  /// Height of the icon in logical pixels; width follows the exact 24:16.872 ratio.
  final double size;
  final Color? color;

  const DolbyIcon({
    super.key,
    this.size = 13,
    this.color,
  });

  static const _viewWidth = 24.0;
  static const _viewHeight = 16.872;
  static const _topOffset = 3.564;

  static final Path _path = parseSvgPath(
    'M0 3.564v16.872h2.488c4.648 0 8.438-3.788 8.438-8.436s-3.79-8.436-8.438-8.436H0z'
    'm21.512 0c-4.648 0-8.438 3.788-8.438 8.436s3.79 8.436 8.438 8.436H24V3.564h-2.488z',
  );

  @override
  Widget build(BuildContext context) {
    final c = color ?? NeuTheme.onSurfaceVariant(context);
    return SizedBox(
      width: size * (_viewWidth / _viewHeight),
      height: size,
      child: CustomPaint(
        painter: _DolbyPainter(c),
      ),
    );
  }
}

class _DolbyPainter extends CustomPainter {
  final Color color;
  const _DolbyPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = (size.width / DolbyIcon._viewWidth)
        .clamp(0.0, size.height / DolbyIcon._viewHeight);
    canvas.save();
    canvas.translate(
      (size.width - DolbyIcon._viewWidth * scale) / 2,
      (size.height - DolbyIcon._viewHeight * scale) / 2 - DolbyIcon._topOffset * scale,
    );
    canvas.scale(scale);
    canvas.drawPath(
      DolbyIcon._path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DolbyPainter old) => old.color != color;
}
