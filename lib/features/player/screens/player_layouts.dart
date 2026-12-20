part of 'player_screen.dart';

// Full-player layouts (Settings, Appearance, Player style). They share
// the parts in player_screen.dart; the screen draws the backdrop and fades
// the layout in while the player opens.

double _topInset(BuildContext context) => MediaQuery.paddingOf(context).top;
double _bottomInset(BuildContext context) => MediaQuery.paddingOf(context).bottom;

class _ClassicLayout extends StatelessWidget {
  final _PlayerKit kit;
  const _ClassicLayout(this.kit);

  @override
  Widget build(BuildContext context) {
    final showVol = kit.appearance.showVolumeBar;
    final showInline = kit.appearance.showInlineLyrics && kit.pane == _Pane.artwork;
    return Padding(
      padding: EdgeInsets.only(top: _topInset(context), bottom: _bottomInset(context)),
      child: Column(
        children: [
          _TopBar(kit),
          Expanded(
            child: _PaneSwitcher(
              kit,
              art: _ArtworkPane(
                track: kit.track,
                motion: kit.appearance.artworkMotion,
                swipe: kit.appearance.swipeToSkip,
              ),
            ),
          ),
          _TitleRow(kit),
          _ErrorBanner(kit),
          if (showInline)
            _InlineLyricsStrip(
              onTap: () => kit.toggle(_Pane.lyrics),
              topGap: 10,
            ),
          SizedBox(height: showVol ? 12 : 16),
          // Repaints on every position update; keep that local.
          RepaintBoundary(
            child: _SeekBar(
              onOpenAudioSettings: () => kit.goTo('${AppRouter.settings}/audio'),
            ),
          ),
          SizedBox(height: showVol ? 10 : 14),
          const _Controls(),
          if (showVol) ...[
            const SizedBox(height: 12),
            const PlayerVolumeBar(),
            const SizedBox(height: 12),
          ] else
            const SizedBox(height: 18),
          _ActionsBar(kit),
        ],
      ),
    );
  }
}

/// Edge-to-edge artwork across the top, fading into the controls.
class _ImmersiveLayout extends ConsumerWidget {
  final _PlayerKit kit;
  const _ImmersiveLayout(this.kit);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    final size = MediaQuery.sizeOf(context);
    final bg = NeuTheme.background(context);
    final showVol = kit.appearance.showVolumeBar;
    // Reaches down to the title; short screens keep room for controls and volume.
    final artH = math.min(
      size.height * (showVol ? 0.58 : 0.66),
      math.max(200.0, size.height - (showVol ? 344 : 280)),
    );
    final track = kit.track;
    final showingArt = kit.pane == _Pane.artwork;

    // The artwork's own alpha fades out toward the bottom, so it melts into
    // whatever backdrop the player draws below it (blurred artwork, accent
    // gradient or solid) instead of ending in a band of solid color that
    // clashes with a blurred or tinted backdrop.
    final art = Breathing(
      active: playing && kit.appearance.artworkMotion,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0xC0FFFFFF),
            Color(0x55FFFFFF),
            Color(0x14FFFFFF),
            Color(0x00FFFFFF),
            Color(0x00FFFFFF),
          ],
          // Fully clear a little before the edge, so no last row of pixels
          // survives at the bottom while the artwork breathes.
          stops: [0, 0.62, 0.76, 0.87, 0.93, 0.97, 1],
        ).createShader(rect),
        child: AnimatedSwitcher(
          duration: NeuTheme.animSlow,
          // Full-bleed: the portrait motion video when there is one.
          child: AnimatedCover(
            key: ValueKey(track.id),
            track: track,
            tall: true,
            fadeTo: bg,
            child: Artwork(
              url: track.largeThumbnail ?? track.thumbnailUrl,
              width: size.width,
              height: artH,
              radius: 0,
            ),
          ),
        ),
      ),
    );

    return Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: artH,
          child: _SwipeToSkip(
            enabled: kit.appearance.swipeToSkip && showingArt,
            child: AnimatedOpacity(
              duration: NeuTheme.animDuration,
              opacity: showingArt ? 1 : 0.18,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Clipped to the artwork area: the breathing scale only
                  // spills past the screen edges or into the faded-out
                  // bottom, and an unclipped edge there showed as a line.
                  ClipRect(child: art),
                  // Keeps the status bar and top bar legible over bright art.
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [bg.withAlpha(150), bg.withAlpha(0)],
                          stops: const [0, 0.24],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: _topInset(context), bottom: _bottomInset(context)),
          child: Column(
            children: [
              _TopBar(kit),
              Expanded(
                child: showingArt
                    ? const SizedBox.expand()
                    : _PaneSwitcher(kit, art: const SizedBox.expand()),
              ),
              _TitleRow(kit, titleSize: 25, titleLines: 2),
              _ErrorBanner(kit),
              if (kit.appearance.showInlineLyrics && showingArt)
                _InlineLyricsStrip(
                  onTap: () => kit.toggle(_Pane.lyrics),
                  topGap: 10,
                ),
              SizedBox(height: showVol ? 10 : 14),
              RepaintBoundary(
                child: _SeekBar(
                  onOpenAudioSettings: () => kit.goTo('${AppRouter.settings}/audio'),
                ),
              ),
              SizedBox(height: showVol ? 8 : 10),
              const _Controls(),
              if (showVol) ...[
                const SizedBox(height: 12),
                const PlayerVolumeBar(),
                const SizedBox(height: 12),
              ] else
                const SizedBox(height: 16),
              _ActionsBar(kit),
            ],
          ),
        ),
      ],
    );
  }
}

/// Tap to play/pause, swipe sideways to skip.
class _SwipeToSkip extends ConsumerStatefulWidget {
  final Widget child;
  final bool enabled;
  const _SwipeToSkip({required this.child, this.enabled = true});

