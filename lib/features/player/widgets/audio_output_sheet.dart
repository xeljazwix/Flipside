import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/networking/app_router.dart';
import '../../../core/player/audio_output.dart';
import '../../../core/support/platform.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/sheets.dart';

IconData outputIcon(OutputKind kind) => switch (kind) {
      OutputKind.phone => Icons.smartphone_rounded,
      OutputKind.bluetooth => Icons.bluetooth_audio_rounded,
      OutputKind.wired => Icons.headphones_rounded,
      OutputKind.usb => Icons.usb_rounded,
      OutputKind.hdmi => Icons.tv_rounded,
      OutputKind.airplay => Icons.airplay_rounded,
      OutputKind.car || OutputKind.carplay => Icons.directions_car_rounded,
    };

/// The output the music plays on (phone, Bluetooth device, Android Auto…),
/// as a pill in the player's button row. Tapping it opens
/// [showAudioOutputSheet]. It takes whatever width the row leaves.
class AudioOutputPill extends ConsumerWidget {
  /// Opens a page after the player collapses (the player kit's goTo).
  final void Function(String route)? onNavigate;

  const AudioOutputPill({super.key, this.onNavigate});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(audioOutputProvider).current;
    final accent = NeuTheme.accentColor(context);
    final on = current.external;
    return Semantics(
      button: true,
      label: 'Playing on ${current.name}',
      child: Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          showAudioOutputSheet(onNavigate: onNavigate);
        },
        child: AnimatedContainer(
          duration: NeuTheme.animDuration,
          curve: NeuTheme.animCurve,
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: on ? accent.withAlpha(38) : NeuTheme.onSurface(context).withAlpha(16),
            borderRadius: BorderRadius.circular(17),
          ),
          child: AnimatedSwitcher(
            duration: NeuTheme.animDuration,
            switchInCurve: NeuTheme.animCurve,
            switchOutCurve: NeuTheme.animCurve,
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: ScaleTransition(scale: Tween(begin: 0.9, end: 1.0).animate(a), child: c),
            ),
            child: LayoutBuilder(
              key: ValueKey(current),
              // Too narrow for a readable name: the icon alone.
              builder: (context, box) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(outputIcon(current.kind),
                      size: 16, color: on ? accent : NeuTheme.onSurfaceVariant(context)),
                  if (box.maxWidth >= 64) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        current.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NeuTheme.body(context,
                            size: 12.5,
                            weight: FontWeight.w600,
                            color: NeuTheme.onSurface(context)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where the music is playing, what else is connected, and ways to change
/// it: Android's own output picker, Bluetooth settings, and the app's
/// equalizer and audio settings.
Future<void> showAudioOutputSheet({void Function(String route)? onNavigate}) =>
    showNeuSheet((ctx) => _OutputSheet(onNavigate: onNavigate));

class _OutputSheet extends ConsumerWidget {
  final void Function(String route)? onNavigate;
  const _OutputSheet({this.onNavigate});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final out = ref.watch(audioOutputProvider);
    final current = out.current;
    final accent = NeuTheme.accentColor(context);
    final others = out.others;
    void close() => Navigator.of(context).pop();
    var i = 0;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 18),
          FadeSlideIn(
            index: i++,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: NeuTheme.accentCircle(context, accent, 56),
                    child: AnimatedSwitcher(
                      duration: NeuTheme.animDuration,
                      child: Icon(outputIcon(current.kind),
                          key: ValueKey(current.kind),
                          size: 26,
                          color: NeuTheme.onAccentColor(context)),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('PLAYING ON', style: NeuTheme.label(context)),
                        const SizedBox(height: 4),
                        AnimatedSwitcher(
                          duration: NeuTheme.animDuration,
                          layoutBuilder: (c, prev) => Stack(
                            alignment: Alignment.centerLeft,
                            children: [...prev, ?c],
                          ),
                          child: Text(
                            current.name,
                            key: ValueKey(current),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: NeuTheme.body(context, size: 19, weight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(current.kind.label, style: NeuTheme.caption(context)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (current.kind == OutputKind.car)
            FadeSlideIn(
              index: i++,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
                child: Text(
                  'While the car is connected, Android Auto decides where music plays.',
                  style: NeuTheme.caption(context),
                ),
              ),
            ),
          if (others.isNotEmpty) ...[
            const SizedBox(height: 20),
            FadeSlideIn(
              index: i++,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text('ALSO CONNECTED', style: NeuTheme.label(context)),
              ),
            ),
            for (final d in others)
              FadeSlideIn(
                index: i++,
                child: SheetAction(
                  icon: outputIcon(d.kind),
                  label: d.name,
                  onTap: () {
                    close();
                    AudioOutputActions.chooseOutput();
                  },
                ),
              ),
          ],
          const SizedBox(height: 10),
          Divider(height: 1, indent: 24, endIndent: 24, color: NeuTheme.divider(context)),
          const SizedBox(height: 4),
          FadeSlideIn(
            index: i++,
            child: SheetAction(
              icon: Icons.speaker_group_rounded,
              label: 'Choose where to play',
              color: accent,
              onTap: () {
                close();
                AudioOutputActions.chooseOutput();
              },
            ),
          ),
          if (!onIPhone) // iOS has it in the picker above.
            FadeSlideIn(
            index: i++,
            child: SheetAction(
              icon: Icons.bluetooth_rounded,
              label: 'Bluetooth settings',
              onTap: () {
                close();
                AudioOutputActions.openBluetooth();
              },
            ),
          ),
          if (onNavigate != null) ...[
            FadeSlideIn(
              index: i++,
              child: SheetAction(
                icon: Icons.equalizer_rounded,
                label: 'Equalizer',
                onTap: () {
                  close();
                  onNavigate!(AppRouter.equalizer);
                },
              ),
            ),
            FadeSlideIn(
              index: i++,
              child: SheetAction(
                icon: Icons.tune_rounded,
                label: 'Audio settings',
                onTap: () {
                  close();
                  onNavigate!('${AppRouter.settings}/audio');
                },
              ),
            ),
          ],
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
