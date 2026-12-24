import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/recap/recap_provider.dart';
import '../../../core/support/platform.dart';
import '../../../core/ui/kit/motion_level.dart';
import '../../../core/api/animated_artwork.dart';
import '../../../core/api/download_service.dart';
import '../../../core/api/motion_source.dart';
import '../../../core/api/music_cache.dart';
import '../../../core/api/stream_service.dart';
import '../../../core/auth/auth_service.dart';
import '../../../core/auth/spotify_auth_notifier.dart';
import '../../../core/backup/settings_backup.dart';
import '../../../core/models/music_models.dart';
import '../../../core/files/file_io.dart';
import '../../../core/networking/app_router.dart';
import '../../../core/support/app_info.dart';
import '../../../core/support/links.dart';
import '../../../core/player/audio_output.dart';
import '../../../core/player/playback_settings.dart';
import '../../../core/player/player_provider.dart';
import '../../../core/sonar/sonar_chat.dart';
import '../../../core/sonar/sonar_models.dart';
import '../../../core/sonar/sonar_settings.dart';
import '../../../core/sonar/sonar_toolbox.dart';
import '../../../core/theme/app_icon.dart';
import '../../../core/theme/appearance_provider.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../core/ui/kit/artwork.dart';
import '../../../core/ui/kit/audio_pipeline_sheet.dart';
import '../../../core/ui/kit/common.dart';
import '../../../core/ui/kit/detail_scaffold.dart';
import '../../../core/ui/kit/dolby_icon.dart';
import '../../../core/ui/kit/flipside_mark.dart';
import '../../../core/ui/kit/lossless_icon.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/sheets.dart';
import '../../../core/ui/kit/social_logo.dart';
import '../../../core/ui/kit/source_badge.dart';
import '../../../core/ui/widgets/neu_button.dart';
import '../../../core/ui/widgets/neu_container.dart';
import '../../../core/ui/widgets/neu_switch.dart';
import '../../about/about_widgets.dart' show openLink;
import '../../player/widgets/sleep_timer_sheet.dart';
import '../../search/providers/search_history.dart';
import '../../sonar/widgets/sonar_sheets.dart';
import '../providers/download_provider.dart';
import '../backup_flow.dart';
import '../providers/settings_provider.dart';
import '../widgets/audio_addons_sheet.dart';
import '../widgets/style_picker.dart';

class SettingsScreen extends ConsumerWidget {
  final String? section;

  const SettingsScreen({super.key, this.section});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = MediaQuery.paddingOf(context).top;
    final themeMode = ref.watch(themeProvider);
    final look = ref.watch(appearanceProvider);
    final settings = ref.watch(settingsProvider);
    final lookN = ref.read(appearanceProvider.notifier);
    final setN = ref.read(settingsProvider.notifier);
    final pb = ref.watch(playbackSettingsProvider);
    final pbN = ref.read(playbackSettingsProvider.notifier);
    final sonar = ref.watch(sonarSettingsProvider);
    final sonarN = ref.read(sonarSettingsProvider.notifier);

