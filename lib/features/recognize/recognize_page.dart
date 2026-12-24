import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/networking/app_router.dart';
import '../../core/player/player_provider.dart';
import '../../core/recognize/recognize_provider.dart';
import '../../core/recognize/shazam_client.dart';
import '../../core/sonar/sonar_chat.dart';
import '../../core/sonar/sonar_settings.dart';
import '../../core/support/app_info.dart';
import '../../core/support/platform.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/artwork.dart';
import '../../core/ui/kit/blurred_artwork.dart';
import '../../core/ui/kit/glass_face.dart';
import '../../core/ui/kit/sheets.dart';
import '../../core/ui/kit/sonar_orb.dart';
import '../../core/ui/widgets/neu_button.dart';
import '../../core/ui/widgets/neu_icon_button.dart';
import '../sonar/widgets/sonar_sheets.dart';

/// Opens the full-screen listening view. The orb grows out of [from] (the
/// button that was pressed) when given. With [inChat] (Sonar's message
/// bar), a match is sent to the open chat as the listener's message, so
/// Sonar can talk about it.
Future<void> showRecognize({bool inChat = false, BuildContext? from}) {
  final ctx = AppRouter.navigatorContext;
  if (ctx == null) return Future.value();
  Rect? origin;
  final box = from?.findRenderObject();
  if (box is RenderBox && box.hasSize && box.attached) {
    origin = box.localToGlobal(Offset.zero) & box.size;
  }
  return Navigator.of(ctx, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: NeuTheme.animSlow,
      reverseTransitionDuration: NeuTheme.animDuration,
      pageBuilder: (context, animation, _) =>
          _RecognizePage(inChat: inChat, origin: origin, enter: animation),
    ),
  );
}

String recognizedPrompt(ShazamMatch m) {
  final from = [
    if (m.album != null && m.album!.isNotEmpty) m.album!,
    if (m.year != null && m.year!.isNotEmpty) m.year!,
  ].join(', ');
  return 'I just heard “${m.title}” by ${m.artist}${from.isEmpty ? '' : ' ($from)'}. '
      'Show me the song and tell me about it.';
}

/// Asks Sonar about [m] on the Sonar tab ([newChat]: in a new chat, else
/// the open one). Without a key, opens the key sheet instead.
void askSonarAbout(WidgetRef ref, ShazamMatch m, {bool newChat = true}) {
  final s = ref.read(sonarSettingsProvider);
  if (!s.ready) {
    showSonarKeySheet(s.provider);
    return;
  }
  if (ref.read(sonarChatProvider).busy) return;
  final chat = ref.read(sonarChatProvider.notifier);
  if (newChat) chat.newChat();
  AppRouter.selectTab(3);
  chat.send(recognizedPrompt(m));
}

class _RecognizePage extends ConsumerStatefulWidget {
  final bool inChat;
  final Rect? origin;
  final Animation<double> enter;
  const _RecognizePage({required this.inChat, required this.origin, required this.enter});

  @override
  ConsumerState<_RecognizePage> createState() => _RecognizePageState();
}

class _RecognizePageState extends ConsumerState<_RecognizePage> with TickerProviderStateMixin {
  // Read up front: ref cannot be used in dispose.
  late final RecognizeNotifier _rec;
  late final PlayerNotifier _player;

  /// Flipside's own music was paused so the microphone hears the room.
  bool _paused = false;
  bool _played = false;
  bool _sent = false;

  bool _stopped = false;

  late final Ticker _ticker = createTicker(_tick);
  final _time = ValueNotifier<double>(0);
  Duration _last = Duration.zero;

  late final AnimationController _bloom = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  late final AnimationController _drag = AnimationController(vsync: this);

