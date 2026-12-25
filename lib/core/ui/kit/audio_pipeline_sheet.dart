import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/stream_service.dart';
import '../../player/audio_output.dart';
import '../../support/platform.dart';
import '../../player/playback_settings.dart';
import '../../player/player_provider.dart';
import '../../theme/neumorphic_theme.dart';
import '../widgets/neu_button.dart';
import '../widgets/neu_container.dart';
import 'common.dart';
import 'dolby_icon.dart';
import 'lossless_icon.dart';
import 'motion.dart';
import 'sheets.dart';
import 'skeleton.dart';

/// Opens the live end-to-end Audio Signal Pipeline sheet, showing every stage
/// from the source file and decoder through DSP/gain and Android's mixer to
/// the speaker, USB DAC, or Bluetooth headset.
Future<void> showAudioPipelineSheet({
  StreamResult? stream,
  VoidCallback? onOpenAudioSettings,
}) =>
    showNeuSheet<void>(
      (ctx) => _AudioPipelineSheet(
        initialStream: stream,
        onOpenAudioSettings: onOpenAudioSettings,
      ),
    );

class _AudioPipelineSheet extends ConsumerStatefulWidget {
  final StreamResult? initialStream;
  final VoidCallback? onOpenAudioSettings;

  const _AudioPipelineSheet({
    this.initialStream,
    this.onOpenAudioSettings,
  });

  @override
  ConsumerState<_AudioPipelineSheet> createState() => _AudioPipelineSheetState();
}

class _AudioPipelineSheetState extends ConsumerState<_AudioPipelineSheet> {
  bool _showSources = false;
  bool _loadingSources = false;
  String? _switchingSource;
  List<StreamResult> _sources = const [];

  Future<void> _openSources() async {
    HapticFeedback.selectionClick();
    if (_showSources) {
      setState(() => _showSources = false);
      return;
    }
    setState(() {
      _showSources = true;
      _loadingSources = true;
    });
    final found = await ref.read(playerProvider.notifier).findCurrentTrackSources();
    if (!mounted) return;
    setState(() {
      _sources = found;
      _loadingSources = false;
    });
  }