  @override
  ConsumerState<_SwipeToSkip> createState() => _SwipeToSkipState();
}

class _SwipeToSkipState extends ConsumerState<_SwipeToSkip> {
  double _dx = 0;

  @override
  Widget build(BuildContext context) {
    final p = ref.read(playerProvider.notifier);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.enabled ? p.togglePlayPause : null,
      onHorizontalDragUpdate: widget.enabled
          ? (d) => setState(() => _dx = (_dx + d.delta.dx).clamp(-120.0, 120.0))
          : null,
      onHorizontalDragEnd: widget.enabled
          ? (d) {
              final v = d.primaryVelocity ?? 0;
              if (_dx < -70 || v < -700) {
                HapticFeedback.lightImpact();
                p.skipNext();
              } else if (_dx > 70 || v > 700) {
                HapticFeedback.lightImpact();
                p.skipPrevious();
              }
              setState(() => _dx = 0);
            }
          : null,
      child: AnimatedContainer(
        duration: _dx == 0 ? NeuTheme.animDuration : Duration.zero,
        curve: NeuTheme.springCurve,
        transform: Matrix4.translationValues(_dx * 0.5, 0, 0),
        // Always the same widget tree: swapping _DoubleTapLike in and out when a
        // pane opened rebuilt the artwork below, which restarted (and sometimes
        // froze) the motion artwork video.
        child: _DoubleTapLike(active: widget.enabled, child: widget.child),
      ),
    );
  }
}

class _VinylLayout extends StatelessWidget {
  final _PlayerKit kit;
  const _VinylLayout(this.kit);

  @override
  Widget build(BuildContext context) {
    final showVol = kit.appearance.showVolumeBar;
    return Padding(
      padding: EdgeInsets.only(top: _topInset(context), bottom: _bottomInset(context)),
      child: Column(
        children: [
          _TopBar(kit),
          Expanded(
            child: _PaneSwitcher(
              kit,
              art: _ArtworkPane(
                track: kit.track,
                motion: false,
                swipe: kit.appearance.swipeToSkip,
                pauseScale: false,
                maxSize: 400,
                artBuilder: (context, size, playing) =>
                    _Turntable(track: kit.track, size: size, playing: playing),
              ),
            ),
          ),
          _TitleRow(kit),
          _ErrorBanner(kit),
          if (kit.appearance.showInlineLyrics && kit.pane == _Pane.artwork)
            _InlineLyricsStrip(
              onTap: () => kit.toggle(_Pane.lyrics),
              topGap: 10,
            ),
          SizedBox(height: showVol ? 12 : 16),
          RepaintBoundary(
            child: _SeekBar(
              onOpenAudioSettings: () => kit.goTo('${AppRouter.settings}/audio'),
            ),
          ),
          SizedBox(height: showVol ? 10 : 14),
          const _Controls(),
          if (showVol) ...[
            const SizedBox(height: 12),
            const PlayerVolumeBar(),
            const SizedBox(height: 12),
          ] else
            const SizedBox(height: 18),
          _ActionsBar(kit),
        ],
      ),
    );
  }
}

/// A neumorphic deck with the artwork as the label of a spinning record and
/// a tonearm that swings onto the record while playing.
class _Turntable extends StatefulWidget {
  final FlipTrack track;
  final double size;
  final bool playing;
  const _Turntable({required this.track, required this.size, required this.playing});

  @override
  State<_Turntable> createState() => _TurntableState();
}

class _TurntableState extends State<_Turntable> with SingleTickerProviderStateMixin {
  // 33⅓ rpm is 1.8 s per turn; a little slower reads calmer on screen.
  late final AnimationController _spin =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void initState() {
    super.initState();
    if (widget.playing) _spin.repeat();
  }

