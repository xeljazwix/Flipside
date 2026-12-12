import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../player/player_provider.dart';
import '../../theme/appearance_provider.dart';
import '../../theme/neumorphic_theme.dart';
import '../kit/artwork.dart';
import '../kit/common.dart';
import '../kit/glass_face.dart';
import '../kit/like_button.dart';
import '../kit/motion.dart';
import 'neu_icon_button.dart';

/// The collapsed player's content row: artwork, title, play and next, with
/// a progress line. It draws no background: the player chrome paints the
/// shape behind it (see `GlobalPlayerOverlay`). Swipe sideways to skip.
class MiniBar extends ConsumerStatefulWidget {
  final VoidCallback? onExpand;

  final bool compact;

  final bool showProgress;

  const MiniBar({super.key, this.onExpand, this.compact = false, this.showProgress = true});

  @override
  ConsumerState<MiniBar> createState() => _MiniBarState();
}

class _MiniBarState extends ConsumerState<MiniBar> {
  double _dx = 0;

  @override
  Widget build(BuildContext context) {
    final track = ref.watch(playerProvider.select((s) => s.currentTrack));
    if (track == null) return const SizedBox.shrink();
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    final loading = ref.watch(playerProvider.select((s) => s.isLoading || s.isBuffering));
    final swipe = ref.watch(appearanceProvider.select((a) => a.swipeToSkip));
    final p = ref.read(playerProvider.notifier);
    final accent = NeuTheme.accentColor(context);
    final art = widget.compact ? 42.0 : 48.0;

    final content = Stack(
      children: [
        Padding(
          padding: widget.compact
              ? const EdgeInsets.fromLTRB(12, 8, 8, 6)
              : const EdgeInsets.fromLTRB(9, 8, 6, 8),
          child: Row(
            children: [
              AnimatedSwitcher(
                duration: NeuTheme.animDuration,
                child: Artwork.square(track.thumbnailUrl,
                    key: ValueKey(track.id), size: art, radius: 12),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AnimatedSwitcher(
                  duration: NeuTheme.animDuration,
                  child: Column(
                    key: ValueKey(track.id),
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.body(context, size: 14, weight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(track.artistName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.caption(context, size: 12)),
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: 46,
                height: 46,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    NeuIconButton(
                      icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      size: 42,
                      isAccent: true,
                      isHeld: playing,
                      onPressed: p.togglePlayPause,
                    ),
                    if (loading)
                      IgnorePointer(
                        child: SizedBox(
                          width: 46,
                          height: 46,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: accent, strokeCap: StrokeCap.round),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                icon: Icon(Icons.skip_next_rounded, color: NeuTheme.onSurface(context)),
                onPressed: p.skipNext,
              ),
            ],
          ),
        ),
        if (widget.showProgress)
        Positioned(
          left: 22,
          right: 22,
          bottom: widget.compact ? 0 : 3,
          child: RepaintBoundary(
            child: Consumer(builder: (context, ref, _) {
              final progress = ref.watch(playerProvider.select((s) => s.progress));
              return ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: Stack(
                  children: [
                    Container(height: 3, color: NeuTheme.onSurfaceVariant(context).withAlpha(40)),
                    FractionallySizedBox(
                      widthFactor: progress,
                      child: Container(height: 3, color: accent),
                    ),
                  ],
                ),
              );
            }),
          ),
        ),
      ],
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onExpand,
      onHorizontalDragUpdate:
          swipe ? (d) => setState(() => _dx = (_dx + d.delta.dx).clamp(-120.0, 120.0)) : null,
      onHorizontalDragEnd: swipe
          ? (d) {
              final v = d.primaryVelocity ?? 0;
              if (_dx < -70 || v < -700) {
                HapticFeedback.lightImpact();
                p.skipNext();
              } else if (_dx > 70 || v > 700) {
                HapticFeedback.lightImpact();
                p.skipPrevious();
              }
              setState(() => _dx = 0);
            }
          : null,
      child: AnimatedContainer(
        duration: _dx == 0 ? NeuTheme.animDuration : Duration.zero,
        curve: NeuTheme.springCurve,
        transform: Matrix4.translationValues(_dx * 0.6, 0, 0),
        child: AnimatedOpacity(
          duration: NeuTheme.animFast,
          opacity: 1 - (_dx.abs() / 240),
          child: content,
        ),
      ),
    );
  }
}

class MiniCapsule extends ConsumerStatefulWidget {
  final VoidCallback? onExpand;
  const MiniCapsule({super.key, this.onExpand});

  @override
  ConsumerState<MiniCapsule> createState() => _MiniCapsuleState();
}

class _MiniCapsuleState extends ConsumerState<MiniCapsule>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin =
      AnimationController(vsync: this, duration: const Duration(seconds: 8));

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final track = ref.watch(playerProvider.select((s) => s.currentTrack));
    if (track == null) return const SizedBox.shrink();
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    final loading = ref.watch(playerProvider.select((s) => s.isLoading || s.isBuffering));
    final p = ref.read(playerProvider.notifier);
    final accent = NeuTheme.accentColor(context);

    if (playing && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!playing && _spin.isAnimating) {
      _spin.stop();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(7, 6, 10, 6),
      child: Row(
        children: [
          GestureDetector(
            onTap: widget.onExpand,
            child: SizedBox(
              width: 50,
              height: 50,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  RepaintBoundary(
                    child: Consumer(builder: (context, ref, _) {
                      final progress = ref.watch(playerProvider.select((s) => s.progress));
                      return CustomPaint(
                        size: const Size.square(50),
                        painter: _RingPainter(
                          progress: progress,
                          color: accent,
                          track: NeuTheme.onSurfaceVariant(context).withAlpha(45),
                        ),
                      );
                    }),
                  ),
                  RepaintBoundary(
                    child: RotationTransition(
                      turns: _spin,
                      child: ClipOval(
                        child: Artwork.square(track.thumbnailUrl,
                            key: ValueKey(track.id), size: 40, radius: 0),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          SizedBox(
            width: 50,
            height: 50,
            child: Stack(
              alignment: Alignment.center,
              children: [
                NeuIconButton(
                  icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 46,
                  isAccent: true,
                  isHeld: playing,
                  onPressed: p.togglePlayPause,
                ),
                if (loading)
                  IgnorePointer(
                    child: SizedBox(
                      width: 50,
                      height: 50,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: accent, strokeCap: StrokeCap.round),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color track;
  const _RingPainter({required this.progress, required this.color, required this.track});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(1.5);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * progress,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color || old.track != track;
}

/// Island mini player: a compact pill (artwork in a progress ring, live
/// equalizer, title, play) that springs open into a controls card. [t] is
/// the pill to card amount; both layouts are laid out once at their final
/// sizes and cross-faded, so the morph never relayouts them.
///
/// Placed over the card's rect; the pill sits at its bottom center.
class MiniIsland extends ConsumerWidget {
  final Animation<double> t;
  final Size pillSize;
  final VoidCallback onTapPill;
  final VoidCallback onOpenPlayer;

  const MiniIsland({
    super.key,
    required this.t,
    required this.pillSize,
    required this.onTapPill,
    required this.onOpenPlayer,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(playerProvider.select((s) => s.currentTrack));
    if (track == null) return const SizedBox.shrink();
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    final p = ref.read(playerProvider.notifier);
    final accent = NeuTheme.accentColor(context);
    final onAccent = NeuTheme.onAccent(accent);

    Widget playButton(double size) => GestureDetector(
          onTap: () {
            HapticFeedback.lightImpact();
            p.togglePlayPause();
          },
          child: Container(
            width: size,
            height: size,
            decoration: GlassScope.of(context)
                ? GlassFace.accent(accent, pressed: playing ? 1 : 0, shape: BoxShape.circle)
                : NeuTheme.accentCircle(context, accent, size, pressed: playing),
            child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: onAccent, size: size * 0.56),
          ),
        );

    final ringArt = SizedBox(
      width: 42,
      height: 42,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RepaintBoundary(
            child: Consumer(builder: (context, ref, _) {
              final progress = ref.watch(playerProvider.select((s) => s.progress));
              return CustomPaint(
                size: const Size.square(42),
                painter: _RingPainter(
                  progress: progress,
                  color: accent,
                  track: NeuTheme.onSurfaceVariant(context).withAlpha(45),
                ),
              );
            }),
          ),
          ClipOval(
            child: Artwork.square(track.thumbnailUrl,
                key: ValueKey(track.id), size: 34, radius: 0),
          ),
        ],
      ),
    );

    final pill = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTapPill,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(7, 7, 8, 7),
        child: Row(
          children: [
            ringArt,
            const SizedBox(width: 10),
            EqualizerBars(playing: playing, size: 14),
            const SizedBox(width: 10),
            Expanded(
              child: Text(track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NeuTheme.body(context, size: 13, weight: FontWeight.w700)),
            ),
            const SizedBox(width: 8),
            playButton(38),
          ],
        ),
      ),
    );

    final card = Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      child: Column(
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: onOpenPlayer,
                child: AnimatedSwitcher(
                  duration: NeuTheme.animDuration,
                  child: Artwork.square(track.thumbnailUrl,
                      key: ValueKey(track.id), size: 56, radius: 14),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onOpenPlayer,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.body(context, size: 16, weight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(track.artistName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.body(context,
                              size: 13, weight: FontWeight.w500, color: accent)),
                    ],
                  ),
                ),
              ),
              LikeButton(track: track, size: 26),
              IconButton(
                tooltip: 'Open player',
                onPressed: onOpenPlayer,
                icon: Icon(Icons.open_in_full_rounded,
                    size: 20, color: NeuTheme.onSurfaceVariant(context)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          RepaintBoundary(
            child: Consumer(builder: (context, ref, _) {
              final pos = ref.watch(playerProvider.select((s) => s.position));
              final dur = ref.watch(playerProvider.select((s) => s.duration));
              final v = dur.inMilliseconds == 0
                  ? 0.0
                  : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);
              final cap = NeuTheme.caption(context, size: 11);
              return Row(
                children: [
                  Text(formatDuration(pos), style: cap),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: Stack(
                        children: [
                          Container(
                              height: 4, color: NeuTheme.onSurface(context).withAlpha(30)),
                          FractionallySizedBox(
                            widthFactor: v,
                            child: Container(height: 4, color: accent),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(dur == Duration.zero ? '--:--' : formatDuration(dur), style: cap),
                ],
              );
            }),
          ),
          const Spacer(),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              NeuIconButton(
                  icon: Icons.skip_previous_rounded, size: 44, onPressed: p.skipPrevious),
              const SizedBox(width: 22),
              playButton(52),
              const SizedBox(width: 22),
              NeuIconButton(icon: Icons.skip_next_rounded, size: 44, onPressed: p.skipNext),
            ],
          ),
        ],
      ),
    );

    return AnimatedBuilder(
      animation: t,
      builder: (context, _) {
        final v = t.value.clamp(0.0, 1.0);
        return Stack(
          children: [
            Align(
              alignment: Alignment.bottomCenter,
              child: IgnorePointer(
                ignoring: v > 0.5,
                child: Opacity(
                  opacity: (1 - v * 2.5).clamp(0.0, 1.0),
                  child: SizedBox.fromSize(size: pillSize, child: pill),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: v < 0.5,
                child: Opacity(
                  opacity: ((v - 0.45) / 0.55).clamp(0.0, 1.0),
                  child: card,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
