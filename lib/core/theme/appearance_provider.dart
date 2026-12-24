import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/motion_source.dart';
import 'custom_player_config.dart';
import 'neumorphic_theme.dart';
import '../ui/kit/motion_level.dart';

export 'custom_player_config.dart';

enum PlayerBackground {
  blur,
  gradient,
  solid,
}

enum MiniPlayerStyle {
  /// A compact pill above the nav that springs open into a controls card
  /// (tap), then into the full player (swipe up).
  island,
  floating,
  capsule,
  insideNav,
}

enum PlayerStyle {
  classic,
  immersive,
  vinyl,
  minimal,
  lyricsStage,
  custom,
}

enum LiquidTarget {
  navigation('Navigation and mini player', 'The nav bar, its selector and the mini player'),
  topBars('Top bars', 'The bar that appears on album, playlist and artist pages as you scroll'),
  sheets('Sheets', 'Song options, add to playlist and other bottom sheets'),
  toasts('Toasts', 'Messages that drop in from the top'),
  pageButtons('Page buttons', 'Back, play, shuffle and save on album and playlist pages'),
  playerControls('Player controls', 'Play, skip, shuffle, repeat and the player\'s top buttons'),
  seekBar('Seek bar', 'A glass lens as the seek bar\'s handle'),
  sonar('Sonar', 'The top bar and message bar of the Sonar chat');

  final String title;
  final String subtitle;
  const LiquidTarget(this.title, this.subtitle);
}

enum SeekBarStyle {
  neumorphic,
  line,

  /// Android 16 style: the played part is a moving wave that flattens when
  /// paused, the rest a flat line.
  squiggle,
}

enum LyricsAlign { left, center }

/// The key Flipside for Windows uses, so backups carry it over.
const _motionKey = 'appearance.desktop.animations';

enum AccentMode {
  dynamic,
  fixed,
}

class AppearanceSettings {
  final AccentMode accentMode;
  final Color fixedAccent;
  final PlayerBackground playerBackground;

  /// Shadow strength, 0.4 to 1.6.
  final double depth;

  final bool artworkMotion;

  final bool animatedArtwork;

  /// Also load motion artwork on mobile data (a lighter stream there).
  final bool animatedArtworkOnMobile;

  final bool artistMotionFallback;

  final bool appleMotion;

  /// Use the track's Spotify Canvas (requires Spotify to be connected).
  final bool spotifyCanvas;

  final List<MotionSource> motionOrder;

  List<MotionSource> get motionSources => activeMotionSources(
        motionOrder,
        appleMusic: appleMotion,
        spotifyCanvas: spotifyCanvas,
      );

  final bool glassChrome;

  /// Refracting, Apple-style glass instead of plain frosted glass on the glass surfaces.
  /// Neumorphic surfaces are unchanged.
  final bool liquidGlass;

  final Set<LiquidTarget> liquidTargets;

  final bool swipeToSkip;

  final bool chromeArtwork;

  final bool settingsPages;

  final MiniPlayerStyle miniPlayerStyle;
  final PlayerStyle playerStyle;

  /// Index into `NeuTheme.tints`, or `NeuTheme.artworkTint` to follow the
  /// playing song's artwork.
  final int tint;

  final bool amoled;

  final SeekBarStyle seekBarStyle;

  final bool showRemaining;

  final bool doubleTapLike;

  final LyricsAlign lyricsAlign;

  /// Dim behind lyrics, 0 to 0.8.
  final double lyricsDim;

  final bool lyricsGlow;

  /// Word-synced lyrics: words not sung yet are lighter and turn bold as
  /// they are sung.
  final bool lyricsWeight;

  final bool showInlineLyrics;

  final bool inlineLyricsSingleLine;

  /// Keeps the screen at its highest refresh rate (120 Hz on most phones
  /// that have it) instead of letting Android lower it.
  final bool highRefresh;

  final MotionLevel motion;

  final bool showVolumeBar;

  final VolumeBarStyle volumeBarStyle;

  final CustomPlayerConfig customPlayer;

