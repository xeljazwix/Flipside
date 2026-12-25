import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

// Flutter 3.50 added its own RepeatMode; the player's is meant here.
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/stream_service.dart';
import '../../../core/api/youtube_music_service.dart';
import '../../../core/library/library_actions.dart';
import '../../../core/models/music_models.dart';
import '../../../core/networking/app_router.dart';
import '../../../core/player/lyrics_provider.dart';
import '../../../core/player/player_provider.dart';
import '../../../core/theme/appearance_provider.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/animated_cover.dart';
import '../../../core/ui/kit/artwork.dart';
import '../../../core/ui/kit/audio_pipeline_sheet.dart';
import '../../../core/ui/kit/blurred_artwork.dart';
import '../../../core/ui/kit/common.dart';
import '../../../core/ui/kit/dolby_icon.dart';
import '../../../core/ui/kit/glass.dart';
import '../../../core/ui/kit/like_button.dart';
import '../../../core/ui/kit/liquid.dart';
import '../../../core/ui/kit/lossless_icon.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/sheets.dart';
import '../../../core/ui/widgets/add_to_playlist_sheet.dart';
import '../../../core/ui/widgets/neu_button.dart';
import '../../../core/ui/widgets/neu_container.dart';
import '../../../core/ui/widgets/neu_icon_button.dart';
import '../../settings/providers/settings_provider.dart';
import '../lyric_share.dart';
import '../widgets/audio_output_sheet.dart';
import '../widgets/player_volume_bar.dart';
import '../widgets/sleep_timer_sheet.dart';
import '../widgets/synced_lyric_line.dart';
import '../widgets/lyric_gap.dart';
import '../widgets/lyrics_source_sheet.dart';
import '../../../core/api/lyrics_service.dart';

part 'player_layouts.dart';

enum _Pane { artwork, lyrics, queue }

/// Full-screen player, shown by GlobalPlayerOverlay (above the router: use
/// AppRouter.router / navigatorContext for navigation and sheets).
class PlayerScreen extends ConsumerStatefulWidget {
  final VoidCallback? onCollapse;

  /// Opacity of everything above the backdrop, driven by the overlay while
  /// the player opens/closes.
  final Animation<double>? reveal;

  /// Fades the background in while the player opens out of the mini
  /// player (null: always shown).
  final Animation<double>? backdropReveal;

  /// Stops playback and closes the player.
  final VoidCallback? onClose;

  const PlayerScreen({super.key, this.onCollapse, this.onClose, this.reveal, this.backdropReveal});

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  _Pane _pane = _Pane.artwork;

  void _toggle(_Pane p) => setState(() => _pane = _pane == p ? _Pane.artwork : p);

  void _goTo(String route) {
    widget.onCollapse?.call();
    AppRouter.router.push(route);
  }

  @override
  Widget build(BuildContext context) {
    final track = ref.watch(playerProvider.select((s) => s.currentTrack));
    final error = ref.watch(playerProvider.select((s) => s.error));
    final appearance = ref.watch(appearanceProvider);
    if (track == null) return const SizedBox.shrink();

    final kit = _PlayerKit(
      track: track,
      error: error,
      appearance: appearance,
      pane: _pane,
      toggle: _toggle,
      goTo: _goTo,
      onCollapse: widget.onCollapse,
      onClose: widget.onClose,
    );

    final layout = switch (appearance.playerStyle) {
      PlayerStyle.classic => _ClassicLayout(kit),
      PlayerStyle.immersive => _ImmersiveLayout(kit),
      PlayerStyle.vinyl => _VinylLayout(kit),
      PlayerStyle.minimal => _MinimalLayout(kit),
      PlayerStyle.lyricsStage => _LyricsStageLayout(kit),
      PlayerStyle.custom => _CustomLayout(kit),
    };

    final backdropStyle = appearance.playerStyle == PlayerStyle.custom
        ? switch (appearance.customPlayer.backdropStyle) {
            CustomBackdropStyle.followApp => appearance.playerBackground,
            CustomBackdropStyle.blur => PlayerBackground.blur,
            CustomBackdropStyle.gradient => PlayerBackground.gradient,
            CustomBackdropStyle.solid => PlayerBackground.solid,
          }
        : appearance.playerBackground;

    return Stack(
      fit: StackFit.expand,
      children: [
        FadeTransition(
          opacity: widget.backdropReveal ?? kAlwaysCompleteAnimation,
          child: _Backdrop(track: track, style: backdropStyle),
        ),
        FadeTransition(opacity: widget.reveal ?? kAlwaysCompleteAnimation, child: layout),
      ],
    );
  }
}

/// Over artwork (immersive) or a blurred / gradient backdrop, solid
/// surface-colored discs read as holes; the player's round buttons switch to
/// frosted glass there.
bool _glassButtons(AppearanceSettings a) {
  if (a.playerStyle == PlayerStyle.custom) {
    final c = a.customPlayer;
    return c.controlsStyle == CustomControlsStyle.glass ||
        c.artworkStyle == CustomArtworkStyle.fullBleed ||
        (c.backdropStyle == CustomBackdropStyle.followApp
            ? a.playerBackground != PlayerBackground.solid
            : c.backdropStyle != CustomBackdropStyle.solid);
  }
  return a.playerStyle == PlayerStyle.immersive ||
      a.playerStyle == PlayerStyle.minimal ||
      a.playerBackground != PlayerBackground.solid;
}

class _PlayerKit {
  final FlipTrack track;
  final String? error;
  final AppearanceSettings appearance;
  final _Pane pane;
  final void Function(_Pane) toggle;
  final void Function(String route) goTo;
  final VoidCallback? onCollapse;
  final VoidCallback? onClose;

  const _PlayerKit({
    required this.track,
    required this.error,
    required this.appearance,
    required this.pane,
    required this.toggle,
    required this.goTo,
    required this.onCollapse,
    required this.onClose,
  });
}

class _TopBar extends StatelessWidget {
  final _PlayerKit kit;

  /// Overrides the context line under "NOW PLAYING".
  final String? subtitle;

  const _TopBar(this.kit, {this.subtitle});

