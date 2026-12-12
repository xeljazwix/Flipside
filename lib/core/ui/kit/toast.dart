import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/neumorphic_theme.dart';
import 'liquid.dart';

// Feedback messages.
//
// - [showAnchoredToast]: the control that was pressed answers. A round
//   button stretches into a pill carrying the message and shrinks back; a
//   wide button sends a callout up out of itself.
// - [showToast]: for actions with nothing left on screen to point at (sheet
//   actions, dialogs, settings rows): a glass pill that drops in from the
//   top.

enum _Tone { positive, neutral, error }

_Tone _toneOf(String text, {bool? error}) {
  if (error == true) return _Tone.error;
  final t = text.toLowerCase();
  if (t.startsWith("couldn't") || t.contains('failed')) return _Tone.error;
  if (t.startsWith('sign in') || t.startsWith('removed') || t.startsWith('unsubscribed') || t.endsWith(' off')) {
    return _Tone.neutral;
  }
  return _Tone.positive;
}

IconData _defaultIcon(_Tone tone, String text) => switch (tone) {
  _Tone.error => Icons.error_outline_rounded,
  _Tone.neutral =>
    text.toLowerCase().startsWith('sign in') ? Icons.lock_outline_rounded : Icons.remove_circle_outline_rounded,
  _Tone.positive => Icons.check_rounded,
};

Duration _holdFor(String text) => Duration(milliseconds: (1300 + text.length * 35).clamp(1600, 3600));

OverlayState? _overlayFor(BuildContext context) {
  if (!context.mounted) return null;
  return Overlay.maybeOf(context, rootOverlay: true);
}

/// One message on screen at a time: a new one sends the previous away.
VoidCallback? _dismissCurrent;

void _takeOver(VoidCallback dismiss) {
  final previous = _dismissCurrent;
  _dismissCurrent = dismiss;
  previous?.call();
}

/// A message with no control to come from: a glass pill that drops in from
/// the top of the screen. Tap or swipe it up to dismiss.
void showToast(BuildContext context, String text, {IconData? icon, bool? error}) {
  final overlay = _overlayFor(context);
  if (overlay == null) return;
  final tone = _toneOf(text, error: error);
  late final OverlayEntry entry;
  var removed = false;
  void remove() {
    if (removed) return;
    removed = true;
    entry.remove();
  }

  final key = GlobalKey<_TopToastState>();
  entry = OverlayEntry(
    builder: (_) => _TopToast(key: key, text: text, icon: icon ?? _defaultIcon(tone, text), tone: tone, onGone: remove),
  );
  _takeOver(() {
    final current = key.currentState;
    if (current != null) {
      current.dismiss();
    } else {
      remove();
    }
  });
  overlay.insert(entry);
}

class _TopToast extends StatefulWidget {
  final String text;
  final IconData icon;
  final _Tone tone;
  final VoidCallback onGone;

  const _TopToast({super.key, required this.text, required this.icon, required this.tone, required this.onGone});

  @override
  State<_TopToast> createState() => _TopToastState();
}

class _TopToastState extends State<_TopToast> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
    reverseDuration: const Duration(milliseconds: 240),
  );
  Timer? _hold;

  @override
  void initState() {
    super.initState();
    _c.forward();
    _hold = Timer(_holdFor(widget.text), dismiss);
  }

  void dismiss() {
    _hold?.cancel();
    if (!mounted) return;
    _c.reverse().whenComplete(widget.onGone);
  }

  @override
  void dispose() {
    _hold?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 10;
    final enter = CurvedAnimation(parent: _c, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
    return Positioned(
      left: 16,
      right: 16,
      top: top,
      child: Center(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, child) => Opacity(
            opacity: _c.value.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, -28 * (1 - enter.value)),
              child: Transform.scale(scale: 0.86 + 0.14 * enter.value, child: child),
            ),
          ),
          child: GestureDetector(
            onTap: dismiss,
            onVerticalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0) < 0) dismiss();
            },
            child: _GlassPill(text: widget.text, icon: widget.icon, tone: widget.tone),
          ),
        ),
      ),
    );
  }
}