  const AppearanceSettings({
    this.accentMode = AccentMode.dynamic,
    this.fixedAccent = const Color(0xFF8C8EFF),
    this.playerBackground = PlayerBackground.blur,
    this.depth = 1.0,
    this.artworkMotion = true,
    this.animatedArtwork = true,
    this.animatedArtworkOnMobile = true,
    this.artistMotionFallback = false,
    this.appleMotion = true,
    this.spotifyCanvas = true,
    this.motionOrder = MotionSource.values,
    this.glassChrome = true,
    this.liquidGlass = false,
    this.liquidTargets = const {...LiquidTarget.values},
    this.swipeToSkip = true,
    this.chromeArtwork = false,
    this.settingsPages = false,
    this.miniPlayerStyle = MiniPlayerStyle.island,
    this.playerStyle = PlayerStyle.classic,
    this.tint = 0,
    this.amoled = false,
    this.seekBarStyle = SeekBarStyle.neumorphic,
    this.showRemaining = false,
    this.doubleTapLike = true,
    this.lyricsAlign = LyricsAlign.left,
    this.lyricsDim = 0,
    this.lyricsGlow = true,
    this.lyricsWeight = true,
    this.showInlineLyrics = true,
    this.inlineLyricsSingleLine = false,
    this.highRefresh = false,
    this.motion = MotionLevel.full,
    this.showVolumeBar = true,
    this.volumeBarStyle = VolumeBarStyle.neumorphic,
    this.customPlayer = const CustomPlayerConfig(),
  });

  AppearanceSettings copyWith({
    AccentMode? accentMode,
    Color? fixedAccent,
    PlayerBackground? playerBackground,
    double? depth,
    bool? artworkMotion,
    bool? animatedArtwork,
    bool? animatedArtworkOnMobile,
    bool? artistMotionFallback,
    bool? appleMotion,
    bool? spotifyCanvas,
    List<MotionSource>? motionOrder,
    bool? glassChrome,
    bool? liquidGlass,
    Set<LiquidTarget>? liquidTargets,
    bool? swipeToSkip,
    bool? chromeArtwork,
    bool? settingsPages,
    MiniPlayerStyle? miniPlayerStyle,
    PlayerStyle? playerStyle,
    int? tint,
    bool? amoled,
    SeekBarStyle? seekBarStyle,
    bool? showRemaining,
    bool? doubleTapLike,
    LyricsAlign? lyricsAlign,
    double? lyricsDim,
    bool? lyricsGlow,
    bool? lyricsWeight,
    bool? showInlineLyrics,
    bool? inlineLyricsSingleLine,
    bool? highRefresh,
    MotionLevel? motion,
    bool? showVolumeBar,
    VolumeBarStyle? volumeBarStyle,
    CustomPlayerConfig? customPlayer,
  }) =>
      AppearanceSettings(
        accentMode: accentMode ?? this.accentMode,
        fixedAccent: fixedAccent ?? this.fixedAccent,
        playerBackground: playerBackground ?? this.playerBackground,
        depth: depth ?? this.depth,
        artworkMotion: artworkMotion ?? this.artworkMotion,
        animatedArtwork: animatedArtwork ?? this.animatedArtwork,
        animatedArtworkOnMobile: animatedArtworkOnMobile ?? this.animatedArtworkOnMobile,
        artistMotionFallback: artistMotionFallback ?? this.artistMotionFallback,
        appleMotion: appleMotion ?? this.appleMotion,
        spotifyCanvas: spotifyCanvas ?? this.spotifyCanvas,
        motionOrder: motionOrder ?? this.motionOrder,
        glassChrome: glassChrome ?? this.glassChrome,
        liquidGlass: liquidGlass ?? this.liquidGlass,
        liquidTargets: liquidTargets ?? this.liquidTargets,
        swipeToSkip: swipeToSkip ?? this.swipeToSkip,
        chromeArtwork: chromeArtwork ?? this.chromeArtwork,
        settingsPages: settingsPages ?? this.settingsPages,
        miniPlayerStyle: miniPlayerStyle ?? this.miniPlayerStyle,
        playerStyle: playerStyle ?? this.playerStyle,
        tint: tint ?? this.tint,
        amoled: amoled ?? this.amoled,
        seekBarStyle: seekBarStyle ?? this.seekBarStyle,
        showRemaining: showRemaining ?? this.showRemaining,
        doubleTapLike: doubleTapLike ?? this.doubleTapLike,
        lyricsAlign: lyricsAlign ?? this.lyricsAlign,
        lyricsDim: lyricsDim ?? this.lyricsDim,
        lyricsGlow: lyricsGlow ?? this.lyricsGlow,
        lyricsWeight: lyricsWeight ?? this.lyricsWeight,
        showInlineLyrics: showInlineLyrics ?? this.showInlineLyrics,
        inlineLyricsSingleLine: inlineLyricsSingleLine ?? this.inlineLyricsSingleLine,
        highRefresh: highRefresh ?? this.highRefresh,
        motion: motion ?? this.motion,
        showVolumeBar: showVolumeBar ?? this.showVolumeBar,
        volumeBarStyle: volumeBarStyle ?? this.volumeBarStyle,
        customPlayer: customPlayer ?? this.customPlayer,
      );
}

