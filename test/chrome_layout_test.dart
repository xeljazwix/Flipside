import 'package:flipside/core/theme/appearance_provider.dart';
import 'package:flipside/core/ui/widgets/liquid_chrome.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const size = Size(400, 800);
  const pad = EdgeInsets.only(bottom: 20);
  // Bottom edge of the chrome: 800 - 20 - 12.
  const bottom = 768.0;

  test('the full nav spans the width above the bottom edge', () {
    const l = ChromeLayout(size, pad);
    expect(l.nav, const Rect.fromLTRB(20, bottom - 66, 380, bottom));
    expect(l.dock, bottom - 66);
  });

  // Compact row: 400 - 40 - 10 = 350 split 70 % (245) nav, 30 % (105) mini.
  test('compact with nothing playing: a slim centered pill', () {
    const l = ChromeLayout(size, pad, compact: 1, presence: 0);
    expect(l.nav.left, closeTo(77.5, 1e-9));
    expect(l.nav.right, closeTo(322.5, 1e-9));
    expect(l.nav.top, bottom - 52);
  });

  test('compact while playing: 70 % nav, 30 % mini player, the same for every style', () {
    const l = ChromeLayout(size, pad, compact: 1);
    expect(l.nav.left, 20);
    expect(l.nav.right, closeTo(265, 1e-9));
    expect(l.inline.left, closeTo(275, 1e-9));
    expect(l.inline.right, 380);
    expect(l.inline.height, 52);
    for (final style in MiniPlayerStyle.values) {
      expect(l.rest(style), l.inline, reason: '$style');
    }
    expect(l.island(0).outerRect, l.inline);
    expect(l.unfolded.rest(MiniPlayerStyle.island).bottom, bottom - 66 - 12);
    final inside = chromeShape(l, MiniPlayerStyle.insideNav, 1);
    expect(inside.nav!.outerRect, l.nav);
    expect(inside.mini!.outerRect, l.inline);
  });

  group('Sonar orb', () {
    test('full nav: the orb sits detached at the right end of the row', () {
      const l = ChromeLayout(size, pad, sonar: 1);
      expect(l.nav, const Rect.fromLTRB(20, bottom - 66, 380 - 66 - 10, bottom));
      expect(l.orb, const Rect.fromLTRB(380 - 66, bottom - 66, 380, bottom));
      final shape = chromeShape(l, MiniPlayerStyle.floating, 1);
      expect(shape.orb!.outerRect, l.orb);
      expect(shape.orb!.tlRadiusX, 33);
      expect(shape.parts, hasLength(3));
    });

    test('compact while playing: nav and orb share the 70 %, the mini player keeps its 30 %', () {
      const l = ChromeLayout(size, pad, compact: 1, sonar: 1);
      expect(l.nav.left, 20);
      expect(l.nav.right, closeTo(265 - 52 - 10, 1e-9));
      expect(l.orb.left, closeTo(265 - 52, 1e-9));
      expect(l.orb.right, closeTo(265, 1e-9));
      expect(l.orb.height, 52);
      expect(l.inline.left, closeTo(275, 1e-9));
      for (final style in MiniPlayerStyle.values) {
        final s = chromeShape(l, style, 1);
        expect(s.orb!.outerRect.overlaps(s.mini?.outerRect ?? Rect.zero), isFalse, reason: '$style');
      }
    });

    test('compact with nothing playing: the pair stays centered', () {
      const l = ChromeLayout(size, pad, compact: 1, presence: 0, sonar: 1);
      expect(l.nav.left, closeTo(77.5, 1e-9));
      expect(l.orb.right, closeTo(322.5, 1e-9));
    });

    test('inside-nav: the bar spans the nav only, the orb stays beside it', () {
      const l = ChromeLayout(size, pad, sonar: 1);
      final s = chromeShape(l, MiniPlayerStyle.insideNav, 1);
      expect(s.nav!.right, l.nav.right);
      expect(s.orb!.left, greaterThan(s.nav!.right));
    });

    test('switched off or hidden: no orb', () {
      expect(chromeShape(const ChromeLayout(size, pad), MiniPlayerStyle.island, 1).orb, isNull);
      expect(chromeShape(const ChromeLayout(size, pad, sonar: 1, hide: 1), MiniPlayerStyle.island, 1).orb,
          isNull);
      const half = ChromeLayout(size, pad, sonar: 0.5);
      expect(half.orb.width, 33);
      expect(half.nav.right, closeTo(380 - 38, 1e-9));
    });
  });

  test('the fold is off while the nav is hidden', () {
    const l = ChromeLayout(size, pad, compact: 1, hide: 1);
    expect(l.c, 0);
    expect(l.rest(MiniPlayerStyle.floating).bottom, bottom - 14);
  });

  test('hidden: the nav leaves the screen and the mini player rests at the bottom', () {
    const l = ChromeLayout(size, pad, hide: 1);
    expect(l.nav.top, greaterThan(size.height));
    expect(l.dock, bottom);
    for (final style in MiniPlayerStyle.values) {
      final shape = chromeShape(
        ChromeLayout(size, pad, hide: 1),
        style,
        1,
      );
      final rects = [?shape.nav, ?shape.mini];
      expect(rects, isNotEmpty, reason: '$style');
      for (final r in rects) {
        expect(r.bottom, lessThanOrEqualTo(bottom + 0.001), reason: '$style');
      }
    }
  });

  test('hidden with nothing playing draws no chrome', () {
    for (final style in MiniPlayerStyle.values) {
      final shape = chromeShape(
        ChromeLayout(size, pad, hide: 1),
        style,
        0,
      );
      expect(shape.nav, isNull, reason: '$style');
      expect(shape.mini, isNull, reason: '$style');
    }
  });
}
