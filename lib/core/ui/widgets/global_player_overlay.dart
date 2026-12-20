import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import '../../../features/player/screens/player_screen.dart';
import '../../networking/app_router.dart';
import '../../player/audio_handler.dart';
import '../../player/player_provider.dart';
import '../../sonar/sonar_chat.dart';
import '../../sonar/sonar_settings.dart';
import '../../theme/appearance_provider.dart';
import '../../theme/neumorphic_theme.dart';
import '../kit/blurred_artwork.dart';
import '../kit/glass_face.dart';
import '../kit/liquid.dart';
import '../kit/motion.dart';
import '../kit/sonar_orb.dart';
import 'liquid_chrome.dart';
import 'mini_player.dart';
import 'nav_items.dart';
import '../../../features/recognize/recognize_page.dart';

/// True while the page under the chrome is being scrolled down: the nav
/// slims down to icons. Scrolling up, reaching the top or opening another
/// page brings the full nav back.
final navCompact = ValueNotifier<bool>(false);

double _scrollTravel = 0;

/// Distance from the bottom of the screen to the top of the chrome (nav,
/// Sonar orb and mini player at rest), kept current while they move. Pages
/// with their own bottom bar (the Sonar composer) float it above this.
final chromeClearance = ValueNotifier<double>(0);

/// Feeds the page's scrolling to [navCompact]. `MainNavigation` listens to
/// every scroll of the pages (not the player's), so any screen works without
/// its own code. Sideways rows, overscroll bounces and pages too short to
/// scroll are ignored; a short distance in one direction is needed before
/// the nav changes, so small jitters do not make it flicker.
bool onPageScroll(ScrollNotification n) {
  final m = n.metrics;
  if (m.axis != Axis.vertical) return false;
  if (m.maxScrollExtent - m.minScrollExtent < 120 || m.pixels <= m.minScrollExtent + 24) {
    _scrollTravel = 0;
    navCompact.value = false;
    return false;
  }
  if (n is! ScrollUpdateNotification || m.outOfRange) return false;
  final d = n.scrollDelta ?? 0;
  if (d == 0) return false;
  if ((d > 0) != (_scrollTravel > 0)) _scrollTravel = 0;
  _scrollTravel += d;
  if (_scrollTravel > 28) {
    navCompact.value = true;
  } else if (_scrollTravel < -28) {
    navCompact.value = false;
  }
  return false;
}

/// The bottom chrome and the player: the nav pill, the mini player in the
/// chosen style, and the full player that opens out of it.
///
/// Nav and mini player are painted as one path (see `liquid_chrome.dart`), so
/// glass costs a single blur. Three controllers drive everything:
/// - presence: the mini player arriving (a track starts) or leaving,
/// - expand: collapsed (0) to full player (1), by tap or drag,
/// - island: the island style's pill (0) opened into its card (1).
///
/// Lives inside the router's shell (see `MainNavigation`), below the root
/// navigator's popup layer, so sheets and dialogs open on top of it.
///
/// The nav slims down to icons while a page is scrolled down ([navCompact])
/// and always on the Sonar page, and sinks away on settings pages ([hideNav]);
/// the mini player rides along in every style, at full size.
class GlobalPlayerOverlay extends ConsumerStatefulWidget {
  final int navIndex;
  final ValueChanged<int> onNavTap;

  /// The page's route; a new page brings the full nav back.
  final String location;

  /// Settings pages: no nav, the mini player rests at the bottom.
  final bool hideNav;

  const GlobalPlayerOverlay({
    super.key,
    required this.navIndex,
    required this.onNavTap,
    this.location = '',
    this.hideNav = false,
  });

  @override
  ConsumerState<GlobalPlayerOverlay> createState() => _GlobalPlayerOverlayState();
}

/// True while the full player is open all the way. Its background is
/// opaque then, so the page and the chrome under it are not drawn at all:
/// otherwise every frame of the motion artwork composited them again,
/// glass blurs included, which dropped frames on 120 Hz screens.
final playerCovers = ValueNotifier<bool>(false);

