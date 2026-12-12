import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/networking/app_router.dart';
import '../../../core/player/playback_settings.dart';
import '../../../core/player/player_provider.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/detail_scaffold.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/widgets/neu_button.dart';
import '../../../core/ui/widgets/neu_container.dart';
import '../../../core/ui/widgets/neu_icon_button.dart';
import '../widgets/dj_controls.dart';
import '../widgets/eq_profiles_panel.dart';

class EqualizerScreen extends ConsumerStatefulWidget {
  const EqualizerScreen({super.key});

  @override
  ConsumerState<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends ConsumerState<EqualizerScreen> {
  static String _bandLabel(int hz) => hz >= 1000 ? '${hz ~/ 1000}K' : '$hz';

  @override
  void initState() {
    super.initState();
    // Install the effect chain now, so every fader and knob move from here
    // on is a live gain change you hear immediately.
    ref.read(playerProvider.notifier).armEffects();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(playbackSettingsProvider);
    final n = ref.read(playbackSettingsProvider.notifier);
    final top = MediaQuery.paddingOf(context).top;
    final accent = NeuTheme.accentColor(context);

    Widget panel(int index, String title, Widget child) => FadeSlideIn(
          index: index,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 6, bottom: 12),
                  child: Text(title, style: NeuTheme.label(context)),
                ),
                NeuContainer(
                  borderRadius: 30,
                  padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
                  child: child,
                ),
              ],
            ),
          ),
        );

    const faderH = 190.0;
    // dB scale beside the faders, aligned with the fader tick marks (the
    // fader slot spans its height minus the cap, below a readout line).
    const labels = ['+12', '+6', '0', '-6', '-12'];
    final scale = SizedBox(
      width: 24,
      height: 22 + faderH,
      child: Stack(
        children: [
          for (var i = 0; i < labels.length; i++)
            Positioned(
              right: 0,
              // Readout line (22) + half a cap (13), then evenly down the slot.
              top: 22 + 13 + i / (labels.length - 1) * (faderH - 26) - 5,
              child: Text(labels[i],
                  style: NeuTheme.caption(context, size: 8.5).copyWith(
                    height: 1.15,
                    fontWeight: FontWeight.w600,
                    color: labels[i] == '0' ? accent : null,
                  )),
            ),
        ],
      ),
    );

    return DetailScaffold(
      title: 'Equalizer',
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, top + 70, 20, 22),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('EQUALIZER', style: NeuTheme.display(context, size: 26)),
                      const SizedBox(height: 4),
                      Text(s.eqEnabled ? 'Shaping every song you play' : 'Bypassed',
                          style: NeuTheme.caption(context, size: 13)),
                    ],
                  ),
                ),
                Column(
                  children: [
                    NeuIconButton(
                      icon: Icons.power_settings_new_rounded,
                      size: 54,
                      isHeld: s.eqEnabled,
                      onPressed: () => n.update((x) => x.copyWith(eqEnabled: !x.eqEnabled)),
                    ),
                    const SizedBox(height: 6),
                    _Led(on: s.eqEnabled, label: s.eqEnabled ? 'ON' : 'OFF'),
                  ],
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: panel(
            0,
            'MIXER',
            Column(
              children: [
                EqDisplay(
                  bands: kEqBands,
                  gains: s.eqBands,
                  bassDb: s.bass * 10,
                  enabled: s.eqEnabled,
                  title: s.eqPreset,
                  status: s.eqEnabled ? 'EQ ON' : 'BYPASS',
                ),
                const SizedBox(height: 18),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    scale,
                    const SizedBox(width: 2),
                    for (var i = 0; i < kEqBands.length; i++)
                      Expanded(
                        child: AnimatedOpacity(
                          duration: NeuTheme.animFast,
                          opacity: s.eqEnabled ? 1 : 0.55,
                          child: DjFader(
                            value: s.eqBands[i],
                            label: _bandLabel(kEqBands[i]),
                            active: s.eqEnabled,
                            height: faderH,
                            onChanged: (db) => n.setBand(i, db),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                Builder(builder: (context) {
                  final names = kEqPresets.keys.toList();
                  const perRow = 4;
                  return Column(
                    children: [
                      for (var r = 0; r * perRow < names.length; r++)
                        Padding(
                          padding: EdgeInsets.only(top: r == 0 ? 0 : 10),
                          child: Row(
                            children: [
                              for (var c = 0; c < perRow; c++) ...[
                                if (c > 0) const SizedBox(width: 10),
                                Expanded(
                                  child: r * perRow + c < names.length
                                      ? DjPad(
                                          label: names[r * perRow + c],
                                          active: s.eqEnabled &&
                                              s.eqPreset == names[r * perRow + c],
                                          onTap: () => n.applyPreset(names[r * perRow + c]),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            ],
                          ),
                        ),
                    ],
                  );
                }),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: panel(1, 'MY PROFILES', const EqProfilesPanel()),
        ),
        SliverToBoxAdapter(
          child: panel(
            2,
            'EFFECTS',
            Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    DjKnob(
                      label: 'BASS',
                      value: s.bass,
                      valueText: s.bass == 0 ? 'Off' : '+${(s.bass * 10).toStringAsFixed(1)} dB',
                      onChanged: (v) => n.update((x) => x.copyWith(bass: v)),
                    ),
                    DjKnob(
                      label: '3D',
                      value: s.width,
                      valueText: s.width == 0 ? 'Off' : '${(s.width * 100).round()}%',
                      onChanged: (v) => n.update((x) => x.copyWith(width: v)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  'Bass lifts the low end. 3D widens the stereo image; it works best '
                  'on headphones. Double-tap a knob or fader to reset it.',
                  textAlign: TextAlign.center,
                  style: NeuTheme.caption(context, size: 12),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: FadeSlideIn(
            index: 3,
            child: Center(
              child: NeuButton(
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  n.update((x) => x.copyWith(
                        eqBands: List<double>.from(kEqPresets['Flat']!),
                        eqPreset: 'Flat',
                        bass: 0,
                        width: 0,
                      ));
                },
                borderRadius: 22,
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.restart_alt_rounded, size: 18, color: NeuTheme.onSurface(context)),
                    const SizedBox(width: 8),
                    Text('Reset all', style: NeuTheme.body(context, size: 14, weight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: kBottomChrome)),
      ],
    );
  }
}

class _Led extends StatelessWidget {
  final bool on;
  final String label;
  const _Led({required this.on, required this.label});

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: NeuTheme.animFast,
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? NeuTheme.lighten(accent, 0.2) : NeuTheme.darken(NeuTheme.surface(context), 0.3),
            boxShadow: on ? [BoxShadow(color: accent, blurRadius: 6)] : null,
          ),
        ),
        const SizedBox(width: 5),
        Text(label,
            style: NeuTheme.label(context).copyWith(
              fontSize: 8.5,
              color: on ? accent : NeuTheme.onSurfaceVariant(context),
            )),
      ],
    );
  }
}
