import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/audio_addon_service.dart';
import '../../api/download_service.dart';
import '../../models/music_models.dart';
import '../../player/playback_settings.dart';
import '../../theme/neumorphic_theme.dart';
import 'source_badge.dart';

/// Lossless audio waveform mark (14 x 9 viewBox, three staggered acoustic waves
/// matching the standard Lossless audio badge).
class LosslessIcon extends StatelessWidget {
  /// Height of the icon in logical pixels; width follows the 14:9 aspect ratio.
  final double size;
  final Color? color;

  const LosslessIcon({
    super.key,
    this.size = 14,
    this.color,
  });

  static final Path _path = parseSvgPath(
    'M4.5522,0C4.8969,0 5.205,0.1229 5.4844,0.3361C5.5808,0.4095 5.6939,0.5149 5.7751,0.6012'
    'C7.2178,2.136 7.8307,6.1801 8.804,7.8187C8.8851,7.9552 8.9397,8.0258 8.9618,8.0559'
    'C9.1839,8.3565 9.4261,8.535 9.7017,8.535C9.7951,8.535 9.8926,8.513 9.9941,8.4706'
    'C10.091,8.5776 10.1918,8.6744 10.2966,8.7588C10.0427,8.9239 9.7355,9 9.4478,9'
    'C9.1031,9 8.795,8.8771 8.5156,8.664C8.4374,8.6043 8.3179,8.4978 8.2249,8.3989'
    'C6.7822,6.864 6.1693,2.8199 5.1959,1.1813C4.9026,0.6879 4.5245,0.3133 4.0059,0.5294'
    'C3.9089,0.4222 3.8082,0.3258 3.7033,0.2411C3.9572,0.0761 4.2643,0 4.5522,0Z'
    'M2.3869,0.0214C5.5605,-0.4229 5.8126,8.535 7.7911,8.535C7.884,8.535 7.981,8.5132 8.0818,8.4714'
    'C8.1792,8.5788 8.2807,8.6743 8.386,8.7589C8.132,8.9238 7.8249,9 7.537,9'
    'C5.8045,9 4.9435,5.8448 4.2734,3.724C4.229,3.5835 4.1847,3.4448 4.1405,3.3079'
    'C3.8674,2.4631 3.5948,1.7027 3.2851,1.1814C3.2223,1.0754 3.1578,0.9796 3.0916,0.8947'
    'C2.7131,0.4102 2.305,0.329 1.8286,0.6833C0.8287,1.4214 0.3651,3.8953 0.2183,5.1524'
    'L0.2183,5.1524C0.2107,5.2178 0.1637,5.2595 0.1092,5.2595C0.1048,5.2595 0.1005,5.2593 0.0961,5.2587'
    'C0.0362,5.2514 -0.0064,5.1959 0.0008,5.1346L0.0008,5.1346'
    'C0.2175,3.7154 0.5767,1.2827 1.6123,0.3783C1.8147,0.1972 2.0896,0.0629 2.3869,0.0214Z'
    'M6.4629,0C8.1955,0 9.0565,3.1564 9.7265,5.276C9.771,5.4165 9.8153,5.5553 9.8595,5.692'
    'C10.1326,6.537 10.4052,7.2972 10.7148,7.8186C10.7777,7.9245 10.8422,8.0205 10.9085,8.1053'
    'C11.1207,8.3769 11.3516,8.535 11.6124,8.535C11.7848,8.535 11.9702,8.4663 12.1713,8.3167'
    'C13.1712,7.5786 13.6348,5.1048 13.7816,3.8477L13.7816,3.8477'
    'C13.7893,3.7822 13.8364,3.7406 13.8908,3.7406C13.8952,3.7406 13.8996,3.7408 13.9039,3.7414'
    'C13.9637,3.7486 14.0063,3.8042 13.9992,3.8653L13.9992,3.8653'
    'C13.7825,5.2845 13.4234,7.7172 12.3876,8.6217C12.1016,8.8779 11.7247,9 11.3584,9'
    'C8.4607,9 8.1211,0.465 6.2089,0.465C6.116,0.465 6.0191,0.4868 5.9182,0.5286'
    'C5.8209,0.4213 5.7194,0.3257 5.614,0.2412C5.868,0.0761 6.1751,0 6.4629,0Z'
    'M11.9867,3.7407C12.0531,3.7487 12.0957,3.8041 12.0885,3.8654L12.0885,3.8654'
    'C11.9128,5.0167 11.6434,6.8324 10.9962,7.9608C10.9326,7.8744 10.8704,7.7766 10.8094,7.6686'
    'C11.437,6.6147 11.7543,4.8471 11.8711,3.8477L11.8711,3.8477'
    'C11.8787,3.7822 11.9257,3.7405 11.9801,3.7405C11.9845,3.7405 11.9889,3.7408 11.9932,3.7413Z'
    'M9.1606,7.1514C9.2138,7.2632 9.2681,7.3719 9.3239,7.4773C9.2504,7.6486 9.1707,7.8106 9.0847,7.9608'
    'C9.0215,7.8746 8.9594,7.7769 8.8985,7.6691C8.9927,7.5108 9.0801,7.3368 9.1606,7.1514Z'
    'M10.076,3.7407C10.1424,3.7487 10.1851,3.8041 10.1779,3.8654L10.1779,3.8654'
    'C10.1111,4.303 10.0313,4.8324 9.9229,5.3838C9.8782,5.2436 9.8336,5.1029 9.7893,4.9621'
    'C9.8681,4.5458 9.9239,4.1593 9.9604,3.8477L9.9604,3.8477'
    'C9.968,3.7822 10.015,3.7405 10.0695,3.7405C10.0739,3.7405 10.0782,3.7408 10.0826,3.7413Z'
    'M3.0038,1.0393C3.0674,1.1256 3.1296,1.2234 3.1906,1.3314'
    'C2.563,2.3853 2.2457,4.153 2.1289,5.1523L2.1289,5.1523'
    'C2.1213,5.2178 2.0743,5.2595 2.0199,5.2595C2.0155,5.2595 2.0111,5.2592 2.0068,5.2587'
    'C1.9469,5.2513 1.9042,5.1958 1.9114,5.1346L1.9114,5.1346'
    'C2.0872,3.9834 2.3565,2.1676 3.0038,1.0393Z'
    'M4.0771,3.6161C4.1218,3.7564 4.1663,3.8971 4.2107,4.038'
    'C4.1319,4.4542 4.076,4.8406 4.0396,5.1523L4.0396,5.1523'
    'C4.032,5.2178 3.985,5.2595 3.9305,5.2595C3.9261,5.2595 3.9218,5.2592 3.9174,5.2587'
    'C3.8575,5.2513 3.8149,5.1958 3.8221,5.1346L3.8221,5.1346'
    'C3.8889,4.697 3.9687,4.1676 4.0771,3.6161Z'
    'M4.9153,1.0392C4.9787,1.1253 5.0406,1.2231 5.1014,1.3309'
    'C5.0072,1.489 4.92,1.6632 4.8394,1.8486C4.7862,1.7368 4.7319,1.6281 4.6762,1.5227'
    'C4.7495,1.3514 4.8293,1.1895 4.9153,1.0392Z',
  )..fillType = PathFillType.evenOdd;

