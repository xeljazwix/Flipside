import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:audio_service/audio_service.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;
import 'core/theme/theme_provider.dart';
import 'core/networking/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/appearance_provider.dart';
import 'core/theme/neumorphic_theme.dart';
import 'core/api/download_service.dart';
import 'core/api/youtube_music_service.dart';
import 'core/car/car_browser.dart';
import 'core/car/car_ids.dart';
import 'core/player/audio_handler.dart';
import 'core/player/player_provider.dart';
import 'core/recap/recap_provider.dart';
import 'core/support/platform.dart';
import 'core/ui/kit/motion_level.dart';
import 'core/ui/screen_shape.dart';
import 'core/ui/widgets/launch_intro.dart';
import 'core/debug/app_log.dart';
import 'core/onboarding/onboarding.dart';
import 'features/about/updates_screen.dart';

// ignore: unused_element, kept so the listener stays registered
late final AppLifecycleListener _lifecycle;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // First: decides whether this is a fresh install (onboarding) before
  // anything else writes settings or the log.
  await Onboarding.check();
  await AppLog.start();

  // Liquid glass (optional style): loads its shaders from disk, no GPU work.
  try {
    await lg.LiquidGlassWidgets.initialize(enablePerformanceMonitor: false);
  } catch (e) {
    debugPrint('[Flipside] liquid glass init failed: $e');
  }

  try {
    await YouTubeMusicService.instance.initialize();
  } catch (e) {
    debugPrint('[Flipside] YouTube Music init failed: $e');
  }

  try {
    flipsideAudioHandler = await AudioService.init(
      builder: () => FlipsideAudioHandler(),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.flipside.audio',
        androidNotificationChannelName: 'Flipside Playback',
        androidNotificationIcon: 'drawable/ic_stat_flipside',
        // Stay a foreground service while paused: Android 12+ refuses to
        // start one again from the background, so resuming from Bluetooth
        // or the lock screen would fail. The service's wake lock is ended
        // by the player's idle release instead (see PlayerNotifier).
        androidNotificationOngoing: false,
        androidStopForegroundOnPause: false,
        // Media buttons (headphones, car, Bluetooth) must not wake a closed
        // app: Android then starts the media service with nothing to play,
        // and kills the app as "not responding" a few seconds later. While
        // the app is running its buttons still work through the session.
        androidResumeOnClick: false,
        // Android Auto: albums, playlists and artists as cards, songs as
        // rows, and the search button.
        androidBrowsableRootExtras: CarStyle.root,
      ),
    );
  } catch (e) {
    debugPrint('[Flipside] AudioService init failed: $e');
  }

  // Launch intro settings, name and resume line, read while the system
  // splash is still showing.
  LaunchIntro.boot = await LaunchBoot.load();

  // One provider container for the app and for Android Auto, which can
  // start Flipside with no screen at all.
  final container = ProviderContainer();
  final handler = flipsideAudioHandler;
  if (handler != null) handler.car = CarBrowser(container);

  runApp(UncontrolledProviderScope(container: container, child: const FlipsideApp()));

  // The player answers the car's and the notification's buttons even before
  // (or without) the first screen.
  if (handler != null) container.read(playerProvider.notifier).attachAudioHandler(handler);

  // The screen's corner radius, once the window is attached (liquid glass
  // top bars follow it).
  WidgetsBinding.instance.addPostFrameCallback((_) => ScreenShape.load());

  // Learns which covers are saved beside downloads, for when there is no
  // network.
  unawaited(DownloadService.instance.listDownloads().then((_) {}, onError: (_) {}));

  // Counted plays are written when the app leaves the screen: the system may
  // end it in the background without telling.
  _lifecycle = AppLifecycleListener(
    onHide: () => unawaited(container.read(playHistoryProvider).flush()),
  );

  // A new GitHub release, offered a few seconds after launch (not over the
  // onboarding). Releases carry an Android package only, so not on iPhone.
  if (!Onboarding.pending && !onIPhone) checkForUpdateOnStart();
}

class FlipsideApp extends ConsumerWidget {
  const FlipsideApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeProvider);
    final appearance = ref.watch(appearanceProvider);
    final dynamicAccent = ref.watch(accentProvider);
    final accentColor = appearance.accentMode == AccentMode.fixed
        ? appearance.fixedAccent
        : dynamicAccent;
    NeuTheme.depth = appearance.depth;
    MotionLevel.chosen = appearance.motion;
    ScreenShape.setHighRefresh(appearance.highRefresh);
    // Background tint / AMOLED: must be set before the themes are built.
    NeuTheme.applyPalette(tint: appearance.tint, amoled: appearance.amoled, artwork: dynamicAccent);

    return MaterialApp.router(
      title: 'Flipside',
      theme: AppTheme.lightTheme(accentColor),
      darkTheme: AppTheme.darkTheme(accentColor),
      themeMode: themeMode,
      // No theme tween: interpolating ThemeData rebuilds every widget that
      // reads the theme on every frame, which stalled each track change
      // (the accent follows the artwork).
      themeAnimationDuration: Duration.zero,
      routerConfig: AppRouter.router,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            disableAnimations: media.disableAnimations || appearance.motion != MotionLevel.full,
          ),
          child: LaunchIntro(child: child ?? const SizedBox.shrink()),
        );
      },
      debugShowCheckedModeBanner: false,
    );
  }
}
