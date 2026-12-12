import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/lyrics_service.dart';
import '../../../core/player/player_provider.dart';
import '../../../core/theme/neumorphic_theme.dart';

enum LyricLineState { past, active, upcoming }

/// How a line sits in the lyrics' depth: its text alpha (the unlit text),
/// its scale and its blur.
@immutable
class LyricDepth {
  final double alpha;
  final double scale;
  final double blur;
  const LyricDepth(this.alpha, this.scale, this.blur);

  static LyricDepth lerp(LyricDepth a, LyricDepth b, double t) => LyricDepth(
        ui.lerpDouble(a.alpha, b.alpha, t)!,
        ui.lerpDouble(a.scale, b.scale, t)!,
        ui.lerpDouble(a.blur, b.blur, t)!,
      );

  @override
  bool operator ==(Object other) =>
      other is LyricDepth && other.alpha == alpha && other.scale == scale && other.blur == blur;

  @override
  int get hashCode => Object.hash(alpha, scale, blur);

  @override
  String toString() => 'LyricDepth($alpha, $scale, $blur)';
}

class _DepthTween extends Tween<LyricDepth> {
  _DepthTween({super.end});
  @override
  LyricDepth lerp(double t) => LyricDepth.lerp(begin ?? end!, end!, t);
}

/// One synced lyrics line, drawn like Apple Music: the unlit text, a lit copy
/// revealed word by word through a soft gradient edge, an accent glow under
/// the lit part, words that rise as they are sung and held notes that swell.
/// Lines away from the sung one fall back in depth. Line-synced lines light
/// and rise as a whole. Only the active line runs a ticker.
class SyncedLyricLine extends ConsumerStatefulWidget {
  final LyricLine line;

  /// This line's index minus the sung line's (0 = the sung line).
  final int distance;

  /// The user is browsing the lyrics: no depth, every line readable.
  final bool browsing;
  final TextStyle style;
  final TextAlign textAlign;
  final Color litColor;

  /// Text color of the unlit text (dimmed by depth); [litColor] if null.
  final Color? dimColor;
  final Color? glowColor;

  const SyncedLyricLine({
    super.key,
    required this.line,
    required this.distance,
    required this.browsing,
    required this.style,
    required this.textAlign,
    required this.litColor,
    this.dimColor,
    this.glowColor,
  });

  LyricLineState get lineState => distance == 0
      ? LyricLineState.active
      : distance < 0
          ? LyricLineState.past
          : LyricLineState.upcoming;

  /// Shortest time a word takes to light, so fast syllables still sweep.
  static const minWordDuration = Duration(milliseconds: 120);

  /// Words held at least this long swell and bloom while sung.
  static const holdDuration = Duration(milliseconds: 1000);

  static double _linear(LyricWord w, Duration pos) {
    final span = math.max((w.end - w.start).inMicroseconds, minWordDuration.inMicroseconds);
    return ((pos - w.start).inMicroseconds / span).clamp(0.0, 1.0);
  }

  /// How far through its sweep a word is at [pos], eased out (fast start,
  /// gentle landing), from 0 (not sung yet) to 1 (fully lit).
  @visibleForTesting
  static double wordProgress(LyricWord w, Duration pos) {
    final inv = 1 - _linear(w, pos);
    return 1 - inv * inv * inv;
  }

  /// How much a held note swells at [pos]: 0 for short words, rising to 1
  /// halfway through a long one and back to 0 at its end.
  @visibleForTesting
  static double holdEmphasis(LyricWord w, Duration pos) {
    if (w.end - w.start < holdDuration) return 0;
    return math.sin(math.pi * _linear(w, pos));
  }

  /// The character ranges of [line] that sweep, each with its word. They
  /// cover the whole text: the spaces and punctuation after a word go
  /// with that word, and anything before the first word with the first
  /// word. Empty for line-synced lines.
  @visibleForTesting
  static List<({int from, int to, LyricWord word})> spans(LyricLine line) {
    if (!line.isWordSynced) return const [];
    final words = [...line.words]..sort((a, b) => a.startChar.compareTo(b.startChar));
    return [
      for (var i = 0; i < words.length; i++)
        (
          from: i == 0 ? 0 : words[i].startChar,
          to: i + 1 < words.length ? words[i + 1].startChar : line.text.length,
          word: words[i],
        ),
    ];
  }

