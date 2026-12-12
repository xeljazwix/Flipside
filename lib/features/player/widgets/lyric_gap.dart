import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/lyrics_service.dart';
import '../../../core/player/player_provider.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/motion.dart';

/// A break in the synced lyrics (the intro, or an instrumental part): a
/// music note, and while the break plays, a bar that fills until the next
/// line starts. Other breaks rest as a small, dim note.
class LyricGap extends ConsumerStatefulWidget {
  final LyricEntry entry;
  final IconData icon;
  final bool active;
  final TextAlign textAlign;
  final double fontSize;
  final Color color;
  final Color dimColor;

  const LyricGap({
    super.key,
    required this.entry,
    required this.icon,
    required this.active,
    required this.textAlign,
    required this.fontSize,
    required this.color,
    required this.dimColor,
  });

  @override
  ConsumerState<LyricGap> createState() => _LyricGapState();
}

class _LyricGapState extends ConsumerState<LyricGap> with SingleTickerProviderStateMixin {
  /// Moved every frame while the break plays; the player reports its position
  /// only a few times a second.
  final _progress = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker(_tick);

  Duration _anchorPos = Duration.zero;
  Duration _anchorAt = Duration.zero;
  Duration _est = Duration.zero;

  /// No estimate runs past the last report by more than this.
  static const _maxLead = Duration(milliseconds: 600);

  @override
  void initState() {
    super.initState();
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(LyricGap old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      _start();
    } else if (!widget.active && old.active) {
      _ticker.stop();
    }
  }

  void _start() {
    final st = ref.read(playerProvider);
    _anchorPos = st.position;
    _anchorAt = Duration.zero;
    _est = st.position;
    _progress.value = widget.entry.progressAt(_est);
    if (_ticker.isActive) _ticker.stop();
    _ticker.start();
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
    final back = _est - est;
    if (back <= Duration.zero || back > const Duration(milliseconds: 300)) _est = est;
    _progress.value = widget.entry.progressAt(_est);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    final center = widget.textAlign == TextAlign.center;
    final noteSize = widget.fontSize * 0.95;
    final barWidth = (widget.fontSize * 5).clamp(96.0, 168.0);
    final track = widget.dimColor.withValues(alpha: 0.16);

    return Column(
      crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Breathing(
          active: active,
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(
              end: active ? widget.color : widget.dimColor.withValues(alpha: 0.32),
            ),
            duration: NeuTheme.animDuration,
            curve: NeuTheme.animCurve,
            builder: (context, c, _) => Icon(widget.icon, size: noteSize, color: c),
          ),
        ),
        // The bar grows in under the note while the break plays.
        AnimatedSize(
          duration: NeuTheme.animDuration,
          curve: NeuTheme.animCurve,
          alignment: Alignment.topCenter,
          child: !active
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: FadeSlideIn(
                    child: SizedBox(
                      width: barWidth,
                      height: 6,
                      child: ValueListenableBuilder<double>(
                        valueListenable: _progress,
                        builder: (context, p, _) => DecoratedBox(
                          decoration: BoxDecoration(
                            color: track,
                            borderRadius: BorderRadius.circular(NeuTheme.radiusFull),
                          ),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: p,
                              heightFactor: 1,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: widget.color,
                                  borderRadius: BorderRadius.circular(NeuTheme.radiusFull),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