  @override
  void didUpdateWidget(covariant _Turntable old) {
    super.didUpdateWidget(old);
    if (widget.playing && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!widget.playing && _spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final record = s * 0.84;
    final label = record * 0.4;
    final accent = NeuTheme.accentColor(context);

    final disc = SizedBox(
      width: record,
      height: record,
      child: Stack(
        alignment: Alignment.center,
        children: [
          const Positioned.fill(child: CustomPaint(painter: _GroovesPainter())),
          ClipOval(
            child: AnimatedSwitcher(
              duration: NeuTheme.animDuration,
              child: Artwork(
                key: ValueKey(widget.track.id),
                url: widget.track.thumbnailUrl,
                width: label,
                height: label,
                radius: 0,
              ),
            ),
          ),
          Container(
            width: label * 0.1,
            height: label * 0.1,
            decoration: BoxDecoration(
              color: NeuTheme.background(context),
              shape: BoxShape.circle,
            ),
          ),
        ],
      ),
    );

    return NeuContainer(
      width: s,
      height: s,
      borderRadius: 34,
      distance: 14,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // The record spins as a cached layer; only its transform changes.
          RepaintBoundary(
            child: RotationTransition(
              turns: _spin,
              child: RepaintBoundary(child: disc),
            ),
          ),
          // Fixed light reflection on the vinyl.
          IgnorePointer(
            child: Container(
              width: record,
              height: record,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: SweepGradient(
                  colors: [
                    Colors.white.withAlpha(0),
                    Colors.white.withAlpha(28),
                    Colors.white.withAlpha(0),
                    Colors.white.withAlpha(0),
                    Colors.white.withAlpha(22),
                    Colors.white.withAlpha(0),
                  ],
                  stops: const [0, 0.12, 0.25, 0.5, 0.62, 0.75],
                ),
              ),
            ),
          ),
          // Tonearm, pivoting at the top-right corner of the deck.
          Positioned(
            top: s * 0.04,
            right: s * 0.04,
            width: s * 0.3,
            height: s * 0.62,
            child: AnimatedRotation(
              turns: widget.playing ? 0.055 : 0,
              alignment: const Alignment(0.55, -0.82),
              duration: const Duration(milliseconds: 650),
              curve: NeuTheme.springCurve,
              child: CustomPaint(painter: _TonearmPainter(accent: accent)),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroovesPainter extends CustomPainter {
  const _GroovesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF15161A));
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = Colors.white.withAlpha(16);
    for (var rr = r * 0.42; rr < r * 0.97; rr += r * 0.028) {
      canvas.drawCircle(c, rr, groove);
    }
    canvas.drawCircle(
      c,
      r - 1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withAlpha(20),
    );
  }

  @override
  bool shouldRepaint(_GroovesPainter old) => false;
}

class _TonearmPainter extends CustomPainter {
  final Color accent;
  const _TonearmPainter({required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final pivot = Offset(w * 0.775, h * 0.09);
    final elbow = Offset(w * 0.68, h * 0.72);
    final head = Offset(w * 0.42, h * 0.9);

    final shadow = Paint()
      ..color = Colors.black.withAlpha(60)
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    final arm = Paint()
      ..shader = LinearGradient(
        colors: [const Color(0xFFE9ECF1), const Color(0xFF9AA1AD)],
      ).createShader(Offset.zero & size)
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final path = Path()
      ..moveTo(pivot.dx, pivot.dy)
      ..lineTo(elbow.dx, elbow.dy)
      ..lineTo(head.dx, head.dy);
    canvas.drawPath(path.shift(const Offset(3, 5)), shadow);
    canvas.drawPath(path, arm);

    // Headshell.
    final shell = RRect.fromRectAndRadius(
      Rect.fromCenter(center: head, width: w * 0.2, height: h * 0.07),
      const Radius.circular(4),
    );
    canvas.save();
    canvas.translate(head.dx, head.dy);
    canvas.rotate(-0.5);
    canvas.translate(-head.dx, -head.dy);
    canvas.drawRRect(shell.shift(const Offset(2, 4)),
        Paint()..color = Colors.black.withAlpha(50)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    canvas.drawRRect(shell, Paint()..color = const Color(0xFF3A3D45));
    canvas.restore();

    // Pivot base with an accent cap.
    canvas.drawCircle(pivot.translate(2, 4), w * 0.14,
        Paint()..color = Colors.black.withAlpha(45)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
    canvas.drawCircle(pivot, w * 0.14, Paint()..color = const Color(0xFFD9DDE4));
    canvas.drawCircle(pivot, w * 0.06, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(_TonearmPainter old) => old.accent != accent;
}

/// Big type over the song's motion artwork: the animated cover fills the
/// screen behind everything (the blurred cover when there is no video) and
/// the still cover sits in front. Opening lyrics or the queue shrinks the
/// cover and title into a compact row at the bottom, with the pane above.
class _MinimalLayout extends ConsumerWidget {
  final _PlayerKit kit;
  const _MinimalLayout(this.kit);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = kit.track;
    final fg = NeuTheme.onSurface(context);
    final showingArt = kit.pane == _Pane.artwork;

    return TweenAnimationBuilder<double>(
      // 0 = the big hero, 1 = the compact row under lyrics or the queue.
      tween: Tween(end: showingArt ? 0 : 1),
      duration: NeuTheme.animSlow,
      curve: NeuTheme.animCurve,
      builder: (context, t, _) => Stack(
        fit: StackFit.expand,
        children: [
          _MinimalBackdrop(track: track, dim: t),
          Padding(
            padding: EdgeInsets.only(top: _topInset(context), bottom: _bottomInset(context)),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: kit.onCollapse,
                        icon: Icon(Icons.keyboard_arrow_down_rounded, size: 30, color: fg),
                      ),
                      const Expanded(child: Center(child: SleepBadge(fallback: SizedBox.shrink()))),
                      LikeButton(track: track, size: 26),
                      IconButton(
                        onPressed: () =>
                            showTrackOptions(track, onClosePlayer: kit.onClose, onNavigate: kit.goTo),
                        icon: Icon(Icons.more_horiz_rounded, color: fg),
                      ),
                    ],
                  ),
                ),
                // The pane rises in above the hero as the hero shrinks.
                Expanded(
                  child: AnimatedSwitcher(
                    duration: NeuTheme.animSlow,
                    switchInCurve: NeuTheme.animCurve,
                    switchOutCurve: NeuTheme.animCurve,
                    transitionBuilder: (c, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(
                        position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(a),
                        child: c,
                      ),
                    ),
                    child: switch (kit.pane) {
                      _Pane.artwork => const SizedBox.expand(key: ValueKey('none')),
                      _Pane.lyrics => const _LyricsPane(key: ValueKey('lyrics')),
                      _Pane.queue => const _QueuePane(key: ValueKey('queue')),
                    },
                  ),
                ),
                _MinimalHero(kit: kit, t: t),
                _ErrorBanner(kit),
                if (kit.appearance.showInlineLyrics && showingArt)
                  _InlineLyricsStrip(
                    onTap: () => kit.toggle(_Pane.lyrics),
                    bottomGap: 8,
                  ),
                RepaintBoundary(
                  child: _SeekBar(
                    onOpenAudioSettings: () => kit.goTo('${AppRouter.settings}/audio'),
                  ),
                ),
                const SizedBox(height: 8),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20),
                  child: _Controls(variant: _ControlsVariant.flat),
                ),
                if (kit.appearance.showVolumeBar) ...[
                  const SizedBox(height: 10),
                  const PlayerVolumeBar(horizontalPadding: 28, compact: true),
                  const SizedBox(height: 10),
                ] else
                  const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 0, 28, 12),
                  child: _ActionsBar(kit, framed: false),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The minimal player's background: the motion artwork filling the screen
/// (portrait video), over the blurred cover, under a scrim that keeps the
/// text readable. [dim] (0..1) deepens the scrim while a pane is open.
class _MinimalBackdrop extends StatelessWidget {
  final FlipTrack track;
  final double dim;
  const _MinimalBackdrop({required this.track, required this.dim});

  @override
  Widget build(BuildContext context) {
    final bg = NeuTheme.background(context);
    final dark = NeuTheme.isDark(context);
    final url = track.largeThumbnail ?? track.thumbnailUrl;
    final d = dim.clamp(0.0, 1.0);
    int a(double v) => (v * 255).round().clamp(0, 255);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: bg),
        AnimatedSwitcher(
          duration: NeuTheme.animSlow,
          child: KeyedSubtree(
            key: ValueKey(track.id),
            child: AnimatedCover(
              track: track,
              tall: true,
              child: SizedBox.expand(
                child: url == null ? const SizedBox.shrink() : BlurredArtwork(url: url),
              ),
            ),
          ),
        ),
        // Light at the top (status bar and top buttons), clear through the
        // middle so the motion shows, dense at the bottom under the type
        // and controls. A pane deepens all of it.
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  bg.withAlpha(a((dark ? 0.45 : 0.5) + 0.3 * d)),
                  bg.withAlpha(a((dark ? 0.12 : 0.18) + 0.55 * d)),
                  bg.withAlpha(a((dark ? 0.55 : 0.62) + 0.3 * d)),
                  bg.withAlpha(a(dark ? 0.94 : 0.92)),
                ],
                stops: const [0, 0.3, 0.6, 1],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The minimal player's cover and titles. [t] morphs it from the big
/// stacked hero (0: large cover, big title under it) into a compact row
/// (1: small cover with the titles beside it), every size and offset
/// interpolated so nothing jumps.
class _MinimalHero extends StatelessWidget {
  final _PlayerKit kit;
  final double t;
  const _MinimalHero({required this.kit, required this.t});

  static const _big = 136.0;
  static const _small = 60.0;

  @override
  Widget build(BuildContext context) {
    final track = kit.track;
    final k = t.clamp(0.0, 1.0);
    final cover = lerpDouble(_big, _small, k)!;
    final radius = lerpDouble(18, 12, k)!;
    final showingArt = kit.pane == _Pane.artwork;

    final art = Container(
      width: cover,
      height: cover,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(NeuTheme.isDark(context) ? 110 : 45),
            blurRadius: lerpDouble(24, 12, k)!,
            offset: Offset(0, lerpDouble(12, 5, k)!),
          ),
        ],
      ),
      child: AnimatedSwitcher(
        duration: NeuTheme.animDuration,
        // The still cover: the motion version plays behind everything.
        child: Artwork.square(
          track.largeThumbnail ?? track.thumbnailUrl,
          key: ValueKey(track.id),
          size: cover,
          radius: radius,
        ),
      ),
    );

    final titles = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSwitcher(
          duration: NeuTheme.animDuration,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.bottomLeft,
            children: [...previous, ?current],
          ),
          child: Text(
            track.title,
            key: ValueKey(track.id),
            maxLines: k > 0.5 ? 2 : 3,
            overflow: TextOverflow.ellipsis,
            style: NeuTheme.display(context, size: lerpDouble(38, 19, k)!, letterSpacing: 0.2)
                .copyWith(height: 1.05),
          ),
        ),
        SizedBox(height: lerpDouble(12, 5, k)),
        GestureDetector(
          onTap: track.artistId == null ? null : () => kit.goTo('/artist/${track.artistId}'),
          child: Text(
            track.artistName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NeuTheme.body(context,
                size: lerpDouble(18, 14, k)!,
                weight: FontWeight.w600,
                color: NeuTheme.accentColor(context)),
          ),
        ),
        if (track.albumName != null)
          // Folds away in the compact row.
          ClipRect(
            child: Align(
              alignment: Alignment.topLeft,
              heightFactor: 1 - k,
              child: Opacity(
                opacity: (1 - k * 2).clamp(0.0, 1.0),
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(track.albumName!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.caption(context, size: 14)),
                ),
              ),
            ),
          ),
      ],
    );

    final hero = Stack(
      children: [
        // The titles slide from under the cover to beside it; their box is
        // at least as tall as the small cover so the row stays centered.
        Padding(
          padding: EdgeInsets.only(left: (cover + 16) * k, top: (cover + 30) * (1 - k)),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: cover * k),
            child: Align(alignment: Alignment.centerLeft, child: titles),
          ),
        ),
        Positioned(
          left: 0,
          top: 0,
          child: _SwipeToSkip(enabled: kit.appearance.swipeToSkip && showingArt, child: art),
        ),
      ],
    );

    return GestureDetector(
      // In the compact row, a tap goes back to the big cover.
      onTap: showingArt ? null : () => kit.toggle(kit.pane),
      behavior: HitTestBehavior.translucent,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          28,
          lerpDouble(0, 8, k)!,
          28,
          lerpDouble(kit.appearance.showVolumeBar ? 18 : 28, 14, k)!,
        ),
        child: SizedBox(width: double.infinity, child: hero),
      ),
    );
  }
}