class _GlassPill extends StatelessWidget {
  final String text;
  final IconData icon;
  final _Tone tone;
  const _GlassPill({required this.text, required this.icon, required this.tone});

  @override
  Widget build(BuildContext context) {
    final surface = NeuTheme.surface(context);
    final accent = NeuTheme.accentColor(context);
    final dark = NeuTheme.isDark(context);
    final BoxDecoration well = switch (tone) {
      _Tone.positive => BoxDecoration(shape: BoxShape.circle, gradient: NeuTheme.accentConvex(accent)),
      _Tone.error => BoxDecoration(shape: BoxShape.circle, color: NeuTheme.error.withAlpha(dark ? 60 : 40)),
      _Tone.neutral => NeuTheme.insetDecoration(surface, radius: 16),
    };
    final iconColor = switch (tone) {
      _Tone.positive => NeuTheme.onAccent(accent),
      _Tone.error => NeuTheme.error,
      _Tone.neutral => NeuTheme.onSurfaceVariant(context),
    };
    // Overlay entries have no Material above them; without one, Text falls
    // back to the debug style (yellow double underline).
    return Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            boxShadow: NeuTheme.raisedOn(surface, distance: 5, intensity: 0.9),
          ),
          child: _ToastGlass(
            surface: surface,
            dark: dark,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 18, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: well,
                    child: Icon(icon, size: 17, color: iconColor),
                  ),
                  const SizedBox(width: 11),
                  Flexible(
                    child: Text(
                      text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.body(
                        context,
                        size: 14,
                        weight: FontWeight.w600,
                        color: tone == _Tone.error ? NeuTheme.error : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ToastGlass extends ConsumerWidget {
  final Color surface;
  final bool dark;
  final Widget child;
  const _ToastGlass({required this.surface, required this.dark, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(liquidTargetProvider(LiquidTarget.toasts))) {
      // Toasts must stay readable over anything: a denser tint.
      return LiquidPanel(radius: 26, tint: 0.72, blur: 6, child: child);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            color: surface.withAlpha(dark ? 225 : 215),
            border: NeuTheme.glassBorder(context),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// The control at [anchor] answers with [text]: a round button stretches
/// into a pill holding the message (toward the side with more room) and
/// shrinks back into itself; a wide button sends a callout up out of it.
/// [emphasis] fills the pill with the accent (a thing turned on: liked,
/// saved, downloading). Falls back to [showToast] when [anchor] is gone.
void showAnchoredToast(BuildContext anchor, String text, {IconData? icon, bool emphasis = false, bool? error}) {
  final overlay = _overlayFor(anchor);
  final box = anchor.mounted ? anchor.findRenderObject() : null;
  final overlayBox = overlay?.context.findRenderObject();
  if (overlay == null || box is! RenderBox || !box.attached || !box.hasSize || overlayBox is! RenderBox) {
    if (anchor.mounted) showToast(anchor, text, icon: icon, error: error);
    return;
  }
  final origin = box.localToGlobal(Offset.zero, ancestor: overlayBox);
  final rect = origin & box.size;
  final tone = _toneOf(text, error: error);
  final i = icon ?? _defaultIcon(tone, text);

  late final OverlayEntry entry;
  var removed = false;
  void remove() {
    if (removed) return;
    removed = true;
    entry.remove();
  }

  final wide = rect.width > rect.height * 1.6;
  final key = GlobalKey<_AnchoredState>();
  entry = OverlayEntry(
    builder: (_) => wide
        ? _Callout(key: key, anchor: rect, text: text, icon: i, tone: tone, onGone: remove)
        : _StretchPill(
            key: key,
            anchor: rect,
            text: text,
            icon: i,
            tone: tone,
            emphasis: emphasis && tone == _Tone.positive,
            onGone: remove,
          ),
  );
  _takeOver(() {
    final current = key.currentState;
    if (current != null) {
      current.dismiss();
    } else {
      remove();
    }
  });
  overlay.insert(entry);
}

abstract class _AnchoredState<T extends StatefulWidget> extends State<T> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    reverseDuration: const Duration(milliseconds: 300),
  );
  Timer? _hold;

  String get text;
  VoidCallback get onGone;

  @override
  void initState() {
    super.initState();
    c.forward();
    _hold = Timer(_holdFor(text), dismiss);
  }

  void dismiss() {
    _hold?.cancel();
    if (!mounted) return;
    c.reverse().whenComplete(onGone);
  }

  @override
  void dispose() {
    _hold?.cancel();
    c.dispose();
    super.dispose();
  }
}

class _StretchPill extends StatefulWidget {
  final Rect anchor;
  final String text;
  final IconData icon;
  final _Tone tone;
  final bool emphasis;
  final VoidCallback onGone;

  const _StretchPill({
    super.key,
    required this.anchor,
    required this.text,
    required this.icon,
    required this.tone,
    required this.emphasis,
    required this.onGone,
  });

  @override
  State<_StretchPill> createState() => _StretchPillState();
}

class _StretchPillState extends _AnchoredState<_StretchPill> {
  @override
  String get text => widget.text;
  @override
  VoidCallback get onGone => widget.onGone;

  late final CurvedAnimation _grow = CurvedAnimation(
    parent: c,
    curve: Curves.easeOutBack,
    reverseCurve: Curves.easeInCubic,
  );

  @override
  void dispose() {
    _grow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final a = widget.anchor;
    // At least a comfortable touch height, centered on the button.
    final h = math.max(a.height, 40.0);
    final accent = NeuTheme.accentColor(context);
    final surface = NeuTheme.surface(context);
    final fg = widget.emphasis
        ? NeuTheme.onAccent(accent)
        : widget.tone == _Tone.error
        ? NeuTheme.error
        : NeuTheme.onSurface(context);
    final iconColor = widget.emphasis
        ? fg
        : widget.tone == _Tone.positive
        ? accent
        : fg;
    final style = NeuTheme.body(context, size: 13.5, weight: FontWeight.w700, color: fg);

    // Grow toward the side with more room, keeping the button's own edge.
    final growLeft = a.center.dx > screen.width / 2;
    final room = growLeft ? a.right - 12 : screen.width - 12 - a.left;
    final tp = TextPainter(
      text: TextSpan(text: widget.text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final endW = math.min(h + tp.width + 22, room);

    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final t = _grow.value;
        final w = ui.lerpDouble(a.width, endW, t)!.clamp(a.width * 0.9, math.max(room, a.width)).toDouble();
        final ht = ui.lerpDouble(a.height, h, c.value)!;
        final left = growLeft ? a.right - w : a.left;
        final top = a.center.dy - ht / 2;
        final textIn = ((c.value - 0.35) / 0.65).clamp(0.0, 1.0);
        // On the way back the pill melts into the button below it.
        final fade = c.status == AnimationStatus.reverse ? (c.value / 0.35).clamp(0.0, 1.0) : 1.0;
        final r = BorderRadius.circular(ht / 2);
        return Positioned(
          left: left,
          top: top,
          width: w,
          height: ht,
          child: Opacity(
            opacity: fade,
            child: Material(
              type: MaterialType.transparency,
              child: GestureDetector(
                onTap: dismiss,
                child: DecoratedBox(
                  decoration: widget.emphasis
                      ? BoxDecoration(
                          borderRadius: r,
                          gradient: NeuTheme.accentConvex(accent),
                          boxShadow: NeuTheme.accentShadows(surface, accent, ht),
                        )
                      : BoxDecoration(
                          borderRadius: r,
                          color: surface,
                          gradient: NeuTheme.convexOn(surface),
                          boxShadow: NeuTheme.raisedOn(surface, distance: ht / 10),
                        ),
                  child: Row(
                    // The icon stays where the button's icon was.
                    textDirection: growLeft ? TextDirection.rtl : TextDirection.ltr,
                    children: [
                      SizedBox(
                        width: ht,
                        child: Center(
                          child: Icon(widget.icon, size: ht * 0.44, color: iconColor),
                        ),
                      ),
                      Expanded(
                        child: Opacity(
                          opacity: textIn,
                          child: Padding(
                            padding: EdgeInsets.only(left: growLeft ? 14 : 0, right: growLeft ? 0 : 14),
                            child: Text(
                              widget.text,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              textAlign: growLeft ? TextAlign.right : TextAlign.left,
                              textDirection: TextDirection.ltr,
                              style: style,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Callout extends StatefulWidget {
  final Rect anchor;
  final String text;
  final IconData icon;
  final _Tone tone;
  final VoidCallback onGone;

  const _Callout({
    super.key,
    required this.anchor,
    required this.text,
    required this.icon,
    required this.tone,
    required this.onGone,
  });

  @override
  State<_Callout> createState() => _CalloutState();
}

class _CalloutState extends _AnchoredState<_Callout> {
  @override
  String get text => widget.text;
  @override
  VoidCallback get onGone => widget.onGone;

  late final CurvedAnimation _pop = CurvedAnimation(
    parent: c,
    curve: Curves.easeOutBack,
    reverseCurve: Curves.easeInCubic,
  );

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.anchor;
    final topInset = MediaQuery.paddingOf(context).top;
    // Above the button, or below it when it sits near the top.
    final above = a.top - topInset > 90;
    final surface = NeuTheme.surface(context);
    // Centered on the button where the screen edges allow.
    final ax = (a.center.dx / MediaQuery.sizeOf(context).width * 2 - 1).clamp(-1.0, 1.0).toDouble();
    return Positioned(
      left: 16,
      right: 16,
      top: above ? null : a.bottom + 10,
      bottom: above ? MediaQuery.sizeOf(context).height - a.top + 10 : null,
      child: AnimatedBuilder(
        animation: c,
        builder: (context, child) {
          final t = _pop.value;
          return Opacity(
            opacity: c.value.clamp(0.0, 1.0),
            child: Transform.translate(
              // Starts on the button and rises to its place.
              offset: Offset(0, (above ? 16 : -16) * (1 - t)),
              child: Transform.scale(
                scale: 0.6 + 0.4 * t,
                alignment: above ? Alignment.bottomCenter : Alignment.topCenter,
                child: child,
              ),
            ),
          );
        },
        child: Align(
          alignment: Alignment(ax, 0),
          child: GestureDetector(
            onTap: dismiss,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!above) _Nub(color: surface, up: true),
                _GlassPill(text: widget.text, icon: widget.icon, tone: widget.tone),
                if (above) _Nub(color: surface, up: false),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Nub extends StatelessWidget {
  final Color color;
  final bool up;
  const _Nub({required this.color, required this.up});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(18, 8),
    painter: _NubPainter(color: color, up: up),
  );
}

class _NubPainter extends CustomPainter {
  final Color color;
  final bool up;
  _NubPainter({required this.color, required this.up});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path();
    if (up) {
      p
        ..moveTo(0, size.height)
        ..quadraticBezierTo(size.width * 0.4, 0, size.width / 2, 0)
        ..quadraticBezierTo(size.width * 0.6, 0, size.width, size.height)
        ..close();
    } else {
      p
        ..moveTo(0, 0)
        ..quadraticBezierTo(size.width * 0.4, size.height, size.width / 2, size.height)
        ..quadraticBezierTo(size.width * 0.6, size.height, size.width, 0)
        ..close();
    }
    canvas.drawPath(p, Paint()..color = color.withAlpha(235));
  }

  @override
  bool shouldRepaint(_NubPainter o) => o.color != color || o.up != up;
}