  @visibleForTesting
  static LyricDepth depthFor(int distance, {required bool browsing}) {
    if (browsing) return LyricDepth(distance < 0 ? 0.55 : 0.5, 1, 0);
    if (distance == 0) return const LyricDepth(0.36, 1, 0);
    final d = distance.abs();
    // Sung lines drift out faster than coming ones.
    final alpha = distance < 0
        ? math.max(0.5 - (d - 1) * 0.12, 0.14)
        : math.max(0.42 - (d - 1) * 0.06, 0.2);
    final blur = d <= 1 ? 0.0 : math.min((d - 1) * 0.8, 2.6);
    return LyricDepth(alpha, 0.955, blur);
  }

  @override
  ConsumerState<SyncedLyricLine> createState() => _SyncedLyricLineState();
}

class _SyncedLyricLineState extends ConsumerState<SyncedLyricLine>
    with TickerProviderStateMixin {
  /// 0 = only the unlit text shows, 1 = the lit copy fully shows.
  late final AnimationController _lit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    reverseDuration: const Duration(milliseconds: 620),
  );

  /// The playing position, moved every frame while the line is active
  /// (the player reports it only a few times a second).
  final _pos = ValueNotifier<Duration>(Duration.zero);
  late final Ticker _ticker = createTicker(_tick);

  Duration _anchorPos = Duration.zero;
  Duration _anchorAt = Duration.zero;

  /// No playing estimate runs past the last report by more than this, so a
  /// stalled stream does not light words that were not sung.
  static const _maxLead = Duration(milliseconds: 600);

  bool get _active => widget.distance == 0;

  @override
  void initState() {
    super.initState();
    if (_active) _activate(instant: true);
  }

  @override
  void didUpdateWidget(SyncedLyricLine old) {
    super.didUpdateWidget(old);
    final was = old.distance == 0;
    if (_active && !was) {
      _activate(instant: false);
    } else if (!_active && was) {
      _deactivate();
    }
  }

  void _activate({required bool instant}) {
    final st = ref.read(playerProvider);
    _anchorPos = st.position;
    _anchorAt = Duration.zero;
    _pos.value = st.position;
    if (_ticker.isActive) _ticker.stop();
    _ticker.start();
    if (instant) {
      _lit.value = 1;
    } else {
      _lit.forward();
    }
  }

  void _deactivate() {
    _ticker.stop();
    // A line that has just been sung fades out fully lit.
    _pos.value = const Duration(days: 1);
    _lit.reverse();
  }

  void _tick(Duration elapsed) {
    final st = ref.read(playerProvider);
    if (st.position != _anchorPos) {
      _anchorPos = st.position;
      _anchorAt = elapsed;
    }
    var est = _anchorPos;
    if (st.isPlaying && !st.isBuffering) {
      final lead = elapsed - _anchorAt;
      est += lead > _maxLead ? _maxLead : lead;
    }
    // Small steps back are report jitter: hold still. Big ones are seeks.
    final back = _pos.value - est;
    if (back <= Duration.zero || back > const Duration(milliseconds: 300)) {
      _pos.value = est;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _lit.dispose();
    _pos.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.line.text.isEmpty ? '♪' : widget.line.text;
    // The painter lays the text out the way [Text] does, so it lands
    // exactly where the (invisible) Text sits.
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    final center = widget.textAlign == TextAlign.center;
    final target = SyncedLyricLine.depthFor(widget.distance, browsing: widget.browsing);

    return TweenAnimationBuilder<LyricDepth>(
      tween: _DepthTween(end: target),
      duration: NeuTheme.animSlow,
      curve: NeuTheme.animCurve,
      builder: (context, depth, child) {
        Widget body = CustomPaint(
          foregroundPainter: _LinePainter(
            line: widget.line,
            text: text,
            style: style.copyWith(color: widget.litColor),
            textAlign: widget.textAlign,
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            heightBehavior: DefaultTextHeightBehavior.maybeOf(context),
            dimColor: widget.dimColor ?? widget.litColor,
            dimAlpha: depth.alpha,
            glow: widget.glowColor,
            // On a light page the halo needs more color to show at all.
            glowStrength: NeuTheme.isDark(context) ? 0.5 : 0.62,
            lit: _lit,
            pos: _pos,
          ),
          child: child,
        );
        if (depth.scale != 1) {
          body = Transform.scale(
            scale: depth.scale,
            alignment: center ? Alignment.center : Alignment.centerLeft,
            child: body,
          );
        }
        if (depth.blur > 0.05) {
          body = ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: depth.blur, sigmaY: depth.blur),
            child: body,
          );
        }
        return body;
      },
      // Lays the line out (and carries its semantics); the painter draws it.
      child: SizedBox(
        width: double.infinity,
        child: Text(
          text,
          textAlign: widget.textAlign,
          style: widget.style.copyWith(color: const Color(0x00000000)),
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  final LyricLine line;
  final String text;
  final TextStyle style;
  final TextAlign textAlign;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final TextHeightBehavior? heightBehavior;
  final Color dimColor;
  final double dimAlpha;
  final Color? glow;
  final double glowStrength;
  final Animation<double> lit;
  final ValueListenable<Duration> pos;

  _LinePainter({
    required this.line,
    required this.text,
    required this.style,
    required this.textAlign,
    required this.textDirection,
    required this.textScaler,
    required this.heightBehavior,
    required this.dimColor,
    required this.dimAlpha,
    required this.glow,
    required this.glowStrength,
    required this.lit,
    required this.pos,
  }) : super(repaint: Listenable.merge([lit, pos]));

  TextPainter? _tp;
  double _laidOutWidth = -1;

  // Paints whose color only carries an alpha for a layer.
  static const _alphaOnly = Color(0xFF000000);

  /// Recolors the text drawn under it to the unlit color.
  Paint get _dimPaint => Paint()
    ..colorFilter = ColorFilter.mode(
      dimColor.withValues(alpha: dimColor.a * dimAlpha),
      BlendMode.srcIn,
    );

  TextPainter _layout(double width) {
    final tp = _tp ??= TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: textAlign,
      textDirection: textDirection,
      textScaler: textScaler,
      textHeightBehavior: heightBehavior,
    );
    if (width != _laidOutWidth) {
      tp.layout(minWidth: width, maxWidth: width);
      _laidOutWidth = width;
    }
    return tp;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final tp = _layout(size.width);
    final t = lit.value;
    final fontSize = style.fontSize ?? 16;
    final bounds = (Offset.zero & Size(size.width, math.max(size.height, tp.height))).inflate(fontSize);

    // At rest: just the unlit text.
    if (t <= 0.001) {
      canvas.saveLayer(bounds, _dimPaint);
      tp.paint(canvas, Offset.zero);
      canvas.restore();
      return;
    }

    final p = pos.value;
    final lift = fontSize * 0.075 * t;
    final pieces = <_Piece>[];
    final spans = SyncedLyricLine.spans(line);
    if (spans.isEmpty) {
      // Line-synced: the whole line lights and rises as one.
      pieces.add(_Piece(_clip(tp, 0, text.length, fontSize), 1, 0, lift, 0, text.length));
    } else {
      for (final s in spans) {
        if (s.to <= s.from) continue;
        final progress = SyncedLyricLine.wordProgress(s.word, p);
        pieces.add(_Piece(
          _clip(tp, s.from, s.to, fontSize),
          progress,
          SyncedLyricLine.holdEmphasis(s.word, p) * t,
          lift * progress,
          s.from,
          s.to,
        ));
      }
    }

    // Each piece is drawn on its own, moved up as it is sung and swollen
    // while a long note is held.
    void inPiece(Canvas c, _Piece pc, void Function() draw) {
      c.save();
      // Moved first, then clipped: the clip travels with the word, so it
      // only ever shows that word's own glyphs.
      c.translate(0, -pc.lift);
      if (pc.swell > 0) {
        final m = pc.clip.getBounds().center;
        final s = 1 + 0.07 * pc.swell;
        c.translate(m.dx, m.dy);
        c.scale(s, s);
        c.translate(-m.dx, -m.dy);
      }
      c.clipPath(pc.clip);
      draw();
      c.restore();
    }

    // The unlit text.
    canvas.saveLayer(bounds, _dimPaint);
    for (final pc in pieces) {
      inPiece(canvas, pc, () => tp.paint(canvas, Offset.zero));
    }
    canvas.restore();

    // The lit copy, with what is not sung yet erased through a soft edge.
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.saveLayer(bounds, Paint());
    for (final pc in pieces) {
      inPiece(c, pc, () {
        tp.paint(c, Offset.zero);
        if (pc.progress < 1) _erase(c, tp, pc.from, pc.to, pc.progress, fontSize);
      });
    }
    c.restore();
    final picture = rec.endRecording();

    final g = glow;
    if (g != null) {
      // One soft halo in the accent color, shaped like the lit letters.
      const sigma = 9.0;
      canvas.saveLayer(
        bounds.inflate(sigma * 3),
        Paint()
          ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma)
          ..colorFilter = ColorFilter.mode(
            g.withValues(alpha: g.a * glowStrength * t),
            BlendMode.srcIn,
          ),
      );
      canvas.drawPicture(picture);
      canvas.restore();
      // Held notes bloom: a wider, brighter halo around just that word.
      for (final pc in pieces) {
        if (pc.swell <= 0.02) continue;
        final area = pc.clip.getBounds().inflate(fontSize * 1.6);
        canvas.save();
        canvas.clipRect(area);
        canvas.saveLayer(
          area,
          Paint()
            ..imageFilter = ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14)
            ..colorFilter = ColorFilter.mode(
              g.withValues(alpha: g.a * math.min(1, glowStrength * 1.6) * pc.swell),
              BlendMode.srcIn,
            ),
        );
        canvas.drawPicture(picture);
        canvas.restore();
        canvas.restore();
      }
    }
    if (t < 1) {
      // Fading in or out.
      canvas.saveLayer(bounds, Paint()..color = _alphaOnly.withValues(alpha: t));
      canvas.drawPicture(picture);
      canvas.restore();
    } else {
      canvas.drawPicture(picture);
    }
    picture.dispose();
  }

  /// The area of characters [from]..[to]: their boxes (a full row tall),
  /// with room for glyph overhang at the line's outer ends.
  Path _clip(TextPainter tp, int from, int to, double fontSize) {
    final path = Path();
    final v = fontSize * 0.4;
    for (final b in tp.getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: to))) {
      path.addRect(Rect.fromLTRB(
        b.left - (from == 0 ? v : 0),
        b.top,
        b.right + (to >= text.length ? v : 0),
        b.bottom,
      ));
    }
    return path;
  }

  /// Erases characters [from]..[to] except their first [p] share, with a
  /// gradient edge as wide as a third of the word.
  void _erase(Canvas c, TextPainter tp, int from, int to, double p, double fontSize) {
    final boxes = tp.getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: to));
    if (boxes.isEmpty) return;
    final total = boxes.fold<double>(0, (w, b) => w + (b.right - b.left));
    if (total <= 0) return;
    final sweep = math.max(total * 0.35, fontSize * 0.4);
    // Edge center, moving from fully hidden (p = 0) to fully shown (p = 1).
    final center = p * (total + sweep) - sweep / 2;
    final v = fontSize * 0.4;
    var acc = 0.0;
    for (final b in boxes) {
      final w = b.right - b.left;
      final g0 = b.left + (center - sweep / 2 - acc);
      final g1 = g0 + sweep;
      acc += w;
      if (g0 >= b.right) continue;
      // Taller than the box and past its end (the piece's clip bounds it),
      // so overhanging glyph edges are erased too.
      final rect = Rect.fromLTRB(math.max(b.left, g0), b.top - v, b.right + v, b.bottom + v);
      c.drawRect(
        rect,
        Paint()
          ..blendMode = BlendMode.dstOut
          ..shader = ui.Gradient.linear(
            Offset(g0, 0),
            Offset(g1, 0),
            // Alpha-only stops for the erase mask.
            const [Color(0x00000000), Color(0xFF000000)],
          ),
      );
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.line != line ||
      old.text != text ||
      old.style != style ||
      old.textAlign != textAlign ||
      old.textScaler != textScaler ||
      old.dimColor != dimColor ||
      old.dimAlpha != dimAlpha ||
      old.glow != glow ||
      old.glowStrength != glowStrength ||
      old.lit != lit ||
      old.pos != pos;
}

class _Piece {
  final Path clip;
  final double progress;
  final double swell;
  final double lift;
  final int from;
  final int to;
  const _Piece(this.clip, this.progress, this.swell, this.lift, this.from, this.to);
}
