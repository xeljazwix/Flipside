import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/player/playback_settings.dart';
import '../../../core/player/sleep_timer.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/sheets.dart';
import '../../../core/ui/widgets/neu_button.dart';
import '../../../core/ui/widgets/neu_container.dart';
import '../../../core/ui/widgets/neu_switch.dart';

Future<void> showSleepTimer() => showNeuSheet((_) => const _SleepTimerSheet());

/// "23:41" / "1:05:00" for a countdown.
String sleepCountdown(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// Short status for a settings row: "23 min left", "After this song", "Off".
String sleepSummary(SleepTimerState s) {
  if (s.endOfSong) return 'After this song';
  if (s.endsAt == null) return 'Off';
  final mins = (s.remaining.inSeconds / 60).ceil();
  return mins >= 60
      ? '${mins ~/ 60} h ${(mins % 60).toString().padLeft(2, '0')} min left'
      : '$mins min left';
}

/// Rebuilds every second while a countdown runs.
class SleepTicker extends ConsumerStatefulWidget {
  final Widget Function(BuildContext context, SleepTimerState timer) builder;
  const SleepTicker({super.key, required this.builder});

  @override
  ConsumerState<SleepTicker> createState() => _SleepTickerState();
}

class _SleepTickerState extends ConsumerState<SleepTicker> {
  Timer? _tick;

  void _sync(bool counting) {
    if (counting && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!counting) {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final timer = ref.watch(sleepTimerProvider);
    _sync(timer.endsAt != null);
    return widget.builder(context, timer);
  }
}

/// The player's sleep indicator: a small moon and the time left, in place
/// of [fallback] while the timer runs. Tap to change it.
class SleepBadge extends StatelessWidget {
  final Widget fallback;
  final Color? color;
  const SleepBadge({super.key, required this.fallback, this.color});

  @override
  Widget build(BuildContext context) {
    return SleepTicker(builder: (context, timer) {
      final c = color ?? NeuTheme.accentColor(context);
      return AnimatedSwitcher(
        duration: NeuTheme.animDuration,
        switchInCurve: NeuTheme.animCurve,
        child: !timer.active
            ? KeyedSubtree(key: const ValueKey('off'), child: fallback)
            : GestureDetector(
                key: const ValueKey('on'),
                behavior: HitTestBehavior.opaque,
                onTap: showSleepTimer,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.bedtime_rounded, size: 12, color: c),
                    const SizedBox(width: 5),
                    Text(
                      timer.endOfSong
                          ? 'SLEEP · END OF SONG'
                          : 'SLEEP · ${sleepCountdown(timer.remaining)}',
                      style: NeuTheme.label(context).copyWith(
                        fontSize: 10,
                        color: c,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
      );
    });
  }
}

class _SleepTimerSheet extends ConsumerStatefulWidget {
  const _SleepTimerSheet();

  @override
  ConsumerState<_SleepTimerSheet> createState() => _SleepTimerSheetState();
}

class _SleepTimerSheetState extends ConsumerState<_SleepTimerSheet> {
  static const _presets = [5, 10, 15, 30, 45, 60, 90, 120];

  double _custom = 25;

  static String _label(int mins) => mins < 60
      ? '$mins min'
      : mins % 60 == 0
          ? '${mins ~/ 60} h'
          : '${mins ~/ 60} h ${mins % 60}';

  void _start(Duration d) {
    HapticFeedback.selectionClick();
    ref.read(sleepTimerProvider.notifier).start(d);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final timerN = ref.read(sleepTimerProvider.notifier);
    final pb = ref.watch(playbackSettingsProvider);
    final accent = NeuTheme.accentColor(context);

    final status = SleepTicker(builder: (context, timer) {
      return AnimatedSize(
        duration: NeuTheme.animDuration,
        curve: NeuTheme.animCurve,
        alignment: Alignment.topCenter,
        child: !timer.active
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
                child: NeuContainer(
                  isInset: true,
                  borderRadius: 26,
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                  child: Column(
                    children: [
                      Text(
                        timer.endOfSong ? 'End of song' : sleepCountdown(timer.remaining),
                        style: NeuTheme.display(context, size: timer.endOfSong ? 24 : 40)
                            .copyWith(
                          color: accent,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        timer.endOfSong
                            ? 'Music stops when this song ends'
                            : 'Music stops at ${TimeOfDay.fromDateTime(timer.endsAt!).format(context)}',
                        style: NeuTheme.caption(context, size: 13),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          if (!timer.endOfSong) ...[
                            Expanded(
                              child: NeuButton(
                                borderRadius: 18,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                onPressed: () => timerN.extend(const Duration(minutes: 5)),
                                child: const Text('+5 min', style: TextStyle(fontSize: 13)),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: NeuButton(
                                borderRadius: 18,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                onPressed: () => timerN.extend(const Duration(minutes: 15)),
                                child: const Text('+15 min', style: TextStyle(fontSize: 13)),
                              ),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: NeuButton(
                              borderRadius: 18,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              textColor: NeuTheme.error,
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                timerN.cancel();
                              },
                              child: const Text('Turn off', style: TextStyle(fontSize: 13)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
      );
    });

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 14),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.bedtime_outlined, size: 16, color: NeuTheme.onSurfaceVariant(context)),
              const SizedBox(width: 6),
              Text('SLEEP TIMER', style: NeuTheme.label(context)),
            ],
          ),
          const SizedBox(height: 14),
          status,
          // Presets, four to a row.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: LayoutBuilder(builder: (context, box) {
              const gap = 12.0;
              final w = (box.maxWidth - gap * 3) / 4;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final m in _presets)
                    NeuContainer(
                      width: w,
                      height: 48,
                      borderRadius: 18,
                      distance: 3,
                      onTap: () => _start(Duration(minutes: m)),
                      child: Center(
                        child: Text(_label(m),
                            style: NeuTheme.body(context, size: 13.5, weight: FontWeight.w700)),
                      ),
                    ),
                ],
              );
            }),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: NeuContainer(
              height: 52,
              borderRadius: 20,
              distance: 3,
              onTap: () {
                HapticFeedback.selectionClick();
                timerN.endOfSong();
                Navigator.of(context).pop();
              },
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.music_off_outlined, size: 18, color: accent),
                  const SizedBox(width: 8),
                  Text('At the end of this song',
                      style: NeuTheme.body(context, size: 14, weight: FontWeight.w700)),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Row(
              children: [
                Text('Custom', style: NeuTheme.body(context, size: 15, weight: FontWeight.w600)),
                const Spacer(),
                Text(_label(_custom.round()), style: NeuTheme.caption(context, size: 13)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
            child: Row(
              children: [
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: accent,
                      inactiveTrackColor: NeuTheme.onSurfaceVariant(context).withAlpha(50),
                      thumbColor: accent,
                      overlayColor: accent.withAlpha(30),
                      trackHeight: 6,
                    ),
                    child: Slider(
                      value: _custom,
                      min: 1,
                      max: 180,
                      divisions: 179,
                      onChanged: (v) => setState(() => _custom = v),
                    ),
                  ),
                ),
                NeuButton.accent(
                  borderRadius: 18,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                  onPressed: () => _start(Duration(minutes: _custom.round())),
                  child: const Text('Start', style: TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ),
          InkWell(
            onTap: () => ref
                .read(playbackSettingsProvider.notifier)
                .update((s) => s.copyWith(sleepFade: !s.sleepFade)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 20, 14),
              child: Row(
                children: [
                  Icon(Icons.blur_linear_rounded, color: NeuTheme.onSurfaceVariant(context)),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Fade out',
                            style: NeuTheme.body(context, size: 15, weight: FontWeight.w600)),
                        Text('Dim the music gently before it stops',
                            style: NeuTheme.caption(context, size: 12.5)),
                      ],
                    ),
                  ),
                  NeuSwitch(
                    value: pb.sleepFade,
                    onChanged: (v) => ref
                        .read(playbackSettingsProvider.notifier)
                        .update((s) => s.copyWith(sleepFade: v)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
