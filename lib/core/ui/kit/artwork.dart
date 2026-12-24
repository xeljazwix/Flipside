import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../api/offline_covers.dart';
import '../../models/music_models.dart';
import '../../theme/neumorphic_theme.dart';

/// Network artwork with a soft placeholder, fade-in, and URL upscaling to
/// the displayed size (YouTube list thumbnails are 60–120 px).
class Artwork extends StatelessWidget {
  final String? url;
  final double? width;
  final double? height;
  final double radius;
  final bool circle;
  final BoxFit fit;
  final IconData placeholderIcon;

  const Artwork({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.radius = NeuTheme.radiusMd,
    this.circle = false,
    this.fit = BoxFit.cover,
    this.placeholderIcon = Icons.music_note_rounded,
  });

  const Artwork.square(
    this.url, {
    super.key,
    required double size,
    this.radius = NeuTheme.radiusMd,
    this.circle = false,
    this.placeholderIcon = Icons.music_note_rounded,
  })  : width = size,
        height = size,
        fit = BoxFit.cover;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final logical = (width ?? height ?? 200);
    final px = (logical * dpr).clamp(120, 1200).round();
    final src = upscaleThumbnail(url, px);

    Widget placeholder() => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                NeuTheme.surfaceVariant(context),
                NeuTheme.accentColor(context).withAlpha(40),
              ],
            ),
          ),
          child: Icon(placeholderIcon,
              size: (logical * 0.36).clamp(14, 64),
              color: NeuTheme.onSurfaceVariant(context).withAlpha(140)),
        );

    final img = src == null
        ? placeholder()
        : CachedNetworkImage(
            imageUrl: src,
            width: width,
            height: height,
            fit: fit,
            memCacheWidth: px,
            fadeInDuration: const Duration(milliseconds: 260),
            placeholder: (_, _) => placeholder(),
            errorWidget: (_, _, _) {
              final saved = OfflineCovers.of(src);
              return saved == null
                  ? placeholder()
                  : Image.file(saved,
                      width: width,
                      height: height,
                      fit: fit,
                      cacheWidth: px,
                      errorBuilder: (_, _, _) => placeholder());
            },
          );

    if (circle) return ClipOval(child: img);
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: img);
  }
}