/// Synced lyrics as the main view, compact controls at the bottom. The
/// first action button swaps lyrics for the artwork.
class _LyricsStageLayout extends StatelessWidget {
  final _PlayerKit kit;
  const _LyricsStageLayout(this.kit);

  @override
  Widget build(BuildContext context) {
    final track = kit.track;
    // On this stage "lyrics" is the resting view; the lyrics toggle shows
    // the artwork instead.
    final view = switch (kit.pane) {
      _Pane.artwork => _Pane.lyrics,
      _Pane.lyrics => _Pane.artwork,
      _Pane.queue => _Pane.queue,
    };

    final main = _ArtAndPanes(
      art: _ArtworkPane(
        track: track,
        motion: kit.appearance.artworkMotion,
        swipe: kit.appearance.swipeToSkip,
      ),
      showArt: view == _Pane.artwork,
      pane: switch (view) {
        _Pane.lyrics => const _LyricsPane(key: ValueKey('stage-lyrics'), stage: true),
        _Pane.queue => const _QueuePane(key: ValueKey('stage-queue')),
        _Pane.artwork => const SizedBox.expand(key: ValueKey('stage-art')),
      },
    );

    return Padding(
      padding: EdgeInsets.only(top: _topInset(context), bottom: _bottomInset(context)),
      child: Column(
        children: [
          _TopBar(
            kit,
            subtitle: switch (view) {
              _Pane.lyrics => track.title,
              _Pane.queue => 'Up next',
              _Pane.artwork => track.albumName ?? track.artistName,
            },
          ),
          Expanded(child: main),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Glass(
              sigma: 0,
              radius: 28,
              opacity: 0.55,
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      AnimatedSwitcher(
                        duration: NeuTheme.animDuration,
                        child: Artwork.square(track.thumbnailUrl,
                            key: ValueKey(track.id), size: 50, radius: 12),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NeuTheme.body(context, size: 16, weight: FontWeight.w800)),
                            const SizedBox(height: 2),
                            GestureDetector(
                              onTap: track.artistId == null
                                  ? null
                                  : () => kit.goTo('/artist/${track.artistId}'),
                              child: Text(track.artistName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NeuTheme.body(context,
                                      size: 13.5,
                                      weight: FontWeight.w500,
                                      color: NeuTheme.accentColor(context))),
                            ),
                          ],
                        ),
                      ),
                      LikeButton(track: track, size: 26),
                    ],
                  ),
                  const SizedBox(height: 6),
                  RepaintBoundary(
                    child: _SeekBar(
                      horizontalPadding: 6,
                      onOpenAudioSettings: () => kit.goTo('${AppRouter.settings}/audio'),
                    ),
                  ),
                  const _Controls(variant: _ControlsVariant.compact),
                  if (kit.appearance.showVolumeBar) ...[
                    const SizedBox(height: 8),
                    const PlayerVolumeBar(horizontalPadding: 6, compact: true),
                  ],
                ],
              ),
            ),
          ),
          _ErrorBanner(kit),
          _ActionsBar(kit, primary: _Pane.artwork),
        ],
      ),
    );
  }
}