class _GlobalPlayerOverlayState extends ConsumerState<GlobalPlayerOverlay> with TickerProviderStateMixin {
  late final AnimationController _expand = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  late final AnimationController _presence = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 820),
    reverseDuration: const Duration(milliseconds: 340),
  );
  // Unbounded above 1 so the spring can overshoot into a little bounce.
  late final AnimationController _island = AnimationController.unbounded(vsync: this);
  Timer? _islandIdle;

  /// Nav slimmed down while scrolling (0 = full, 1 = compact).
  late final AnimationController _compact = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  /// Nav sunk away on settings pages (0 = shown, 1 = hidden).
  late final AnimationController _hide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  /// The Sonar orb beside the nav (0 = switched off, 1 = shown).
  late final AnimationController _sonar = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  late final Listenable _shapeTicks = Listenable.merge([_presence, _island, _compact, _hide, _sonar]);
  late final Listenable _miniTicks = Listenable.merge([_presence, _island, _expand, _compact, _hide, _sonar]);
  late final Listenable _windowTicks = Listenable.merge([_expand, _compact, _hide, _sonar]);

  final _reveals = <MiniPlayerStyle, Animation<double>>{};
  MiniPlayerStyle _style = MiniPlayerStyle.island;
  Size _size = Size.zero;
  EdgeInsets _padding = EdgeInsets.zero;

  ChromeLayout get _layout => ChromeLayout(
        _size,
        _padding,
        compact: _compact.value,
        hide: _hide.value,
        presence: _p.clamp(0.0, 1.0),
        sonar: NeuTheme.animCurve.transform(_sonar.value),
      );

  void _publishClearance() {
    if (_size.isEmpty) return;
    final l = _layout;
    final parts = chromeShape(l, _style, _p.clamp(0.0, 1.0)).parts;
    final top = parts.isEmpty ? l.bottomLine : parts.map((r) => r.top).reduce(math.min);
    final v = (_size.height - top).clamp(0.0, _size.height);
    if ((chromeClearance.value - v).abs() > 0.5) chromeClearance.value = v;
  }

  /// The Sonar page always has the slim nav: the chat's message bar rests
  /// on the chrome, and the full nav under it looks heavy.
  bool get _slimPage => widget.location.startsWith(AppRouter.sonar);

  void _onCompactChanged() {
    final compact = navCompact.value || _slimPage;
    if (compact) {
      // Scrolling away from the island card folds it back to a pill.
      if (_island.value > 0.5 && _expand.value == 0) _setIsland(false);
      _compact.animateTo(1, curve: NeuTheme.animCurve);
    } else {
      _compact.animateTo(0, curve: NeuTheme.animCurve);
    }
  }

  @override
  void didUpdateWidget(GlobalPlayerOverlay old) {
    super.didUpdateWidget(old);
    if (old.location != widget.location) {
      navCompact.value = false;
      // Entering or leaving the Sonar page changes the nav even when the
      // flag was already false.
      _onCompactChanged();
    }
    if (old.hideNav != widget.hideNav) {
      _hide.animateTo(widget.hideNav ? 1 : 0, curve: NeuTheme.animCurve);
    }
  }

  @override
  void initState() {
    super.initState();
    _presence.value = ref.read(playerProvider).hasTrack ? 1 : 0;
    _hide.value = widget.hideNav ? 1 : 0;
    _sonar.value = ref.read(sonarSettingsProvider).showTab ? 1 : 0;
    _compact.value = _slimPage ? 1 : 0;
    _shapeTicks.addListener(_publishClearance);
    _expand.addListener(_syncCovers);
    navCompact.value = false;
    navCompact.addListener(_onCompactChanged);
    _expand.addStatusListener((s) {
      // Once the full player is open, the island goes back to a pill, so
      // closing the player lands on the pill.
      if (s == AnimationStatus.completed) {
        _islandIdle?.cancel();
        _island.value = 0;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final handler = flipsideAudioHandler;
      if (handler != null) {
        ref.read(playerProvider.notifier).attachAudioHandler(handler);
      }
    });
  }

  @override
  void dispose() {
    _expand.removeListener(_syncCovers);
    playerCovers.value = false;
    navCompact.removeListener(_onCompactChanged);
    _shapeTicks.removeListener(_publishClearance);
    _sonar.dispose();
    _compact.dispose();
    _hide.dispose();
    _expand.dispose();
    _presence.dispose();
    _island.dispose();
    _islandIdle?.cancel();
    super.dispose();
  }

  /// Presence through a style-specific curve: a springy arrival, a quick
  /// sink on the way out.
  double get _p {
    final t = _presence.value;
    if (_dismissing) return t;
    final arriving = _presence.status == AnimationStatus.forward || _presence.status == AnimationStatus.completed;
    if (!arriving) return Curves.easeInCubic.transform(t);
    return switch (_style) {
      MiniPlayerStyle.island || MiniPlayerStyle.capsule => const ElasticOutCurve(0.75).transform(t),
      _ => Curves.easeOutBack.transform(t),
    };
  }

  /// Island pill (0) to card (1), clamped for geometry.
  double get _i => _island.value.clamp(0.0, 1.15);

  static const _islandSpring = SpringDescription(mass: 1, stiffness: 320, damping: 22);

  void _setIsland(bool open) {
    _islandIdle?.cancel();
    HapticFeedback.selectionClick();
    _island.animateWith(SpringSimulation(_islandSpring, _island.value, open ? 1 : 0, 0));
    if (open) _armIslandIdle();
  }

  void _armIslandIdle() {
    _islandIdle?.cancel();
    _islandIdle = Timer(const Duration(seconds: 6), () {
      if (mounted && _expand.value == 0 && _island.value > 0.5) _setIsland(false);
    });
  }

  /// System back / gesture, undoing the most recent thing first: a sheet or
  /// dialog, the player, the island card, then pages and tabs (see
  /// `AppRouter.back`). Returning false lets the system leave the app.
  Future<bool> _onBack() async {
    // Sheets and dialogs live on the root navigator, above everything.
    final root = AppRouter.rootNavigatorKey.currentState;
    if (root != null && root.canPop()) {
      root.maybePop();
      return true;
    }
    if (_expand.value > 0 || _expand.isAnimating) {
      // Also while it is mid-drag or mid-animation.
      _collapse();
      return true;
    }
    if (_island.value > 0.5) {
      _setIsland(false);
      return true;
    }
    return AppRouter.back();
  }

  Duration get _expandDuration =>
      _style == MiniPlayerStyle.island ? const Duration(milliseconds: 460) : const Duration(milliseconds: 380);

  Curve get _expandCurve => NeuTheme.animCurve;

  void _open() => _expand.animateTo(1, duration: _expandDuration, curve: _expandCurve);

  void _collapse() => _expand.animateBack(0, duration: _expandDuration, curve: _expandCurve);

  void _onDragUpdate(DragUpdateDetails d) {
    final h = MediaQuery.sizeOf(context).height;
    _expand.value -= (d.primaryDelta ?? 0) / h;
  }

  static const _dismissDistance = 110.0;
  double _dismiss = 0;
  bool _dismissing = false;

  void _closePlayer() {
    HapticFeedback.mediumImpact();
    ref.read(playerProvider.notifier).stop();
  }

  void _closeFromPlayer() {
    _collapse();
    Future.delayed(_expandDuration, () {
      if (mounted) _closePlayer();
    });
  }

  /// Dragging the collapsed mini player down plays its arrival in reverse,
  /// so it visibly sinks into the nav. True when the drag is this.
  bool _dismissUpdate(DragUpdateDetails d) {
    final dy = d.primaryDelta ?? 0;
    if (!_dismissing) {
      if (dy <= 0 || _expand.value > 0 || _expand.isAnimating) return false;
      _dismissing = true;
    }
    final before = _dismiss;
    _dismiss = (_dismiss + dy).clamp(0.0, _dismissDistance * 1.5);
    // A tick where letting go starts to close it.
    final at = _dismissDistance * 0.6;
    if ((before < at) != (_dismiss < at)) HapticFeedback.selectionClick();
    _presence.value = (1 - _dismiss / (_dismissDistance * 1.7)).clamp(0.0, 1.0);
    return true;
  }

  bool _dismissEnd(DragEndDetails d) {
    if (!_dismissing) return false;
    final close = _dismiss > _dismissDistance * 0.6 || (d.primaryVelocity ?? 0) > 900;
    _dismissing = false;
    _dismiss = 0;
    if (close) {
      _closePlayer();
    } else {
      _presence.animateTo(1, duration: const Duration(milliseconds: 420), curve: Curves.easeOutBack);
    }
    return true;
  }

  void _dismissCancel() {
    if (!_dismissing) return;
    _dismissing = false;
    _dismiss = 0;
    _presence.animateTo(1, duration: const Duration(milliseconds: 300));
  }

  /// A drag taken over by something else: settle to the nearer state
  /// instead of staying half open.
  void _onDragCancel() {
    if (_expand.isAnimating) return;
    if (_expand.value > 0.5) {
      _open();
    } else if (_expand.value > 0) {
      _collapse();
    }
  }

  void _onDragEnd(DragEndDetails d) {
    final velocity = -(d.primaryVelocity ?? 0); // positive is up
    if (velocity > 500) {
      _open();
    } else if (velocity < -500) {
      _collapse();
    } else if (_expand.value > 0.5) {
      _open();
    } else {
      _collapse();
    }
  }

  Object? _chromeKey;
  Path? _chromePathCache;

  List<RRect> _chromeRRects() => chromeShape(_layout, _style, _p, island: _i).parts;

  Path _chromePath() {
    final l = _layout;
    final p = _p;
    final i = _i;
    final key = (
      l.size,
      l.padding,
      _style,
      (p * 2000).round(),
      (i * 2000).round(),
      (l.compact * 2000).round(),
      (l.hide * 2000).round(),
      (l.sonar * 2000).round(),
    );
    if (key != _chromeKey || _chromePathCache == null) {
      _chromeKey = key;
      _chromePathCache = chromeShape(l, _style, p, island: i).toPath();
    }
    return _chromePathCache!;
  }

  Object? _windowKey;
  Path? _windowPathCache;

  Path _windowPath() {
    final l = _layout;
    final v = _expand.value;
    final i = _i;
    final key = (
      l.size,
      l.padding,
      _style,
      (v * 4000).round(),
      (i * 2000).round(),
      (l.compact * 2000).round(),
      (l.hide * 2000).round(),
      (l.sonar * 2000).round(),
    );
    if (key != _windowKey || _windowPathCache == null) {
      _windowKey = key;
      _windowPathCache = playerWindow(l, _style, v, island: i);
    }
    return _windowPathCache!;
  }

  /// Vertical offset of the window's top edge from the mini player's rest
  /// position while opening, so the mini content rides along.
  double _windowTopShift(ChromeLayout l, double v) {
    final rest = l.rest(_style);
    switch (_style) {
      case MiniPlayerStyle.island:
        final top = l.island(_i).top;
        return lerpDouble(top, 0, Curves.easeInOutCubic.transform(v))! - top;
      case MiniPlayerStyle.capsule:
        return 0;
      case MiniPlayerStyle.floating:
      case MiniPlayerStyle.insideNav:
        return lerpDouble(rest.top, 0, v)! - rest.top;
    }
  }

  /// The player's own background fades in over the first half of opening,
  /// on top of a fill that looks like the mini player it grows out of, so
  /// the color never jumps.
  /// Everything under the player is hidden once it is all the way open
  /// (its background is fully revealed from halfway).
  void _syncCovers() {
    final covers = _expand.value >= 1;
    if (playerCovers.value != covers) playerCovers.value = covers;
  }

  /// [path] plus a one-pixel dot in the top-left and bottom-right screen
  /// corners (hidden by the display's rounded corners), so its bounds span
  /// the whole screen. Liquid glass draws in coordinates that start at the
  /// corner of the clip around it: with the bare window as the clip, the
  /// glass on the player's buttons slid away from them while the window
  /// shrank.
  static Path _screenSpan(Path path, Size screen) => Path.from(path)
    ..addRect(const Rect.fromLTWH(0, 0, 1, 1))
    ..addRect(Rect.fromLTWH(screen.width - 1, screen.height - 1, 1, 1));

  late final Animation<double> _backdropReveal = CurvedAnimation(
    parent: _expand,
    curve: const Interval(0.0, 0.5, curve: Curves.easeOut),
  );

  /// The blurred current artwork behind the chrome tint (the Artwork
  /// navigation setting), cross-faded when the song changes.
  Widget _artLayer(String? url) => AnimatedSwitcher(
    duration: NeuTheme.animSlow,
    child: url == null ? const SizedBox.expand() : BlurredArtwork(key: ValueKey(url), url: url, saturation: 1.45),
  );

  /// Where the chrome's artwork sits: the band the nav and mini player
  /// occupy, so they show the artwork's main colors (stretched over the
  /// whole screen, only its bottom edge would show, often a dark strip).
  Rect _artRect() {
    final l = _layout;
    final top = math.min(l.islandCard.top, l.rest(_style).top) - 8;
    return Rect.fromLTRB(0, top, l.size.width, l.nav.bottom + 8);
  }

  /// What the chrome's body looks like: frosted glass (a blur of the page
  /// behind), the blurred artwork, or the solid neumorphic surface, under
  /// the chrome tint. Shared by the chrome itself and the opening player
  /// window, so the window starts out as the mini player.
  Widget _chromeFill({
    required bool glass,
    required String? art,
    required Color base,
    required bool dark,
    required Listenable repaint,
    required Path Function() shape,
    bool border = true,
  }) {
    // Over artwork, the page color washes it the way the player's blurred
    // background is washed: a pastel in light mode, tinted dark glass in
    // dark mode.
    final tint = NeuTheme.glassTint(context, opacity: art == null ? 0.74 : (dark ? 0.58 : 0.66));
    Widget fill = CustomPaint(
      painter: ChromeTintPainter(
        repaint: repaint,
        shape: shape,
        tint: glass || art != null ? tint : Colors.transparent,
        border: border ? Colors.white.withAlpha(dark ? 26 : 120) : null,
      ),
    );
    if (art != null) {
      fill = Stack(
        fit: StackFit.expand,
        children: [
          // Solid page color under the art, so it never mixes with the
          // page content showing through.
          ColoredBox(color: NeuTheme.background(context)),
          Positioned.fromRect(rect: _artRect(), child: _artLayer(art)),
          fill,
        ],
      );
    }
    if (art != null) {
      // The artwork covers everything behind it: no blur needed.
    } else if (glass) {
      fill = BackdropFilter.grouped(filter: NeuTheme.glassBlur(22), child: fill);
    } else {
      // Solid chrome: the convex neumorphic body.
      fill = DecoratedBox(
        decoration: BoxDecoration(color: base, gradient: NeuTheme.convexOn(base)),
        child: fill,
      );
    }
    return fill;
  }

  /// The opening player window as liquid glass, the same material as the
  /// liquid mini player it grows out of.
  Widget _liquidWindow(BuildContext context, ChromeLayout l, double v, {String? art}) {
    final rr = playerWindowRRect(l, _style, v, island: _i);
    return Stack(
      children: [
        // The artwork wash rides along under the glass (clipped by the
        // window), as on the liquid mini player.
        if (art != null) Positioned.fromRect(rect: _artRect(), child: _artWash(art)),
        Positioned.fromRect(
          rect: rr.outerRect,
          child: lg.GlassContainer(
            useOwnLayer: true,
            quality: liquidQuality,
            shape: lg.LiquidRoundedSuperellipse(borderRadius: rr.tlRadiusX.clamp(0, rr.shortestSide / 2)),
            settings: liquidSettings(context, tint: 0.22, blur: 3),
          ),
        ),
      ],
    );
  }

  /// Artwork navigation under liquid glass: the blurred artwork, light
  /// enough that the page still shows through the glass.
  Widget _artWash(String url) => Opacity(opacity: 0.38, child: _artLayer(url));

  Animation<double> _reveal(MiniPlayerStyle s) => _reveals.putIfAbsent(
    s,
    () => CurvedAnimation(
      parent: _expand,
      curve: switch (s) {
        MiniPlayerStyle.island => const Interval(0.3, 0.85, curve: Curves.easeOut),
        MiniPlayerStyle.capsule => const Interval(0.3, 0.85, curve: Curves.easeOut),
        _ => const Interval(0.25, 0.8, curve: Curves.easeOut),
      },
    ),
  );

  Widget _dragToOpenOrClose(Widget child) => GestureDetector(
        onVerticalDragUpdate: (d) {
          if (_dismissUpdate(d)) return;
          _onDragUpdate(d);
        },
        onVerticalDragEnd: (d) {
          if (_dismissEnd(d)) return;
          _onDragEnd(d);
        },
        onVerticalDragCancel: () {
          _dismissCancel();
          _onDragCancel();
        },
        child: Material(type: MaterialType.transparency, child: child),
      );

  @override
  Widget build(BuildContext context) {
    final style = ref.watch(appearanceProvider.select((a) => a.miniPlayerStyle));
    final glass = ref.watch(appearanceProvider.select((a) => a.glassChrome));
    final liquid = ref.watch(liquidTargetProvider(LiquidTarget.navigation));
    final liquidControls = ref.watch(liquidTargetProvider(LiquidTarget.playerControls));
    final artChrome = ref.watch(appearanceProvider.select((a) => a.chromeArtwork));
    final artUrl = artChrome ? ref.watch(playerProvider.select((s) => s.currentTrack?.thumbnailUrl)) : null;
    _style = style;
    // Liquid glass chrome: with frosted glass or Artwork navigation on.
    final liquidChrome = liquid && (glass || artUrl != null);
    // Glass chrome carries glass controls (play button and the like).
    final onGlass = glass || artUrl != null;

    ref.listen(sonarSettingsProvider.select((s) => s.showTab), (_, show) {
      _sonar.animateTo(show ? 1 : 0, curve: Curves.linear);
    });
    final sonarPhase = ref.watch(sonarChatProvider.select((s) => s.phase));

    ref.listen(playerProvider.select((s) => s.hasTrack), (_, has) {
      if (has) {
        _presence.forward();
      } else {
        _expand.value = 0;
        _island.value = 0;
        _presence.reverse();
      }
    });

    final media = MediaQuery.of(context);
    if (media.size != _size || media.padding != _padding) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _publishClearance();
      });
    }
    _size = media.size;
    _padding = media.padding;
    final l = _layout;
    final dark = NeuTheme.isDark(context);
    final base = NeuTheme.surface(context);

    final full = RepaintBoundary(
      child: GestureDetector(
        onVerticalDragUpdate: _onDragUpdate,
        onVerticalDragEnd: _onDragEnd,
        onVerticalDragCancel: _onDragCancel,
        child: Material(
          type: MaterialType.transparency,
          child: PlayerScreen(
            onCollapse: _collapse,
            onClose: _closeFromPlayer,
            reveal: _reveal(style),
            backdropReveal: _backdropReveal,
          ),
        ),
      ),
    );

    final Widget mini;
    if (style == MiniPlayerStyle.island) {
      // The pill's full size: built while the nav is compact, the folded
      // size would stick and squeeze the title out once it unfolds.
      final pill = l.unfolded.rest(style);
      mini = Listener(
        // Any touch on the card keeps it open a little longer.
        onPointerDown: (_) {
          if (_island.value > 0.5) _armIslandIdle();
        },
        child: GestureDetector(
          onVerticalDragUpdate: (d) {
            // Down on the pill closes the player; down on the open card
            // folds it; up opens the player.
            if (_dismissing || (_island.value < 0.5 && _dismissUpdate(d))) return;
            if (_expand.value == 0 && (d.primaryDelta ?? 0) > 0) return;
            _onDragUpdate(d);
          },
          onVerticalDragCancel: _dismissCancel,
          onVerticalDragEnd: (d) {
            if (_dismissEnd(d)) return;
            final down = (d.primaryVelocity ?? 0) > 200;
            if (_expand.value == 0 && down) {
              if (_island.value > 0.5) _setIsland(false);
              return;
            }
            _onDragEnd(d);
          },
          child: Material(
            type: MaterialType.transparency,
            child: GlassScope(
              enabled: onGlass,
              child: MiniIsland(t: _island, pillSize: pill.size, onTapPill: () => _setIsland(true), onOpenPlayer: _open),
            ),
          ),
        ),
      );
    } else {
      mini = _dragToOpenOrClose(
        GlassScope(
          enabled: onGlass,
          child: style == MiniPlayerStyle.capsule
              ? MiniCapsule(onExpand: _open)
              : MiniBar(onExpand: _open, compact: style == MiniPlayerStyle.insideNav),
        ),
      );
    }

    // The mini player folded beside the compact nav, the same in every
    // style: spinning artwork and play button, scaled to the slim row. Tap
    // the artwork or swipe up to open the player, swipe down to close it.
    final folded = _dragToOpenOrClose(
      Center(
        child: FittedBox(
          child: SizedBox(
            width: 124,
            height: 62,
            child: GlassScope(enabled: onGlass, child: MiniCapsule(onExpand: _open)),
          ),
        ),
      ),
    );

    return BackButtonListener(
      // System back closes the full player before leaving the page.
      onBackButtonPressed: _onBack,
      child: Stack(
        children: [
          // The chrome, not drawn while the open player covers it.
          Positioned.fill(
            child: ValueListenableBuilder<bool>(
              valueListenable: playerCovers,
              builder: (context, covers, chrome) => Offstage(offstage: covers, child: chrome),
              child: Stack(
                children: [
                // Shadows (and, without glass, the neumorphic body).
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: ChromeShadowPainter(
                          repaint: _shapeTicks,
                          shape: _chromePath,
                          glass: glass,
                          dark: dark,
                          base: base,
                        ),
                      ),
                    ),
                  ),
                ),
                // Liquid glass body: the nav pill and mini player as liquid glass
                // in one layer, so they melt into each other where they meet. With
                // Artwork navigation, a light wash of the blurred artwork sits
                // behind the glass: the glass refracts both it and the page.
                if (liquidChrome)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (artUrl != null)
                            ClipPath(
                              clipper: AnimatedPathClipper(reclip: _shapeTicks, shape: _chromePath),
                              child: AnimatedBuilder(
                                animation: _shapeTicks,
                                child: _artWash(artUrl),
                                builder: (context, wash) => Stack(
                                  children: [Positioned.fromRect(rect: _artRect(), child: wash!)],
                                ),
                              ),
                            ),
                          AnimatedBuilder(
                            animation: _shapeTicks,
                            builder: (context, _) => lg.AdaptiveLiquidGlassLayer(
                              quality: liquidQuality,
                              settings: liquidSettings(context, tint: 0.22, blur: 3),
                              child: Stack(
                                children: [
                                  for (final r in _chromeRRects())
                                    Positioned.fromRect(
                                      rect: r.outerRect,
                                      child: lg.GlassContainer(
                                        quality: liquidQuality,
                                        shape: lg.LiquidRoundedSuperellipse(
                                          borderRadius: r.tlRadiusX.clamp(0, r.shortestSide / 2),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                // Frosted and/or artwork body: one blur for the whole chrome.
                else if (glass || artUrl != null)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ClipPath(
                        clipper: AnimatedPathClipper(reclip: _shapeTicks, shape: _chromePath),
                        child: _chromeFill(
                          glass: glass,
                          art: artUrl,
                          base: base,
                          dark: dark,
                          repaint: _shapeTicks,
                          shape: _chromePath,
                        ),
                      ),
                    ),
                  ),
                AnimatedBuilder(
                  animation: _shapeTicks,
                  builder: (context, _) {
                    final l = _layout;
                    final shown = 1 - l.hide;
                    return Positioned.fromRect(
                      rect: style == MiniPlayerStyle.insideNav ? l.insideBar : l.nav,
                      child: Offstage(
                        offstage: shown <= 0.01,
                        child: IgnorePointer(
                          ignoring: shown < 0.99,
                          child: Opacity(
                            opacity: Curves.easeOut.transform(shown.clamp(0.0, 1.0)),
                            child: NavItems(
                              index: widget.navIndex,
                              onTap: widget.onNavTap,
                              glass: glass || artUrl != null,
                              liquid: liquidChrome,
                              compact: l.compact,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                AnimatedBuilder(
                  animation: _shapeTicks,
                  builder: (context, _) {
                    final l = _layout;
                    final shown = (1 - l.hide) * _sonar.value;
                    return Positioned.fromRect(
                      rect: l.orb,
                      child: Offstage(
                        offstage: shown <= 0.01 || l.orb.width < 4,
                        child: IgnorePointer(
                          ignoring: shown < 0.99,
                          child: Opacity(
                            opacity: Curves.easeOut.transform(shown.clamp(0.0, 1.0)),
                            child: _SonarOrbButton(
                              selected: widget.navIndex == 3,
                              glass: glass || artUrl != null,
                              liquid: liquidChrome,
                              mood: switch (sonarPhase) {
                                SonarPhase.idle => OrbMood.idle,
                                SonarPhase.writing => OrbMood.speaking,
                                _ => OrbMood.thinking,
                              },
                              busy: sonarPhase != SonarPhase.idle,
                              onTap: () => widget.onNavTap(3),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                ],
              ),
            ),
          ),
          // The full player, revealed through a window that grows out of
          // the mini player. Built once and kept mounted (tickers off while
          // collapsed) so opening it never pays for building it.
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _windowTicks,
              child: full,
              builder: (context, child) {
                final l = _layout;
                final v = _expand.value;
                final hidden = v == 0;
                Widget body = child!;
                if (style == MiniPlayerStyle.floating) {
                  // Slight parallax: the player rises with the window.
                  final top = lerpDouble(l.rest(style).top, 0, v)!;
                  body = Transform.translate(offset: Offset(0, top * 0.3), child: body);
                }
                return Offstage(
                  offstage: hidden,
                  child: TickerMode(
                    enabled: !hidden,
                    child: IgnorePointer(
                      ignoring: v < 0.5,
                      // Always a ClipPath, clipping switched off when fully
                      // open. Swapping it in and out changed the widget type
                      // above the player, which rebuilt the player and
                      // cancelled the swipe-down that had just started.
                      child: ClipPath(
                        clipBehavior: v >= 1 ? Clip.none : Clip.antiAlias,
                        clipper: _FixedPathClipper(
                          liquidControls ? _screenSpan(_windowPath(), MediaQuery.sizeOf(context)) : _windowPath(),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // The mini player's own look, under the player
                            // background while that fades in. Liquid glass
                            // chrome: the window itself is liquid glass, so
                            // the mini player grows without changing look.
                            if (liquidChrome)
                              Offstage(
                                offstage: _backdropReveal.value >= 1,
                                child: _liquidWindow(context, l, v, art: artUrl),
                              )
                            else
                              Offstage(
                                offstage: _backdropReveal.value >= 1,
                                child: _chromeFill(
                                  glass: glass,
                                  art: artUrl,
                                  base: base,
                                  dark: dark,
                                  repaint: _expand,
                                  shape: _windowPath,
                                  border: false,
                                ),
                              ),
                            body,
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          AnimatedBuilder(
            animation: _miniTicks,
            child: mini,
            builder: (context, child) {
              final l = _layout;
              // Laid out at its own size, then shrunk onto the folded shape
              // while the nav is compact.
              final l0 = l.unfolded;
              final island = style == MiniPlayerStyle.island;
              final box = island ? l0.islandCard : l0.rest(style);
              final from = island ? l0.island(_i).outerRect : l0.rest(style);
              final to = island ? l.island(_i).outerRect : l.rest(style);
              final fold = to.height / from.height;
              final shift = to.center - from.center;
              // The full mini player fades out over the first half of the
              // fold, the folded one fades in over the second half.
              final keep = (1 - l.c * 2).clamp(0.0, 1.0);
              return Positioned.fromRect(
                rect: box,
                child: Transform(
                  origin: from.center - box.topLeft,
                  transform: Matrix4.translationValues(shift.dx, shift.dy, 0)
                    ..scaleByDouble(fold, fold, 1, 1),
                  child: Builder(builder: (context) {
                final p = _p;
                final v = _expand.value;
                double dy = _windowTopShift(l0, v);
                var scale = 1.0;
                double opacity;
                switch (style) {
                  case MiniPlayerStyle.island:
                    // Pops up from the nav: scale about the bottom edge.
                    scale = p.clamp(0.0, 1.2);
                    opacity = ((p - 0.4) / 0.6).clamp(0.0, 1.0) * (1 - v / 0.25).clamp(0.0, 1.0);
                  case MiniPlayerStyle.capsule:
                    scale = p.clamp(0.0, 1.2);
                    opacity = ((p - 0.4) / 0.6).clamp(0.0, 1.0) * (1 - v / 0.15).clamp(0.0, 1.0);
                  case MiniPlayerStyle.floating:
                    dy += (1 - p) * 26;
                    opacity = ((p - 0.4) / 0.6).clamp(0.0, 1.0) * (1 - v / 0.3).clamp(0.0, 1.0);
                  case MiniPlayerStyle.insideNav:
                    dy += ChromeLayout.insideExtra * (1 - p);
                    opacity = ((p - 0.5) / 0.5).clamp(0.0, 1.0) * (1 - v / 0.3).clamp(0.0, 1.0);
                }
                opacity *= keep;
                return Offstage(
                  offstage: opacity <= 0.01,
                  child: IgnorePointer(
                    ignoring: v > 0.05 || p < 0.5 || keep < 0.99,
                    child: Transform.translate(
                      offset: Offset(0, dy),
                      child: Transform.scale(
                        scale: scale,
                        alignment: style == MiniPlayerStyle.island ? Alignment.bottomCenter : Alignment.center,
                        child: Opacity(opacity: opacity, child: child),
                      ),
                    ),
                  ),
                );
                  }),
                ),
              );
            },
          ),
          AnimatedBuilder(
            animation: _miniTicks,
            child: folded,
            builder: (context, child) {
              final l = _layout;
              final v = _expand.value;
              final shown = ((l.c - 0.5) / 0.5).clamp(0.0, 1.0) *
                  ((_p - 0.4) / 0.6).clamp(0.0, 1.0) *
                  (1 - v / 0.3).clamp(0.0, 1.0);
              return Positioned.fromRect(
                rect: l.inline,
                child: Offstage(
                  offstage: shown <= 0.01,
                  child: IgnorePointer(
                    ignoring: shown < 0.99 || v > 0.05,
                    child: Opacity(opacity: shown, child: child),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// The Sonar orb in the nav row: the orb itself is the icon. Selected, it
/// sits in a recessed (or tinted glass, or liquid lens) well like the nav's
/// selected tab, and lights up. It animates only while Sonar is answering.
class _SonarOrbButton extends StatelessWidget {
  final bool selected;
  final bool glass;
  final bool liquid;
  final bool busy;
  final OrbMood mood;
  final VoidCallback onTap;

  const _SonarOrbButton({
    required this.selected,
    required this.glass,
    required this.liquid,
    required this.busy,
    required this.mood,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final dark = NeuTheme.isDark(context);
    return Semantics(
      button: true,
      selected: selected,
      label: 'Sonar',
      hint: 'Hold to recognize a song',
      child: Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        // Holding the orb listens for the song playing nearby.
        onLongPress: () {
          HapticFeedback.mediumImpact();
          showRecognize(from: context);
        },
        child: LayoutBuilder(builder: (context, box) {
          final d = box.biggest.shortestSide;
          final well = d - 12;
          final Widget selection = liquid
              ? LiquidLens(radius: well / 2)
              : DecoratedBox(
                  decoration: glass
                      ? BoxDecoration(
                          shape: BoxShape.circle,
                          color: accent.withAlpha(dark ? 46 : 36),
                          border: Border.all(color: accent.withAlpha(dark ? 70 : 60)),
                        )
                      : NeuTheme.insetDecoration(NeuTheme.surface(context), radius: well / 2),
                );
          return Stack(
            alignment: Alignment.center,
            children: [
              AnimatedOpacity(
                opacity: selected ? 1 : 0,
                duration: NeuTheme.animDuration,
                curve: NeuTheme.animCurve,
                child: AnimatedScale(
                  scale: selected ? 1 : 0.6,
                  duration: liquid ? const Duration(milliseconds: 750) : NeuTheme.animDuration,
                  curve: liquid ? Curves.elasticOut : NeuTheme.animCurve,
                  child: SizedBox.square(dimension: well, child: selection),
                ),
              ),
              SonarOrb(
                size: d * 0.8,
                mood: mood,
                animate: busy,
                glow: selected || busy ? 1 : 0.3,
              ),
            ],
          );
        }),
      ),
    );
  }
}

class _FixedPathClipper extends CustomClipper<Path> {
  final Path path;
  const _FixedPathClipper(this.path);

  @override
  Path getClip(Size size) => path;

  @override
  bool shouldReclip(_FixedPathClipper old) => !identical(old.path, path);
}