    var i = 0;
    Widget section(String title, List<Widget> children, {bool label = true}) => FadeSlideIn(
          index: i++,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 26),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (label)
                  Padding(
                    padding: const EdgeInsets.only(left: 6, bottom: 12),
                    child: Text(title, style: NeuTheme.label(context)),
                  ),
                NeuContainer(
                  borderRadius: 26,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(children: children),
                ),
              ],
            ),
          ),
        );

    final groups = <_Group>[
      _Group('APPEARANCE', [
            _Block(
              title: 'Settings layout',
              child: NeuTabs(
                margin: EdgeInsets.zero,
                labels: const ['One page', 'Grouped'],
                index: look.settingsPages ? 1 : 0,
                onChanged: (v) => lookN.update((s) => s.copyWith(settingsPages: v == 1)),
              ),
            ),
            _Block(
              title: 'Theme',
              child: NeuTabs(
                margin: EdgeInsets.zero,
                labels: const ['System', 'Light', 'Dark'],
                index: switch (themeMode) {
                  ThemeMode.light => 1,
                  ThemeMode.dark => 2,
                  _ => 0,
                },
                onChanged: (v) => ref
                    .read(themeProvider.notifier)
                    .setTheme([ThemeMode.system, ThemeMode.light, ThemeMode.dark][v]),
              ),
            ),
            _ToggleRow(
              icon: Icons.contrast_rounded,
              title: 'AMOLED black',
              subtitle: 'Pure black background in dark mode',
              value: look.amoled,
              onChanged: (v) => lookN.update((s) => s.copyWith(amoled: v)),
            ),
            _Block(
              title: 'Background tint',
              trailing: look.tint == NeuTheme.artworkTint
                  ? 'Artwork'
                  : NeuTheme.tints[look.tint.clamp(0, NeuTheme.tints.length - 1)].$1,
              child: Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  for (var i = 0; i < NeuTheme.tints.length; i++)
                    _TintSwatch(
                      light: NeuTheme.tints[i].$2,
                      dark: NeuTheme.tints[i].$3,
                      selected: look.tint == i,
                      onTap: () => lookN.update((s) => s.copyWith(tint: i)),
                    ),
                  // Follows the playing song's artwork.
                  Builder(builder: (context) {
                    final (light, dark) = NeuTheme.artworkBases(ref.watch(accentProvider));
                    return _TintSwatch(
                      light: light,
                      dark: dark,
                      icon: Icons.album_outlined,
                      selected: look.tint == NeuTheme.artworkTint,
                      onTap: () => lookN.update((s) => s.copyWith(tint: NeuTheme.artworkTint)),
                    );
                  }),
                ],
              ),
            ),
            _ToggleRow(
              icon: Icons.palette_outlined,
              title: 'Color from artwork',
              subtitle: 'Accent follows the song that is playing',
              value: look.accentMode == AccentMode.dynamic,
              onChanged: (v) => lookN.update((s) =>
                  s.copyWith(accentMode: v ? AccentMode.dynamic : AccentMode.fixed)),
            ),
            AnimatedSize(
              duration: NeuTheme.animDuration,
              curve: NeuTheme.animCurve,
              child: look.accentMode == AccentMode.fixed
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                      child: Wrap(
                        spacing: 14,
                        runSpacing: 14,
                        children: [
                          for (final c in NeuTheme.accentPresets)
                            _Swatch(
                              color: c,
                              selected: look.fixedAccent.toARGB32() == c.toARGB32(),
                              onTap: () =>
                                  lookN.update((s) => s.copyWith(fixedAccent: c)),
                            ),
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            Consumer(builder: (context, ref, _) {
              final icon = ref.watch(appIconProvider);
              return _Block(
                title: 'App icon',
                trailing: icon.label,
                child: LayoutBuilder(builder: (context, box) {
                  const gap = 10.0;
                  final w = (box.maxWidth - gap * 2) / 3;
                  return Wrap(
                    spacing: gap,
                    runSpacing: 14,
                    children: [
                      for (final v in AppIconVariant.values)
                        _AppIconTile(
                          variant: v,
                          width: w,
                          selected: v == icon,
                          onTap: () async {
                            if (v == icon) return;
                            HapticFeedback.selectionClick();
                            final ok = await ref.read(appIconProvider.notifier).select(v);
                            if (!context.mounted) return;
                            showToast(
                              context,
                              ok
                                  ? (onIPhone ? 'App icon changed' : 'New icon appears when you leave the app')
                                  : "Couldn't change the icon",
                              icon: Icons.apps_rounded,
                            );
                          },
                        ),
                    ],
                  );
                }),
              );
            }),
            _Block(
              title: 'Mini player',
              child: StylePicker<MiniPlayerStyle>(
                values: MiniPlayerStyle.values,
                selected: look.miniPlayerStyle,
                label: miniStyleLabel,
                preview: (v, accent, bg, ink) => MiniStylePreview(v, accent, bg, ink),
                onChanged: (v) => lookN.update((s) => s.copyWith(miniPlayerStyle: v)),
              ),
            ),
            _Block(
              title: 'Player style',
              child: StylePicker<PlayerStyle>(
                values: PlayerStyle.values,
                selected: look.playerStyle,
                label: playerStyleLabel,
                preview: (v, accent, bg, ink) => PlayerStylePreview(v, accent, bg, ink),
                onChanged: (v) => lookN.update((s) => s.copyWith(playerStyle: v)),
              ),
            ),
            _NavRow(
              icon: Icons.dashboard_customize_rounded,
              title: 'Player editor',
              value: look.playerStyle == PlayerStyle.custom
                  ? '${look.customPlayer.visibleBlocks.length} blocks'
                  : 'Customize',
              onTap: () {
                HapticFeedback.selectionClick();
                AppRouter.router.push(AppRouter.playerEditor);
              },
            ),
            _Block(
              title: 'Player background',
              child: NeuTabs(
                margin: EdgeInsets.zero,
                labels: const ['Blur', 'Gradient', 'Solid'],
                index: look.playerBackground.index,
                onChanged: (v) => lookN.update(
                    (s) => s.copyWith(playerBackground: PlayerBackground.values[v])),
              ),
            ),
            _Block(
              title: 'Seek bar',
              child: NeuTabs(
                margin: EdgeInsets.zero,
                labels: const ['Neumorphic', 'Line', 'Squiggle'],
                index: look.seekBarStyle.index,
                onChanged: (v) =>
                    lookN.update((s) => s.copyWith(seekBarStyle: SeekBarStyle.values[v])),
              ),
            ),
            _ToggleRow(
              icon: Icons.volume_up_rounded,
              title: 'Volume bar',
              subtitle: 'Show a live media volume slider in the player',
              value: look.showVolumeBar,
              onChanged: (v) => lookN.update((s) => s.copyWith(showVolumeBar: v)),
            ),
            AnimatedOpacity(
              duration: NeuTheme.animFast,
              opacity: look.showVolumeBar ? 1.0 : 0.45,
              child: IgnorePointer(
                ignoring: !look.showVolumeBar,
                child: _Block(
                  title: 'Volume bar style',
                  trailing: look.showVolumeBar ? null : 'Turn on Volume bar first',
                  child: NeuTabs(
                    margin: EdgeInsets.zero,
                    labels: [for (final s in VolumeBarStyle.values) s.label],
                    index: look.volumeBarStyle.index,
                    onChanged: (v) => lookN.update(
                      (s) => s.copyWith(volumeBarStyle: VolumeBarStyle.values[v]),
                    ),
                  ),
                ),
              ),
            ),
            _ToggleRow(
              icon: Icons.timelapse_rounded,
              title: 'Show remaining time',
              subtitle: 'Count down instead of the total length',
              value: look.showRemaining,
              onChanged: (v) => lookN.update((s) => s.copyWith(showRemaining: v)),
            ),
            _ToggleRow(
              icon: Icons.favorite_border_rounded,
              title: 'Double-tap to like',
              subtitle: 'Double-tap the player artwork',
              value: look.doubleTapLike,
              onChanged: (v) => lookN.update((s) => s.copyWith(doubleTapLike: v)),
            ),
            _Block(
              title: 'Depth',
              trailing: '${(look.depth * 100).round()}%',
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: NeuTheme.accentColor(context),
                  inactiveTrackColor: NeuTheme.onSurfaceVariant(context).withAlpha(50),
                  thumbColor: NeuTheme.accentColor(context),
                  overlayColor: NeuTheme.accentColor(context).withAlpha(30),
                  trackHeight: 6,
                ),
                child: Slider(
                  value: look.depth,
                  min: 0.4,
                  max: 1.6,
                  divisions: 12,
                  onChanged: (v) => lookN.update((s) => s.copyWith(depth: v)),
                ),
              ),
            ),
            _ToggleRow(
              icon: Icons.blur_on_rounded,
              title: 'Glass navigation',
              subtitle: 'Frosted nav bar and mini player',
              value: look.glassChrome,
              onChanged: (v) => lookN.update((s) => s.copyWith(glassChrome: v)),
            ),
            _ToggleRow(
              icon: Icons.water_drop_outlined,
              title: 'Liquid glass',
              subtitle: look.glassChrome
                  ? 'Refracting, Apple-style glass. Choose where below'
                  : 'Turn on Glass navigation to use liquid glass',
              value: look.liquidGlass && look.glassChrome,
              enabled: look.glassChrome,
              onChanged: (v) => lookN.update((s) => s.copyWith(liquidGlass: v)),
            ),
            AnimatedSize(
              duration: NeuTheme.animDuration,
              curve: NeuTheme.animCurve,
              alignment: Alignment.topCenter,
              child: look.liquidGlass && look.glassChrome
                  ? Padding(
                      padding: const EdgeInsets.only(left: 22),
                      child: Column(
                        children: [
                          for (final t in LiquidTarget.values)
                            _ToggleRow(
                              icon: _liquidIcon(t),
                              title: t.title,
                              subtitle: t.subtitle,
                              value: look.liquidTargets.contains(t),
                              onChanged: (v) => lookN.update((s) => s.copyWith(
                                    liquidTargets: v
                                        ? {...s.liquidTargets, t}
                                        : ({...s.liquidTargets}..remove(t)),
                                  )),
                            ),
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            _ToggleRow(
              icon: Icons.gradient_rounded,
              title: 'Artwork navigation',
              subtitle: 'Nav bar and mini player take the blurred artwork',
              value: look.chromeArtwork,
              onChanged: (v) => lookN.update((s) => s.copyWith(chromeArtwork: v)),
            ),
            _Block(
              title: 'Animations',
              child: NeuTabs(
                margin: EdgeInsets.zero,
                labels: [for (final m in MotionLevel.values) m.label],
                index: look.motion.index,
                onChanged: (v) =>
                    lookN.update((s) => s.copyWith(motion: MotionLevel.values[v])),
              ),
            ),
            if (!onIPhone) // ProMotion is always on there.
              _ToggleRow(
              icon: Icons.speed_rounded,
              title: 'Force 120 Hz',
              subtitle: 'Keep the screen at its fastest refresh rate. Uses more battery',
              value: look.highRefresh,
              onChanged: (v) => lookN.update((s) => s.copyWith(highRefresh: v)),
            ),
            _ToggleRow(
              icon: Icons.motion_photos_on_outlined,
              title: 'Living artwork',
              subtitle: 'Artwork gently breathes while playing',
              value: look.artworkMotion,
              onChanged: (v) => lookN.update((s) => s.copyWith(artworkMotion: v)),
            ),
            _ToggleRow(
              icon: Icons.animation_rounded,
              title: 'Animated artwork',
              subtitle: 'Moving artwork in the player, when a song has it',
              value: look.animatedArtwork,
              onChanged: (v) => lookN.update((s) => s.copyWith(animatedArtwork: v)),
            ),
            AnimatedOpacity(
              duration: NeuTheme.animFast,
              opacity: look.animatedArtwork ? 1 : 0.45,
              child: IgnorePointer(
                ignoring: !look.animatedArtwork,
                child: Column(
                  children: [
                    _Block(
                      title: 'Motion sources',
                      trailing: 'Drag to set priority',
                      child: _MotionSourceList(
                        order: look.motionOrder,
                        enabled: {...look.motionSources},
                        spotifyConnected:
                            ref.watch(spotifyAuthProvider.select((s) => s.isAuthenticated)),
                        onReorder: (from, to) => lookN.update((s) {
                          final order = [...s.motionOrder];
                          order.insert(to, order.removeAt(from));
                          return s.copyWith(motionOrder: order);
                        }),
                        onToggle: (source, v) => lookN.update((s) => switch (source) {
                              MotionSource.appleMusic => s.copyWith(appleMotion: v),
                              MotionSource.spotifyCanvas => s.copyWith(spotifyCanvas: v),
                            }),
                      ),
                    ),
                    _ToggleRow(
                      icon: Icons.signal_cellular_alt_rounded,
                      title: 'Animated artwork on mobile data',
                      subtitle: look.animatedArtworkOnMobile
                          ? 'A lighter version of the video off Wi-Fi'
                          : 'Off: moving artwork only shows on Wi-Fi',
                      value: look.animatedArtworkOnMobile,
                      onChanged: (v) =>
                          lookN.update((s) => s.copyWith(animatedArtworkOnMobile: v)),
                    ),
                    _ToggleRow(
                      icon: Icons.person_pin_outlined,
                      title: 'Artist video as a fallback',
                      subtitle: look.appleMotion
                          ? "The artist's motion clip when no source above has one"
                          : 'Turn on Apple Music motion to use this',
                      enabled: look.appleMotion,
                      value: look.artistMotionFallback,
                      onChanged: (v) =>
                          lookN.update((s) => s.copyWith(artistMotionFallback: v)),
                    ),
                  ],
                ),
              ),
            ),
            _ToggleRow(
              icon: Icons.swipe_rounded,
              title: 'Swipe to skip',
              subtitle: 'Swipe the artwork or mini player',
              value: look.swipeToSkip,
              onChanged: (v) => lookN.update((s) => s.copyWith(swipeToSkip: v)),
            ),
      ]),
      _Group('PLAYBACK', [
            SleepTicker(
              builder: (context, timer) => _NavRow(
                icon: timer.active ? Icons.bedtime_rounded : Icons.bedtime_outlined,
                title: 'Sleep timer',
                value: sleepSummary(timer),
                onTap: showSleepTimer,
              ),
            ),
            _ToggleRow(
              icon: Icons.nights_stay_outlined,
              title: 'Fade out for sleep',
              subtitle: 'The sleep timer dims the music before it stops',
              value: pb.sleepFade,
              onChanged: (v) => pbN.update((s) => s.copyWith(sleepFade: v)),
            ),
            _Block(
              title: 'Crossfade',
              trailing: pb.crossfade == 0 ? 'Off' : '${pb.crossfade.round()} s',
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: NeuTheme.accentColor(context),
                  inactiveTrackColor: NeuTheme.onSurfaceVariant(context).withAlpha(50),
                  thumbColor: NeuTheme.accentColor(context),
                  overlayColor: NeuTheme.accentColor(context).withAlpha(30),
                  trackHeight: 6,
                ),
                child: Slider(
                  value: pb.crossfade,
                  min: 0,
                  max: 12,
                  divisions: 12,
                  onChanged: (v) => pbN.update((s) => s.copyWith(crossfade: v)),
                ),
              ),
            ),
            _ToggleRow(
              icon: Icons.album_outlined,
              title: 'Smart crossfade',
              subtitle: 'Gapless inside an album, for live sets and mixes',
              value: pb.smartCrossfade,
              onChanged: (v) => pbN.update((s) => s.copyWith(smartCrossfade: v)),
            ),
            _ToggleRow(
              icon: Icons.blur_linear_rounded,
              title: 'Fade on pause and skip',
              subtitle: 'Soft volume ramps instead of hard cuts',
              value: pb.fades,
              onChanged: (v) => pbN.update((s) => s.copyWith(fades: v)),
            ),
            _ToggleRow(
              icon: Icons.content_cut_rounded,
              title: 'Trim silence',
              subtitle: 'Skip silence at the start and end of songs',
              value: pb.trimSilence,
              onChanged: (v) => pbN.update((s) => s.copyWith(trimSilence: v)),
            ),
            _ToggleRow(
              icon: Icons.history_rounded,
              title: 'Resume last session',
              subtitle: 'Reopen with your queue, song and position',
              value: pb.resumeSession,
              onChanged: (v) => pbN.update((s) => s.copyWith(resumeSession: v)),
            ),
            _ToggleRow(
              icon: Icons.explicit_outlined,
              title: 'Hide explicit songs',
              subtitle: 'Leave them out of lists, queues and radios',
              value: pb.hideExplicit,
              onChanged: (v) => pbN.update((s) => s.copyWith(hideExplicit: v)),
            ),
            _ToggleRow(
              icon: Icons.headset_off_rounded,
              title: 'Pause when headphones disconnect',
              subtitle: 'Unplugged or Bluetooth dropped',
              value: pb.pauseOnDisconnect,
              onChanged: (v) => pbN.update((s) => s.copyWith(pauseOnDisconnect: v)),
            ),
            AnimatedOpacity(
              duration: NeuTheme.animFast,
              opacity: pb.pauseOnDisconnect ? 1 : 0.45,
              child: IgnorePointer(
                ignoring: !pb.pauseOnDisconnect,
                child: _ToggleRow(
                  icon: Icons.headphones_rounded,
                  title: 'Resume when they reconnect',
                  subtitle: 'Picks up where the disconnect paused',
                  value: pb.resumeOnReconnect,
                  onChanged: (v) => pbN.update((s) => s.copyWith(resumeOnReconnect: v)),
                ),
              ),
            ),
            _ToggleRow(
              icon: Icons.volume_off_outlined,
              title: 'Pause when muted',
              subtitle: 'Volume all the way down pauses; turning it up resumes',
              value: pb.pauseOnMute,
              onChanged: (v) => pbN.update((s) => s.copyWith(pauseOnMute: v)),
            ),
            if (!onIPhone) // iOS always ends an app that is swiped away.
              _ToggleRow(
              icon: Icons.power_settings_new_rounded,
              title: 'Stop when swiped away',
              subtitle: 'Closing Flipside from recent apps stops the music and shuts it down',
              value: pb.stopOnSwipe,
              onChanged: (v) => pbN.update((s) => s.copyWith(stopOnSwipe: v)),
            ),
      ]),
      _Group('AUDIO', [
            _NavRow(
              icon: Icons.equalizer_rounded,
              title: 'Equalizer',
              value: pb.eqEnabled || pb.bass > 0 || pb.width > 0
                  ? [
                      if (pb.eqEnabled) pb.eqPreset,
                      if (pb.bass > 0) 'Bass',
                      if (pb.width > 0) '3D',
                    ].join(' · ')
                  : 'Off',
              onTap: () => AppRouter.router.push(AppRouter.equalizer),
            ),
            _Block(
              title: 'Volume normalization',
              child: NeuTabs(
                margin: EdgeInsets.zero,
                labels: const ['Off', 'Quiet', 'Normal', 'Loud'],
                index: pb.normalization.index,
                onChanged: (v) =>
                    pbN.update((s) => s.copyWith(normalization: Normalization.values[v])),
              ),
            ),
            _Block(
              title: 'Audio boost',
              trailing: pb.boostDb < 0.5 ? 'Off' : '+${pb.boostDb.round()} dB',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: pb.boostDb > 6
                          ? Color.lerp(NeuTheme.accentColor(context), NeuTheme.error, 0.55)
                          : NeuTheme.accentColor(context),
                      inactiveTrackColor: NeuTheme.onSurfaceVariant(context).withAlpha(50),
                      thumbColor: NeuTheme.accentColor(context),
                      overlayColor: NeuTheme.accentColor(context).withAlpha(30),
                      trackHeight: 6,
                    ),
                    child: Slider(
                      value: pb.boostDb,
                      min: 0,
                      max: kBoostMaxDb,
                      divisions: kBoostMaxDb.round(),
                      onChanged: (v) => pbN.update((s) => s.copyWith(boostDb: v)),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text('Louder than the system allows. Loud songs can distort.',
                        style: NeuTheme.caption(context, size: 12.5)),
                  ),
                ],
              ),
            ),
            _NavRow(
              icon: Icons.wifi_rounded,
              title: 'Wi-Fi quality',
              value: settings.audioQualityLabel,
              leading: settings.audioQuality == AudioQuality.lossless
                  ? LosslessIcon(size: 14, color: NeuTheme.accentColor(context))
                  : null,
              onTap: () => _pickQuality(context, settings.audioQuality, setN.setAudioQuality),
            ),
            _NavRow(
              icon: Icons.signal_cellular_alt_rounded,
              title: 'Mobile data quality',
              value: AppSettings.qualityLabel(pb.mobileQuality),
              leading: pb.mobileQuality == AudioQuality.lossless
                  ? LosslessIcon(size: 14, color: NeuTheme.accentColor(context))
                  : null,
              onTap: () => _pickQuality(
                  context, pb.mobileQuality, (q) => pbN.update((s) => s.copyWith(mobileQuality: q))),
            ),
            _NavRow(
              icon: Icons.download_rounded,
              title: 'Download quality',
              value: settings.downloadQualityLabel,
              leading: settings.downloadQuality == AudioQuality.lossless
                  ? LosslessIcon(size: 14, color: NeuTheme.accentColor(context))
                  : null,
              onTap: () =>
                  _pickQuality(context, settings.downloadQuality, setN.setDownloadQuality),
            ),
            _NavRow(
              icon: Icons.route_rounded,
              title: 'Audio signal pipeline',
              value: ref.watch(playerProvider.select((s) => s.activeStream?.qualityLabel)) ??
                  ref.watch(audioOutputProvider).current.name,
              onTap: () => showAudioPipelineSheet(),
            ),
            _Block(
              title: 'Audio source priority',
              trailing: 'Drag to reorder',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _AudioSourcePriorityList(
                    order: pb.normalizedSourceOrder,
                    addons: pb.audioAddons,
                    jiosaavnEnabled: pb.jiosaavnEnabled,
                    onReorder: pbN.reorderAudioSources,
                    onToggleAddon: pbN.toggleAddon,
                    onEditAddon: (addon) => showAddAudioAddonSheet(existing: addon),
                    onToggleJioSaavn: (v) => pbN.update((s) => s.copyWith(jiosaavnEnabled: v)),
                  ),
                  const SizedBox(height: 12),
                  NeuButton(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      showAddAudioAddonSheet();
                    },
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        LosslessIcon(size: 14, color: NeuTheme.accentColor(context)),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            'Add lossless manifest URL',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NeuTheme.body(context, size: 13.5, weight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (pb.audioAddons.isNotEmpty &&
                      settings.audioQuality != AudioQuality.lossless &&
                      pb.mobileQuality != AudioQuality.lossless &&
                      settings.downloadQuality != AudioQuality.lossless) ...[
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        'Pick Lossless · FLAC above to stream from your add-ons.',
                        style: NeuTheme.caption(context, size: 12),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Consumer(builder: (context, ref, _) {
              final output = ref.watch(audioOutputProvider);
              final dolby = output.dolby;
              final apiReady = output.supportsUsbBitPerfectApi;
              final bpOn = apiReady && pb.usbBitPerfect;
              final dolbyOn = dolby.supported && pb.dolbyEnabled;
              return Column(
                children: [
                  _Block(
                    title: 'Dolby & Spatial Audio',
                    trailing: dolby.supported
                        ? (dolbyOn ? 'Active' : 'Supported')
                        : 'Unsupported',
                    child: _DolbyStatusCard(output: output, active: dolbyOn),
                  ),
                  _ToggleRow(
                    icon: Icons.surround_sound_rounded,
                    leading: DolbyIcon(
                      size: 12,
                      color: dolbyOn
                          ? NeuTheme.accentColor(context)
                          : NeuTheme.onSurfaceVariant(context),
                    ),
                    title: 'Dolby Atmos & Spatial Audio',
                    subtitle: dolby.supported
                        ? 'Bypasses 2-channel EQ so system Dolby Atmos and Spatial Audio render intact'
                        : '${output.current.name} does not report Dolby or Spatial Audio support',
                    value: dolbyOn,
                    enabled: dolby.supported,
                    onChanged: (v) => pbN.update((s) => s.copyWith(dolbyEnabled: v)),
                  ),
                  if (dolby.supported)
                    _NavRow(
                      icon: Icons.spatial_audio_rounded,
                      title: 'System Dolby & Spatial settings',
                      value: dolby.spatializerEnabled
                          ? 'On'
                          : (dolby.oemDolby ? 'System' : 'Open'),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        AudioOutputActions.openSoundSettings();
                      },
                    ),
                  _Block(
                    title: 'USB DAC & Hi-Res output',
                    trailing: output.isUsbActive
                        ? (output.usbDac?.bitPerfectActive == true ? 'Bit-perfect' : 'Connected')
                        : 'No DAC',
                    child: _UsbDacCard(output: output),
                  ),
                  _ToggleRow(
                    icon: Icons.usb_rounded,
                    leading: LosslessIcon(
                      size: 14,
                      color: bpOn
                          ? NeuTheme.accentColor(context)
                          : NeuTheme.onSurfaceVariant(context),
                    ),
                    title: onIPhone ? 'USB Hi-Res mode' : 'USB bit-perfect mode',
                    subtitle: onIPhone
                        ? 'Asks iOS to run your DAC at the rate below, without effects'
                        : apiReady
                        ? 'Bypasses Android resampling on supported USB DACs (Android 14+)'
                        : 'Requires Android 14 or newer',
                    value: bpOn,
                    enabled: apiReady,
                    onChanged: (v) => pbN.update((s) => s.copyWith(usbBitPerfect: v)),
                  ),
                  AnimatedOpacity(
                    duration: NeuTheme.animFast,
                    opacity: bpOn ? 1.0 : 0.45,
                    child: IgnorePointer(
                      ignoring: !bpOn,
                      child: _Block(
                        title: 'USB sample rate',
                        trailing: bpOn
                            ? (pb.usbSampleRateMode == UsbSampleRateMode.matchTrack
                                ? 'Original rate'
                                : 'Max DAC rate')
                            : 'Turn on ${onIPhone ? 'USB Hi-Res mode' : 'USB bit-perfect'} first',
                        child: NeuTabs(
                          margin: EdgeInsets.zero,
                          labels: const ['Match track', 'Highest DAC'],
                          index: pb.usbSampleRateMode.index,
                          onChanged: (v) => pbN.update(
                            (s) => s.copyWith(usbSampleRateMode: UsbSampleRateMode.values[v]),
                          ),
                        ),
                      ),
                    ),
                  ),
                  _ToggleRow(
                    icon: Icons.bolt_rounded,
                    title: 'Bypass DSP on USB DAC',
                    subtitle: bpOn
                        ? 'Always active while ${onIPhone ? 'USB Hi-Res' : 'USB bit-perfect'} mode is on'
                        : 'Skips EQ, bass, 3D width, boost and normalization on USB audio',
                    value: bpOn || pb.usbBypassFx,
                    enabled: !bpOn,
                    onChanged: (v) => pbN.update((s) => s.copyWith(usbBypassFx: v)),
                  ),
                  _ToggleRow(
                    icon: Icons.volume_up_rounded,
                    title: 'Fixed volume on USB DAC',
                    subtitle: bpOn
                        ? 'Always active while ${onIPhone ? 'USB Hi-Res' : 'USB bit-perfect'} mode is on'
                        : 'Keeps app volume at 100% on USB audio for hardware DAC control',
                    value: bpOn || pb.usbFixedVolume,
                    enabled: !bpOn,
                    onChanged: (v) => pbN.update((s) => s.copyWith(usbFixedVolume: v)),
                  ),
                ],
              );
            }),
            _ToggleRow(
              icon: Icons.fast_forward_rounded,
              title: 'Preload next song',
              subtitle: 'Instant skips and smooth transitions',
              value: pb.preloadNext,
              onChanged: (v) => pbN.update((s) => s.copyWith(preloadNext: v)),
            ),
      ]),
      // iOS draws its own lock screen buttons.
      if (!onIPhone) _Group('NOTIFICATION', [
            _NavRow(
              icon: Icons.west_rounded,
              title: 'Left button',
              value: _notiLabel(pb.notiLeft, pb.seekStep),
              onTap: () => _pickNoti(context, pb.notiLeft, pb.seekStep,
                  (b) => pbN.update((s) => s.copyWith(notiLeft: b))),
            ),
            _NavRow(
              icon: Icons.east_rounded,
              title: 'Right button',
              value: _notiLabel(pb.notiRight, pb.seekStep),
              onTap: () => _pickNoti(context, pb.notiRight, pb.seekStep,
                  (b) => pbN.update((s) => s.copyWith(notiRight: b))),
            ),
            _Block(
              title: 'Rewind and forward step',
              trailing: 'Notification, headset, car',
              child: NeuTabs(
                margin: EdgeInsets.zero,
                labels: [for (final s in kSeekSteps) '$s s'],
                index: math.max(0, kSeekSteps.indexOf(pb.seekStep)),
                onChanged: (v) => pbN.update((s) => s.copyWith(seekStep: kSeekSteps[v])),
              ),
            ),
      ]),
      _Group('LYRICS', [
            _ToggleRow(
              icon: Icons.lyrics_outlined,
              title: 'Synced lyrics',
              subtitle: 'Follow along line by line',
              value: settings.syncedLyricsEnabled,
              onChanged: setN.setSyncedLyricsEnabled,
            ),
            _ToggleRow(
              icon: Icons.subtitles_outlined,
              title: 'Inline lyrics',
              subtitle: 'Show the active lyric line directly on the player',
              value: look.showInlineLyrics,
              onChanged: (v) => lookN.update((s) => s.copyWith(showInlineLyrics: v)),
            ),
            AnimatedOpacity(
              duration: NeuTheme.animFast,
              opacity: look.showInlineLyrics ? 1.0 : 0.45,
              child: IgnorePointer(
                ignoring: !look.showInlineLyrics,
                child: _Block(
                  title: 'Inline lyrics lines',
                  trailing: look.showInlineLyrics ? null : 'Turn on Inline lyrics first',
                  child: NeuTabs(
                    margin: EdgeInsets.zero,
                    labels: const ['Two lines', 'One line'],
                    index: look.inlineLyricsSingleLine ? 1 : 0,
                    onChanged: (v) =>
                        lookN.update((s) => s.copyWith(inlineLyricsSingleLine: v == 1)),
                  ),
                ),
              ),
            ),
            _Block(
              title: 'Text size',
              child: NeuTabs(
                margin: EdgeInsets.zero,
                labels: const ['Small', 'Medium', 'Large'],
                index: settings.lyricsFontSize,
                onChanged: setN.setLyricsFontSize,
              ),
            ),
            _Block(
              title: 'Alignment',
              child: NeuTabs(
                margin: EdgeInsets.zero,
                labels: const ['Left', 'Center'],
                index: look.lyricsAlign.index,
                onChanged: (v) =>
                    lookN.update((s) => s.copyWith(lyricsAlign: LyricsAlign.values[v])),
              ),
            ),
            _Block(
              title: 'Background dim',
              trailing: look.lyricsDim == 0 ? 'Off' : '${(look.lyricsDim * 100).round()}%',
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: NeuTheme.accentColor(context),
                  inactiveTrackColor: NeuTheme.onSurfaceVariant(context).withAlpha(50),
                  thumbColor: NeuTheme.accentColor(context),
                  overlayColor: NeuTheme.accentColor(context).withAlpha(30),
                  trackHeight: 6,
                ),
                child: Slider(
                  value: look.lyricsDim,
                  min: 0.0,
                  max: 0.8,
                  divisions: 8,
                  onChanged: (v) => lookN.update((s) => s.copyWith(lyricsDim: v)),
                ),
              ),
            ),
            _ToggleRow(
              icon: Icons.flare_rounded,
              title: 'Glow on current line',
              subtitle: 'Soft accent glow on the line being sung',
              value: look.lyricsGlow,
              onChanged: (v) => lookN.update((s) => s.copyWith(lyricsGlow: v)),
            ),
            _ToggleRow(
              icon: Icons.format_bold_rounded,
              title: 'Words thicken as sung',
              subtitle: 'Word-by-word lyrics start light and turn bold as each word is sung',
              value: look.lyricsWeight,
              onChanged: (v) => lookN.update((s) => s.copyWith(lyricsWeight: v)),
            ),
      ]),
      _Group('ASSISTANT', [
            _Block(
              title: 'Service',
              trailing: sonar.ready ? 'Connected' : 'No key yet',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NeuChips(
                    labels: [for (final p in SonarProvider.values) p.label],
                    selected: SonarProvider.values.indexOf(sonar.provider),
                    padding: EdgeInsets.zero,
                    onTap: (k) {
                      HapticFeedback.selectionClick();
                      sonarN.setProvider(SonarProvider.values[k]);
                    },
                  ),
                  const SizedBox(height: 6),
                  Text(sonar.provider.note, style: NeuTheme.caption(context, size: 12.5)),
                ],
              ),
            ),
            _NavRow(
              icon: Icons.key_rounded,
              title: 'API key',
              value: sonar.keys.contains(sonar.provider) ? 'Saved' : 'Add',
              onTap: () => showSonarKeySheet(sonar.provider),
            ),
            _NavRow(
              icon: Icons.hub_outlined,
              title: 'Model',
              value: sonar.model,
              onTap: () => showSonarModelPicker(mode: SonarMode.thinking),
            ),
            _NavRow(
              icon: Icons.bolt_rounded,
              title: 'Fast mode model',
              value: sonar.fastModelOf(sonar.provider) ?? 'Same as Thinking',
              onTap: () => showSonarModelPicker(mode: SonarMode.fast),
            ),
            _Block(
              title: 'Thinking',
              trailing: 'In Thinking mode',
              child: NeuTabs(
                labels: [for (final l in ThinkingLevel.values) l.label],
                index: sonar.thinking.index,
                margin: EdgeInsets.zero,
                onChanged: (k) {
                  HapticFeedback.selectionClick();
                  sonarN.setThinking(ThinkingLevel.values[k]);
                },
              ),
            ),
            _Block(
              title: 'Personality',
              child: NeuTabs(
                labels: [for (final p in SonarPersona.values) p.label],
                index: sonar.persona.index,
                margin: EdgeInsets.zero,
                onChanged: (k) {
                  HapticFeedback.selectionClick();
                  sonarN.setPersona(SonarPersona.values[k]);
                },
              ),
            ),
            _ToggleRow(
              icon: Icons.library_music_outlined,
              title: 'Let Sonar see your library',
              subtitle: 'Shares your likes, playlists and artists with the AI service '
                  'you picked, so its picks fit you',
              value: sonar.useLibrary,
              onChanged: (v) {
                sonarN.setUseLibrary(v);
                SonarToolbox.forgetTaste();
              },
            ),
            _ToggleRow(
              icon: Icons.travel_explore_rounded,
              title: 'Let Sonar look things up',
              subtitle: 'Wikipedia for facts and pictures, news headlines and new '
                  'releases. No keys needed',
              value: sonar.useWikipedia,
              onChanged: sonarN.setUseWikipedia,
            ),
            AnimatedOpacity(
              duration: NeuTheme.animFast,
              opacity: sonar.useWikipedia ? 1 : 0.45,
              child: _NavRow(
                icon: Icons.language_rounded,
                title: 'Web search',
                value: !sonar.useWikipedia
                    ? 'Turn on looking things up'
                    : sonar.webKey
                        ? 'On · Firecrawl'
                        : 'Add a free key',
                onTap: sonar.useWikipedia ? showWebSearchKeySheet : null,
              ),
            ),
            _ToggleRow(
              icon: Icons.blur_circular_rounded,
              title: 'Sonar button',
              subtitle: 'The round button beside the nav',
              value: sonar.showTab,
              onChanged: sonarN.setShowTab,
            ),
            _ToggleRow(
              icon: Icons.forum_outlined,
              title: 'Include chats in backups',
              subtitle: 'Your Sonar chats go into settings backups',
              value: sonar.backupChats,
              onChanged: sonarN.setBackupChats,
            ),
            _ToggleRow(
              icon: Icons.key_off_outlined,
              title: 'Include API keys in backups',
              subtitle: sonar.backupKeys
                  ? 'On: anyone with a backup file can use your keys'
                  : 'Off is safer. Backups are plain text files',
              value: sonar.backupKeys,
              onChanged: (v) async {
                if (v) {
                  final ok = await _confirm(
                    context,
                    'Include API keys?',
                    'Backups are plain text files. Anyone who gets one can use your '
                        'API keys and spend your credit. Turn this on only if you keep '
                        'your backups private.',
                    action: 'Include',
                  );
                  if (ok != true) return;
                }
                sonarN.setBackupKeys(v);
              },
            ),
            Consumer(builder: (context, ref, _) {
              final n = ref.watch(sonarChatProvider.select((s) => s.chats.length));
              return _NavRow(
                icon: Icons.delete_sweep_outlined,
                title: 'Delete all chats',
                value: n == 1 ? '1 chat' : '$n chats',
                onTap: n == 0
                    ? null
                    : () async {
                        final ok = await _confirm(context, 'Delete all chats?',
                            'All $n Sonar chats will be removed from this $deviceNoun.');
                        if (ok != true) return;
                        await ref.read(sonarChatProvider.notifier).deleteAll();
                        if (context.mounted) showToast(context, 'Chats deleted');
                      },
              );
            }),
      ]),
      _Group('HISTORY', [
            _NavRow(
              icon: Icons.insights_rounded,
              title: 'Recap',
              value: 'Your weeks, months and years',
              onTap: () => AppRouter.router.push(AppRouter.recap),
            ),
            Consumer(builder: (context, ref, _) => _ToggleRow(
                  icon: Icons.history_rounded,
                  title: 'Keep a listening history',
                  subtitle: 'Makes your recaps. Stays on this $deviceNoun',
                  value: ref.watch(keepHistoryProvider),
                  onChanged: ref.read(keepHistoryProvider.notifier).set,
                )),
            _NavRow(
              icon: Icons.delete_sweep_outlined,
              title: 'Clear listening history',
              onTap: () async {
                final ok = await _confirm(
                    context,
                    'Clear listening history?',
                    'Every play counted for your recaps is removed from this $deviceNoun. '
                        "This can't be undone.",
                    action: 'Clear');
                if (ok != true) return;
                await ref.read(playHistoryProvider).clear();
                if (context.mounted) showToast(context, 'Listening history cleared');
              },
            ),
      ]),
      _Group('STORAGE', [
            _ToggleRow(
              icon: Icons.offline_bolt_outlined,
              title: 'Cache songs you play',
              subtitle: 'Replays start instantly and work offline',
              value: pb.cacheMusic,
              onChanged: (v) => pbN.update((s) => s.copyWith(cacheMusic: v)),
            ),
            AnimatedOpacity(
              duration: NeuTheme.animFast,
              opacity: pb.cacheMusic ? 1 : 0.45,
              child: IgnorePointer(
                ignoring: !pb.cacheMusic,
                child: _ToggleRow(
                  icon: Icons.signal_cellular_alt_rounded,
                  title: 'Cache on mobile data',
                  subtitle: 'Otherwise only on Wi-Fi',
                  value: pb.cacheOnMobile,
                  onChanged: (v) => pbN.update((s) => s.copyWith(cacheOnMobile: v)),
                ),
              ),
            ),
            _NavRow(
              icon: Icons.data_usage_rounded,
              title: 'Cache limit',
              value: _sizeLabel(settings.maxCacheSizeMb),
              onTap: () => _pickCacheLimit(context, settings.maxCacheSizeMb, (mb) {
                setN.setMaxCacheSize(mb);
                // Over the new limit: the least recently played go now.
                MusicCache.instance.trim(mb).then((_) => ref.invalidate(_cacheUsageProvider));
              }),
            ),
            Consumer(builder: (context, ref, _) {
              final u = ref.watch(_cacheUsageProvider).valueOrNull;
              return _NavRow(
                icon: Icons.cleaning_services_outlined,
                title: 'Clear cached music',
                value: u == null
                    ? '…'
                    : u.songs == 0
                        ? 'Empty'
                        : '${_sizeLabel(u.bytes ~/ (1024 * 1024))} · ${u.songs} songs',
                onTap: u == null || u.songs == 0
                    ? null
                    : () async {
                        final ok = await _confirm(context, 'Clear cached music?',
                            'The ${u.songs} cached songs will stream again next time. Downloads stay.',
                            action: 'Clear');
                        if (ok != true) return;
                        await MusicCache.instance.clear();
                        ref.invalidate(_cacheUsageProvider);
                        if (context.mounted) showToast(context, 'Cache cleared');
                      },
              );
            }),
            Consumer(builder: (context, ref, _) {
              final u = ref.watch(_artworkUsageProvider).valueOrNull;
              return _NavRow(
                icon: Icons.motion_photos_on_outlined,
                title: 'Clear animated artwork',
                value: u == null
                    ? '…'
                    : u.videos == 0
                        ? 'Empty'
                        : '${_sizeLabel(u.bytes ~/ (1024 * 1024))} · ${u.videos} covers',
                onTap: u == null
                    ? null
                    : () async {
                        final ok = await _confirm(context, 'Clear animated artwork?',
                            'Saved motion covers are removed and looked up again when their songs play.',
                            action: 'Clear');
                        if (ok != true) return;
                        await AnimatedArtworkService.instance.clearCache();
                        ref.invalidate(_artworkUsageProvider);
                        if (context.mounted) showToast(context, 'Animated artwork cleared');
                      },
              );
            }),
            Consumer(builder: (context, ref, _) {
              final n = ref.watch(downloadedTracksProvider).valueOrNull?.length ?? 0;
              return _NavRow(
                icon: Icons.delete_sweep_outlined,
                title: 'Delete all downloads',
                value: '$n songs',
                onTap: n == 0
                    ? null
                    : () async {
                        final ok = await _confirm(context, 'Delete all downloads?',
                            'All $n downloaded songs will be removed from this $deviceNoun.');
                        if (ok != true) return;
                        await DownloadService.instance.clearAllDownloads();
                        ref.invalidate(downloadProvider);
                        ref.invalidate(downloadedTracksProvider);
                        if (context.mounted) showToast(context, 'Downloads deleted');
                      },
              );
            }),
            _NavRow(
              icon: Icons.history_toggle_off_rounded,
              title: 'Clear search history',
              onTap: () {
                ref.read(searchHistoryProvider.notifier).clear();
                showToast(context, 'Search history cleared');
              },
            ),
      ]),
      _Group('BACKUP', [
            _NavRow(
              icon: Icons.save_alt_rounded,
              title: 'Back up settings',
              value: 'Save to a file',
              onTap: () => _backup(context, ref),
            ),
            _NavRow(
              icon: Icons.settings_backup_restore_rounded,
              title: 'Restore a backup',
              onTap: () => _restore(context, ref),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                'A backup holds your appearance, playback, audio and equalizer '
                'profiles, lyrics, notification and storage settings, the app icon, '
                'your search history and Sonar settings and chats. Sonar API keys '
                'only go in when you turn that on under Assistant. Your sign-in, '
                'downloads and cached songs are not included.',
                style: NeuTheme.caption(context, size: 12),
              ),
            ),
      ]),
      _Group('ABOUT', [
            _NavRow(
              icon: Icons.bug_report_outlined,
              title: 'Report a bug',
              onTap: () => AppRouter.router.push('${AppRouter.report}?kind=bug'),
            ),
            _NavRow(
              icon: Icons.lightbulb_outline_rounded,
              title: 'Send feedback',
              onTap: () => AppRouter.router.push('${AppRouter.report}?kind=feedback'),
            ),
            _NavRow(
              icon: Icons.system_update_rounded,
              title: 'Updates and changelog',
              onTap: () => AppRouter.router.push(AppRouter.updates),
            ),
            _NavRow(
              icon: Icons.info_outline_rounded,
              title: 'About Flipside',
              onTap: () => AppRouter.router.push(AppRouter.about),
            ),
      ]),
    ];

    Widget header(String title) => SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, top + 70, 20, 22),
            child: Text(title, style: NeuTheme.display(context, size: 26)),
          ),
        );

    final only = this.section == null
        ? null
        : groups.where((g) => g.id == this.section).firstOrNull;
    if (only != null) {
      return DetailScaffold(
        title: only.name,
        slivers: [
          header(only.title),
          SliverToBoxAdapter(child: section(only.title, only.children, label: false)),
        ],
      );
    }

    return DetailScaffold(
      title: 'Settings',
      slivers: [
        header('SETTINGS'),
        SliverToBoxAdapter(child: FadeSlideIn(child: const _AccountCard())),
        const SliverToBoxAdapter(child: SizedBox(height: 14)),
        SliverToBoxAdapter(child: FadeSlideIn(child: const _AccountsTile())),
        const SliverToBoxAdapter(child: SizedBox(height: 14)),
        SliverToBoxAdapter(child: FadeSlideIn(child: const _DiscordTile())),
        const SliverToBoxAdapter(child: SizedBox(height: 26)),
        if (look.settingsPages)
          SliverToBoxAdapter(
            child: FadeSlideIn(
              index: i++,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 26),
                child: Column(
                  children: [
                    for (final g in groups) _GroupTile(group: g),
                  ],
                ),
              ),
            ),
          )
        else
          for (final g in groups) SliverToBoxAdapter(child: section(g.title, g.children)),
        SliverToBoxAdapter(
          child: FadeSlideIn(
            index: i++,
            child: Pressable(
              onTap: () => AppRouter.router.push(AppRouter.about),
              child: Column(
                children: [
                  const FlipsideLogo(markSize: 40),
                  const SizedBox(height: 10),
                  Text(
                      'v${ref.watch(appInfoProvider).valueOrNull?.version ?? '1.0.3'} · YouTube Music, softly',
                      style: NeuTheme.caption(context, size: 12)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static Future<void> _backup(BuildContext context, WidgetRef ref) async {
    // Sonar chats and keys go in only as the user chose under Assistant.
    final sonar = ref.read(sonarSettingsProvider);
    final keys = sonar.backupKeys ? await SonarKeys.all() : null;
    if (!context.mounted) return;
    final text = await SettingsBackup.create(
      appIcon: ref.read(appIconProvider).native,
      sonarChats: sonar.backupChats ? ref.read(sonarChatProvider).chats : null,
      sonarKeys: keys,
    );
    final d = DateTime.now();
    final ok = await FileIO.saveText(
        'flipside-backup-${d.year}-${_two(d.month)}-${_two(d.day)}.json', text);
    if (ok == null || !context.mounted) return;
    showToast(context, ok ? 'Backup saved' : "Couldn't save the backup",
        icon: Icons.save_alt_rounded, error: !ok);
  }

  static Future<void> _restore(BuildContext context, WidgetRef ref) =>
      restoreBackupFromFile(context, ref);

  static String _sizeLabel(int mb) =>
      mb >= 1024 ? '${(mb / 1024).toStringAsFixed(mb % 1024 == 0 ? 0 : 1)} GB' : '$mb MB';

  static void _pickCacheLimit(BuildContext context, int current, ValueChanged<int> onPick) {
    showNeuSheet((ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 14),
            Text('CACHE LIMIT', style: NeuTheme.label(ctx)),
            const SizedBox(height: 6),
            for (final mb in const [250, 500, 1024, 2048, 5120, 10240])
              SheetAction(
                icon: mb == current
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: mb == current ? NeuTheme.accentColor(ctx) : null,
                label: _sizeLabel(mb),
                onTap: () {
                  onPick(mb);
                  Navigator.pop(ctx);
                },
              ),
            const SizedBox(height: 10),
          ],
        ));
  }

  static Future<bool?> _confirm(BuildContext context, String title, String body,
      {String action = 'Delete'}) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NeuTheme.background(ctx),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Text(title, style: NeuTheme.display(ctx, size: 16)),
        content: Text(body, style: NeuTheme.body(ctx)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action, style: TextStyle(color: NeuTheme.error)),
          ),
        ],
      ),
    );
  }

  static String _notiLabel(NotiButton b, int step) => switch (b) {
        NotiButton.none => 'Nothing',
        NotiButton.like => 'Like',
        NotiButton.shuffle => 'Shuffle',
        NotiButton.repeat => 'Repeat',
        NotiButton.rewind => 'Back $step s',
        NotiButton.forward => 'Forward $step s',
        NotiButton.close => 'Close',
      };

  static IconData _notiIcon(NotiButton b, int step) => switch (b) {
        NotiButton.none => Icons.block_rounded,
        NotiButton.like => Icons.favorite_border_rounded,
        NotiButton.shuffle => Icons.shuffle_rounded,
        NotiButton.repeat => Icons.repeat_rounded,
        NotiButton.rewind => switch (step) {
            5 => Icons.replay_5_rounded,
            10 => Icons.replay_10_rounded,
            30 => Icons.replay_30_rounded,
            _ => Icons.fast_rewind_rounded,
          },
        NotiButton.forward => switch (step) {
            5 => Icons.forward_5_rounded,
            10 => Icons.forward_10_rounded,
            30 => Icons.forward_30_rounded,
            _ => Icons.fast_forward_rounded,
          },
        NotiButton.close => Icons.close_rounded,
      };

  static void _pickNoti(
      BuildContext context, NotiButton current, int step, ValueChanged<NotiButton> onPick) {
    showNeuSheet((ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 14),
            Text('NOTIFICATION BUTTON', style: NeuTheme.label(ctx)),
            const SizedBox(height: 6),
            for (final b in NotiButton.values)
              SheetAction(
                icon: _notiIcon(b, step),
                color: b == current ? NeuTheme.accentColor(ctx) : null,
                label: b == current ? '${_notiLabel(b, step)}  ✓' : _notiLabel(b, step),
                onTap: () {
                  onPick(b);
                  Navigator.pop(ctx);
                },
              ),
            const SizedBox(height: 10),
          ],
        ));
  }

  static void _pickQuality(
      BuildContext context, AudioQuality current, void Function(AudioQuality) onPick) {
    showNeuSheet((ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 14),
            Text('QUALITY', style: NeuTheme.label(ctx)),
            const SizedBox(height: 6),
            for (final q in AudioQuality.values)
              InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  onPick(q);
                  Navigator.pop(ctx);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  child: Row(
                    children: [
                      if (q == AudioQuality.lossless)
                        LosslessIcon(
                          size: 14,
                          color: q == current
                              ? NeuTheme.accentColor(ctx)
                              : NeuTheme.onSurfaceVariant(ctx),
                        )
                      else
                        Icon(
                          q == current
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          size: 22,
                          color: q == current
                              ? NeuTheme.accentColor(ctx)
                              : NeuTheme.onSurfaceVariant(ctx),
                        ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Text(
                          AppSettings.qualityLabel(q),
                          style: NeuTheme.body(
                            ctx,
                            size: 15,
                            weight: q == current ? FontWeight.w700 : FontWeight.w500,
                            color: q == current
                                ? NeuTheme.accentColor(ctx)
                                : NeuTheme.onSurface(ctx),
                          ),
                        ),
                      ),
                      if (q == AudioQuality.lossless)
                        Icon(
                          q == current
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          size: 20,
                          color: q == current
                              ? NeuTheme.accentColor(ctx)
                              : NeuTheme.onSurfaceVariant(ctx),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 10),
          ],
        ));
  }
}