  Future<void> _pickSource(StreamResult chosen) async {
    if (_switchingSource != null) return;
    HapticFeedback.selectionClick();
    final key = '${chosen.source}|${chosen.isLocalFile}';
    setState(() => _switchingSource = key);
    final ok = await ref.read(playerProvider.notifier).switchSessionSource(chosen);
    if (!mounted) return;
    setState(() => _switchingSource = null);
    if (ok) {
      showToast(
        context,
        'Playing from ${chosen.sourceLabel}',
        icon: Icons.swap_horiz_rounded,
      );
      setState(() => _showSources = false);
    } else {
      showToast(
        context,
        'Could not switch to ${chosen.sourceLabel}',
        icon: Icons.error_outline_rounded,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final liveStream = ref.watch(playerProvider.select((s) => s.activeStream));
    final hasTrack = ref.watch(playerProvider.select((s) => s.currentTrack != null));
    final stream = liveStream ?? widget.initialStream;
    final pb = ref.watch(playbackSettingsProvider);
    final output = ref.watch(audioOutputProvider);
    final accent = NeuTheme.accentColor(context);

    final isLossless = stream?.isLossless == true;
    final isDolby = stream?.isDolby == true;
    final isHiRes = stream?.isHiRes == true;
    final hiFi = stream?.isHighBitrate == true;

    final usbActive = output.isUsbActive;
    final usbDac = output.usbDac;
    final usbBypass = usbActive && (pb.usbBypassFx || pb.usbBitPerfect);
    final usbFixedVol = usbActive && (pb.usbFixedVolume || pb.usbBitPerfect);
    final dolbyActive = output.dolby.supported && (pb.dolbyEnabled || isDolby);
    final bitPerfectLive = usbActive && (usbDac?.bitPerfectActive == true);

    final headline = _headline(stream);
    final codecDesc = _codecDescription(stream);

    final stages = _buildStages(
      stream: stream,
      pb: pb,
      output: output,
      usbBypass: usbBypass,
      usbFixedVol: usbFixedVol,
      dolbyActive: dolbyActive,
      bitPerfectLive: bitPerfectLive,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (isDolby) ...[
                DolbyIcon(size: 12, color: accent),
                const SizedBox(width: 7),
              ] else if (isLossless) ...[
                LosslessIcon(size: 13, color: accent),
                const SizedBox(width: 7),
              ],
              Text(
                isDolby
                    ? 'DOLBY AUDIO PIPELINE'
                    : isHiRes
                        ? 'HI-RES LOSSLESS PIPELINE'
                        : isLossless
                            ? 'LOSSLESS AUDIO PIPELINE'
                            : 'AUDIO PIPELINE',
                style: NeuTheme.label(context).copyWith(
                  color: (isLossless || isDolby) ? accent : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          NeuContainer(
            isInset: true,
            borderRadius: 22,
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              children: [
                if (isDolby) ...[
                  DolbyIcon(size: 24, color: accent),
                  const SizedBox(height: 8),
                ] else if (isLossless) ...[
                  LosslessIcon(size: 26, color: accent),
                  const SizedBox(height: 8),
                ],
                Text(
                  headline,
                  textAlign: TextAlign.center,
                  style: NeuTheme.display(ctxOr(context), size: 22).copyWith(
                    color: hiFi ? accent : NeuTheme.onSurface(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  codecDesc,
                  textAlign: TextAlign.center,
                  style: NeuTheme.caption(context, size: 12.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AnimatedSwitcher(
            duration: NeuTheme.animDuration,
            switchInCurve: NeuTheme.animCurve,
            switchOutCurve: NeuTheme.animCurve,
            child: _showSources
                ? _buildSourcesPanel(context, stream)
                : Column(
                    key: const ValueKey('pipeline-stages'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < stages.length; i++)
                        FadeSlideIn(
                          index: i,
                          child: _PipelineNode(
                            stage: stages[i],
                            isLast: i == stages.length - 1,
                          ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 14),
          if (hasTrack) ...[
            NeuButton(
              expanded: true,
              borderRadius: 18,
              padding: const EdgeInsets.symmetric(vertical: 12),
              isHeld: _showSources,
              onPressed: _openSources,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    _showSources ? Icons.graphic_eq_rounded : Icons.swap_horiz_rounded,
                    size: 17,
                    color: _showSources ? accent : NeuTheme.onSurface(context),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _showSources ? 'Back to pipeline' : 'Switch source',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.body(
                      context,
                      size: 13.5,
                      weight: FontWeight.w700,
                      color: _showSources ? accent : NeuTheme.onSurface(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(
                child: NeuButton(
                  borderRadius: 18,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    AudioOutputActions.chooseOutput();
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _outputIcon(output.current.kind),
                        size: 16,
                        color: NeuTheme.onSurface(context),
                      ),
                      const SizedBox(width: 7),
                      const Flexible(
                        child: Text(
                          'Switch output',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.onOpenAudioSettings != null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: NeuButton(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    onPressed: () {
                      final open = widget.onOpenAudioSettings;
                      Navigator.of(context).pop();
                      open?.call();
                    },
                    child: const Text(
                      'Audio settings',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSourcesPanel(BuildContext context, StreamResult? active) {
    final accent = NeuTheme.accentColor(context);
    final muted = NeuTheme.onSurfaceVariant(context);

    return Column(
      key: const ValueKey('sources-panel'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('SOURCES FOR THIS SONG', style: NeuTheme.label(context)),
        const SizedBox(height: 4),
        Text(
          'Only changes this playing session. Your default quality and source order stay the same.',
          style: NeuTheme.caption(context, size: 12),
        ),
        const SizedBox(height: 12),
        if (_loadingSources)
          const Shimmer(
            child: Column(
              children: [
                SkeletonBox(width: double.infinity, height: 56, radius: 18),
                SizedBox(height: 10),
                SkeletonBox(width: double.infinity, height: 56, radius: 18),
              ],
            ),
          )
        else if (_sources.isEmpty)
          NeuContainer(
            isInset: true,
            borderRadius: 18,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            child: Center(
              child: Text(
                'No alternate sources matched this track',
                style: NeuTheme.caption(context, size: 13),
              ),
            ),
          )
        else
          for (var i = 0; i < _sources.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            FadeSlideIn(
              index: i,
              child: _buildSourceRow(context, _sources[i], active, accent, muted),
            ),
          ],
      ],
    );
  }

  Widget _buildSourceRow(
    BuildContext context,
    StreamResult option,
    StreamResult? active,
    Color accent,
    Color muted,
  ) {
    final key = '${option.source}|${option.isLocalFile}';
    final isCurrent = active != null &&
        active.source == option.source &&
        active.isLocalFile == option.isLocalFile;
    final switching = _switchingSource == key;
    final detail = option.isDolby
        ? option.qualityLabel
        : option.isLossless
            ? (option.resolutionLabel != null
                ? '${option.resolutionLabel} · ${option.codecLabel}'
                : 'Lossless · ${option.codecLabel}')
            : (option.kbps > 0 && option.codecLabel.isNotEmpty
                ? '${option.kbps} kbps · ${option.codecLabel}'
                : option.qualityLabel);

    return Pressable(
      onTap: isCurrent || _switchingSource != null ? null : () => _pickSource(option),
      child: NeuContainer(
        borderRadius: 18,
        distance: isCurrent ? 2 : 4,
        isPressed: isCurrent,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 26,
              child: Center(
                child: option.isDolby
                    ? DolbyIcon(size: 12, color: isCurrent ? accent : muted)
                    : option.isLossless
                        ? LosslessIcon(size: 13, color: isCurrent ? accent : muted)
                        : Icon(
                            option.isLocalFile
                                ? Icons.offline_pin_rounded
                                : option.isHighBitrate
                                    ? Icons.high_quality_rounded
                                    : Icons.music_note_rounded,
                            size: 19,
                            color: isCurrent ? accent : muted,
                          ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    option.sourceLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.body(
                      context,
                      size: 14,
                      weight: FontWeight.w700,
                      color: isCurrent ? accent : NeuTheme.onSurface(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.caption(context, size: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (switching)
              Text(
                'Switching…',
                style: NeuTheme.caption(context, size: 11.5, color: accent),
              )
            else if (isCurrent)
              Icon(Icons.check_circle_rounded, size: 20, color: accent)
            else
              Icon(Icons.play_arrow_rounded, size: 20, color: muted),
          ],
        ),
      ),
    );
  }

  BuildContext ctxOr(BuildContext c) => c;

  String _headline(StreamResult? stream) {
    if (stream == null) return 'IDLE';
    if (stream.isDolby) return stream.qualityLabel.toUpperCase();
    if (stream.isLossless) {
      return stream.resolutionLabel ?? 'LOSSLESS FLAC';
    }
    if (stream.kbps > 0) return '${stream.kbps} KBPS';
    return stream.codecLabel.isNotEmpty ? stream.codecLabel : 'AUDIO';
  }

  String _codecDescription(StreamResult? stream) {
    if (stream == null) return 'Start a track to inspect its live signal path';
    final base = switch (stream.codecLabel) {
      'ATMOS' => 'Dolby Atmos · E-AC-3 JOC Spatial Audio',
      'DD+' => 'Dolby Digital Plus · E-AC-3',
      'DD' => 'Dolby Digital · AC-3',
      'AC-4' => 'Dolby AC-4 · Immersive Audio',
      'TRUEHD' => 'Dolby TrueHD · Lossless Surround',
      'FLAC' => stream.isHiRes ? 'FLAC · Hi-Res Lossless' : 'FLAC · Lossless Audio',
      'ALAC' => 'ALAC · Lossless Audio',
      'WAV' => 'WAV · Uncompressed PCM',
      'AAC' => 'AAC · MPEG-4 Audio',
      'OPUS' => 'Opus · WebM Audio',
      'MP3' => 'MP3 · MPEG Audio',
      _ => stream.mimeType,
    };
    if ((stream.isLossless || stream.isDolby) && stream.kbps > 0) {
      return '$base · ~${stream.kbps} kbps';
    }
    return base;
  }

  List<_Stage> _buildStages({
    required StreamResult? stream,
    required PlaybackSettings pb,
    required AudioOutputState output,
    required bool usbBypass,
    required bool usbFixedVol,
    required bool dolbyActive,
    required bool bitPerfectLive,
  }) {
    final decoder = onIPhone ? 'AVPlayer' : 'MediaCodec';
    final sourceTitle = stream == null ? 'No active stream' : stream.sourceLabel;
    final delivery = stream == null
        ? 'Idle'
        : stream.isLocalFile
            ? (stream.isCached ? 'Cached on device' : 'Saved offline')
            : 'Direct stream';
    final sourceSub = stream == null
        ? 'Play a song to trace its source and audio path'
        : '$delivery${stream.itag > 0 ? ' · itag ${stream.itag}' : ''}';

    final decodeTitle = stream == null
        ? onIPhone ? 'AVPlayer decoder' : 'ExoPlayer decoder'
        : stream.isLossless
            ? '${stream.codecLabel} -> Uncompressed PCM'
            : '${stream.codecLabel.isNotEmpty ? stream.codecLabel : stream.mimeType} -> PCM';
    final decodeSub = stream == null
        ? 'Waiting for audio frames'
        : stream.isLossless
            ? '${stream.resolutionLabel ?? 'Bit-exact decode'} · Dual-deck $decoder'
            : '${stream.kbps > 0 ? '${stream.kbps} kbps lossy' : stream.mimeType} · Dual-deck $decoder';

    final String dspTitle;
    final String dspSub;
    final bool dspHighlight;
    final bool dspDolby;
    if (usbBypass) {
      dspTitle = 'DSP Bypassed · USB Direct';
      dspSub = usbFixedVol
          ? 'EQ, boost and normalization skipped · Fixed 100% volume'
          : 'EQ, bass, width and normalization skipped for USB DAC';
      dspHighlight = true;
      dspDolby = false;
    } else if (dolbyActive) {
      dspTitle = 'Dolby / Spatial Passthrough';
      dspSub = '2-channel EQ bypassed so system Dolby / Spatializer renders intact';
      dspHighlight = true;
      dspDolby = true;
    } else {
      final active = <String>[
        if (pb.normalization != Normalization.off) 'Norm (${pb.normalization.name})',
        if (pb.eqEnabled) 'EQ (${pb.eqPreset})',
        if (pb.bass > 0.01) 'Bass',
        if (pb.width > 0.01) '3D width',
        if (pb.boostDb >= 0.5) '+${pb.boostDb.round()} dB boost',
      ];
      if (active.isEmpty) {
        dspTitle = 'Unity gain · Effects off';
        dspSub = 'No EQ, normalization or boost applied';
        dspHighlight = false;
      } else {
        dspTitle = onIPhone ? 'Flipside effect chain' : 'Native DynamicsProcessing';
        dspSub = '${active.join(' · ')} · -1 dB limiter';
        dspHighlight = false;
      }
      dspDolby = false;
    }

    final sysRate = output.systemSampleRate != null
        ? UsbDacInfo.formatSampleRate(output.systemSampleRate!)
        : '48 kHz';
    final String mixerTitle;
    final String mixerSub;
    final bool mixerHighlight;
    if (bitPerfectLive) {
      mixerTitle = 'USB Bit-Perfect Mixer';
      mixerSub =
          '${output.usbDac?.activeFormatLabel ?? 'Direct PCM'} · Bypasses AudioFlinger resampling';
      mixerHighlight = true;
    } else if (dolbyActive && (output.dolby.spatializerEnabled || output.dolby.oemDolby)) {
      mixerTitle = output.dolby.spatializerEnabled
          ? 'Android Spatializer ($sysRate)'
          : 'System Dolby Audio ($sysRate)';
      mixerSub = output.dolby.summary;
      mixerHighlight = true;
    } else if (onIPhone) {
      mixerTitle = output.dolby.spatializerEnabled ? 'Spatial Audio ($sysRate)' : 'iOS mixer ($sysRate)';
      mixerSub = output.isUsbActive && pb.usbBitPerfect
          ? 'Asked to run at the rate your DAC needs'
          : 'System mixer at $sysRate${pb.crossfade > 0 ? ' · Crossfade ready' : ''}';
      mixerHighlight = output.dolby.spatializerEnabled;
    } else if (output.isUsbActive && pb.usbBitPerfect) {
      mixerTitle = 'AudioFlinger ($sysRate)';
      mixerSub = output.supportsUsbBitPerfectApi
          ? 'USB DAC did not expose a bit-perfect mixer profile'
          : 'Bit-perfect USB mixer needs Android 14 or newer';
      mixerHighlight = false;
    } else {
      mixerTitle = 'Android AudioFlinger';
      mixerSub = 'System mixer at $sysRate${pb.crossfade > 0 ? ' · Crossfade ready' : ''}';
      mixerHighlight = false;
    }

    final dev = output.current;
    final String outSub;
    switch (dev.kind) {
      case OutputKind.usb:
        final dac = output.usbDac;
        final caps = [
          if (dac?.maxRateLabel != null) 'Up to ${dac!.maxRateLabel}',
          if (dac != null && dac.encodings.isNotEmpty) dac.encodings.last,
        ].join(' · ');
        outSub = caps.isNotEmpty
            ? 'USB Audio -> External DAC ($caps)'
            : 'USB Audio -> External DAC -> Amp';
      case OutputKind.bluetooth:
        outSub = 'A2DP live encode (SBC/AAC/aptX/LDAC) -> Headset DAC';
      case OutputKind.wired:
        outSub = 'Internal DAC -> Analog amp -> Wired headphones';
      case OutputKind.hdmi:
        outSub = 'Digital PCM -> HDMI receiver DAC';
      case OutputKind.car:
        outSub = 'Android Auto audio route -> Car head unit';
      case OutputKind.airplay:
        outSub = 'Lossless over Wi-Fi -> AirPlay receiver DAC';
      case OutputKind.carplay:
        outSub = 'CarPlay audio route -> Car head unit';
      case OutputKind.phone:
        outSub = 'Internal DAC -> Amplifier -> Phone speaker';
    }

    return [
      _Stage(
        label: 'SOURCE',
        title: sourceTitle,
        subtitle: sourceSub,
        icon: (stream?.isLossless == true || stream?.isDolby == true)
            ? null
            : Icons.cloud_done_outlined,
        losslessIcon: stream?.isLossless == true,
        dolbyIcon: stream?.isDolby == true,
        highlight: stream?.isLossless == true || stream?.isDolby == true,
      ),
      _Stage(
        label: 'DECODER',
        title: decodeTitle,
        subtitle: decodeSub,
        icon: Icons.memory_rounded,
        highlight: stream?.isLossless == true || stream?.isDolby == true,
      ),
      _Stage(
        label: 'DSP & GAIN',
        title: dspTitle,
        subtitle: dspSub,
        icon: dspDolby ? null : (usbBypass ? Icons.bolt_rounded : Icons.tune_rounded),
        dolbyIcon: dspDolby,
        highlight: dspHighlight,
      ),
      _Stage(
        label: onIPhone ? 'IOS MIXER' : 'ANDROID MIXER',
        title: mixerTitle,
        subtitle: mixerSub,
        icon: bitPerfectLive ? Icons.verified_outlined : Icons.layers_outlined,
        highlight: mixerHighlight,
      ),
      _Stage(
        label: 'OUTPUT',
        title: dev.name,
        subtitle: outSub,
        icon: _outputIcon(dev.kind),
        highlight: dev.kind == OutputKind.usb || (dolbyActive && output.dolby.supported),
      ),
    ];
  }

  static IconData _outputIcon(OutputKind kind) => switch (kind) {
        OutputKind.bluetooth => Icons.bluetooth_audio_rounded,
        OutputKind.wired => Icons.headphones_rounded,
        OutputKind.usb => Icons.usb_rounded,
        OutputKind.hdmi => Icons.tv_rounded,
        OutputKind.airplay => Icons.airplay_rounded,
        OutputKind.car || OutputKind.carplay => Icons.directions_car_rounded,
        OutputKind.phone => Icons.smartphone_rounded,
      };
}

class _Stage {
  final String label;
  final String title;
  final String subtitle;
  final IconData? icon;
  final bool losslessIcon;
  final bool dolbyIcon;
  final bool highlight;

  const _Stage({
    required this.label,
    required this.title,
    required this.subtitle,
    this.icon,
    this.losslessIcon = false,
    this.dolbyIcon = false,
    this.highlight = false,
  });
}

class _PipelineNode extends StatelessWidget {
  final _Stage stage;
  final bool isLast;

  const _PipelineNode({required this.stage, required this.isLast});

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final muted = NeuTheme.onSurfaceVariant(context);
    final color = stage.highlight ? accent : muted;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 34,
            child: Column(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: NeuTheme.insetDecoration(
                    NeuTheme.surface(context),
                    radius: 16,
                  ),
                  child: stage.dolbyIcon
                      ? DolbyIcon(size: 12, color: color)
                      : stage.losslessIcon
                          ? LosslessIcon(size: 13, color: color)
                          : Icon(stage.icon ?? Icons.circle, size: 17, color: color),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      decoration: BoxDecoration(
                        color: stage.highlight
                            ? accent.withAlpha(110)
                            : NeuTheme.divider(context),
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 2 : 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    stage.label,
                    style: NeuTheme.label(context).copyWith(
                      fontSize: 9.5,
                      color: stage.highlight ? accent : muted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    stage.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.body(context, size: 14, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    stage.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.caption(context, size: 12),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