  // Haptic beats: a tick when the level jumps above its recent average.
  double _average = 0;
  Duration _lastBeat = Duration.zero;
  final _clock = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    _rec = ref.read(recognizeProvider.notifier);
    _player = ref.read(playerProvider.notifier);
    _rec.level.addListener(_beat);
    _ticker.start();
    WidgetsBinding.instance.addPostFrameCallback((_) => _listen());
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _time.value += dt * (0.5 + 1.6 * _rec.level.value);
  }

  void _beat() {
    final l = _rec.level.value;
    _average += (l - _average) * 0.08;
    final now = _clock.elapsed;
    if (l > 0.35 && l - _average > 0.16 && now - _lastBeat > const Duration(milliseconds: 170)) {
      _lastBeat = now;
      HapticFeedback.lightImpact();
    }
  }

  void _listen() {
    if (!mounted) return;
    if (ref.read(playerProvider).isPlaying) {
      _paused = true;
      _player.pause();
    }
    setState(() => _stopped = false);
    _bloom.value = 0;
    _rec.start();
  }

  void _tapOrb() {
    HapticFeedback.selectionClick();
    if (ref.read(recognizeProvider).listening) {
      setState(() => _stopped = true);
      _rec.cancel();
    } else {
      _listen();
    }
  }

  @override
  void dispose() {
    _rec.level.removeListener(_beat);
    _rec.cancel();
    if (_paused && !_played) _player.resume();
    _ticker.dispose();
    _time.dispose();
    _bloom.dispose();
    _drag.dispose();
    super.dispose();
  }

  void _close() {
    if (mounted) Navigator.of(context).pop();
  }

  void _askSonar(ShazamMatch m, {required bool newChat}) {
    // Asked before closing: ref is gone once the page is.
    askSonarAbout(ref, m, newChat: newChat);
    _close();
  }

  void _onFound(RecognizeState st) {
    HapticFeedback.heavyImpact();
    _bloom.forward(from: 0);
    if (widget.inChat && !_sent) {
      _sent = true;
      final m = st.match!;
      // Long enough to see the cover, then Sonar takes over.
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted) _askSonar(m, newChat: false);
      });
    }
  }

  void _dragUpdate(DragUpdateDetails d) {
    final h = MediaQuery.sizeOf(context).height;
    _drag.value = (_drag.value + d.delta.dy / h).clamp(0.0, 1.0);
  }

  void _dragEnd(DragEndDetails d) {
    if (_drag.value > 0.18 || d.velocity.pixelsPerSecond.dy > 900) {
      _close();
    } else {
      _drag.animateTo(0, duration: NeuTheme.animDuration, curve: NeuTheme.animCurve);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<RecognizeState>(recognizeProvider, (prev, next) {
      if (next.phase == RecognizePhase.found && prev?.phase != RecognizePhase.found && next.match != null) {
        _onFound(next);
      }
    });
    final st = ref.watch(recognizeProvider);
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final accent = NeuTheme.accentColor(context);
    final bg = NeuTheme.background(context);
    final listening = st.listening || (st.phase == RecognizePhase.idle && !_stopped);
    final found = st.phase == RecognizePhase.found && st.match != null;

    final orbSize = math.min(size.width * 0.86, 340.0);
    final orbCenter = Offset(size.width / 2, size.height * 0.42);
    final coverSize = math.min(size.width - 96, 300.0);
    // The cover and the words under it are one group, centered on the
    // screen (the panel's height is about what its rows take).
    final panelHeight = widget.inChat ? 120.0 : 250.0;
    const coverGap = 26.0;
    final coverTop = math.max(
      pad.top + 76,
      (size.height - pad.bottom - coverSize - coverGap - panelHeight) / 2,
    );
    final coverCenter = Offset(size.width / 2, coverTop + coverSize / 2);
    final enter = CurvedAnimation(parent: widget.enter, curve: NeuTheme.springCurve);
    final fade = CurvedAnimation(parent: widget.enter, curve: NeuTheme.animCurve);

    // A Material base gives the text its default style (a bare route
    // underlines it).
    return Material(
      type: MaterialType.transparency,
      child: AnimatedBuilder(
        animation: Listenable.merge([widget.enter, _bloom, _drag]),
        builder: (context, _) {
          final e = enter.value;
          final f = fade.value.clamp(0.0, 1.0);
          final b = found ? Curves.easeOutCubic.transform(_bloom.value) : 0.0;
          final drag = _drag.value;
          final from = widget.origin;
          final center = from == null ? orbCenter : Offset.lerp(from.center, orbCenter, e)!;
          final orbNow = math.max(
            1.0,
            from == null ? orbSize * (0.6 + 0.4 * e) : lerpDouble(from.shortestSide * 1.6, orbSize, e)!,
          );
          final sphere = orbNow * 0.58;
          final cover = found ? st.match!.coverUrl : null;

          return Transform.translate(
            offset: Offset(0, drag * size.height),
            child: Opacity(
              opacity: (f * (1 - drag * 1.2)).clamp(0.0, 1.0),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: _dragUpdate,
                onVerticalDragEnd: _dragEnd,
                child: Stack(
                  children: [
                    Positioned.fill(child: ColoredBox(color: bg)),
                    if (cover != null) ...[
                      Positioned.fill(
                        child: Opacity(
                          opacity: b.clamp(0.0, 1.0),
                          child: BlurredArtwork(url: cover, blur: 0.09, saturation: 1.3),
                        ),
                      ),
                      Positioned.fill(
                        child: Opacity(
                          opacity: b.clamp(0.0, 1.0),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  bg.withValues(alpha: 0.25),
                                  bg.withValues(alpha: 0.55),
                                  bg.withValues(alpha: 0.92),
                                ],
                                stops: const [0, 0.5, 0.85],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                    Positioned.fill(
                      child: IgnorePointer(
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: _RipplePainter(
                              time: _time,
                              level: _rec.level,
                              center: center,
                              from: sphere * 0.5,
                              color: accent,
                              strength: e.clamp(0.0, 1.0) * (1 - b) * (listening ? 1 : 0.35),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: center.dx - orbNow / 2,
                      top: center.dy - orbNow / 2,
                      width: orbNow,
                      height: orbNow,
                      child: Opacity(
                        opacity: (1 - b).clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: 1 + 0.25 * b,
                          child: Semantics(
                            button: true,
                            label: listening ? 'Stop listening' : 'Listen',
                            child: GestureDetector(
                              onTap: found ? null : _tapOrb,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  RepaintBoundary(
                                    child: CustomPaint(
                                      painter: _SpectrumPainter(
                                        bands: _rec.spectrum,
                                        color: accent,
                                        strength: listening ? e.clamp(0.0, 1.0) : 0,
                                      ),
                                    ),
                                  ),
                                  SonarOrb(
                                    size: orbNow,
                                    mood: listening ? OrbMood.listening : OrbMood.idle,
                                    level: _rec.level,
                                    glow: listening ? 1 : 0.5,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (found) _cover(st.match!, sphere, coverSize, orbCenter, coverCenter, b),
                    Positioned(
                      left: 16,
                      right: 16,
                      top: pad.top + 10,
                      child: SizedBox(
                        height: 48,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: GlassScope(
                                enabled: cover != null,
                                child: NeuIconButton(
                                  icon: Icons.keyboard_arrow_down_rounded,
                                  size: 46,
                                  tooltip: 'Close',
                                  onPressed: _close,
                                ),
                              ),
                            ),
                            AnimatedSwitcher(
                              duration: NeuTheme.animFast,
                              child: Text(
                                _title(st, listening),
                                key: ValueKey(_title(st, listening)),
                                style: NeuTheme.label(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (found)
                      Positioned(
                        left: 24,
                        right: 24,
                        top: coverTop + coverSize + coverGap,
                        child: Opacity(
                          opacity: Curves.easeOut.transform(((_bloom.value - 0.25) / 0.75).clamp(0.0, 1.0)),
                          child: Transform.translate(
                            offset: Offset(0, 24 * (1 - b)),
                            child: _foundPanel(st, glass: cover != null),
                          ),
                        ),
                      ),
                    Positioned(
                      left: 24,
                      right: 24,
                      bottom: pad.bottom + 28,
                      child: AnimatedSwitcher(
                        duration: NeuTheme.animDuration,
                        switchInCurve: NeuTheme.animCurve,
                        transitionBuilder: (child, a) => FadeTransition(
                          opacity: a,
                          child: SlideTransition(
                            position: Tween(begin: const Offset(0, 0.08), end: Offset.zero).animate(a),
                            child: child,
                          ),
                        ),
                        child: found ? const SizedBox.shrink() : _hint(st, listening),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _cover(
    ShazamMatch m,
    double sphere,
    double coverSize,
    Offset orbCenter,
    Offset coverCenter,
    double b,
  ) {
    final c = Offset.lerp(orbCenter, coverCenter, b)!;
    final s = math.max(1.0, lerpDouble(sphere, coverSize, b)!);
    final radius = lerpDouble(s / 2, 30, b)!;
    return Positioned(
      left: c.dx - s / 2,
      top: c.dy - s / 2,
      width: s,
      height: s,
      child: Opacity(
        opacity: Curves.easeOut.transform(_bloom.value.clamp(0.0, 1.0)),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF000000).withValues(alpha: 0.35 * b),
                blurRadius: 40,
                offset: const Offset(0, 18),
              ),
            ],
          ),
          child: Artwork(url: m.coverUrl, width: s, height: s, radius: radius),
        ),
      ),
    );
  }

  String _title(RecognizeState st, bool listening) => switch (st.phase) {
    RecognizePhase.found => 'FOUND IT',
    RecognizePhase.notFound => 'NO MATCH',
    RecognizePhase.failed => 'COULD NOT LISTEN',
    _ => listening ? 'LISTENING' : 'RECOGNIZE',
  };

  Widget _hint(RecognizeState st, bool listening) {
    final (title, caption) = switch (st.phase) {
      RecognizePhase.notFound ||
      RecognizePhase.failed => (st.message ?? 'No match.', 'Tap the orb to try again'),
      _ when listening => ('Hold your phone near the music', 'Tap the orb to stop'),
      _ => ('Stopped listening', 'Tap the orb to listen'),
    };
    return Column(
      key: ValueKey('$title|$caption'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: NeuTheme.body(context, size: 17, weight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Text(caption, textAlign: TextAlign.center, style: NeuTheme.caption(context, size: 14)),
        if (onIPhone && st.message == kMicDenied) ...[
          const SizedBox(height: 16),
          NeuButton(
            onPressed: AppInfo.openSettings,
            borderRadius: 24,
            child: const Text('Open microphone settings'),
          ),
        ],
        const SizedBox(height: 40),
      ],
    );
  }

  Widget _foundPanel(RecognizeState st, {required bool glass}) {
    final m = st.match!;
    final track = st.track;
    final details = [
      if (m.album != null && m.album!.isNotEmpty) m.album!,
      if (m.year != null && m.year!.isNotEmpty) m.year!,
    ].join(' · ');
    return GlassScope(
      key: const ValueKey('found'),
      enabled: glass,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            m.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: NeuTheme.body(context, size: 24, weight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            m.artist,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NeuTheme.body(context, size: 16, color: NeuTheme.onSurfaceVariant(context)),
          ),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              details,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NeuTheme.caption(context, size: 13),
            ),
          ],
          const SizedBox(height: 22),
          if (widget.inChat)
            Text('Asking Sonar…', style: NeuTheme.caption(context, size: 14))
          else ...[
            Row(
              children: [
                Expanded(
                  child: NeuButton.accent(
                    borderRadius: 22,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    onPressed: track == null
                        ? null
                        : () {
                            HapticFeedback.selectionClick();
                            _played = true;
                            _player.playTrack(track);
                            _close();
                          },
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.play_arrow_rounded, size: 22),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            st.lookingUp
                                ? 'Finding it…'
                                : track == null
                                ? 'Not on YouTube Music'
                                : 'Play',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: NeuButton(
                    borderRadius: 22,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    onPressed: () => _askSonar(m, newChat: true),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SonarOrb(size: 22, animate: false),
                        SizedBox(width: 6),
                        Flexible(child: Text('Ask Sonar', maxLines: 1, overflow: TextOverflow.ellipsis)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                NeuIconButton(
                  icon: Icons.more_horiz_rounded,
                  size: 48,
                  tooltip: 'More options',
                  onPressed: track == null
                      ? null
                      : () {
                          _close();
                          showTrackOptions(track);
                        },
                ),
                const SizedBox(width: 18),
                NeuIconButton(
                  icon: Icons.refresh_rounded,
                  size: 48,
                  tooltip: 'Listen again',
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    _listen();
                  },
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _RipplePainter extends CustomPainter {
  final ValueNotifier<double> time;
  final ValueListenable<double> level;
  final Offset center;
  final double from;
  final Color color;
  final double strength;

  _RipplePainter({
    required this.time,
    required this.level,
    required this.center,
    required this.from,
    required this.color,
    required this.strength,
  }) : super(repaint: time);

  @override
  void paint(Canvas canvas, Size size) {
    if (strength <= 0.01) return;
    final l = level.value;
    final far = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((c) => (c - center).distance).reduce(math.max);
    canvas.drawCircle(
      center,
      from * 2.2,
      Paint()
        ..color = color.withValues(alpha: (0.10 + 0.22 * l) * strength)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(1, from * 0.9)),
    );
    const rings = 5;
    final ring = Paint()..style = PaintingStyle.stroke;
    for (var i = 0; i < rings; i++) {
      final ph = (time.value * 0.32 + i / rings) % 1.0;
      final r = from + (far - from) * math.pow(ph, 0.85);
      final a = math.pow(1 - ph, 2.2) * (0.10 + 0.45 * l) * strength;
      ring
        ..strokeWidth = 1 + (1 - ph) * (1.5 + 4 * l)
        ..color = color.withValues(alpha: a.toDouble());
      canvas.drawCircle(center, r, ring);
    }
  }

  @override
  bool shouldRepaint(_RipplePainter old) =>
      old.center != center || old.from != from || old.color != color || old.strength != strength;
}

/// The microphone's spectrum as bars around the orb, mirrored left and
/// right: low notes at the top, high ones at the bottom.
class _SpectrumPainter extends CustomPainter {
  final ValueListenable<Float64List> bands;
  final Color color;
  final double strength;

  _SpectrumPainter({required this.bands, required this.color, required this.strength})
    : super(repaint: bands);

  @override
  void paint(Canvas canvas, Size size) {
    if (strength <= 0.01) return;
    final v = bands.value;
    if (v.isEmpty) return;
    final c = size.center(Offset.zero);
    final half = size.shortestSide / 2;
    final inner = half * 0.66;
    final reach = half * 0.3;
    final n = v.length;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1, 2 * math.pi * inner / (n * 2) * 0.5);
    for (var k = 0; k < n; k++) {
      final value = v[k];
      final len = (3 + reach * value) * strength;
      paint.color = color.withValues(alpha: (0.25 + 0.65 * value) * strength);
      for (final side in const [1.0, -1.0]) {
        final a = -math.pi / 2 + side * (k + 0.5) / n * math.pi;
        final dir = Offset(math.cos(a), math.sin(a));
        canvas.drawLine(c + dir * inner, c + dir * (inner + len), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_SpectrumPainter old) => old.color != color || old.strength != strength;
}