class _AccountCard extends ConsumerWidget {
  const _AccountCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: NeuContainer(
        borderRadius: 28,
        padding: const EdgeInsets.all(18),
        distance: 7,
        child: auth.isSignedIn
            ? Row(
                children: [
                  NeuContainer(
                    borderRadius: 34,
                    padding: const EdgeInsets.all(4),
                    child: Artwork.square(auth.accountPhotoUrl,
                        size: 58, circle: true, placeholderIcon: Icons.person_rounded),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(auth.accountName ?? 'YouTube Music account',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NeuTheme.body(context, size: 17, weight: FontWeight.w800)),
                        if ((auth.accountEmail ?? auth.accountHandle) != null)
                          Text(auth.accountEmail ?? auth.accountHandle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NeuTheme.caption(context, size: 13)),
                        if (auth.isUnverified)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text('Offline — not verified yet',
                                style: NeuTheme.caption(context, size: 12)),
                          ),
                      ],
                    ),
                  ),
                  NeuButton(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    borderRadius: 18,
                    textColor: NeuTheme.error,
                    onPressed: () async {
                      final ok = await SettingsScreen._confirm(
                          context, 'Sign out?', 'Your library will be hidden until you sign in again.');
                      if (ok == true) {
                        await ref.read(authProvider.notifier).signOut();
                        if (context.mounted) showToast(context, 'Signed out');
                      }
                    },
                    child: const Text('Sign out', style: TextStyle(fontSize: 13)),
                  ),
                ],
              )
            : Row(
                children: [
                  Icon(Icons.account_circle_outlined,
                      size: 44, color: NeuTheme.onSurfaceVariant(context)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text('Not signed in',
                        style: NeuTheme.body(context, size: 16, weight: FontWeight.w700)),
                  ),
                  NeuButton.accent(
                    borderRadius: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    onPressed: () => AppRouter.router.push(AppRouter.accounts),
                    child: const Text('Connect', style: TextStyle(fontSize: 13)),
                  ),
                ],
              ),
      ),
    );
  }
}

