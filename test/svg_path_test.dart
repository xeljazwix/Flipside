import 'dart:ui';

import 'package:flipside/core/ui/kit/source_badge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses absolute, relative and smooth curve commands', () {
    final p = parseSvgPath('M12 0C5.4 0 0 5.4 0 12s5.4 12 12 12 12-5.4 12-12S18.66 0 12 0z');
    final b = p.getBounds();
    expect(b.left, closeTo(0, 0.01));
    expect(b.top, closeTo(0, 0.01));
    expect(b.right, closeTo(24, 0.01));
    expect(b.bottom, closeTo(24, 0.01));
    expect(p.contains(const Offset(12, 12)), isTrue);
  });

  test('lines, H and V, and implicit linetos after M', () {
    final p = parseSvgPath('M2 2 10 2V10H2z');
    expect(p.getBounds(), const Rect.fromLTRB(2, 2, 10, 10));
  });

  test('YouTube Music mark: the triangle is a hole, the inner disc is filled', () {
    final p = parseSvgPath(
        'M12 0C5.376 0 0 5.376 0 12s5.376 12 12 12 12-5.376 12-12S18.624 0 12 0zm0 19.104c-3.924 0-7.104-3.18-7.104-7.104S8.076 4.896 12 4.896s7.104 3.18 7.104 7.104-3.18 7.104-7.104 7.104zm0-13.332c-3.432 0-6.228 2.796-6.228 6.228S8.568 18.228 12 18.228s6.228-2.796 6.228-6.228S15.432 5.772 12 5.772zM9.684 15.54V8.46L15.816 12l-6.132 3.54z');
    expect(p.contains(const Offset(2, 12)), isTrue); // red rim
    expect(p.contains(const Offset(12, 12)), isFalse); // white triangle
    expect(p.contains(const Offset(7, 12)), isTrue); // red inner disc
  });
}
