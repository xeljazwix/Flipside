// Drives the real app in the iPhone simulator (tools/simulator_run.sh). Local
// playback must work; what needs YouTube is only reported, since it often
// turns away the build machines' addresses.
import 'dart:async';

import 'package:flipside/core/api/youtube_music_service.dart';
import 'package:flipside/core/models/music_models.dart';
import 'package:flipside/core/networking/app_router.dart';
import 'package:flipside/core/player/audio_native.dart';
import 'package:flipside/core/player/audio_output.dart';
import 'package:flipside/core/player/playback_settings.dart';
import 'package:flipside/core/player/player_provider.dart';
import 'package:flipside/core/recap/play_log.dart';
import 'package:flipside/core/recap/recap.dart';
import 'package:flipside/core/recap/recap_provider.dart';
import 'package:flipside/core/support/app_info.dart';
import 'package:flipside/core/theme/app_icon.dart';
import 'package:flipside/core/ui/screen_shape.dart';
import 'package:flipside/features/recap/recap_story.dart';
import 'package:flipside/main.dart' as app;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

const sounds = String.fromEnvironment('SOUNDS');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  void note(String s) => print('NOTE $s');

  testWidgets('the app on an iPhone', (t) async {
    Future<void> wait(int seconds) async {
      for (var i = 0; i < seconds * 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(String name) async {
      await wait(1);
      print('SHOT $name');
      await wait(3);
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('onboarding.state', 'done');
    app.main();
    await wait(12);
    await shot('home');
    final scope = ProviderScope.containerOf(t.element(find.byType(app.FlipsideApp)));

    // Native channels.
    final info = await AppInfo.load();
    note(info.describe().replaceAll('\n', ', '));
    expect(info.ios, isNotEmpty);
    note('corner radius ${ScreenShape.cornerRadius}');
    note('metered ${await AudioNative.isMetered()}, volume ${await AudioNative.getVolume()}');
    note('output ${scope.read(audioOutputProvider).current.name}');
    const auth = MethodChannel('com.flipside/auth');
    expect(await auth.invokeMethod<String>('getCookies', {'url': 'https://music.youtube.com'}),
        isA<String>());
    note('icon ${scope.read(appIconProvider).name}');

    // Where sound starts and ends in a file.
    final bounds = await AudioNative.analyzeSilence('file://$sounds/song.m4a',
        duration: const Duration(seconds: 29));
    note('silence ${bounds?.start} ${bounds?.end}');
    expect(bounds, isNotNull);
    expect(bounds!.start.inMilliseconds, closeTo(2000, 200));
    expect(bounds.end.inMilliseconds, closeTo(26000, 250));

    // Playback, with the effects switched on in the middle.
    final player = AudioPlayer(
        handleInterruptions: false,
        handleAudioSessionActivation: false,
        useProxyForRequestHeaders: false);
    for (final file in ['song.m4a', 'song.flac']) {
      final length = await player.setAudioSource(AudioSource.uri(Uri.file('$sounds/$file')));
      note('$file length $length');
      expect(length!.inMilliseconds, closeTo(29000, 200));
      unawaited(player.play());
      await wait(3);
      final a = player.position;
      await player.setFlipsideFx(
          enabled: true, gainDb: -3, left: [1000, 6, 1], right: [1000, 6, 1]);
      await wait(3);
      final b = player.position;
      note('$file at $a, with effects at $b');
      expect(a, greaterThan(const Duration(milliseconds: 1500)));
      expect(b - a, greaterThan(const Duration(milliseconds: 1800)));
      await player.setFlipsideFx(enabled: false);
      await player.stop();
    }
    await player.dispose();

    // Recap from a play log.
    final log = scope.read(playLogProvider);
    for (var i = 0; i < 24; i++) {
      log.add(PlayEvent(
        id: 's${i % 5}',
        title: ['Paper Boats', 'حبيبي يا نور العين', 'Glass', 'Slow Tide', 'Ember'][i % 5],
        artist: ['Test Artist', 'عمرو دياب', 'Ivy', 'Marlow', 'Junia'][i % 5],
        at: DateTime.now().toUtc().subtract(Duration(minutes: 5 * i)),
        listened: 200,
        duration: 210,
      ));
    }
    await log.flush();
    scope.read(playLogRevisionProvider.notifier).state++;
    unawaited(AppRouter.router.push(AppRouter.recap));
    await shot('recap');
    AppRouter.back();
    await wait(1);
    final now = wallOf(DateTime.now());
    final recap = await scope.read(recapProvider(RecapPeriod.containing(RecapKind.week, now)).future);
    unawaited(openRecapStory(recap, summary: true));
    await shot('story');
    AppRouter.rootNavigatorKey.currentState!.pop();
    await wait(1);

    // YouTube Music through the app's own player.
    try {
      final found = await YouTubeMusicService.instance.searchSongs('Daft Punk Get Lucky', limit: 5);
      note('search found ${found.length}');
      final notifier = scope.read(playerProvider.notifier);
      scope.read(playbackSettingsProvider.notifier).update((s) => s.copyWith(eqEnabled: true, bass: 0.4));
      unawaited(notifier.playTrack(found.first));
      for (var i = 0; i < 20; i++) {
        await wait(2);
        if (scope.read(playerProvider).position > const Duration(seconds: 6)) break;
      }
      final s = scope.read(playerProvider);
      note('YOUTUBE ${s.currentTrack?.title}: position ${s.position}, length ${s.duration} '
          '(listed ${found.first.duration}), ${s.activeStream?.codecLabel} ${s.activeStream?.kbps} kbps, '
          'queue ${s.queue.length}, error ${s.error}');
      await shot('playing');
      if (s.position > Duration.zero) {
        await notifier.skipNext();
        await wait(12);
        final n = scope.read(playerProvider);
        note('NEXT ${n.currentTrack?.title}: position ${n.position}, playing ${n.isPlaying}');
        note('recent ${scope.read(recentSongsProvider).map((FlipTrack t) => t.title).toList()}');
      }
    } catch (e) {
      note('YOUTUBE failed: $e');
    }
    unawaited(AppRouter.router.push('/settings/audio'));
    await shot('audio');
    AppRouter.back();
    AppRouter.selectTab(2);
    await shot('library');
  }, timeout: const Timeout(Duration(minutes: 8)));
}