class AppearanceNotifier extends StateNotifier<AppearanceSettings> {
  AppearanceNotifier() : super(const AppearanceSettings()) {
    _load();
  }

  static const _p = 'appearance.';

  /// Reads everything again (after a backup was restored).
  Future<void> reload() => _load();

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final s = AppearanceSettings(
      accentMode: AccentMode.values[
          (prefs.getInt('${_p}accentMode') ?? 0).clamp(0, AccentMode.values.length - 1)],
      fixedAccent: Color(prefs.getInt('${_p}fixedAccent') ??
          NeuTheme.accentPresets.first.toARGB32()),
      playerBackground: PlayerBackground.values[(prefs.getInt('${_p}playerBg') ?? 0)
          .clamp(0, PlayerBackground.values.length - 1)],
      depth: (prefs.getDouble('${_p}depth') ?? 1.0).clamp(0.4, 1.6),
      artworkMotion: prefs.getBool('${_p}artworkMotion') ?? true,
      animatedArtwork: prefs.getBool('${_p}animatedArtwork') ?? true,
      // A new key: the old one was off on some phones without the listener
      // knowing, which hid motion artwork everywhere off Wi-Fi.
      animatedArtworkOnMobile: prefs.getBool('${_p}animatedArtworkOnMobile.v2') ?? true,
      // Off by default: songs show their own album's motion artwork only.
      // (New key: the old one was saved as on for everyone.)
      artistMotionFallback: prefs.getBool('${_p}artistVideoFallback') ?? false,
      appleMotion: prefs.getBool('${_p}appleMotion') ?? true,
      // Saved under its first name, so an earlier choice is kept.
      spotifyCanvas: prefs.getBool('${_p}spotifyCanvasFallback') ?? true,
      motionOrder: parseMotionOrder(prefs.getStringList('${_p}motionOrder')),
      glassChrome: prefs.getBool('${_p}glassChrome') ?? true,
      liquidGlass: prefs.getBool('${_p}liquidGlass') ?? false,
      liquidTargets: switch (prefs.getStringList('${_p}liquidTargets')) {
        null => {...LiquidTarget.values},
        final names => {
            for (final t in LiquidTarget.values)
              if (names.contains(t.name)) t,
          },
      },
      swipeToSkip: prefs.getBool('${_p}swipeToSkip') ?? true,
      chromeArtwork: prefs.getBool('${_p}chromeArtwork') ?? false,
      settingsPages: prefs.getBool('${_p}settingsPages') ?? false,
      miniPlayerStyle: MiniPlayerStyle.values[(prefs.getInt('${_p}miniStyle') ?? 0)
          .clamp(0, MiniPlayerStyle.values.length - 1)],
      playerStyle: PlayerStyle.values[(prefs.getInt('${_p}playerStyle') ?? 0)
          .clamp(0, PlayerStyle.values.length - 1)],
      tint: prefs.getInt('${_p}tint') ?? 0,
      amoled: prefs.getBool('${_p}amoled') ?? false,
      seekBarStyle: SeekBarStyle.values[(prefs.getInt('${_p}seekBar') ?? 0)
          .clamp(0, SeekBarStyle.values.length - 1)],
      showRemaining: prefs.getBool('${_p}showRemaining') ?? false,
      doubleTapLike: prefs.getBool('${_p}doubleTapLike') ?? true,
      lyricsAlign: LyricsAlign.values[(prefs.getInt('${_p}lyricsAlign') ?? 0)
          .clamp(0, LyricsAlign.values.length - 1)],
      lyricsDim: (prefs.getDouble('${_p}lyricsDim') ?? 0).clamp(0.0, 0.8),
      lyricsGlow: prefs.getBool('${_p}lyricsGlow') ?? true,
      lyricsWeight: prefs.getBool('${_p}lyricsWeight') ?? true,
      showInlineLyrics: prefs.getBool('${_p}showInlineLyrics') ?? true,
      inlineLyricsSingleLine: prefs.getBool('${_p}inlineLyricsSingleLine') ?? false,
      highRefresh: prefs.getBool('${_p}highRefresh') ?? false,
      motion: MotionLevel.values[(prefs.getInt(_motionKey) ?? 0).clamp(0, 2)],
      showVolumeBar: prefs.getBool('${_p}showVolumeBar') ?? true,
      volumeBarStyle: VolumeBarStyle.values[(prefs.getInt('${_p}volumeBarStyle') ?? 0)
          .clamp(0, VolumeBarStyle.values.length - 1)],
      customPlayer: CustomPlayerConfig.decode(prefs.getString('${_p}customPlayer')),
    );
    if (mounted) state = s;
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('${_p}accentMode', state.accentMode.index);
    await prefs.setInt('${_p}fixedAccent', state.fixedAccent.toARGB32());
    await prefs.setInt('${_p}playerBg', state.playerBackground.index);
    await prefs.setDouble('${_p}depth', state.depth);
    await prefs.setBool('${_p}artworkMotion', state.artworkMotion);
    await prefs.setBool('${_p}animatedArtwork', state.animatedArtwork);
    await prefs.setBool('${_p}animatedArtworkOnMobile.v2', state.animatedArtworkOnMobile);
    await prefs.setBool('${_p}artistVideoFallback', state.artistMotionFallback);
    await prefs.setBool('${_p}appleMotion', state.appleMotion);
    await prefs.setBool('${_p}spotifyCanvasFallback', state.spotifyCanvas);
    await prefs.setStringList('${_p}motionOrder', [for (final s in state.motionOrder) s.name]);
    await prefs.setBool('${_p}glassChrome', state.glassChrome);
    await prefs.setBool('${_p}liquidGlass', state.liquidGlass);
    await prefs.setStringList('${_p}liquidTargets', [for (final t in state.liquidTargets) t.name]);
    await prefs.setBool('${_p}swipeToSkip', state.swipeToSkip);
    await prefs.setBool('${_p}chromeArtwork', state.chromeArtwork);
    await prefs.setBool('${_p}settingsPages', state.settingsPages);
    await prefs.setInt('${_p}miniStyle', state.miniPlayerStyle.index);
    await prefs.setInt('${_p}playerStyle', state.playerStyle.index);
    await prefs.setInt('${_p}tint', state.tint);
    await prefs.setBool('${_p}amoled', state.amoled);
    await prefs.setInt('${_p}seekBar', state.seekBarStyle.index);
    await prefs.setBool('${_p}showRemaining', state.showRemaining);
    await prefs.setBool('${_p}doubleTapLike', state.doubleTapLike);
    await prefs.setInt('${_p}lyricsAlign', state.lyricsAlign.index);
    await prefs.setDouble('${_p}lyricsDim', state.lyricsDim);
    await prefs.setBool('${_p}lyricsGlow', state.lyricsGlow);
    await prefs.setBool('${_p}lyricsWeight', state.lyricsWeight);
    await prefs.setBool('${_p}showInlineLyrics', state.showInlineLyrics);
    await prefs.setBool('${_p}inlineLyricsSingleLine', state.inlineLyricsSingleLine);
    await prefs.setBool('${_p}highRefresh', state.highRefresh);
    await prefs.setInt(_motionKey, state.motion.index);
    await prefs.setBool('${_p}showVolumeBar', state.showVolumeBar);
    await prefs.setInt('${_p}volumeBarStyle', state.volumeBarStyle.index);
    await prefs.setString('${_p}customPlayer', state.customPlayer.encode());
  }

  void update(AppearanceSettings Function(AppearanceSettings) change) {
    state = change(state);
    _save();
  }
}

final appearanceProvider =
    StateNotifierProvider<AppearanceNotifier, AppearanceSettings>(
        (ref) => AppearanceNotifier());