class _AccountsTile extends ConsumerWidget {
  const _AccountsTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final yt = ref.watch(authProvider.select((s) => s.isSignedIn));
    final sp = ref.watch(spotifyAuthProvider.select((s) => s.isAuthenticated));
    final connected = [if (yt) 'YouTube Music', if (sp) 'Spotify'];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: NeuContainer(
        borderRadius: 24,
        onTap: () => AppRouter.router.push(AppRouter.accounts),
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: [
            SizedBox(
              width: 58,
              height: 34,
              child: Stack(
                children: [
                  ServiceLogo(source: FlipSource.youtube, size: 34, muted: !yt),
                  Positioned(
                    left: 24,
                    child: ServiceLogo(source: FlipSource.spotify, size: 34, muted: !sp),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Connected accounts',
                      style: NeuTheme.body(context, size: 15, weight: FontWeight.w700)),
                  Text(connected.isEmpty ? 'None yet' : connected.join(' · '),
                      style: NeuTheme.caption(context, size: 12.5)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: NeuTheme.onSurfaceVariant(context)),
          ],
        ),
      ),
    );
  }
}

class _DiscordTile extends StatelessWidget {
  const _DiscordTile();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: NeuContainer(
        borderRadius: 24,
        onTap: () {
          HapticFeedback.selectionClick();
          openLink(context, Links.discord);
        },
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: NeuTheme.insetDecoration(NeuTheme.surface(context), radius: 19),
              child: const Center(
                child: SocialLogo(social: Social.discord, size: 20),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Join our Discord',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.body(context, size: 15, weight: FontWeight.w700),
                  ),
                  Text(
                    'Community, updates and support',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.caption(context, size: 12.5),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            NeuButton(
              height: 34,
              borderRadius: 17,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              onPressed: () {
                HapticFeedback.selectionClick();
                openLink(context, Links.discord);
              },
              child: const Center(child: Text('Join', style: TextStyle(fontSize: 13))),
            ),
          ],
        ),
      ),
    );
  }
}