  @override
  Widget build(BuildContext context) {
    final c = color ?? NeuTheme.onSurfaceVariant(context);
    return SizedBox(
      width: size * (14 / 9),
      height: size,
      child: CustomPaint(
        painter: _LosslessWavePainter(c),
      ),
    );
  }
}

class _LosslessWavePainter extends CustomPainter {
  final Color color;
  const _LosslessWavePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = (size.width / 14).clamp(0.0, size.height / 9);
    canvas.save();
    canvas.translate((size.width - 14 * scale) / 2, (size.height - 9 * scale) / 2);
    canvas.scale(scale);
    canvas.drawPath(
      LosslessIcon._path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LosslessWavePainter old) => old.color != color;
}

/// Lossless availability badge for album headers: checks local `.flac` downloads
/// and enabled HTTP audio add-ons asynchronously without blocking the page.
class AlbumLosslessBadge extends ConsumerStatefulWidget {
  final String albumKey;
  final List<FlipTrack> tracks;

  const AlbumLosslessBadge({
    super.key,
    required this.albumKey,
    required this.tracks,
  });

  @override
  ConsumerState<AlbumLosslessBadge> createState() => _AlbumLosslessBadgeState();
}

class _AlbumLosslessBadgeState extends ConsumerState<AlbumLosslessBadge> {
  AlbumLosslessAvailability _status = AlbumLosslessAvailability.none;
  String _lastSig = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void didUpdateWidget(covariant AlbumLosslessBadge old) {
    super.didUpdateWidget(old);
    if (old.albumKey != widget.albumKey || old.tracks.length != widget.tracks.length) {
      _check();
    }
  }

  Future<void> _check() async {
    if (!mounted || widget.tracks.isEmpty) return;
    final pb = ref.read(playbackSettingsProvider);
    final sig = [
      widget.albumKey,
      widget.tracks.first.id,
      for (final a in pb.audioAddons) '${a.id}:${a.enabled}:${a.selectedQuality ?? ''}',
    ].join('|');
    if (sig == _lastSig) return;
    _lastSig = sig;

    for (final t in widget.tracks.take(3)) {
      final local = await DownloadService.instance.getOfflinePath(t.id);
      if (local != null && local.toLowerCase().endsWith('.flac')) {
        if (mounted) {
          setState(() {
            _status = const AlbumLosslessAvailability(available: true);
          });
        }
        return;
      }
    }

    final lead = widget.tracks.first;
    final res = await AudioAddonService.instance.checkLosslessAvailability(
      albumKey: widget.albumKey,
      trackTitle: lead.title,
      artist: lead.artistName,
      artists: [for (final a in lead.artists) a.name],
      duration: lead.duration,
      addons: pb.audioAddons,
      sourceOrder: pb.audioSourceOrder,
    );
    if (mounted) setState(() => _status = res);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(
      playbackSettingsProvider.select(
        (s) => (s.audioAddons, s.audioSourceOrder),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());

    final accent = NeuTheme.accentColor(context);
    return AnimatedSize(
      duration: NeuTheme.animDuration,
      curve: NeuTheme.animCurve,
      child: AnimatedSwitcher(
        duration: NeuTheme.animDuration,
        switchInCurve: NeuTheme.animCurve,
        child: !_status.available
            ? const SizedBox.shrink(key: ValueKey('no-lossless'))
            : Padding(
                key: ValueKey(_status.label),
                padding: const EdgeInsets.only(top: 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: accent.withAlpha(26),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: accent.withAlpha(90), width: 1),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LosslessIcon(size: 12, color: accent),
                      const SizedBox(width: 6),
                      Text(
                        _status.label.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NeuTheme.label(context).copyWith(
                          fontSize: 10,
                          letterSpacing: 0.8,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