/// Renders the user-built layout from [AppearanceSettings.customPlayer].
class _CustomLayout extends ConsumerWidget {
  final _PlayerKit kit;
  final bool preview;
  const _CustomLayout(this.kit, {this.preview = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = kit.appearance.customPlayer;
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    final visible = cfg.visibleBlocks;
    final artEnabled = cfg.isEnabled(CustomPlayerBlock.artwork);
    final fullBleed = artEnabled && cfg.artworkStyle == CustomArtworkStyle.fullBleed;
    final minimalArt = artEnabled && cfg.artworkStyle == CustomArtworkStyle.minimal;
    final hasExpandedArt = artEnabled &&
        (cfg.artworkStyle == CustomArtworkStyle.rounded ||
            cfg.artworkStyle == CustomArtworkStyle.vinyl ||
            cfg.artworkStyle == CustomArtworkStyle.fullBleed);
    final hasExpandedLyrics = !hasExpandedArt &&
        !minimalArt &&
        cfg.isEnabled(CustomPlayerBlock.inlineLyrics);
    final showingArt = kit.pane == _Pane.artwork;
    final gap = cfg.gap;

    Widget buildContent(double minimalT) {
      Widget buildBlock(CustomPlayerBlock block) {
        switch (block) {
          case CustomPlayerBlock.topBar:
            return _TopBar(kit);
          case CustomPlayerBlock.artwork:
            if (cfg.artworkStyle == CustomArtworkStyle.hidden) {
              return const SizedBox.shrink();
            }
            if (cfg.artworkStyle == CustomArtworkStyle.fullBleed) {
              return Expanded(
                child: showingArt
                    ? const SizedBox.expand()
                    : _PaneSwitcher(kit, art: const SizedBox.expand()),
              );
            }
            if (cfg.artworkStyle == CustomArtworkStyle.minimal) {
              return _MinimalHero(kit: kit, t: minimalT);
            }
            final artPane = cfg.artworkStyle == CustomArtworkStyle.vinyl
                ? _ArtworkPane(
                    track: kit.track,
                    motion: false,
                    swipe: kit.appearance.swipeToSkip,
                    pauseScale: false,
                    maxSize: 400,
                    sizeFactor: cfg.artworkSize,
                    artBuilder: (context, size, isPlaying) =>
                        _Turntable(track: kit.track, size: size, playing: isPlaying),
                  )
                : _ArtworkPane(
                    track: kit.track,
                    motion: kit.appearance.artworkMotion,
                    swipe: kit.appearance.swipeToSkip,
                    sizeFactor: cfg.artworkSize,
                    cornerRadius: cfg.cornerRadius,
                  );
            return Expanded(child: _PaneSwitcher(kit, art: artPane));
          case CustomPlayerBlock.titleInfo:
            // Minimal artwork already renders the track's title and artist.
            if (minimalArt) return _ErrorBanner(kit);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _TitleRow(
                  kit,
                  titleSize: cfg.density == CustomDensity.airy ? 24 : 21,
                  titleLines: cfg.density == CustomDensity.compact ? 1 : 2,
                  centered: cfg.alignment == CustomAlignment.center,
                  showLike: cfg.showLikeInTitle,
                ),
                _ErrorBanner(kit),
              ],
            );
          case CustomPlayerBlock.inlineLyrics:
            if (!showingArt && !hasExpandedLyrics) return const SizedBox.shrink();
            final strip = _InlineLyricsStrip(
              expanded: hasExpandedLyrics,
              preview: preview,
              onTap: () => kit.toggle(_Pane.lyrics),
            );
            if (hasExpandedLyrics) {
              return Expanded(child: _PaneSwitcher(kit, art: strip));
            }
            return strip;
          case CustomPlayerBlock.seekBar:
            final seekOverride = switch (cfg.seekStyle) {
              CustomSeekStyle.followApp => null,
              CustomSeekStyle.neumorphic => SeekBarStyle.neumorphic,
              CustomSeekStyle.line => SeekBarStyle.line,
              CustomSeekStyle.squiggle => SeekBarStyle.squiggle,
            };
            return RepaintBoundary(
              child: _SeekBar(
                styleOverride: seekOverride,
                showQualityPill: cfg.showQualityPill,
                onOpenAudioSettings: () => kit.goTo('${AppRouter.settings}/audio'),
              ),
            );
          case CustomPlayerBlock.controls:
            final variant = switch (cfg.controlsStyle) {
              CustomControlsStyle.minimal => _ControlsVariant.flat,
              _ => cfg.density == CustomDensity.compact
                  ? _ControlsVariant.compact
                  : _ControlsVariant.full,
            };
            final glassOverride = switch (cfg.controlsStyle) {
              CustomControlsStyle.glass => true,
              CustomControlsStyle.neumorphic => false,
              CustomControlsStyle.solid => false,
              CustomControlsStyle.minimal => null,
            };
            final ctrl = _Controls(
              variant: variant,
              glassOverride: glassOverride,
              solidButtons: cfg.controlsStyle == CustomControlsStyle.solid,
            );
            return variant == _ControlsVariant.flat
                ? Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: ctrl)
                : ctrl;
          case CustomPlayerBlock.volumeBar:
            return PlayerVolumeBar(
              styleOverride: cfg.volumeStyle,
              compact: cfg.density == CustomDensity.compact,
              previewValue: preview ? 0.68 : null,
            );
          case CustomPlayerBlock.actionsBar:
            return switch (cfg.actionsStyle) {
              CustomActionsStyle.pill => _ActionsBar(kit),
              CustomActionsStyle.flat => Padding(
                  padding: const EdgeInsets.fromLTRB(28, 0, 28, 12),
                  child: _ActionsBar(kit, framed: false),
                ),
              CustomActionsStyle.minimal => Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: _ActionsBar(kit, framed: false, compact: true),
                ),
            };
        }
      }

      final children = <Widget>[];
      if (!cfg.isEnabled(CustomPlayerBlock.topBar)) {
        children.add(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: kit.onCollapse,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: NeuTheme.onSurfaceVariant(context).withAlpha(90),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      var insertedFlexiblePane = false;
      for (var i = 0; i < visible.length; i++) {
        final b = visible[i];
        if (!hasExpandedArt && !hasExpandedLyrics && !insertedFlexiblePane && i > 0) {
          children.add(
            Expanded(
              child: AnimatedSwitcher(
                duration: NeuTheme.animSlow,
                switchInCurve: NeuTheme.animCurve,
                switchOutCurve: NeuTheme.animCurve,
                child: switch (kit.pane) {
                  _Pane.artwork => const SizedBox.expand(key: ValueKey('none')),
                  _Pane.lyrics => const _LyricsPane(key: ValueKey('lyrics')),
                  _Pane.queue => const _QueuePane(key: ValueKey('queue')),
                },
              ),
            ),
          );
          insertedFlexiblePane = true;
        }
        final widgetBlock = buildBlock(b);
        if (widgetBlock is! SizedBox) {
          if (children.isNotEmpty &&
              b != CustomPlayerBlock.topBar &&
              widgetBlock is! Expanded) {
            children.add(SizedBox(height: gap));
          }
          children.add(widgetBlock);
        }
      }
      if (!hasExpandedArt && !hasExpandedLyrics && !insertedFlexiblePane) {
        children.add(
          Expanded(
            child: showingArt
                ? const SizedBox.expand()
                : _PaneSwitcher(kit, art: const SizedBox.expand()),
          ),
        );
      }
      if (!cfg.isEnabled(CustomPlayerBlock.actionsBar)) {
        children.add(const SizedBox(height: 14));
      }

      return Padding(
        padding: EdgeInsets.only(top: _topInset(context), bottom: _bottomInset(context)),
        child: Column(children: children),
      );
    }

    if (minimalArt) {
      return TweenAnimationBuilder<double>(
        tween: Tween(end: showingArt ? 0 : 1),
        duration: NeuTheme.animSlow,
        curve: NeuTheme.animCurve,
        builder: (context, t, _) => Stack(
          fit: StackFit.expand,
          children: [
            _MinimalBackdrop(track: kit.track, dim: t),
            buildContent(t),
          ],
        ),
      );
    }

    final column = buildContent(0);
    if (!fullBleed) return column;

    final size = MediaQuery.sizeOf(context);
    final bg = NeuTheme.background(context);
    final artH = math.min(
      size.height * (0.42 + 0.22 * cfg.artworkSize),
      math.max(200.0, size.height - 320),
    );
    final bleedArt = Breathing(
      active: playing && kit.appearance.artworkMotion,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0xC0FFFFFF),
            Color(0x55FFFFFF),
            Color(0x14FFFFFF),
            Color(0x00FFFFFF),
          ],
          stops: [0, 0.58, 0.74, 0.86, 0.94, 1],
        ).createShader(rect),
        child: AnimatedSwitcher(
          duration: NeuTheme.animSlow,
          child: AnimatedCover(
            key: ValueKey(kit.track.id),
            track: kit.track,
            tall: true,
            fadeTo: bg,
            child: Artwork(
              url: kit.track.largeThumbnail ?? kit.track.thumbnailUrl,
              width: size.width,
              height: artH,
              radius: 0,
            ),
          ),
        ),
      ),
    );

    return Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: artH,
          child: _SwipeToSkip(
            enabled: kit.appearance.swipeToSkip && showingArt,
            child: AnimatedOpacity(
              duration: NeuTheme.animDuration,
              opacity: showingArt ? 1 : 0.18,
              child: ClipRect(child: bleedArt),
            ),
          ),
        ),
        column,
      ],
    );
  }
}