class _Block extends StatelessWidget {
  final String title;
  final String? trailing;
  final Widget child;
  const _Block({required this.title, required this.child, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: NeuTheme.body(context, size: 15, weight: FontWeight.w600)),
              ),
              if (trailing != null)
                Text(trailing!, style: NeuTheme.caption(context, size: 13)),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _MotionSourceList extends StatelessWidget {
  final List<MotionSource> order;
  final Set<MotionSource> enabled;
  final bool spotifyConnected;
  final void Function(int oldIndex, int newIndex) onReorder;
  final void Function(MotionSource source, bool value) onToggle;

  const _MotionSourceList({
    required this.order,
    required this.enabled,
    required this.spotifyConnected,
    required this.onReorder,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final surface = NeuTheme.surface(context);
    final accent = NeuTheme.accentColor(context);
    final muted = NeuTheme.onSurfaceVariant(context);

    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      buildDefaultDragHandles: false,
      itemCount: order.length,
      onReorderStart: (_) => HapticFeedback.selectionClick(),
      onReorderItem: (oldIndex, newIndex) {
        HapticFeedback.selectionClick();
        onReorder(oldIndex, newIndex);
      },
      proxyDecorator: (child, index, animation) => Material(
        color: Colors.transparent,
        child: ScaleTransition(
          scale: Tween(begin: 1.0, end: 1.03).animate(animation),
          child: child,
        ),
      ),
      itemBuilder: (context, index) {
        final source = order[index];
        final available = source != MotionSource.spotifyCanvas || spotifyConnected;
        final on = available && enabled.contains(source);
        final color = on ? accent : muted;

        return ReorderableDelayedDragStartListener(
          key: ValueKey(source),
          index: index,
          child: Padding(
            padding: EdgeInsets.only(bottom: index == order.length - 1 ? 0 : 10),
            child: AnimatedOpacity(
              duration: NeuTheme.animFast,
              opacity: on ? 1.0 : 0.55,
              child: NeuContainer(
                borderRadius: 20,
                distance: 4,
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: NeuTheme.insetDecoration(surface, radius: 13),
                      child: Text(
                        '${index + 1}',
                        style: NeuTheme.caption(context, size: 12)
                            .copyWith(fontWeight: FontWeight.w800, color: color),
                      ),
                    ),
                    const SizedBox(width: 10),
                    switch (source) {
                      MotionSource.appleMusic => Icon(Icons.apple, size: 20, color: color),
                      MotionSource.spotifyCanvas =>
                        ServiceLogo(source: FlipSource.spotify, size: 20, muted: !on),
                    },
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            source.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: NeuTheme.body(context, size: 14.5, weight: FontWeight.w700),
                          ),
                          Text(
                            available ? source.subtitle : 'Connect Spotify in Accounts',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: NeuTheme.caption(context, size: 12),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    IgnorePointer(
                      ignoring: !available,
                      child: NeuSwitch(
                        value: on,
                        onChanged: (v) {
                          HapticFeedback.selectionClick();
                          onToggle(source, v);
                        },
                      ),
                    ),
                    ReorderableDragStartListener(
                      index: index,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(Icons.drag_indicator_rounded, color: muted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

IconData _liquidIcon(LiquidTarget t) => switch (t) {
      LiquidTarget.navigation => Icons.space_dashboard_outlined,
      LiquidTarget.topBars => Icons.web_asset_rounded,
      LiquidTarget.sheets => Icons.view_agenda_outlined,
      LiquidTarget.toasts => Icons.notifications_none_rounded,
      LiquidTarget.pageButtons => Icons.album_outlined,
      LiquidTarget.playerControls => Icons.play_circle_outline_rounded,
      LiquidTarget.seekBar => Icons.linear_scale_rounded,
      LiquidTarget.sonar => Icons.blur_circular_rounded,
    };

class _ToggleRow extends StatelessWidget {
  final IconData icon;
  final Widget? leading;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  final bool enabled;

  const _ToggleRow({
    required this.icon,
    this.leading,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final row = InkWell(
      onTap: enabled
          ? () {
              HapticFeedback.selectionClick();
              onChanged(!value);
            }
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Center(
                child: leading ?? Icon(icon, color: NeuTheme.onSurfaceVariant(context)),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: NeuTheme.body(context, size: 15, weight: FontWeight.w600)),
                  if (subtitle != null)
                    Text(subtitle!, style: NeuTheme.caption(context, size: 12.5)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            IgnorePointer(
              ignoring: !enabled,
              child: NeuSwitch(value: value, onChanged: onChanged),
            ),
          ],
        ),
      ),
    );
    if (enabled) return row;
    return AnimatedOpacity(opacity: 0.4, duration: NeuTheme.animFast, child: row);
  }
}

class _NavRow extends StatelessWidget {
  final IconData icon;
  final Widget? leading;
  final String title;
  final String? value;
  final VoidCallback? onTap;

  const _NavRow({
    required this.icon,
    this.leading,
    required this.title,
    this.value,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Center(
                child: leading ?? Icon(icon, color: NeuTheme.onSurfaceVariant(context)),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(title,
                  style: NeuTheme.body(context, size: 15, weight: FontWeight.w600)),
            ),
            if (value != null)
              Flexible(
                child: Text(value!,
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.caption(context, size: 13)),
              ),
            if (onTap != null)
              Icon(Icons.chevron_right_rounded, color: NeuTheme.onSurfaceVariant(context)),
          ],
        ),
      ),
    );
  }
}

class _AudioSourcePriorityList extends StatelessWidget {
  final List<String> order;
  final List<AudioAddon> addons;
  final bool jiosaavnEnabled;
  final void Function(int oldIndex, int newIndex) onReorder;
  final void Function(String addonId, bool enabled) onToggleAddon;
  final ValueChanged<AudioAddon> onEditAddon;
  final ValueChanged<bool> onToggleJioSaavn;

  const _AudioSourcePriorityList({
    required this.order,
    required this.addons,
    required this.jiosaavnEnabled,
    required this.onReorder,
    required this.onToggleAddon,
    required this.onEditAddon,
    required this.onToggleJioSaavn,
  });

  @override
  Widget build(BuildContext context) {
    final surface = NeuTheme.surface(context);
    final accent = NeuTheme.accentColor(context);
    final muted = NeuTheme.onSurfaceVariant(context);
    final bySource = {for (final a in addons) a.sourceId: a};

    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      buildDefaultDragHandles: false,
      itemCount: order.length,
      onReorderStart: (_) => HapticFeedback.selectionClick(),
      onReorderItem: (oldIndex, newIndex) {
        HapticFeedback.selectionClick();
        onReorder(oldIndex, newIndex);
      },
      proxyDecorator: (child, index, animation) => Material(
        color: Colors.transparent,
        child: ScaleTransition(
          scale: Tween(begin: 1.0, end: 1.03).animate(animation),
          child: child,
        ),
      ),
      itemBuilder: (context, index) {
        final id = order[index];
        final addon = bySource[id];
        final isJio = id == AudioAddonParser.kSourceJioSaavn;
        final isYt = id == AudioAddonParser.kSourceYouTube;

        final on = isYt
            ? true
            : isJio
                ? jiosaavnEnabled
                : (addon?.enabled ?? false);
        final color = on ? accent : muted;

        final title = isYt
            ? 'YouTube Music'
            : isJio
                ? 'JioSaavn'
                : (addon?.name ?? id);
        final subtitle = isYt
            ? 'Built-in fallback · Opus / AAC'
            : isJio
                ? '320 kbps AAC · Max & Lossless'
                : '${addon!.selectedQualityLabel} · ${addon.hostLabel}';

        return ReorderableDelayedDragStartListener(
          key: ValueKey(id),
          index: index,
          child: Padding(
            padding: EdgeInsets.only(bottom: index == order.length - 1 ? 0 : 10),
            child: AnimatedOpacity(
              duration: NeuTheme.animFast,
              opacity: on ? 1.0 : 0.55,
              child: NeuContainer(
                borderRadius: 20,
                distance: 4,
                onTap: addon != null ? () => onEditAddon(addon) : null,
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: NeuTheme.insetDecoration(surface, radius: 13),
                      child: Text(
                        '${index + 1}',
                        style: NeuTheme.caption(context, size: 12)
                            .copyWith(fontWeight: FontWeight.w800, color: color),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 24,
                      child: Center(
                        child: isYt
                            ? ServiceLogo(source: FlipSource.youtube, size: 19, muted: !on)
                            : isJio
                                ? Icon(Icons.high_quality_rounded, size: 20, color: color)
                                : LosslessIcon(size: 13, color: color),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NeuTheme.body(context, size: 14.5, weight: FontWeight.w700),
                          ),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NeuTheme.caption(context, size: 12),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (!isYt)
                      NeuSwitch(
                        value: on,
                        onChanged: (v) {
                          HapticFeedback.selectionClick();
                          if (isJio) {
                            onToggleJioSaavn(v);
                          } else if (addon != null) {
                            onToggleAddon(addon.id, v);
                          }
                        },
                      ),
                    ReorderableDragStartListener(
                      index: index,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(Icons.drag_indicator_rounded, color: muted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DolbyStatusCard extends StatelessWidget {
  final AudioOutputState output;
  final bool active;
  const _DolbyStatusCard({required this.output, required this.active});

  @override
  Widget build(BuildContext context) {
    final dolby = output.dolby;
    final accent = NeuTheme.accentColor(context);
    final muted = NeuTheme.onSurfaceVariant(context);

    if (!dolby.supported) {
      return NeuContainer(
        isInset: true,
        borderRadius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            DolbyIcon(size: 12, color: muted.withAlpha(140)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${output.current.name} does not support Dolby Atmos passthrough or ${onIPhone ? '' : 'Android '}Spatial Audio.',
                style: NeuTheme.caption(context, size: 12.5),
              ),
            ),
          ],
        ),
      );
    }

    final details = <String>[
      if (dolby.decoders.isNotEmpty) 'Decoders: ${dolby.decoders.join(', ')}',
      if (dolby.passthrough.isNotEmpty) 'Passthrough: ${dolby.passthrough.join(', ')}',
      if (dolby.canSpatialize)
        dolby.spatializerEnabled
            ? (dolby.headTracking
                ? '${onIPhone ? 'Spatial Audio' : 'Android Spatializer'} active · Head tracking ready'
                : '${onIPhone ? 'Spatial Audio' : 'Android Spatializer'} active')
            : '${onIPhone ? 'Spatial Audio' : 'Android Spatializer'} available (turn on in system Sound settings)',
      if (dolby.oemDolby) 'System Dolby Audio engine detected',
    ];

    return NeuContainer(
      isInset: true,
      borderRadius: 18,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DolbyIcon(size: 13, color: active ? accent : muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  output.current.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NeuTheme.body(context, size: 14.5, weight: FontWeight.w700),
                ),
              ),
              Text(
                active ? 'Passthrough on' : 'Ready',
                style: NeuTheme.caption(context, size: 11.5).copyWith(
                  color: active ? accent : muted,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final line in details)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  line,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NeuTheme.caption(context, size: 12),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _UsbDacCard extends StatelessWidget {
  final AudioOutputState output;
  const _UsbDacCard({required this.output});

  @override
  Widget build(BuildContext context) {
    final dac = output.usbDac;
    final accent = NeuTheme.accentColor(context);
    final muted = NeuTheme.onSurfaceVariant(context);

    if (dac == null) {
      return NeuContainer(
        isInset: true,
        borderRadius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.usb_off_rounded, size: 20, color: muted),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Plug in a USB-C DAC or headset to inspect its supported sample rates and bit-perfect status.',
                style: NeuTheme.caption(context, size: 12.5),
              ),
            ),
          ],
        ),
      );
    }

    final ratesText = dac.sampleRates.isEmpty
        ? 'Rates reported at playback'
        : dac.sampleRates.map(UsbDacInfo.formatSampleRate).join(' · ');
    final encText = dac.encodings.isEmpty ? null : dac.encodings.join(' · ');

    return NeuContainer(
      isInset: true,
      borderRadius: 18,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (dac.bitPerfectActive)
                LosslessIcon(size: 14, color: accent)
              else
                Icon(Icons.usb_rounded, size: 18, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  dac.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NeuTheme.body(context, size: 14.5, weight: FontWeight.w700),
                ),
              ),
              Text(
                dac.bitPerfectActive
                    ? (dac.activeFormatLabel ?? 'Bit-perfect')
                    : dac.bitPerfectSupported
                        ? 'Bit-perfect ready'
                        : 'Standard USB',
                style: NeuTheme.caption(context, size: 11.5).copyWith(
                  color: dac.bitPerfectActive ? accent : muted,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            ratesText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: NeuTheme.caption(context, size: 12),
          ),
          if (encText != null) ...[
            const SizedBox(height: 2),
            Text(
              encText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NeuTheme.caption(context, size: 11.5),
            ),
          ],
        ],
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  const _Swatch({required this.color, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return NeuContainer(
      width: 44,
      height: 44,
      borderRadius: 22,
      isPressed: selected,
      onTap: onTap,
      padding: const EdgeInsets.all(7),
      child: Container(
        decoration: BoxDecoration(
          color: NeuTheme.tuneAccent(color, Theme.of(context).brightness),
          shape: BoxShape.circle,
        ),
        child: selected
            ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
            : null,
      ),
    );
  }
}

class _AppIconTile extends StatelessWidget {
  final AppIconVariant variant;
  final double width;
  final bool selected;
  final VoidCallback onTap;

  const _AppIconTile({
    required this.variant,
    required this.width,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final v = variant;
    const size = 58.0;
    final bg = v.background;
    final accent = NeuTheme.accentColor(context);
    // The launcher shows the middle 72 of the adaptive icon's 108 units;
    // the mark is drawn at the drawable's scale within that.
    const mark = size * 256 * 0.2488 / 72;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: Column(
          children: [
            AnimatedContainer(
              duration: NeuTheme.animDuration,
              curve: NeuTheme.animCurve,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? accent : Colors.transparent,
                  width: 2,
                ),
              ),
              child: AnimatedScale(
                scale: selected ? 1 : 0.94,
                duration: NeuTheme.animDuration,
                curve: NeuTheme.springCurve,
                child: Container(
                  width: size,
                  height: size,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: bg,
                    ),
                    boxShadow: NeuTheme.raisedOn(NeuTheme.surface(context),
                        intensity: 0.7, distance: 3),
                  ),
                  child: Center(
                    child: FlipsideMark(
                      size: mark,
                      color: v.shell,
                      duration: Duration.zero,
                      sideB: v.flipped,
                      shadowOn: v.molded ? bg.first : null,
                      shadow: 0.5,
                      windowColor: v.oneColor ? Color.lerp(bg.first, bg.last, 0.5) : v.window,
                      inkColor: v.oneColor ? v.shell : null,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              v.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NeuTheme.caption(context, size: 12).copyWith(
                color: selected ? accent : null,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TintSwatch extends StatelessWidget {
  final Color light;
  final Color dark;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  const _TintSwatch({
    required this.light,
    required this.dark,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return NeuContainer(
      width: 44,
      height: 44,
      borderRadius: 22,
      isPressed: selected,
      onTap: onTap,
      padding: const EdgeInsets.all(7),
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? NeuTheme.accentColor(context) : NeuTheme.divider(context),
            width: selected ? 2 : 1,
          ),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [light, light, dark, dark],
            stops: const [0, 0.5, 0.5, 1],
          ),
        ),
        child: icon == null
            ? null
            : Center(child: Icon(icon, size: 16, color: NeuTheme.onSurfaceVariant(context))),
      ),
    );
  }
}

final _cacheUsageProvider =
    FutureProvider.autoDispose((ref) => MusicCache.instance.usage());

final _artworkUsageProvider =
    FutureProvider.autoDispose((ref) => AnimatedArtworkService.instance.usage());

class _Group {
  final String title;
  final List<Widget> children;
  const _Group(this.title, this.children);

  String get id => title.toLowerCase();

  String get name => title[0] + title.substring(1).toLowerCase();

  IconData get icon => switch (title) {
        'APPEARANCE' => Icons.palette_outlined,
        'PLAYBACK' => Icons.play_circle_outline_rounded,
        'AUDIO' => Icons.graphic_eq_rounded,
        'NOTIFICATION' => Icons.notifications_none_rounded,
        'LYRICS' => Icons.lyrics_outlined,
        'ASSISTANT' => Icons.blur_circular_rounded,
        'STORAGE' => Icons.sd_storage_outlined,
        'BACKUP' => Icons.settings_backup_restore_rounded,
        'ABOUT' => Icons.info_outline_rounded,
        _ => Icons.tune_rounded,
      };

  String get summary => switch (title) {
        'APPEARANCE' => 'Theme, colors, player and mini player styles',
        'PLAYBACK' => 'Sleep timer, crossfade, resume, headphones',
        'AUDIO' => 'Equalizer, lossless add-ons, USB DAC, pipeline',
        'NOTIFICATION' => 'Media notification buttons, seek step',
        'LYRICS' => 'Synced lyrics, size, alignment, glow',
        'ASSISTANT' => 'Sonar: service, API key, model, thinking',
        'STORAGE' => 'Cache, downloads, search history',
        'BACKUP' => 'Save your settings to a file, or restore them',
        'ABOUT' => 'Updates, bug reports, feedback, credits',
        _ => '',
      };
}

class _GroupTile extends StatelessWidget {
  final _Group group;
  const _GroupTile({required this.group});

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: NeuContainer(
        borderRadius: 24,
        onTap: () => AppRouter.router.push('${AppRouter.settings}/${group.id}'),
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: NeuTheme.insetDecoration(NeuTheme.surface(context), radius: 23),
              child: Icon(group.icon, color: accent, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(group.name,
                      style: NeuTheme.body(context, size: 16, weight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(group.summary, style: NeuTheme.caption(context, size: 12.5)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: NeuTheme.onSurfaceVariant(context)),
          ],
        ),
      ),
    );
  }
}