  @override
  Widget build(BuildContext context) {
    final track = kit.track;
    final look = kit.appearance;
    final immersive = look.playerStyle == PlayerStyle.immersive;
    final glass = _glassButtons(look);
    // Live blur only over the sharp immersive artwork; the blurred backdrop
    // needs none.
    final blur = immersive ? 14.0 : 0.0;
    final row = LiquidScope(
      target: LiquidTarget.playerControls,
      child: Row(
        children: [
          NeuIconButton(
            icon: Icons.keyboard_arrow_down_rounded,
            size: 44,
            glass: glass,
            glassBlur: blur,
            onPressed: kit.onCollapse,
          ),
          Expanded(
            child: Column(
              children: [
                // The sleep timer, while it runs, takes this line.
                SleepBadge(
                  fallback: Text(
                    'NOW PLAYING',
                    style: NeuTheme.label(
                      context,
                    ).copyWith(fontSize: 10, color: NeuTheme.onSurfaceVariant(context)),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle ??
                      switch (kit.pane) {
                        _Pane.lyrics => 'Lyrics',
                        _Pane.queue => 'Up next',
                        _ => track.albumName ?? track.artistName,
                      },
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NeuTheme.body(context, size: 13, weight: FontWeight.w600),
                ),
              ],
            ),
          ),
          NeuIconButton(
            icon: Icons.more_horiz_rounded,
            size: 44,
            glass: glass,
            glassBlur: blur,
            onPressed: () => showTrackOptions(track, onClosePlayer: kit.onClose, onNavigate: kit.goTo),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      // Its own group: both buttons share one backdrop capture, taken after
      // the artwork below them has been painted.
      child: blur > 0 ? BackdropGroup(child: row) : row,
    );
  }
}

class _TitleRow extends StatelessWidget {
  final _PlayerKit kit;
  final double titleSize;
  final int titleLines;
  final bool centered;
  final bool showLike;

  const _TitleRow(
    this.kit, {
    this.titleSize = 22,
    this.titleLines = 1,
    this.centered = false,
    this.showLike = true,
  });

  @override
  Widget build(BuildContext context) {
    final track = kit.track;
    final textColumn = Column(
      crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        AnimatedSwitcher(
          duration: NeuTheme.animDuration,
          child: Text(
            track.title,
            key: ValueKey(track.id),
            textAlign: centered ? TextAlign.center : TextAlign.start,
            maxLines: titleLines,
            overflow: TextOverflow.ellipsis,
            style: NeuTheme.body(
              context,
              size: titleSize,
              weight: FontWeight.w800,
              height: 1.15,
            ),
          ),
        ),
        const SizedBox(height: 4),
        GestureDetector(
          onTap: track.artistId == null ? null : () => kit.goTo('/artist/${track.artistId}'),
          child: Row(
            mainAxisSize: centered ? MainAxisSize.min : MainAxisSize.max,
            mainAxisAlignment: centered ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              if (track.isExplicit) const ExplicitBadge(),
              Flexible(
                child: Text(
                  track.artistName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NeuTheme.body(
                    context,
                    size: 15,
                    weight: FontWeight.w500,
                    color: NeuTheme.accentColor(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    if (centered) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
        child: Row(
          children: [
            if (showLike) const SizedBox(width: 48),
            Expanded(child: textColumn),
            if (showLike)
              LiquidScope(
                target: LiquidTarget.playerControls,
                child: LikeButton(
                  track: track,
                  raised: true,
                  size: 44,
                  glass: _glassButtons(kit.appearance),
                ),
              ),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(28, 4, showLike ? 16 : 28, 0),
      child: Row(
        children: [
          Expanded(child: textColumn),
          if (showLike)
            // A liquid glass disc with the other player buttons when that part
            // is switched on.
            LiquidScope(
              target: LiquidTarget.playerControls,
              child: LikeButton(
                track: track,
                raised: true,
                size: 48,
                glass: _glassButtons(kit.appearance),
              ),
            ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends ConsumerWidget {
  final _PlayerKit kit;
  const _ErrorBanner(this.kit);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (kit.error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
      child: Glass(
        sigma: 0,
        radius: 14,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, size: 18, color: NeuTheme.error),
            const SizedBox(width: 8),
            Expanded(
              child: Text("Couldn't play this track", style: NeuTheme.body(context, size: 13)),
            ),
            GestureDetector(
              onTap: () => ref
                  .read(playerProvider.notifier)
                  .skipToQueueItem(ref.read(playerProvider).queueIndex),
              child: Text(
                'Retry',
                style: NeuTheme.body(
                  context,
                  size: 13,
                  weight: FontWeight.w700,
                  color: NeuTheme.accentColor(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionsBar extends StatelessWidget {
  final _PlayerKit kit;

  /// Shown first instead of the lyrics toggle (lyrics stage swaps lyrics
  /// and artwork).
  final _Pane primary;
  final bool framed;
  final bool compact;

  const _ActionsBar(
    this.kit, {
    this.primary = _Pane.lyrics,
    this.framed = true,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final track = kit.track;
    // Panes on the left, the output in the middle (it takes the space the
    // buttons leave, so a long device name never crowds them), track
    // actions on the right.
    final row = Row(
      mainAxisAlignment: compact ? MainAxisAlignment.spaceEvenly : MainAxisAlignment.start,
      children: [
        _PaneButton(
          icon: primary == _Pane.lyrics ? Icons.lyrics_outlined : Icons.album_rounded,
          active: kit.pane == _Pane.lyrics,
          onTap: () => kit.toggle(_Pane.lyrics),
        ),
        _PaneButton(
          icon: Icons.queue_music_rounded,
          active: kit.pane == _Pane.queue,
          onTap: () => kit.toggle(_Pane.queue),
        ),
        if (!compact)
          Expanded(
            child: Center(child: AudioOutputPill(onNavigate: kit.goTo)),
          ),
        _PaneButton(
          icon: Icons.playlist_add_rounded,
          onTap: () {
            final ctx = AppRouter.navigatorContext;
            if (ctx != null) showAddToPlaylistSheet(ctx, track);
          },
        ),
        Builder(
          builder: (button) => _PaneButton(
            icon: Icons.ios_share_rounded,
            onTap: () {
              Clipboard.setData(
                ClipboardData(text: 'https://music.youtube.com/watch?v=${track.id}'),
              );
              showAnchoredToast(button, 'Link copied', icon: Icons.link_rounded);
            },
          ),
        ),
      ],
    );
    if (!framed) return row;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 14),
      // The backdrop is already blurred: tint only, no live blur.
      child: Glass(
        sigma: 0,
        radius: 26,
        opacity: 0.45,
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        child: row,
      ),
    );
  }
}

/// The main area: [art] or the lyrics / queue panes, cross-faded.
class _PaneSwitcher extends StatelessWidget {
  final _PlayerKit kit;
  final Widget art;

  const _PaneSwitcher(this.kit, {required this.art});

  @override
  Widget build(BuildContext context) {
    return _ArtAndPanes(
      art: art,
      showArt: kit.pane == _Pane.artwork,
      pane: switch (kit.pane) {
        _Pane.artwork => const SizedBox.expand(key: ValueKey('none')),
        _Pane.lyrics => const _LyricsPane(key: ValueKey('lyrics')),
        _Pane.queue => const _QueuePane(key: ValueKey('queue')),
      },
    );
  }
}

/// [art] with a pane cross-fading over it. The artwork stays mounted while a
/// pane is open (hidden, with its tickers muted), so the motion artwork video
/// pauses and carries on where it was instead of being rebuilt and starting
/// over every time lyrics or the queue close.
class _ArtAndPanes extends StatelessWidget {
  final Widget art;
  final bool showArt;
  final Widget pane;

  const _ArtAndPanes({required this.art, required this.showArt, required this.pane});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          ignoring: !showArt,
          child: AnimatedOpacity(
            opacity: showArt ? 1 : 0,
            duration: NeuTheme.animDuration,
            curve: NeuTheme.animCurve,
            child: AnimatedScale(
              scale: showArt ? 1 : 0.96,
              duration: NeuTheme.animDuration,
              curve: NeuTheme.animCurve,
              // Inside the fade, so the fade itself still animates.
              child: TickerMode(enabled: showArt, child: art),
            ),
          ),
        ),
        AnimatedSwitcher(
          duration: NeuTheme.animDuration,
          switchInCurve: NeuTheme.animCurve,
          transitionBuilder: (c, a) => FadeTransition(
            opacity: a,
            child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(a), child: c),
          ),
          child: pane,
        ),
      ],
    );
  }
}

class _PaneButton extends StatelessWidget {
  final IconData icon;
  final bool active;
  final VoidCallback onTap;
  const _PaneButton({required this.icon, required this.onTap, this.active = false});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      // Tight, so the output pill between the buttons has room for a name.
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 46, height: 46),
      icon: AnimatedContainer(
        duration: NeuTheme.animFast,
        padding: const EdgeInsets.all(8),
        decoration: active
            ? NeuTheme.insetDecoration(NeuTheme.surface(context), radius: 20)
            : BoxDecoration(color: Colors.transparent, borderRadius: BorderRadius.circular(20)),
        child: Icon(
          icon,
          size: 22,
          color: active ? NeuTheme.accentColor(context) : NeuTheme.onSurface(context),
        ),
      ),
    );
  }
}

class _Backdrop extends StatelessWidget {
  final FlipTrack track;
  final PlayerBackground style;
  const _Backdrop({required this.track, required this.style});

  @override
  Widget build(BuildContext context) {
    final bg = NeuTheme.background(context);
    final accent = NeuTheme.accentColor(context);
    final dark = NeuTheme.isDark(context);

    switch (style) {
      case PlayerBackground.solid:
        return ColoredBox(color: bg);
      case PlayerBackground.gradient:
        return AnimatedContainer(
          duration: NeuTheme.animSlow,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color.lerp(bg, accent, dark ? 0.32 : 0.28)!, bg, bg],
              stops: const [0, 0.6, 1],
            ),
          ),
        );
      case PlayerBackground.blur:
        final url = track.thumbnailUrl;
        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: bg),
            if (url != null)
              AnimatedSwitcher(
                duration: NeuTheme.animSlow,
                child: BlurredArtwork(key: ValueKey(url), url: url),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    bg.withAlpha(dark ? 120 : 110),
                    bg.withAlpha(dark ? 170 : 160),
                    bg.withAlpha(dark ? 230 : 215),
                  ],
                ),
              ),
            ),
          ],
        );
    }
  }
}

class _ArtworkPane extends ConsumerStatefulWidget {
  final FlipTrack track;
  final bool motion;
  final bool swipe;

  final Widget Function(BuildContext context, double size, bool playing)? artBuilder;
  final double maxSize;
  final double sizeFactor;
  final double cornerRadius;

  final bool pauseScale;

  const _ArtworkPane({
    required this.track,
    required this.motion,
    required this.swipe,
    this.artBuilder,
    this.maxSize = 380,
    this.sizeFactor = 1.0,
    this.cornerRadius = 26,
    this.pauseScale = true,
  });

  @override
  ConsumerState<_ArtworkPane> createState() => _ArtworkPaneState();
}

class _ArtworkPaneState extends ConsumerState<_ArtworkPane> {
  double _dx = 0;

  @override
  Widget build(BuildContext context) {
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    final player = ref.read(playerProvider.notifier);

    return LayoutBuilder(
      builder: (context, box) {
        final maxH = math.max(96.0, box.maxHeight - 20);
        final maxW = math.max(96.0, box.maxWidth - 56);
        final baseSize = math.min(maxW, maxH).clamp(96.0, widget.maxSize);
        final size = (baseSize * widget.sizeFactor).clamp(88.0, baseSize);
        final outerRadius = (widget.cornerRadius + 8).clamp(4.0, 48.0);
        final custom = widget.artBuilder;
        Widget art = custom != null
            ? custom(context, size, playing)
            : NeuContainer(
                width: size,
                height: size,
                padding: const EdgeInsets.all(10),
                borderRadius: outerRadius,
                distance: 14,
                child: AnimatedSwitcher(
                  duration: NeuTheme.animDuration,
                  child: AnimatedCover(
                    key: ValueKey(widget.track.id),
                    track: widget.track,
                    borderRadius: BorderRadius.circular(widget.cornerRadius),
                    child: Artwork(
                      url: widget.track.largeThumbnail ?? widget.track.thumbnailUrl,
                      width: size - 20,
                      height: size - 20,
                      radius: widget.cornerRadius,
                    ),
                  ),
                ),
              );
        art = AnimatedScale(
          scale: playing || !widget.pauseScale ? 1 : 0.88,
          duration: NeuTheme.animSlow,
          curve: NeuTheme.springCurve,
          child: Breathing(active: playing && widget.motion, child: art),
        );

        return Center(
          child: GestureDetector(
            onTap: () => player.togglePlayPause(),
            onHorizontalDragUpdate: widget.swipe
                ? (d) => setState(() => _dx = (_dx + d.delta.dx).clamp(-140.0, 140.0))
                : null,
            onHorizontalDragEnd: widget.swipe
                ? (d) {
                    final v = d.primaryVelocity ?? 0;
                    if (_dx < -80 || v < -700) {
                      HapticFeedback.lightImpact();
                      player.skipNext();
                    } else if (_dx > 80 || v > 700) {
                      HapticFeedback.lightImpact();
                      player.skipPrevious();
                    }
                    setState(() => _dx = 0);
                  }
                : null,
            child: AnimatedContainer(
              duration: _dx == 0 ? NeuTheme.animDuration : Duration.zero,
              curve: NeuTheme.springCurve,
              transform: Matrix4.translationValues(_dx, 0, 0)..rotateZ(_dx / 2400),
              transformAlignment: Alignment.center,
              child: Opacity(
                opacity: 1 - (_dx.abs() / 400),
                child: _DoubleTapLike(child: art),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Double-tap [child] to like the playing song (Settings, Gestures), with
/// a heart that pops over it. Only likes; unliking stays on the button so a
/// stray double-tap never removes a like.
class _DoubleTapLike extends ConsumerStatefulWidget {
  final Widget child;

  /// Off while a pane covers the artwork. The tree stays the same either way,
  /// so the artwork (and its motion video) is never rebuilt.
  final bool active;
  const _DoubleTapLike({required this.child, this.active = true});

  @override
  ConsumerState<_DoubleTapLike> createState() => _DoubleTapLikeState();
}

class _DoubleTapLikeState extends ConsumerState<_DoubleTapLike> {
  int _burst = 0;

  Future<void> _like() async {
    final track = ref.read(playerProvider).currentTrack;
    if (track == null) return;
    HapticFeedback.mediumImpact();
    setState(() => _burst++);
    if (!YouTubeMusicService.instance.isAuthenticated) {
      showToast(context, 'Sign in from Library to like songs');
      return;
    }
    if (ref.read(isSongLikedProvider(track.id))) return;
    await ref.read(libraryActionsProvider.notifier).toggleSongLike(track, currentlyLiked: false);
  }

  @override
  Widget build(BuildContext context) {
    final enabled =
        ref.watch(appearanceProvider.select((a) => a.doubleTapLike)) && widget.active;
    return GestureDetector(
      onDoubleTap: enabled ? _like : null,
      child: Stack(
        alignment: Alignment.center,
        children: [
          widget.child,
          if (_burst > 0)
            IgnorePointer(
              child: TweenAnimationBuilder<double>(
                key: ValueKey(_burst),
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 750),
                builder: (context, t, _) {
                  final grow = Curves.elasticOut.transform((t * 1.6).clamp(0.0, 1.0));
                  final fade = t < 0.6 ? 1.0 : 1 - (t - 0.6) / 0.4;
                  return Opacity(
                    opacity: fade.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: 0.4 + 0.6 * grow,
                      child: Icon(
                        Icons.favorite_rounded,
                        size: 96,
                        color: Colors.white.withAlpha(235),
                        shadows: const [Shadow(color: Colors.black38, blurRadius: 24)],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Seek bar in the style chosen in Settings (neumorphic groove, hairline, or
/// Android-style squiggle), with elapsed and total (or remaining) time.
class _SeekBar extends ConsumerStatefulWidget {
  final double horizontalPadding;
  final VoidCallback? onOpenAudioSettings;
  final SeekBarStyle? styleOverride;
  final bool showQualityPill;
  const _SeekBar({
    this.horizontalPadding = 28,
    this.onOpenAudioSettings,
    this.styleOverride,
    this.showQualityPill = true,
  });

  @override
  ConsumerState<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends ConsumerState<_SeekBar> {
  double? _drag;

  Widget _liquidThumb(double w, double value) {
    const box = LiquidThumb.box;
    return Positioned(
      left: (w * value - box.width / 2).clamp(-box.width / 2 + 8, w - box.width / 2 - 8),
      child: LiquidThumb(pressed: _drag != null),
    );
  }

  Widget _thinTrack(
    BuildContext context,
    double w,
    double value,
    Color accent, {
    bool liquid = false,
  }) {
    final dragging = _drag != null;
    return Stack(
      alignment: Alignment.centerLeft,
      clipBehavior: Clip.none,
      children: [
        AnimatedContainer(
          duration: NeuTheme.animFast,
          height: dragging ? 6 : 3,
          decoration: BoxDecoration(
            color: NeuTheme.onSurface(context).withAlpha(36),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        AnimatedContainer(
          duration: NeuTheme.animFast,
          height: dragging ? 6 : 3,
          width: w * value,
          decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(3)),
        ),
        if (liquid)
          _liquidThumb(w, value)
        else
          Positioned(
            left: (w * value - 6).clamp(-6.0, w - 6),
            child: AnimatedScale(
              scale: dragging ? 1.5 : 1,
              duration: NeuTheme.animFast,
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final pos = ref.watch(playerProvider.select((s) => s.position));
    final dur = ref.watch(playerProvider.select((s) => s.duration));
    final total = dur.inMilliseconds;
    final value = _drag ?? (total == 0 ? 0.0 : (pos.inMilliseconds / total).clamp(0.0, 1.0));
    final accent = NeuTheme.accentColor(context);
    final base = NeuTheme.surface(context);
    final shown = _drag != null ? Duration(milliseconds: (total * _drag!).round()) : pos;
    final style = widget.styleOverride ??
        ref.watch(appearanceProvider.select((a) => a.seekBarStyle));
    final remaining = ref.watch(appearanceProvider.select((a) => a.showRemaining));
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    // Settings, Appearance, Liquid glass, Seek bar: a glass lens handle.
    final liquidThumb = ref.watch(liquidTargetProvider(LiquidTarget.seekBar));

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              void at(double x) => setState(() => _drag = (x / w).clamp(0.0, 1.0));
              void commit() {
                final d = _drag;
                if (d != null && total > 0) {
                  ref
                      .read(playerProvider.notifier)
                      .seekTo(Duration(milliseconds: (total * d).round()));
                }
                setState(() => _drag = null);
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (d) => at(d.localPosition.dx),
                onHorizontalDragUpdate: (d) => at(d.localPosition.dx),
                onHorizontalDragEnd: (_) => commit(),
                onTapDown: (d) => at(d.localPosition.dx),
                onTapUp: (_) => commit(),
                child: SizedBox(
                  height: 30,
                  child: style == SeekBarStyle.line
                      ? _thinTrack(context, w, value, accent, liquid: liquidThumb)
                      : style == SeekBarStyle.squiggle
                      ? _SquiggleTrack(
                          value: value,
                          playing: playing,
                          dragging: _drag != null,
                          active: accent,
                          rest: accent.withAlpha(70),
                        )
                      : Stack(
                          alignment: Alignment.centerLeft,
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              height: 10,
                              decoration: NeuTheme.insetDecoration(base, radius: 5),
                            ),
                            Container(
                              height: 10,
                              width: (w * value).clamp(10.0, w),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(5),
                                gradient: LinearGradient(colors: [accent.withAlpha(170), accent]),
                                boxShadow: [BoxShadow(color: accent.withAlpha(55), blurRadius: 6)],
                              ),
                            ),
                            if (liquidThumb)
                              _liquidThumb(w, value)
                            else
                              Positioned(
                                left: (w * value - 11).clamp(-2.0, w - 20),
                                child: AnimatedScale(
                                  scale: _drag != null ? 1.25 : 1,
                                  duration: NeuTheme.animFast,
                                  child: Container(
                                    width: 22,
                                    height: 22,
                                    decoration: BoxDecoration(
                                      color: base,
                                      gradient: NeuTheme.convexOn(base),
                                      shape: BoxShape.circle,
                                      boxShadow: NeuTheme.raisedOn(base, distance: 3),
                                    ),
                                    child: Center(
                                      child: Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: accent,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
              );
            },
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 24,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      formatDuration(shown),
                      style: NeuTheme.caption(context, size: 12).copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      total == 0
                          ? '--:--'
                          : remaining
                          ? '-${formatDuration(dur - shown)}'
                          : formatDuration(dur),
                      style: NeuTheme.caption(context, size: 12).copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                if (widget.showQualityPill)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 52),
                    child: Center(
                      child: _AudioQualityPill(
                        onOpenAudioSettings: widget.onOpenAudioSettings,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AudioQualityPill extends ConsumerWidget {
  final VoidCallback? onOpenAudioSettings;
  const _AudioQualityPill({this.onOpenAudioSettings});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stream = ref.watch(playerProvider.select((s) => s.activeStream));
    final solidBg = ref.watch(
      appearanceProvider.select(
        (a) =>
            a.playerBackground == PlayerBackground.solid &&
            a.playerStyle != PlayerStyle.immersive,
      ),
    );
    final label = stream?.qualityLabel ?? '';

    return AnimatedSwitcher(
      duration: NeuTheme.animFast,
      switchInCurve: NeuTheme.animCurve,
      child: stream == null || label.isEmpty
          ? const SizedBox.shrink(key: ValueKey('no-stream'))
          : _buildPill(context, stream, solidBg),
    );
  }

  Widget _buildPill(BuildContext context, StreamResult stream, bool solidBg) {
    final accent = NeuTheme.accentColor(context);
    final surface = NeuTheme.surface(context);
    final hiFi = stream.isHighBitrate;
    final lossless = stream.isLossless;
    final dolby = stream.isDolby;
    final ink = hiFi ? accent : NeuTheme.onSurfaceVariant(context);
    final text = dolby
        ? stream.qualityLabel.toUpperCase()
        : lossless
            ? (stream.resolutionLabel != null
                ? '${stream.resolutionLabel!.toUpperCase()} · ${stream.codecLabel}'
                : 'LOSSLESS · ${stream.codecLabel}')
            : (stream.kbps > 0 && stream.codecLabel.isNotEmpty
                ? '${stream.kbps} KBPS · ${stream.codecLabel}'
                : stream.qualityLabel.toUpperCase());

    final BoxDecoration decoration;
    if (hiFi) {
      decoration = BoxDecoration(
        color: accent.withAlpha(solidBg ? 24 : 36),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withAlpha(95), width: 1),
      );
    } else if (solidBg) {
      decoration = NeuTheme.insetDecoration(surface, radius: 999);
    } else {
      decoration = BoxDecoration(
        color: surface.withAlpha(110),
        borderRadius: BorderRadius.circular(999),
        border: NeuTheme.glassBorder(context),
      );
    }

    return Pressable(
      key: ValueKey(
        '${stream.source}:${stream.bitrate}:${stream.mimeType}:${stream.bitDepth}:${stream.sampleRate}',
      ),
      onTap: () {
        HapticFeedback.selectionClick();
        showAudioPipelineSheet(
          stream: stream,
          onOpenAudioSettings: onOpenAudioSettings,
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: decoration,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dolby)
              DolbyIcon(size: 11, color: ink)
            else if (lossless)
              LosslessIcon(size: 12, color: ink)
            else
              Icon(
                hiFi ? Icons.high_quality_rounded : Icons.graphic_eq_rounded,
                size: 13,
                color: ink,
              ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NeuTheme.label(context).copyWith(
                  fontSize: 9.5,
                  letterSpacing: 0.7,
                  color: ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Android 16 style seek track: the played part is a sine wave that
/// travels while playing and flattens out when paused or scrubbing; a gap
/// on each side of a vertical-bar thumb; the rest a flat line.
class _SquiggleTrack extends StatefulWidget {
  final double value;
  final bool playing;
  final bool dragging;
  final Color active;
  final Color rest;

  const _SquiggleTrack({
    required this.value,
    required this.playing,
    required this.dragging,
    required this.active,
    required this.rest,
  });

  @override
  State<_SquiggleTrack> createState() => _SquiggleTrackState();
}

class _SquiggleTrackState extends State<_SquiggleTrack> with TickerProviderStateMixin {
  late final AnimationController _phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  late final AnimationController _amp = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: _waving ? 1 : 0,
  );
  late final AnimationController _grab = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
    value: widget.dragging ? 1 : 0,
  );

  bool get _waving => widget.playing && !widget.dragging;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _SquiggleTrack old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    _amp.animateTo(_waving ? 1 : 0, curve: Curves.easeInOutCubic);
    _grab.animateTo(widget.dragging ? 1 : 0, curve: Curves.easeOut);
    if (_waving && !_phase.isAnimating) {
      _phase.repeat();
    } else if (!_waving && _phase.isAnimating) {
      // Let the wave flatten, then stop ticking.
      _amp.addStatusListener(_stopWhenFlat);
    }
  }

  void _stopWhenFlat(AnimationStatus s) {
    if (s == AnimationStatus.dismissed || s == AnimationStatus.completed) {
      _amp.removeStatusListener(_stopWhenFlat);
      if (!_waving) _phase.stop();
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    _amp.dispose();
    _grab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.infinite,
      painter: _SquigglePainter(
        value: widget.value,
        phase: _phase,
        amp: _amp,
        grab: _grab,
        active: widget.active,
        rest: widget.rest,
      ),
    );
  }
}

class _SquigglePainter extends CustomPainter {
  final double value;
  final Animation<double> phase;
  final Animation<double> amp;
  final Animation<double> grab;
  final Color active;
  final Color rest;

  _SquigglePainter({
    required this.value,
    required this.phase,
    required this.amp,
    required this.grab,
    required this.active,
    required this.rest,
  }) : super(repaint: Listenable.merge([phase, amp, grab]));

  static const _stroke = 4.0;
  static const _wavelength = 34.0;
  static const _amplitude = 3.4;
  static const _gap = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final w = size.width;
    final edge = _stroke / 2;
    final x = (value * w).clamp(edge, w - edge);
    final g = grab.value;
    final a = _amplitude * amp.value;
    final shift = phase.value * 2 * math.pi;

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round;

    // Played part: the wave, easing in from the start so it leaves the
    // line smoothly.
    final end = x - _gap - 1;
    if (end > edge) {
      final path = Path();
      for (var px = edge; px <= end; px += 1.5) {
        final ramp = ((px - edge) / (_wavelength / 2)).clamp(0.0, 1.0);
        final y = cy + a * ramp * math.sin(2 * math.pi * px / _wavelength - shift);
        px == edge ? path.moveTo(px, y) : path.lineTo(px, y);
      }
      canvas.drawPath(path, line..color = active);
    }

    // The rest of the song: a flat line.
    final start = x + _gap + 1;
    if (start < w - edge) {
      canvas.drawLine(Offset(start, cy), Offset(w - edge, cy), line..color = rest);
    }

    // Thumb: a vertical bar that grows while you scrub.
    final tw = 5 + 2 * g;
    final th = 20 + 8 * g;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(x, cy), width: tw, height: th),
        Radius.circular(tw / 2),
      ),
      Paint()..color = active,
    );
  }

  @override
  bool shouldRepaint(_SquigglePainter old) =>
      old.value != value || old.active != active || old.rest != rest;
}

enum _ControlsVariant {
  full,

  compact,

  flat,
}

class _Controls extends ConsumerWidget {
  final _ControlsVariant variant;
  final bool? glassOverride;
  final bool solidButtons;
  const _Controls({
    this.variant = _ControlsVariant.full,
    this.glassOverride,
    this.solidButtons = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    final loading = ref.watch(playerProvider.select((s) => s.isLoading || s.isBuffering));
    final p = ref.read(playerProvider.notifier);
    final shuffleMode = ref.watch(playerProvider.select((s) => s.shuffleMode));
    final shuffle = shuffleMode != ShuffleMode.off;
    // Smart shuffle shows the filled shuffle icon.
    final shuffleIcon = shuffleMode == ShuffleMode.smart
        ? Icons.shuffle_on_rounded
        : Icons.shuffle_rounded;
    void cycleShuffle(BuildContext button) {
      p.toggleShuffle();
      final next = ref.read(playerProvider).shuffleMode;
      showToast(button, switch (next) {
        ShuffleMode.on => 'Shuffle on',
        ShuffleMode.smart => 'Smart shuffle: suggestions mixed in',
        ShuffleMode.off => 'Shuffle off',
      }, icon: next == ShuffleMode.smart ? Icons.shuffle_on_rounded : Icons.shuffle_rounded);
    }

    final repeat = ref.watch(playerProvider.select((s) => s.repeatMode));
    final accent = NeuTheme.accentColor(context);

    if (variant == _ControlsVariant.flat) {
      final fg = NeuTheme.onSurface(context);
      final onAccent = NeuTheme.onAccent(accent);
      Widget plain(IconData icon, VoidCallback onTap, {bool on = false, double size = 26}) =>
          IconButton(
            onPressed: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            icon: Icon(icon, size: size, color: on ? accent : fg.withAlpha(210)),
          );
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Builder(
            builder: (button) =>
                plain(shuffleIcon, () => cycleShuffle(button), on: shuffle, size: 22),
          ),
          plain(Icons.skip_previous_rounded, p.skipPrevious, size: 36),
          GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              p.togglePlayPause();
            },
            child: Container(
              width: 68,
              height: 68,
              decoration: NeuTheme.accentCircle(context, accent, 68, pressed: playing),
              child: loading
                  ? Padding(
                      padding: const EdgeInsets.all(22),
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: onAccent),
                    )
                  : Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      size: 36,
                      color: onAccent,
                    ),
            ),
          ),
          plain(Icons.skip_next_rounded, p.skipNext, size: 36),
          plain(
            repeat == RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
            p.cycleRepeatMode,
            on: repeat != RepeatMode.off,
            size: 22,
          ),
        ],
      );
    }

    final compact = variant == _ControlsVariant.compact;
    final playSize = compact ? 58.0 : 76.0;
    // Play keeps its accent fill; the rest go glass with the top bar.
    final defaultGlass = ref.watch(appearanceProvider.select(_glassButtons));
    final glass = solidButtons ? false : (glassOverride ?? defaultGlass);
    return LiquidScope(
      target: LiquidTarget.playerControls,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          Builder(
            builder: (button) => NeuIconButton(
              icon: shuffleIcon,
              size: compact ? 40 : 46,
              isHeld: shuffle,
              glass: glass,
              onPressed: () => cycleShuffle(button),
            ),
          ),
          NeuIconButton(
            icon: Icons.skip_previous_rounded,
            size: compact ? 46 : 58,
            iconScale: 0.52,
            glass: glass,
            onPressed: p.skipPrevious,
          ),
          SizedBox(
            width: playSize + 4,
            height: playSize + 4,
            child: Stack(
              alignment: Alignment.center,
              children: [
                NeuIconButton(
                  icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: playSize,
                  isAccent: true,
                  isHeld: playing,
                  iconScale: 0.5,
                  onPressed: p.togglePlayPause,
                ),
                if (loading)
                  IgnorePointer(
                    child: SizedBox(
                      width: playSize + 4,
                      height: playSize + 4,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: accent,
                        strokeCap: StrokeCap.round,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          NeuIconButton(
            icon: Icons.skip_next_rounded,
            size: compact ? 46 : 58,
            iconScale: 0.52,
            glass: glass,
            onPressed: p.skipNext,
          ),
          NeuIconButton(
            icon: repeat == RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
            size: compact ? 40 : 46,
            isHeld: repeat != RepeatMode.off,
            glass: glass,
            onPressed: p.cycleRepeatMode,
          ),
        ],
      ),
    );
  }
}

class _LyricsPane extends ConsumerStatefulWidget {
  final bool stage;
  const _LyricsPane({super.key, this.stage = false});

  @override
  ConsumerState<_LyricsPane> createState() => _LyricsPaneState();
}

class _LyricsPaneState extends ConsumerState<_LyricsPane> with SingleTickerProviderStateMixin {
  final _keys = <int, GlobalKey>{};
  final _scroll = ScrollController();
  int _last = -1;

  // When the lyrics move on to the next line, the lines do not move as one
  // block: each one follows the scroll a little later than the line above
  // it, so the move ripples down the lyrics like on Apple Music. The
  // scroll offset is sampled every frame of the move, and each line is
  // drawn where the list was a few frames earlier.

  late final Ticker _waveTicker = createTicker(_onWave);

  final _wave = ValueNotifier<int>(0);

  /// Scroll offsets during the wave: (time in microseconds, offset).
  final _samples = <(int, double)>[];
  Duration _waveNow = Duration.zero;

  int _waveFrom = 0;

  static const _waveStep = Duration(milliseconds: 45);
  static const _waveMaxSteps = 8;

  void _startWave(int from) {
    if (!_scroll.hasClients) return;
    _waveFrom = from;
    _samples
      ..clear()
      ..add((0, _scroll.offset));
    _waveNow = Duration.zero;
    if (_waveTicker.isActive) _waveTicker.stop();
    _waveTicker.start();
  }

  void _onWave(Duration elapsed) {
    if (!_scroll.hasClients) return _stopWave();
    _waveNow = elapsed;
    _samples.add((elapsed.inMicroseconds, _scroll.offset));
    _wave.value++;
    if (elapsed > NeuTheme.animSlow + _waveStep * (_waveMaxSteps + 2)) _stopWave();
  }

  void _stopWave() {
    if (_waveTicker.isActive) _waveTicker.stop();
    _samples.clear();
    _wave.value++;
  }

  double _lagOf(int i) {
    if (_samples.isEmpty || !_scroll.hasClients) return 0;
    final steps = (i - _waveFrom + 1).clamp(0, _waveMaxSteps);
    final at = (_waveNow - _waveStep * steps).inMicroseconds;
    var then = _samples.first.$2;
    for (var k = _samples.length - 1; k >= 0; k--) {
      final (t, off) = _samples[k];
      if (t <= at) {
        if (k + 1 < _samples.length) {
          final (t2, off2) = _samples[k + 1];
          final f = t2 == t ? 0.0 : (at - t) / (t2 - t);
          then = off + (off2 - off) * f;
        } else {
          then = off;
        }
        break;
      }
    }
    return _scroll.offset - then;
  }

  /// The user scrolled away: stop following until they come
  /// back to the current line, tap the pill or a line, or reopen lyrics.
  bool _detached = false;

  /// Identity of the shown lyrics, to start following again on a new song.
  Object? _linesRef;

  @override
  void dispose() {
    _waveTicker.dispose();
    _wave.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Keep the current line in view. The first jump (opening lyrics mid-song)
  /// is instant; later line changes glide.
  void _follow(int index, {required double topPad, required double estLine}) {
    if (index == _last || index < 0) return;
    final first = _last < 0;
    _last = index;
    if (_detached) return; // browsing: never yank the list back

    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _scrollTo(index, topPad: topPad, estLine: estLine, animate: !first, tries: 4),
    );
  }

  bool _lineInFocus(int index) {
    final ctx = _keys[index]?.currentContext;
    final box = ctx?.findRenderObject() as RenderBox?;
    final view = _scroll.hasClients ? context.findRenderObject() as RenderBox? : null;
    if (box == null || view == null || !box.attached) return false;
    final y = box.localToGlobal(box.size.center(Offset.zero), ancestor: view).dy;
    final h = view.size.height;
    return y > h * 0.12 && y < h * 0.7;
  }

  /// Opens the lyric card editor on the line sung at [at].
  void _share(Duration at) {
    final track = ref.read(currentTrackProvider);
    final result = ref.read(lyricsProvider).result;
    if (track != null && result != null) openLyricShare(track, result, at: at);
  }

  bool _onScroll(ScrollNotification n) {
    // Only the user's own drags detach; programmatic follow scrolls have no
    // drag details.
    if (n is ScrollStartNotification && n.dragDetails != null && !_detached) {
      // The user's own drag moves every line together.
      _stopWave();
      setState(() => _detached = true);
    } else if (n is ScrollEndNotification && _detached && _lineInFocus(_last)) {
      // They scrolled back to the line being sung: follow again.
      setState(() => _detached = false);
    }
    return false;
  }

  void _resync({required double topPad, required double estLine}) {
    setState(() => _detached = false);
    if (_last >= 0) {
      _scrollTo(_last, topPad: topPad, estLine: estLine, animate: true, tries: 4);
    }
  }

  void _scrollTo(
    int index, {
    required double topPad,
    required double estLine,
    required bool animate,
    required int tries,
  }) {
    if (!mounted) return;
    final ctx = _keys[index]?.currentContext;
    if (ctx != null) {
      if (animate) _startWave(index);
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.35,
        duration: animate ? NeuTheme.animSlow : Duration.zero,
        curve: NeuTheme.animCurve,
      );
      return;
    }
    // The list builds lines lazily, so a line far down (e.g. opening the
    // lyrics mid-song) has no context yet: jump near it by an estimated
    // offset, then snap to it exactly once it has been built.
    if (!_scroll.hasClients || tries <= 0) return;
    final pos = _scroll.position;
    final target = (topPad + index * estLine - pos.viewportDimension * 0.35).clamp(
      0.0,
      pos.maxScrollExtent,
    );
    _scroll.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _scrollTo(index, topPad: topPad, estLine: estLine, animate: false, tries: tries - 1),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = ref.watch(lyricsProvider);
    final settings = ref.watch(settingsProvider);
    final fontSize = settings.lyricsFontSizeValue + (widget.stage ? 10 : 4);
    final look = ref.watch(
      appearanceProvider.select(
        (a) => (align: a.lyricsAlign, dim: a.lyricsDim, glow: a.lyricsGlow, weight: a.lyricsWeight),
      ),
    );
    final textAlign = look.align == LyricsAlign.center ? TextAlign.center : TextAlign.start;
    final accent = NeuTheme.accentColor(context);
    // Background dim: wash the artwork behind the lyrics toward the page
    // color (darker in dark mode, lighter in light mode) for readability.
    Widget dimmed(Widget child) => look.dim <= 0
        ? child
        : DecoratedBox(
            decoration: BoxDecoration(
              color: NeuTheme.background(context).withValues(alpha: look.dim),
              borderRadius: BorderRadius.circular(24),
            ),
            child: child,
          );
    Widget mask(Widget child) => ShaderMask(
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
        stops: [0, 0.12, 0.85, 1],
      ).createShader(r),
      blendMode: BlendMode.dstIn,
      child: child,
    );

    // Where the lyrics come from; tapping it lists the other sources.
    Widget withSource(Widget child) => Stack(
          children: [
            Positioned.fill(child: child),
            Positioned(
              top: widget.stage ? 56 : 8,
              right: 16,
              child: const LyricsSourcePill(),
            ),
            Positioned(
              top: widget.stage ? 56 : 8,
              left: 16,
              child: _ShareLyricsPill(onTap: () => _share(ref.read(playerProvider).position)),
            ),
          ],
        );

    if (lyrics.isLoading) {
      return Center(
        child: CircularProgressIndicator(color: NeuTheme.accentColor(context), strokeWidth: 2),
      );
    }
    final result = lyrics.result;
    if (result == null || !result.hasAnyLyrics) {
      return MessageState(
        icon: Icons.lyrics_outlined,
        title: 'No lyrics for this song',
        actionLabel: 'Look again',
        onAction: ref.read(lyricsProvider.notifier).refresh,
      );
    }

    if (result.hasSyncedLyrics && settings.syncedLyricsEnabled) {
      final lines = result.syncedLines!;
      if (!identical(lines, _linesRef)) {
        // New song: start fresh, following from the top of its lyrics.
        _linesRef = lines;
        _detached = false;
        _last = -1;
      }
      // Rows: the lines, with the breaks where nothing is sung.
      final entries = lyrics.entries;
      final current = lyrics.currentEntryIndex;
      final topPad = widget.stage ? 110.0 : 60.0;
      // Average line: ~1.4 wrapped rows at line height 1.25, plus padding.
      final estLine = fontSize * 1.25 * 1.4 + 22;
      _follow(current, topPad: topPad, estLine: estLine);
      final onSurface = NeuTheme.onSurface(context);
      // On a light page, dark lit text hides its own glow: sung words take
      // a deep accent instead, so the accent halo around them shows.
      final litColor = NeuTheme.isDark(context) ? onSurface : Color.lerp(accent, onSurface, 0.3)!;

      final list = ListView.builder(
        controller: _scroll,
        padding: EdgeInsets.fromLTRB(28, topPad, 28, widget.stage ? 240 : 180),
        physics: const BouncingScrollPhysics(),
        itemCount: entries.length,
        itemBuilder: (context, i) {
          final key = _keys.putIfAbsent(i, () => GlobalKey());
          final entry = entries[i];
          // Before the first row: every row is still to come.
          final distance = current < 0 ? i + 1 : i - current;
          final line = entry.line;
          final Widget row;
          if (line == null) {
            row = LyricGap(
              entry: entry,
              icon: Icons.music_note_rounded,
              active: distance == 0,
              textAlign: textAlign,
              fontSize: fontSize,
              color: litColor,
              dimColor: onSurface,
            );
          } else {
            final bg = line.background;
            Widget sung(LyricLine l, TextStyle style) => SyncedLyricLine(
                  line: l,
                  distance: distance,
                  browsing: _detached,
                  style: style,
                  textAlign: textAlign,
                  litColor: litColor,
                  dimColor: onSurface,
                  glowColor: look.glow ? accent : null,
                  thicken: look.weight,
                );
            row = Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                sung(line, NeuTheme.body(context, size: fontSize, weight: FontWeight.w800, height: 1.25)),
                // Background vocals: smaller, under the line, lit by
                // their own timings.
                if (bg != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: sung(
                      bg,
                      NeuTheme.body(context, size: fontSize * 0.62, weight: FontWeight.w700, height: 1.25),
                    ),
                  ),
              ],
            );
          }
          return GestureDetector(
            key: key,
            behavior: HitTestBehavior.opaque,
            onTap: () {
              ref.read(playerProvider.notifier).seekTo(entry.start);
              if (_detached) _resync(topPad: topPad, estLine: estLine);
            },
            onLongPress: line == null
                ? null
                : () {
                    HapticFeedback.mediumImpact();
                    _share(entry.start);
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              // Every line has the same size and weight, so the text never
              // reflows when the current line moves on.
              child: AnimatedBuilder(
                animation: _wave,
                builder: (context, line) =>
                    Transform.translate(offset: Offset(0, _lagOf(i)), child: line),
                child: row,
              ),
            ),
          );
        },
      );

      return withSource(dimmed(
        Stack(
          children: [
            Positioned.fill(
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: mask(list),
              ),
            ),
            // Shown while browsing: jump back to the line being sung.
            Positioned(
              left: 0,
              right: 0,
              bottom: 14,
              child: Center(
                child: AnimatedScale(
                  scale: _detached ? 1 : 0.6,
                  duration: NeuTheme.animDuration,
                  curve: NeuTheme.springCurve,
                  child: AnimatedOpacity(
                    opacity: _detached ? 1 : 0,
                    duration: NeuTheme.animFast,
                    child: IgnorePointer(
                      ignoring: !_detached,
                      child: NeuButton(
                        onPressed: () => _resync(topPad: topPad, estLine: estLine),
                        borderRadius: 22,
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.my_location_rounded, size: 18, color: accent),
                            const SizedBox(width: 8),
                            Text(
                              'Now playing line',
                              style: NeuTheme.body(
                                context,
                                size: 13.5,
                                weight: FontWeight.w700,
                                color: accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ));
    }

    return withSource(dimmed(
      mask(
        SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 50, 28, 120),
          physics: const BouncingScrollPhysics(),
          child: SizedBox(
            width: double.infinity,
            child: Text(
              result.plainLyrics ?? '',
              textAlign: textAlign,
              style: NeuTheme.body(context, size: fontSize, weight: FontWeight.w600, height: 1.6),
            ),
          ),
        ),
      ),
    ));
  }
}

class _ShareLyricsPill extends StatelessWidget {
  final VoidCallback onTap;
  const _ShareLyricsPill({required this.onTap});

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: NeuTheme.background(context).withAlpha(120),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.ios_share_rounded, size: 14, color: NeuTheme.onSurfaceVariant(context)),
              const SizedBox(width: 6),
              Text('Share',
                  style: NeuTheme.caption(context, size: 12).copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      );
}

class _QueuePane extends ConsumerStatefulWidget {
  const _QueuePane({super.key});

  @override
  ConsumerState<_QueuePane> createState() => _QueuePaneState();
}

class _QueuePaneState extends ConsumerState<_QueuePane> {
  /// A row: 48 cover, 6 padding and 3 margin above and below.
  static const _rowHeight = 66.0;

  /// Opens at the playing song, with the one before it in sight.
  late final _scroll = ScrollController(
    initialScrollOffset: math.max(0, ref.read(playerProvider).queueIndex - 1) * _rowHeight,
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _header(int count, int index) {
    final p = ref.read(playerProvider.notifier);
    Widget action(IconData icon, String label, VoidCallback? onTap) => Pressable(
          onTap: onTap,
          child: AnimatedOpacity(
            duration: NeuTheme.animFast,
            opacity: onTap == null ? 0.4 : 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 17, color: NeuTheme.accentColor(context)),
                  const SizedBox(width: 6),
                  Text(label, style: NeuTheme.body(context, size: 13, weight: FontWeight.w700)),
                ],
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 0, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${index + 1} of $count',
              maxLines: 1,
              style: NeuTheme.caption(context, size: 13),
            ),
          ),
          action(Icons.radio_rounded, 'Radio', () async {
            final ok = await p.startRadioFromCurrent();
            if (mounted) {
              showAnchoredToast(context, ok ? 'Radio up next' : "Couldn't start a radio",
                  icon: Icons.radio_rounded);
            }
          }),
          action(Icons.clear_all_rounded, 'Clear', index + 1 >= count ? null : p.clearUpcoming),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final queue = ref.watch(playerProvider.select((s) => s.queue));
    final index = ref.watch(playerProvider.select((s) => s.queueIndex));
    final suggested = ref.watch(playerProvider.select((s) => s.suggested));
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    final p = ref.read(playerProvider.notifier);

    if (queue.isEmpty) {
      return const MessageState(icon: Icons.queue_music_rounded, title: 'Queue is empty');
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(children: [
        _header(queue.length, index),
        Expanded(child: ReorderableListView.builder(
        scrollController: _scroll,
        padding: const EdgeInsets.only(top: 6, bottom: 20),
        buildDefaultDragHandles: false,
        itemCount: queue.length,
        onReorder: p.moveQueueItem,
        proxyDecorator: (child, i, a) => Material(
          color: Colors.transparent,
          child: ScaleTransition(scale: Tween(begin: 1.0, end: 1.03).animate(a), child: child),
        ),
        itemBuilder: (context, i) {
          final t = queue[i];
          final current = i == index;
          final row = Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
            decoration: BoxDecoration(
              color: current
                  ? NeuTheme.accentColor(context).withAlpha(36)
                  : NeuTheme.background(context).withAlpha(70),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 48,
                  height: 48,
                  child: Stack(
                    children: [
                      Artwork.square(t.thumbnailUrl, size: 48, radius: 10),
                      if (current)
                        Positioned.fill(
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.black.withAlpha(110),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Center(
                              child: EqualizerBars(playing: playing, size: 16, color: Colors.white),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => p.skipToQueueItem(i),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.body(
                            context,
                            size: 14.5,
                            weight: FontWeight.w600,
                            color: current ? NeuTheme.accentColor(context) : null,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            // Mixed in by smart shuffle.
                            if (suggested.contains(t.id)) ...[
                              Icon(
                                Icons.shuffle_on_rounded,
                                size: 13,
                                color: NeuTheme.accentColor(context),
                              ),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: Text(
                                suggested.contains(t.id)
                                    ? 'Suggested · ${t.artistName}'
                                    : t.artistName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NeuTheme.caption(context, size: 12.5),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (t.duration case final d?)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}',
                      style: NeuTheme.caption(context, size: 12),
                    ),
                  ),
                ReorderableDragStartListener(
                  index: i,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      color: NeuTheme.onSurfaceVariant(context),
                    ),
                  ),
                ),
              ],
            ),
          );
          if (current) return KeyedSubtree(key: ValueKey('q$i${t.id}'), child: row);
          return Dismissible(
            key: ValueKey('q$i${t.id}'),
            direction: DismissDirection.endToStart,
            onDismissed: (_) => p.removeFromQueue(i),
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 24),
              child: Icon(Icons.delete_outline_rounded, color: NeuTheme.error),
            ),
            child: row,
          );
        },
      )),
      ]),
    );
  }
}
