import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../api/animated_artwork.dart';
import '../../models/music_models.dart';
import '../../player/audio_native.dart';
import '../../support/platform.dart';
import '../../player/player_provider.dart';
import '../../theme/appearance_provider.dart';

/// Shows [child] (the static cover) with the track's motion artwork fading
/// in over it once its first frame is ready. Apple's motion covers start on
/// the still cover, so the switch is seamless.
///
/// The video is silent and loops, and never takes audio focus.
class AnimatedCover extends ConsumerStatefulWidget {
  final FlipTrack track;
  final Widget child;

  final bool tall;

  final BorderRadius borderRadius;

  /// Some GPUs composite video textures without the parent's fade mask, which
  /// left a hard edge at the bottom; painting the fade over the video avoids it.
  final Color? fadeTo;

  const AnimatedCover({
    super.key,
    required this.track,
    required this.child,
    this.tall = false,
    this.borderRadius = BorderRadius.zero,
    this.fadeTo,
  });

  @override
  ConsumerState<AnimatedCover> createState() => _AnimatedCoverState();
}

class _AnimatedCoverState extends ConsumerState<AnimatedCover> {
  VideoPlayerController? _video;
  bool _ready = false;
  bool _visible = true;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_resolve());
  }

  @override
  void didUpdateWidget(covariant AnimatedCover old) {
    super.didUpdateWidget(old);
    if (old.track.id != widget.track.id || old.tall != widget.tall) {
      _drop();
      unawaited(_resolve());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Off while the full player is folded into the mini player.
    _visible = TickerMode.of(context);
    _sync();
  }

  @override
  void dispose() {
    _drop();
    super.dispose();
  }

  void _drop() {
    _gen++;
    final v = _video;
    _video = null;
    _ready = false;
    v?.removeListener(_onFrame);
    if (v != null) unawaited(v.dispose().catchError((_) {}));
  }

  Future<void> _resolve() async {
    try {
      await _resolveVideo();
    } catch (e) {
      debugPrint('[AnimatedCover] ${widget.track.title}: failed: $e');
    }
  }

  Future<void> _resolveVideo() async {
    final gen = ++_gen;
    final look = ref.read(appearanceProvider);
    if (!look.animatedArtwork) return;
    final metered = await AudioNative.isMetered();
    if (metered && !look.animatedArtworkOnMobile) {
      debugPrint('[AnimatedCover] skipped: on mobile data');
      return;
    }
    final service = AnimatedArtworkService.instance;
    debugPrint('[AnimatedCover] ${widget.track.title} / ${widget.track.artistName} '
        '(${widget.track.albumName}): metered=$metered sources=${look.motionSources.map((s) => s.name)}');
    final art = await service.lookup(
      widget.track,
      sources: look.motionSources,
      artistFallback: look.artistMotionFallback,
    );
    debugPrint('[AnimatedCover] ${widget.track.title}: ${art?.square ?? 'none'}');
    if (art == null || !mounted || gen != _gen) return;
    // Mobile data gets a lighter stream for Apple HLS; Spotify Canvas is already a single MP4.
    final rawUrl = widget.tall ? (art.tall ?? art.square) : art.square;
    final url = art.isDirectMp4
        ? rawUrl
        : await service.playable(rawUrl, lite: metered);
    if (!mounted || gen != _gen) return;
    // A saved copy loops without a stall (streamed HLS stalls at every loop).
    // The first play streams at once while the copy downloads.
    String? local;
    if (await service.hasLocalCopy(url, isDirectMp4: art.isDirectMp4)) {
      local = await service.localCopy(url, isDirectMp4: art.isDirectMp4);
    } else {
      unawaited(service.localCopy(url, isDirectMp4: art.isDirectMp4));
    }
    if (!mounted || gen != _gen) return;
    debugPrint('[AnimatedCover] playing ${local ?? url}');
    final options = VideoPlayerOptions(
      // Never take audio focus from the music. On iOS the setting covers the
      // whole app, and a player that mixes with others loses the lock screen.
      mixWithOthers: !onIPhone,
      preventsDisplaySleepDuringVideoPlayback: false,
    );
    final v = local != null
        ? VideoPlayerController.file(File(local), videoPlayerOptions: options)
        : VideoPlayerController.networkUrl(
            Uri.parse(url),
            formatHint: art.isDirectMp4 ? null : VideoFormat.hls,
            videoPlayerOptions: options,
          );
    try {
      await v.initialize();
      await v.setVolume(0);
      await v.setLooping(true);
    } catch (e) {
      debugPrint('[AnimatedCover] video failed: $e');
      unawaited(v.dispose());
      return;
    }
    if (!mounted || gen != _gen) {
      unawaited(v.dispose());
      return;
    }
    v.addListener(_onFrame);
    setState(() => _video = v);
    _sync();
  }

  /// Shown once the first frame is on screen, not merely when initialized.
  void _onFrame() {
    if (!mounted) return;
    final v = _video;
    if (v == null || _ready) return;
    if (v.value.isInitialized && v.value.position > Duration.zero) {
      debugPrint('[AnimatedCover] ${widget.track.title}: showing');
      setState(() => _ready = true);
    }
  }

  void _sync() {
    final v = _video;
    if (v == null || !v.value.isInitialized) return;
    final playing = ref.read(playerProvider).isPlaying;
    if (_visible && playing) {
      if (!v.value.isPlaying) unawaited(v.play().catchError((_) {}));
    } else if (v.value.isPlaying) {
      unawaited(v.pause().catchError((_) {}));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playerProvider.select((s) => s.isPlaying), (_, _) => _sync());
    ref.listen(
        appearanceProvider.select((a) => (
              a.animatedArtwork,
              a.animatedArtworkOnMobile,
              a.artistMotionFallback,
              // A string, so equal lists compare as equal.
              a.motionSources.map((s) => s.name).join(','),
            )),
        (prev, next) {
      if (next == prev) return;
      setState(_drop);
      unawaited(_resolve());
    });

    final v = _video;
    return Stack(
      children: [
        widget.child,
        if (v != null)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _ready ? 1 : 0,
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOut,
                child: ClipRRect(
                  borderRadius: widget.borderRadius,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _CoverVideo(controller: v),
                      if (widget.fadeTo != null)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                widget.fadeTo!.withAlpha(0),
                                widget.fadeTo!.withAlpha(0),
                                widget.fadeTo!.withAlpha(150),
                                widget.fadeTo!,
                              ],
                              stops: const [0, 0.68, 0.9, 1],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The video scaled to cover its box (like BoxFit.cover), laid out at its
/// final size instead of scaled with a transform: some Android GPUs draw a
/// scaled video texture at the wrong size.
class _CoverVideo extends StatelessWidget {
  final VideoPlayerController controller;
  const _CoverVideo({required this.controller});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final video = controller.value.size;
      if (video.isEmpty || !box.hasBoundedWidth || !box.hasBoundedHeight) {
        return VideoPlayer(controller);
      }
      final scale = (box.maxWidth / video.width) > (box.maxHeight / video.height)
          ? box.maxWidth / video.width
          : box.maxHeight / video.height;
      final w = video.width * scale;
      final h = video.height * scale;
      return ClipRect(
        child: OverflowBox(
          minWidth: w,
          maxWidth: w,
          minHeight: h,
          maxHeight: h,
          child: SizedBox(width: w, height: h, child: VideoPlayer(controller)),
        ),
      );
    });
  }
}