/// Live inline lyrics strip matching Flipside's full lyrics rendering
/// (word-by-word sweep, weight thickening, glow, and depth fade).
class _InlineLyricsStrip extends ConsumerWidget {
  final bool expanded;
  final bool preview;
  final double topGap;
  final double bottomGap;
  final VoidCallback onTap;

  const _InlineLyricsStrip({
    this.expanded = false,
    this.preview = false,
    this.topGap = 0,
    this.bottomGap = 0,
    required this.onTap,
  });

  /// Measures how many visual lines [text] occupies at [style] inside [maxWidth].
  static int _lineCount(
    String text,
    TextStyle style,
    double maxWidth,
    TextScaler textScaler,
    TextDirection dir,
  ) {
    if (text.isEmpty || maxWidth <= 0) return 1;
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: dir,
      textScaler: textScaler,
      textAlign: TextAlign.start,
    )..layout(maxWidth: maxWidth);
    return tp.computeLineMetrics().length;
  }

  /// Picks the largest font size from [candidates] that lets [text] fit within
  /// [maxLines] lines, falling back to the smallest size if still longer.
  static double _fitFontSize(
    String text, {
    required List<double> candidates,
    required double height,
    required int maxLines,
    required double maxWidth,
    required BuildContext context,
  }) {
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    for (final size in candidates) {
      final style = NeuTheme.body(
        context,
        size: size,
        weight: FontWeight.w800,
        height: height,
      );
      if (_lineCount(text, style, maxWidth, scaler, dir) <= maxLines) {
        return size;
      }
    }
    return candidates.last;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyrics = ref.watch(lyricsProvider);
    final syncedEnabled = ref.watch(settingsProvider.select((s) => s.syncedLyricsEnabled));
    final look = ref.watch(
      appearanceProvider.select(
        (a) => (
          glow: a.lyricsGlow,
          weight: a.lyricsWeight,
          singleLine: a.inlineLyricsSingleLine,
        ),
      ),
    );
    const textAlign = TextAlign.start;
    final singleLine = look.singleLine;
    final accent = NeuTheme.accentColor(context);
    final onSurface = NeuTheme.onSurface(context);
    final litColor = NeuTheme.isDark(context) ? onSurface : Color.lerp(accent, onSurface, 0.3)!;
    final glowColor = look.glow ? accent : null;
    final result = lyrics.result;
    final hasSynced = syncedEnabled &&
        result != null &&
        result.hasSyncedLyrics &&
        lyrics.entries.isNotEmpty;

    // Only show inline lyrics for timed (word-by-word or line-by-line) tracks.
    if (!hasSynced && !preview) {
      return const SizedBox.shrink();
    }

    final textScale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.25);
    // Reserve generous fixed vertical height (without clipping) so the song
    // title stays locked in place and word lift / accent glow never clip out.
    final fixedHeight = (singleLine ? 64.0 : 60.0) * textScale;

    Widget buildInner(double maxWidth) {
      if (!hasSynced) {
        final fontSize = expanded
            ? (singleLine ? 23.0 : 19.0)
            : (singleLine ? 18.5 : 15.0);
        final baseStyle = NeuTheme.body(
          context,
          size: fontSize,
          weight: FontWeight.w800,
          height: 1.24,
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'City lights blur past the midnight lane',
              maxLines: singleLine ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              textAlign: textAlign,
              style: baseStyle.copyWith(
                color: litColor,
                shadows: glowColor != null
                    ? [Shadow(color: glowColor.withAlpha(140), blurRadius: 16)]
                    : null,
              ),
            ),
            if (!singleLine) ...[
              const SizedBox(height: 4),
              Text(
                'Chasing the echo through the pouring rain',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: textAlign,
                style: baseStyle.copyWith(
                  fontSize: fontSize * 0.92,
                  fontWeight: FontWeight.w600,
                  color: onSurface.withAlpha(105),
                ),
              ),
            ],
          ],
        );
      }

      final entries = lyrics.entries;
      final current = lyrics.currentEntryIndex;
      final focus = current < 0 ? 0 : current.clamp(0, entries.length - 1);
      final focusEntry = entries[focus];
      final focusText = focusEntry.line?.text ?? '';
      final lineH = singleLine ? 1.22 : 1.24;

      final double fontSize;
      final List<int> indices;
      final int activeMaxLines;

      if (expanded) {
        fontSize = singleLine ? 23.0 : 19.0;
        indices = singleLine
            ? <int>[focus]
            : <int>[
                if (focus > 0) focus - 1,
                focus,
                if (focus + 1 < entries.length) focus + 1,
              ];
        activeMaxLines = 2;
      } else if (singleLine) {
        // Step down only for extra-long lyrics so the full line fits cleanly in
        // at most 2 visual rows without getting cut off.
        fontSize = _fitFontSize(
          focusText,
          candidates: const [18.5, 16.5, 14.5, 13.0],
          height: lineH,
          maxLines: 2,
          maxWidth: maxWidth,
          context: context,
        );
        indices = <int>[focus];
        activeMaxLines = 2;
      } else {
        // In two-line mode, show active + next when active fits on 1 row;
        // if the active lyric itself needs 2 rows, give it both rows instead of
        // clipping it mid-phrase, keeping the visual total capped at 2 rows.
        final probeStyle = NeuTheme.body(context, size: 15.0, weight: FontWeight.w800, height: lineH);
        final focusLines = _lineCount(
          focusText,
          probeStyle,
          maxWidth,
          MediaQuery.textScalerOf(context),
          Directionality.of(context),
        );
        if (focusLines <= 1 && focus + 1 < entries.length) {
          fontSize = 15.0;
          indices = <int>[focus, focus + 1];
          activeMaxLines = 1;
        } else {
          fontSize = _fitFontSize(
            focusText,
            candidates: const [15.0, 13.8, 12.6],
            height: lineH,
            maxLines: 2,
            maxWidth: maxWidth,
            context: context,
          );
          indices = <int>[focus];
          activeMaxLines = 2;
        }
      }

      final baseStyle = NeuTheme.body(
        context,
        size: fontSize,
        weight: FontWeight.w800,
        height: lineH,
      );
      final currentKey = ValueKey('${result.source}:$focus:$singleLine');

      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 280),
        reverseDuration: const Duration(milliseconds: 160),
        layoutBuilder: (currentChild, previousChildren) => Stack(
          alignment: Alignment.centerLeft,
          children: [...previousChildren, ?currentChild],
        ),
        transitionBuilder: (child, anim) {
          final isIncoming = child.key == currentKey;
          // Outgoing clears upward quickly first; incoming glides up into clear
          // space so two lyric lines never overlap or scramble mid-switch.
          final fade = isIncoming
              ? CurvedAnimation(
                  parent: anim,
                  curve: const Interval(0.32, 1.0, curve: Curves.easeOut),
                )
              : CurvedAnimation(
                  parent: anim,
                  curve: const Interval(0.45, 1.0, curve: Curves.easeIn),
                );
          final slide = Tween<Offset>(
            begin: isIncoming ? const Offset(0, 0.35) : const Offset(0, -0.35),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: anim,
              curve: Curves.easeOutCubic,
            ),
          );
          return FadeTransition(
            opacity: fade,
            child: SlideTransition(position: slide, child: child),
          );
        },
        child: Column(
          key: currentKey,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var k = 0; k < indices.length; k++) ...[
              if (k > 0) SizedBox(height: expanded ? 10 : 4),
              _buildEntry(
                context,
                entries[indices[k]],
                distance: current < 0 ? indices[k] + 1 : indices[k] - current,
                style: baseStyle,
                textAlign: textAlign,
                litColor: litColor,
                dimColor: onSurface,
                glowColor: glowColor,
                thicken: look.weight,
                fontSize: fontSize,
                maxLines: indices[k] == focus ? activeMaxLines : 1,
              ),
            ],
          ],
        ),
      );
    }

    Widget body = LayoutBuilder(
      builder: (context, constraints) => buildInner(constraints.maxWidth),
    );

    if (expanded) {
      body = ShaderMask(
        shaderCallback: (r) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
          stops: [0, 0.14, 0.86, 1],
        ).createShader(r),
        blendMode: BlendMode.dstIn,
        child: Align(alignment: Alignment.centerLeft, child: body),
      );
    } else {
      body = SizedBox(
        height: fixedHeight,
        width: double.infinity,
        child: Align(alignment: Alignment.centerLeft, child: body),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(28, topGap, 28, bottomGap),
        child: SizedBox(width: double.infinity, child: body),
      ),
    );
  }

  Widget _buildEntry(
    BuildContext context,
    LyricEntry entry, {
    required int distance,
    required TextStyle style,
    required TextAlign textAlign,
    required Color litColor,
    required Color dimColor,
    required Color? glowColor,
    required bool thicken,
    required double fontSize,
    required int maxLines,
  }) {
    final line = entry.line;
    if (line == null) {
      return LyricGap(
        entry: entry,
        icon: Icons.music_note_rounded,
        active: distance == 0,
        textAlign: textAlign,
        fontSize: fontSize,
        color: litColor,
        dimColor: dimColor,
      );
    }
    return SyncedLyricLine(
      line: line,
      distance: distance,
      browsing: false,
      style: style,
      textAlign: textAlign,
      litColor: litColor,
      dimColor: dimColor,
      glowColor: glowColor,
      thicken: thicken,
      maxLines: maxLines,
    );
  }
}

