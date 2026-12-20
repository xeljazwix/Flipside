import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/player/media_volume_provider.dart';
import '../../../core/theme/appearance_provider.dart';
import '../../../core/theme/neumorphic_theme.dart';

/// Live media volume slider with neumorphic, slim, and tick styles.
class PlayerVolumeBar extends ConsumerStatefulWidget {
  final VolumeBarStyle? styleOverride;
  final double horizontalPadding;
  final bool compact;
  final double? previewValue;

  const PlayerVolumeBar({
    super.key,
    this.styleOverride,
    this.horizontalPadding = 28,
    this.compact = false,
    this.previewValue,
  });

  @override
  ConsumerState<PlayerVolumeBar> createState() => _PlayerVolumeBarState();
}

class _PlayerVolumeBarState extends ConsumerState<PlayerVolumeBar> {
  double? _drag;
  int _lastHapticStep = -1;

  @override
  Widget build(BuildContext context) {
    final vol = ref.watch(mediaVolumeProvider);
    final appStyle = ref.watch(appearanceProvider.select((a) => a.volumeBarStyle));
    final style = widget.styleOverride ?? appStyle;
    final value = widget.previewValue ?? _drag ?? vol.ratio;
    final accent = NeuTheme.accentColor(context);
    final base = NeuTheme.surface(context);
    final muted = NeuTheme.onSurfaceVariant(context);
    final dragging = _drag != null;
    final iconSize = widget.compact ? 17.0 : 19.0;
    final leftIcon = value <= 0.01
        ? Icons.volume_off_rounded
        : value < 0.45
            ? Icons.volume_down_rounded
            : Icons.volume_up_rounded;

    void updateAt(double x, double width) {
      if (widget.previewValue != null || width <= 0) return;
      final next = (x / width).clamp(0.0, 1.0);
      final step = MediaVolumeState.ratioToStep(next, vol.min, vol.max);
      if (step != _lastHapticStep) {
        _lastHapticStep = step;
        HapticFeedback.selectionClick();
      }
      setState(() => _drag = next);
      ref.read(mediaVolumeProvider.notifier).setRatio(next);
    }

    void commit() {
      if (widget.previewValue != null) return;
      final d = _drag;
      if (d != null) {
        ref.read(mediaVolumeProvider.notifier).setRatio(d, forceWrite: true);
      }
      setState(() => _drag = null);
      _lastHapticStep = -1;
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
      child: Row(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.previewValue != null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    ref.read(mediaVolumeProvider.notifier).toggleMute();
                  },
            child: Padding(
              padding: const EdgeInsets.only(right: 10, top: 4, bottom: 4),
              child: AnimatedSwitcher(
                duration: NeuTheme.animFast,
                child: Icon(
                  leftIcon,
                  key: ValueKey(leftIcon),
                  size: iconSize,
                  color: value <= 0.01 ? accent : muted,
                ),
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final w = box.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (d) => updateAt(d.localPosition.dx, w),
                  onHorizontalDragUpdate: (d) => updateAt(d.localPosition.dx, w),
                  onHorizontalDragEnd: (_) => commit(),
                  onHorizontalDragCancel: commit,
                  onTapDown: (d) => updateAt(d.localPosition.dx, w),
                  onTapUp: (_) => commit(),
                  child: SizedBox(
                    height: widget.compact ? 26 : 30,
                    child: switch (style) {
                      VolumeBarStyle.neumorphic =>
                        _buildNeumorphic(context, w, value, accent, base, dragging),
                      VolumeBarStyle.slim => _buildSlim(context, w, value, accent, dragging),
                      VolumeBarStyle.ticks => _buildTicks(context, value, accent, dragging),
                    },
                  ),
                );
              },
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.previewValue != null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    ref.read(mediaVolumeProvider.notifier).nudge(1);
                  },
            child: Padding(
              padding: const EdgeInsets.only(left: 10, top: 4, bottom: 4),
              child: Icon(
                Icons.volume_up_rounded,
                size: iconSize,
                color: value >= 0.98 ? accent : muted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNeumorphic(
    BuildContext context,
    double w,
    double value,
    Color accent,
    Color base,
    bool dragging,
  ) {
    final trackH = widget.compact ? 6.0 : 8.0;
    final thumbSize = widget.compact ? 16.0 : 18.0;
    return Stack(
      alignment: Alignment.centerLeft,
      clipBehavior: Clip.none,
      children: [
        Container(
          height: trackH,
          decoration: NeuTheme.insetDecoration(base, radius: trackH / 2),
        ),
        AnimatedContainer(
          duration: dragging ? Duration.zero : NeuTheme.animFast,
          height: trackH,
          width: (w * value).clamp(value > 0.01 ? trackH : 0.0, w),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(trackH / 2),
            gradient: LinearGradient(colors: [accent.withAlpha(170), accent]),
            boxShadow: [BoxShadow(color: accent.withAlpha(55), blurRadius: 6)],
          ),
        ),
        Positioned(
          left: (w * value - thumbSize / 2).clamp(-2.0, w - thumbSize + 2),
          child: AnimatedScale(
            scale: dragging ? 1.25 : 1.0,
            duration: NeuTheme.animFast,
            child: Container(
              width: thumbSize,
              height: thumbSize,
              decoration: BoxDecoration(
                color: base,
                gradient: NeuTheme.convexOn(base),
                shape: BoxShape.circle,
                boxShadow: NeuTheme.raisedOn(base, distance: 2.5),
              ),
              child: Center(
                child: Container(
                  width: widget.compact ? 5.5 : 6.5,
                  height: widget.compact ? 5.5 : 6.5,
                  decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSlim(
    BuildContext context,
    double w,
    double value,
    Color accent,
    bool dragging,
  ) {
    final h = dragging ? 6.0 : (widget.compact ? 3.0 : 3.5);
    final thumb = widget.compact ? 10.0 : 11.0;
    return Stack(
      alignment: Alignment.centerLeft,
      clipBehavior: Clip.none,
      children: [
        AnimatedContainer(
          duration: NeuTheme.animFast,
          height: h,
          decoration: BoxDecoration(
            color: NeuTheme.onSurface(context).withAlpha(36),
            borderRadius: BorderRadius.circular(h / 2),
          ),
        ),
        AnimatedContainer(
          duration: dragging ? Duration.zero : NeuTheme.animFast,
          height: h,
          width: (w * value).clamp(0.0, w),
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(h / 2),
          ),
        ),
        Positioned(
          left: (w * value - thumb / 2).clamp(-thumb / 2, w - thumb / 2),
          child: AnimatedScale(
            scale: dragging ? 1.4 : 1.0,
            duration: NeuTheme.animFast,
            child: Container(
              width: thumb,
              height: thumb,
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTicks(
    BuildContext context,
    double value,
    Color accent,
    bool dragging,
  ) {
    const count = 15;
    final activeCount = (value * count).round().clamp(0, count);
    final rest = NeuTheme.onSurface(context).withAlpha(42);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: dragging ? Duration.zero : NeuTheme.animFast,
            width: widget.compact ? 3.5 : 4.0,
            height: i < activeCount
                ? (i == activeCount - 1 && dragging
                    ? (widget.compact ? 18.0 : 20.0)
                    : (widget.compact ? 12.0 : 14.0))
                : (widget.compact ? 7.0 : 8.0),
            decoration: BoxDecoration(
              color: i < activeCount ? accent : rest,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    );
  }
}
