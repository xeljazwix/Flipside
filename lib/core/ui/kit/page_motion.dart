import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../theme/neumorphic_theme.dart';
import '../screen_shape.dart';
import 'motion_level.dart';

/// Page motion for the whole app.
///
/// Opening a page is a "soft lift": the new page rises a little from below
/// as a card with the screen's rounded corners, grows to full size and
/// settles flat, while the page under it sinks back and dims, as if pressed
/// into the surface. Closing plays the same path in reverse, quicker. Tabs
/// use a short fade-through instead, since they are siblings, not layers.
/// With the system's reduced motion setting both become a plain fade.
class PageMotion {
  PageMotion._();

  static Page<void> lift(GoRouterState s, Widget child) => CustomTransitionPage(
        key: s.pageKey,
        child: child,
        transitionDuration: NeuTheme.animPageIn,
        reverseTransitionDuration: NeuTheme.animPageOut,
        transitionsBuilder: (context, a, sa, child) => SoftLift(
          animation: a,
          secondaryAnimation: sa,
          child: child,
        ),
      );

  static Page<void> tab(GoRouterState s, Widget child) => CustomTransitionPage(
        key: s.pageKey,
        child: child,
        transitionDuration: NeuTheme.animTab,
        reverseTransitionDuration: NeuTheme.animTab,
        transitionsBuilder: (context, a, sa, child) =>
            FadeThrough(animation: a, child: child),
      );
}

/// The opening and closing motion of a page, and how the page beneath it
/// reacts. Used by go_router pages and, through [SoftLiftTransitionsBuilder],
/// by plain `MaterialPageRoute`s.
class SoftLift extends StatelessWidget {
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  const SoftLift({
    super.key,
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final motion = MotionLevel.of(context);
    if (motion == MotionLevel.off) return child;
    if (motion == MotionLevel.reduced) {
      return FadeTransition(opacity: animation, child: child);
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = ScreenShape.cornerRadius > 0 ? ScreenShape.cornerRadius : 28.0;

    final enter = CurvedAnimation(
      parent: animation,
      curve: NeuTheme.pageEnterCurve,
      reverseCurve: NeuTheme.pageExitCurve,
    );
    final under = CurvedAnimation(
      parent: secondaryAnimation,
      curve: NeuTheme.pageEnterCurve,
      reverseCurve: NeuTheme.pageExitCurve,
    );
    // Opacity leads the movement, so the page is solid before it settles.
    final fade = CurvedAnimation(
      parent: animation,
      curve: const Interval(0, 0.3, curve: Curves.easeOut),
      reverseCurve: const Interval(0.55, 1, curve: Curves.easeIn),
    );

    return AnimatedBuilder(
      animation: Listenable.merge([enter, under]),
      child: child,
      builder: (context, child) {
        final t = enter.value;
        final s = under.value;
        Widget page = child!;

        // This page sinking back while another lifts above it.
        if (s > 0) {
          page = Transform.translate(
            offset: Offset(0, -24 * s),
            child: Transform.scale(
              scale: 1 - 0.07 * s,
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  page,
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: (dark ? 0.42 : 0.18) * s),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        // This page lifting in: a rounded card that settles flat.
        if (t < 1) {
          final height = MediaQuery.sizeOf(context).height;
          page = Transform.translate(
            offset: Offset(0, height * 0.1 * (1 - t)),
            child: Transform.scale(
              scale: 0.9 + 0.1 * t,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius * math.min(1, (1 - t) * 1.4)),
                child: page,
              ),
            ),
          );
        }
        return page;
      },
    ).fadedBy(fade);
  }
}

/// Tabs: the old one fades away, the new one fades in while growing from
/// just under full size.
class FadeThrough extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;
  const FadeThrough({super.key, required this.animation, required this.child});

  @override
  Widget build(BuildContext context) {
    final motion = MotionLevel.of(context);
    if (motion == MotionLevel.off) return child;
    if (motion == MotionLevel.reduced) {
      return FadeTransition(opacity: animation, child: child);
    }
    final fade = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.2, 1, curve: Curves.easeOut),
      reverseCurve: const Interval(0.5, 1, curve: Curves.easeIn),
    );
    final grow = CurvedAnimation(parent: animation, curve: NeuTheme.pageEnterCurve);
    return FadeTransition(
      opacity: fade,
      child: ScaleTransition(
        scale: Tween(begin: 0.965, end: 1.0).animate(grow),
        child: child,
      ),
    );
  }
}

/// Gives `MaterialPageRoute`s (the sign-in screens) the same motion as the
/// rest of the app.
class SoftLiftTransitionsBuilder extends PageTransitionsBuilder {
  const SoftLiftTransitionsBuilder();

  @override
  Duration get transitionDuration => NeuTheme.animPageIn;

  @override
  Duration get reverseTransitionDuration => NeuTheme.animPageOut;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      SoftLift(animation: animation, secondaryAnimation: secondaryAnimation, child: child);
}

extension on Widget {
  Widget fadedBy(Animation<double> opacity) => FadeTransition(opacity: opacity, child: this);
}