/// Live scaled phone preview used inside the Custom Player Layout Editor.
class CustomPlayerPreview extends ConsumerWidget {
  final CustomPlayerConfig config;
  const CustomPlayerPreview({super.key, required this.config});

  static const _sampleTrack = FlipTrack(
    id: 'preview',
    title: 'Midnight Drive',
    artistName: 'Neon Echo',
    albumName: 'After Hours',
    duration: Duration(minutes: 4),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(playerProvider.select((s) => s.currentTrack)) ?? _sampleTrack;
    final appearance = ref.watch(appearanceProvider).copyWith(
          playerStyle: PlayerStyle.custom,
          customPlayer: config,
        );
    final backdropStyle = switch (config.backdropStyle) {
      CustomBackdropStyle.followApp => appearance.playerBackground,
      CustomBackdropStyle.blur => PlayerBackground.blur,
      CustomBackdropStyle.gradient => PlayerBackground.gradient,
      CustomBackdropStyle.solid => PlayerBackground.solid,
    };

    final kit = _PlayerKit(
      track: track,
      error: null,
      appearance: appearance,
      pane: _Pane.artwork,
      toggle: (_) {},
      goTo: (_) {},
      onCollapse: null,
      onClose: null,
    );

    // Render at real phone dimensions and scale cleanly into the preview frame
    // so proportions match what the user will see in the full player.
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox(
        width: 390,
        height: 760,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(32),
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 12, bottom: 8)),
            child: IgnorePointer(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _Backdrop(track: track, style: backdropStyle),
                  _CustomLayout(kit, preview: true),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
