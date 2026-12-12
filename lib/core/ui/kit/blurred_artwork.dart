import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Artwork blurred once into a tiny bitmap and stretched over its box.
///
/// A live blur filter (`ImageFiltered` / `BackdropFilter`) over a large area
/// costs the GPU a big pass on every frame it is composited, including every
/// scroll frame. This draws one textured quad instead; bilinear upscaling of
/// an already blurred image looks the same.
class BlurredArtwork extends StatefulWidget {
  final String url;

  final double blur;

  final double opacity;

  /// Color saturation baked into the blurred bitmap (1 = unchanged), so a
  /// tinted wash keeps the artwork's colors without a filter layer.
  final double saturation;

  const BlurredArtwork({
    super.key,
    required this.url,
    this.blur = 0.07,
    this.opacity = 1,
    this.saturation = 1,
  });

  @override
  State<BlurredArtwork> createState() => _BlurredArtworkState();
}

class _BlurredArtworkState extends State<BlurredArtwork> {
  static const _px = 48;
  static final _cache = <String, ui.Image>{};

  ui.Image? _image;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  String get _key => '${widget.url}|${widget.blur}|${widget.saturation}';

  @override
  void initState() {
    super.initState();
    _image = _cache[_key];
    if (_image == null) _resolve();
  }

  void _resolve() {
    final provider = ResizeImage(
      CachedNetworkImageProvider(widget.url),
      width: _px,
      height: _px,
    );
    final stream = provider.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, _) => _blur(info),
      onError: (_, _) {},
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  Future<void> _blur(ImageInfo info) async {
    final key = _key;
    final src = info.image;
    final sigma = _px * widget.blur / 2;
    final rec = ui.PictureRecorder();
    Canvas(rec).drawImageRect(
      src,
      Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
      Rect.fromLTWH(0, 0, _px.toDouble(), _px.toDouble()),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = widget.saturation == 1 ? null : _saturate(widget.saturation)
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: TileMode.clamp,
        ),
    );
    final out = await rec.endRecording().toImage(_px, _px);
    info.dispose();
    if (!mounted) {
      out.dispose();
      return;
    }
    // Images are tiny (48x48); keep recent ones for back-and-forth skips and
    // page revisits. Evicted images are not disposed, since a widget might
    // still be showing one; the GC reclaims them.
    if (_cache.length >= 24) _cache.remove(_cache.keys.first);
    _cache[key] = out;
    setState(() => _image = out);
  }

  static ColorFilter _saturate(double s) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final i = 1 - s;
    return ColorFilter.matrix([
      r * i + s, g * i, b * i, 0, 0,
      r * i, g * i + s, b * i, 0, 0,
      r * i, g * i, b * i + s, 0, 0,
      0, 0, 0, 1, 0,
    ]);
  }

  @override
  void dispose() {
    final l = _listener;
    if (l != null) _stream?.removeListener(l);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final img = _image;
    if (img == null) return const SizedBox.expand();
    return RawImage(
      image: img,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      filterQuality: FilterQuality.medium,
      opacity: widget.opacity >= 1 ? null : AlwaysStoppedAnimation(widget.opacity),
    );
  }
}
