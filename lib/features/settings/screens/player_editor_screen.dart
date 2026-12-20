import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/networking/app_router.dart';
import '../../../core/theme/appearance_provider.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/common.dart';
import '../../../core/ui/kit/glass.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/widgets/neu_button.dart';
import '../../../core/ui/widgets/neu_container.dart';
import '../../../core/ui/widgets/neu_icon_button.dart';
import '../../../core/ui/widgets/neu_switch.dart';
import '../../player/screens/player_screen.dart';

/// Interactive editor for the Custom player style: drag-and-drop block order,
/// per-block styling, layout spacing, and starter presets with a live preview.
class PlayerEditorScreen extends ConsumerStatefulWidget {
  const PlayerEditorScreen({super.key});

  @override
  ConsumerState<PlayerEditorScreen> createState() => _PlayerEditorScreenState();
}

class _PlayerEditorScreenState extends ConsumerState<PlayerEditorScreen> {
  late CustomPlayerConfig _draft;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _draft = ref.read(appearanceProvider).customPlayer;
  }

  void _update(CustomPlayerConfig next) => setState(() => _draft = next);

  void _reset() {
    HapticFeedback.selectionClick();
    setState(() => _draft = const CustomPlayerConfig());
    showToast(context, 'Reset to default layout', icon: Icons.refresh_rounded);
  }

  void _save() {
    HapticFeedback.lightImpact();
    ref.read(appearanceProvider.notifier).update(
          (s) => s.copyWith(
            playerStyle: PlayerStyle.custom,
            customPlayer: _draft,
          ),
        );
    showToast(context, 'Custom player saved', icon: Icons.check_rounded);
    if (AppRouter.router.canPop()) AppRouter.router.pop();
  }

  @override
  Widget build(BuildContext context) {
    final bg = NeuTheme.background(context);
    final accent = NeuTheme.accentColor(context);
    final topPad = MediaQuery.paddingOf(context).top;
    final screenH = MediaQuery.sizeOf(context).height;
    final dark = NeuTheme.isDark(context);
    // Keep the preview tall enough to inspect every control while leaving room
    // for the editor tabs on shorter screens.
    final previewH = (screenH * 0.37).clamp(220.0, 330.0);

    return Scaffold(
      backgroundColor: bg,
      body: Column(
        children: [
          Glass(
            sigma: 14,
            radius: 0,
            opacity: 0.72,
            padding: EdgeInsets.fromLTRB(14, topPad + 8, 14, 10),
            child: Row(
              children: [
                NeuIconButton(
                  icon: Icons.arrow_back_rounded,
                  size: 38,
                  glass: true,
                  onPressed: () {
                    if (AppRouter.router.canPop()) AppRouter.router.pop();
                  },
                ),
                const SizedBox(width: 10),
                // AkiraExpanded is wide; scale down gently so the title never clips at 360 dp.
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'PLAYER EDITOR',
                        maxLines: 1,
                        style: NeuTheme.display(context, size: 15.5, letterSpacing: 0.6),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                NeuIconButton(
                  icon: Icons.refresh_rounded,
                  size: 38,
                  glass: true,
                  onPressed: _reset,
                ),
                const SizedBox(width: 8),
                NeuButton.accent(
                  borderRadius: 999,
                  padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
                  onPressed: _save,
                  child: Text(
                    'Save',
                    style: NeuTheme.body(
                      context,
                      size: 13,
                      weight: FontWeight.w700,
                      color: NeuTheme.onAccent(accent),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: SizedBox(
              height: previewH,
              width: double.infinity,
              child: Center(
                child: AspectRatio(
                  aspectRatio: 390 / 760,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: NeuTheme.onSurface(context).withAlpha(dark ? 32 : 24),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withAlpha(dark ? 115 : 38),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: CustomPlayerPreview(config: _draft),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: NeuTabs(
              margin: EdgeInsets.zero,
              labels: const ['Blocks', 'Style', 'Presets'],
              index: _tab,
              onChanged: (i) {
                HapticFeedback.selectionClick();
                setState(() => _tab = i);
              },
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: AnimatedSwitcher(
              duration: NeuTheme.animDuration,
              switchInCurve: NeuTheme.animCurve,
              switchOutCurve: NeuTheme.animCurve,
              child: switch (_tab) {
                0 => _BlocksTab(
                    key: const ValueKey('blocks'),
                    config: _draft,
                    onChanged: _update,
                    onOpenStyle: () => setState(() => _tab = 1),
                  ),
                1 => _StyleTab(
                    key: const ValueKey('style'),
                    config: _draft,
                    onChanged: _update,
                  ),
                _ => _PresetsTab(
                    key: const ValueKey('presets'),
                    config: _draft,
                    onPick: (preset) {
                      HapticFeedback.selectionClick();
                      _update(preset.config);
                      showToast(
                        context,
                        'Loaded ${preset.name}',
                        icon: Icons.tune_rounded,
                      );
                    },
                  ),
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _BlocksTab extends StatelessWidget {
  final CustomPlayerConfig config;
  final ValueChanged<CustomPlayerConfig> onChanged;
  final VoidCallback onOpenStyle;

  const _BlocksTab({
    super.key,
    required this.config,
    required this.onChanged,
    required this.onOpenStyle,
  });

  static IconData _iconFor(CustomPlayerBlock b) => switch (b) {
        CustomPlayerBlock.topBar => Icons.view_day_rounded,
        CustomPlayerBlock.artwork => Icons.album_rounded,
        CustomPlayerBlock.titleInfo => Icons.title_rounded,
        CustomPlayerBlock.seekBar => Icons.linear_scale_rounded,
        CustomPlayerBlock.controls => Icons.play_circle_outline_rounded,
        CustomPlayerBlock.volumeBar => Icons.volume_up_rounded,
        CustomPlayerBlock.actionsBar => Icons.more_horiz_rounded,
        CustomPlayerBlock.inlineLyrics => Icons.lyrics_outlined,
      };

  static bool _hasStyle(CustomPlayerBlock b) =>
      b != CustomPlayerBlock.topBar && b != CustomPlayerBlock.inlineLyrics;

  @override
  Widget build(BuildContext context) {
    final blocks = CustomPlayerConfig.normalizeOrder(config.blockOrder);
    final accent = NeuTheme.accentColor(context);
    final muted = NeuTheme.onSurfaceVariant(context);

    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, kBottomChrome),
      buildDefaultDragHandles: false,
      itemCount: blocks.length,
      onReorderItem: (oldIndex, newIndex) {
        HapticFeedback.selectionClick();
        onChanged(config.reorderBlock(oldIndex, newIndex));
      },
      proxyDecorator: (child, index, animation) {
        return AnimatedBuilder(
          animation: animation,
          builder: (context, c) {
            final t = Curves.easeOut.transform(animation.value);
            return Transform.scale(
              scale: 1.0 + 0.02 * t,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: accent.withAlpha((150 * t).round()),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha((72 * t).round()),
                      blurRadius: 16 * t,
                      offset: Offset(0, 6 * t),
                    ),
                  ],
                ),
                child: c,
              ),
            );
          },
          child: child,
        );
      },
      itemBuilder: (context, index) {
        final block = blocks[index];
        final on = config.isEnabled(block);
        final chipLabel = config.blockStyleChip(block);

        return Padding(
          key: ValueKey(block),
          padding: const EdgeInsets.only(bottom: 8),
          child: AnimatedOpacity(
            duration: NeuTheme.animFast,
            opacity: on ? 1.0 : 0.52,
            child: NeuContainer(
              borderRadius: 16,
              distance: on ? 3 : 1.5,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(
                children: [
                  ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      child: Icon(Icons.drag_indicator_rounded, size: 19, color: muted),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(_iconFor(block), size: 18, color: on ? accent : muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      block.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.body(context, size: 14, weight: FontWeight.w600),
                    ),
                  ),
                  if (on && _hasStyle(block)) ...[
                    const SizedBox(width: 6),
                    Pressable(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onOpenStyle();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              chipLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NeuTheme.caption(context, size: 12, color: muted),
                            ),
                            Icon(Icons.chevron_right_rounded, size: 15, color: muted),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  NeuSwitch(
                    value: on,
                    onChanged: (v) => onChanged(config.toggleBlock(block, v)),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StyleTab extends StatelessWidget {
  final CustomPlayerConfig config;
  final ValueChanged<CustomPlayerConfig> onChanged;

  const _StyleTab({
    super.key,
    required this.config,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final muted = NeuTheme.onSurfaceVariant(context);
    final div = NeuTheme.divider(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, kBottomChrome),
      children: [
        FadeSlideIn(
          child: NeuContainer(
            borderRadius: 22,
            distance: 4,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ChoiceSection<CustomArtworkStyle>(
                  title: 'Artwork',
                  values: CustomArtworkStyle.values,
                  selected: config.artworkStyle,
                  label: (v) => v.label,
                  onSelect: (v) => onChanged(config.copyWith(artworkStyle: v)),
                ),
                Divider(height: 24, color: div),
                _ChoiceSection<CustomControlsStyle>(
                  title: 'Controls',
                  values: CustomControlsStyle.values,
                  selected: config.controlsStyle,
                  label: (v) => v.label,
                  onSelect: (v) => onChanged(config.copyWith(controlsStyle: v)),
                ),
                Divider(height: 24, color: div),
                _ChoiceSection<CustomSeekStyle>(
                  title: 'Seek bar',
                  values: CustomSeekStyle.values,
                  selected: config.seekStyle,
                  label: (v) => v.label,
                  onSelect: (v) => onChanged(config.copyWith(seekStyle: v)),
                ),
                Divider(height: 24, color: div),
                Text('VOLUME BAR', style: NeuTheme.label(context)),
                const SizedBox(height: 10),
                NeuTabs(
                  margin: EdgeInsets.zero,
                  labels: [for (final s in VolumeBarStyle.values) s.label],
                  index: config.volumeStyle.index,
                  onChanged: (i) {
                    HapticFeedback.selectionClick();
                    onChanged(config.copyWith(volumeStyle: VolumeBarStyle.values[i]));
                  },
                ),
                Divider(height: 24, color: div),
                Text('ACTIONS BAR', style: NeuTheme.label(context)),
                const SizedBox(height: 10),
                NeuTabs(
                  margin: EdgeInsets.zero,
                  labels: [for (final a in CustomActionsStyle.values) a.label],
                  index: config.actionsStyle.index,
                  onChanged: (i) {
                    HapticFeedback.selectionClick();
                    onChanged(config.copyWith(actionsStyle: CustomActionsStyle.values[i]));
                  },
                ),
                Divider(height: 24, color: div),
                _ChoiceSection<CustomBackdropStyle>(
                  title: 'Background',
                  values: CustomBackdropStyle.values,
                  selected: config.backdropStyle,
                  label: (v) => v.label,
                  onSelect: (v) => onChanged(config.copyWith(backdropStyle: v)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        NeuContainer(
          borderRadius: 22,
          distance: 4,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('ALIGNMENT', style: NeuTheme.label(context)),
              const SizedBox(height: 10),
              NeuTabs(
                margin: EdgeInsets.zero,
                labels: [for (final a in CustomAlignment.values) a.label],
                index: config.alignment.index,
                onChanged: (i) {
                  HapticFeedback.selectionClick();
                  onChanged(config.copyWith(alignment: CustomAlignment.values[i]));
                },
              ),
              const SizedBox(height: 14),
              Text('SPACING', style: NeuTheme.label(context)),
              const SizedBox(height: 10),
              NeuTabs(
                margin: EdgeInsets.zero,
                labels: [for (final d in CustomDensity.values) d.label],
                index: config.density.index,
                onChanged: (i) {
                  HapticFeedback.selectionClick();
                  onChanged(config.copyWith(density: CustomDensity.values[i]));
                },
              ),
              Divider(height: 24, color: div),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('ARTWORK SIZE', style: NeuTheme.label(context)),
                  Text(
                    '${(config.artworkSize * 100).round()}%',
                    style: NeuTheme.caption(context, size: 12, color: accent).copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: accent,
                  inactiveTrackColor: muted.withAlpha(45),
                  thumbColor: accent,
                  overlayColor: accent.withAlpha(24),
                  trackHeight: 4,
                ),
                child: Slider(
                  value: config.artworkSize,
                  min: 0.55,
                  max: 1.0,
                  divisions: 9,
                  onChanged: (v) => onChanged(config.copyWith(artworkSize: v)),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('CORNER RADIUS', style: NeuTheme.label(context)),
                  Text(
                    '${config.cornerRadius.round()} dp',
                    style: NeuTheme.caption(context, size: 12, color: accent).copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: accent,
                  inactiveTrackColor: muted.withAlpha(45),
                  thumbColor: accent,
                  overlayColor: accent.withAlpha(24),
                  trackHeight: 4,
                ),
                child: Slider(
                  value: config.cornerRadius,
                  min: 0,
                  max: 40,
                  divisions: 20,
                  onChanged: (v) => onChanged(config.copyWith(cornerRadius: v)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        NeuContainer(
          borderRadius: 22,
          distance: 4,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(Icons.high_quality_rounded, size: 20, color: muted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Audio quality badge',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.body(context, size: 14, weight: FontWeight.w600),
                        ),
                        Text(
                          'Lossless, Dolby and bitrate pill under the seek bar',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.caption(context, size: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  NeuSwitch(
                    value: config.showQualityPill,
                    onChanged: (v) => onChanged(config.copyWith(showQualityPill: v)),
                  ),
                ],
              ),
              Divider(height: 20, color: div),
              Row(
                children: [
                  Icon(Icons.favorite_border_rounded, size: 20, color: muted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Like button in title',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.body(context, size: 14, weight: FontWeight.w600),
                        ),
                        Text(
                          'Hide for a cleaner, centered title stack',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.caption(context, size: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  NeuSwitch(
                    value: config.showLikeInTitle,
                    onChanged: (v) => onChanged(config.copyWith(showLikeInTitle: v)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChoiceSection<T> extends StatelessWidget {
  final String title;
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelect;

  const _ChoiceSection({
    required this.title,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final surface = NeuTheme.surface(context);
    final accent = NeuTheme.accentColor(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title.toUpperCase(), style: NeuTheme.label(context)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final v in values)
              Pressable(
                onTap: () {
                  HapticFeedback.selectionClick();
                  onSelect(v);
                },
                child: AnimatedContainer(
                  duration: NeuTheme.animFast,
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                  decoration: v == selected
                      ? NeuTheme.insetDecoration(surface, radius: 14).copyWith(
                          border: Border.all(color: accent.withAlpha(155), width: 1.3),
                        )
                      : BoxDecoration(
                          color: surface,
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: NeuTheme.raisedOn(surface, distance: 2.5),
                        ),
                  child: Text(
                    label(v),
                    style: NeuTheme.body(
                      context,
                      size: 12.5,
                      weight: v == selected ? FontWeight.w700 : FontWeight.w500,
                      color: v == selected ? accent : NeuTheme.onSurface(context),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _PresetsTab extends StatelessWidget {
  final CustomPlayerConfig config;
  final ValueChanged<CustomPlayerPreset> onPick;

  const _PresetsTab({
    super.key,
    required this.config,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final bg = NeuTheme.background(context);
    final ink = NeuTheme.onSurface(context);

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, kBottomChrome),
      itemCount: CustomPlayerConfig.presets.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final preset = CustomPlayerConfig.presets[index];
        final active = preset.config == config;
        return Pressable(
          onTap: () => onPick(preset),
          child: NeuContainer(
            borderRadius: 18,
            distance: active ? 2 : 4,
            isPressed: active,
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 86,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: active
                        ? Border.all(color: accent.withAlpha(170), width: 1.4)
                        : Border.all(color: NeuTheme.divider(context), width: 0.8),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: CustomPaint(
                      painter: _PresetMiniPainter(
                        preset.config,
                        accent: accent,
                        bg: bg,
                        ink: ink,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              preset.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NeuTheme.body(
                                context,
                                size: 15,
                                weight: FontWeight.w700,
                                color: active ? accent : ink,
                              ),
                            ),
                          ),
                          if (active)
                            Icon(Icons.check_circle_rounded, size: 18, color: accent),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        preset.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: NeuTheme.caption(context, size: 12.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PresetMiniPainter extends CustomPainter {
  final CustomPlayerConfig config;
  final Color accent;
  final Color bg;
  final Color ink;

  const _PresetMiniPainter(
    this.config, {
    required this.accent,
    required this.bg,
    required this.ink,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(bg, accent, 0.24)!, bg],
        ).createShader(Offset.zero & size),
    );
    final art = Paint()..color = accent.withAlpha(175);
    final line = Paint()..color = ink.withAlpha(85);
    final strong = Paint()..color = ink.withAlpha(175);
    final dot = Paint()..color = accent;

    switch (config.artworkStyle) {
      case CustomArtworkStyle.fullBleed:
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h * 0.44), art);
      case CustomArtworkStyle.vinyl:
        final c = Offset(w / 2, h * 0.27);
        canvas.drawCircle(c, math.min(w, h) * 0.30, Paint()..color = Colors.black.withAlpha(220));
        canvas.drawCircle(c, math.min(w, h) * 0.12, art);
      case CustomArtworkStyle.minimal:
        canvas.drawRRect(RRect.fromLTRBR(8, 12, 26, 30, const Radius.circular(5)), art);
        canvas.drawRRect(RRect.fromLTRBR(8, 35, w - 8, 42, const Radius.circular(2)), strong);
        canvas.drawRRect(RRect.fromLTRBR(8, 45, w * 0.62, 50, const Radius.circular(2)), dot);
      case CustomArtworkStyle.rounded:
        final rad = (config.cornerRadius / 4).clamp(2.0, 9.0);
        canvas.drawRRect(RRect.fromLTRBR(9, 10, w - 9, 10 + w - 18, Radius.circular(rad)), art);
      case CustomArtworkStyle.hidden:
        break;
    }

    if (config.isEnabled(CustomPlayerBlock.inlineLyrics)) {
      canvas.drawRRect(
        RRect.fromLTRBR(8, h * 0.56, w * 0.82, h * 0.59, const Radius.circular(2)),
        strong,
      );
      canvas.drawRRect(
        RRect.fromLTRBR(8, h * 0.62, w * 0.60, h * 0.64, const Radius.circular(2)),
        line,
      );
    }

    canvas.drawRRect(RRect.fromLTRBR(8, h - 28, w - 8, h - 25.5, const Radius.circular(2)), line);
    for (var i = 0; i < 3; i++) {
      final cx = w * (i + 1) / 4;
      canvas.drawCircle(Offset(cx, h - 17), i == 1 ? 5.0 : 3.0, i == 1 ? dot : strong);
    }
    if (config.isEnabled(CustomPlayerBlock.volumeBar)) {
      canvas.drawRRect(RRect.fromLTRBR(11, h - 8, w - 11, h - 6, const Radius.circular(1)), dot);
    }
  }

  @override
  bool shouldRepaint(_PresetMiniPainter old) =>
      old.config != config || old.accent != accent || old.bg != bg || old.ink != ink;
}
