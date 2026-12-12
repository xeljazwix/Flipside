import 'package:flipside/core/theme/neumorphic_theme.dart';
import 'dart:ui' show Color;
import 'package:flutter_test/flutter_test.dart';

void main() {
  const dark = Color(0xFF161821);
  const white = Color(0xFFFFFFFF);

  // Luminances computed by hand with the WCAG formula.
  test('saturated mid-tone accents get a white icon', () {
    expect(NeuTheme.onAccent(const Color(0xFFFF8040)), white); // 0.371
    expect(NeuTheme.onAccent(const Color(0xFFE05555)), white);
    expect(NeuTheme.onAccent(const Color(0xFF1E3A8A)), white);
  });

  test('light accents get a dark icon', () {
    expect(NeuTheme.onAccent(const Color(0xFFFFFF00)), dark); // 0.928
    expect(NeuTheme.onAccent(const Color(0xFFFFFFFF)), dark);
  });
}
