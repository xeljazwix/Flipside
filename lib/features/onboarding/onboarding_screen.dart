import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/stream_service.dart';
import '../../core/auth/auth_service.dart';
import '../../core/auth/spotify_auth_notifier.dart';
import '../../core/models/music_models.dart';
import '../../core/networking/app_router.dart';
import '../../core/onboarding/onboarding.dart';
import '../../core/player/playback_settings.dart';
import '../../core/sources/music_source_provider.dart';
import '../../core/theme/appearance_provider.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/theme/theme_provider.dart';
import '../../core/ui/kit/common.dart';
import '../../core/ui/kit/flipside_mark.dart';
import '../../core/ui/kit/motion.dart';
import '../../core/ui/kit/source_badge.dart';
import '../../core/ui/widgets/neu_button.dart';
import '../../core/ui/widgets/neu_container.dart';
import '../../core/ui/widgets/neu_switch.dart';
import '../auth/connect_flows.dart';
import '../settings/backup_flow.dart';
import '../settings/providers/settings_provider.dart';
import '../settings/widgets/style_picker.dart';
import 'live_preview.dart';

enum _Step { welcome, start, look, player, listening, accounts, done }

/// The first-launch onboarding (see [Onboarding] for when it shows).
///
/// New listeners pick their look (with a live preview), their player, how
/// they listen, and sign in. Listeners with a backup restore it and go
/// straight to signing in, since backups hold no sign-ins. Every choice is
/// saved as it is made, through the same providers as Settings, so leaving
/// halfway keeps what was picked.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  _Step _step = _Step.welcome;
  bool _restored = false;
  bool _restoring = false;

  List<_Step> get _path => _restored
      ? const [_Step.welcome, _Step.start, _Step.accounts, _Step.done]
      : _Step.values;

  int get _index => _path.indexOf(_step);

  void _go(_Step s) {
    if (s == _step) return;
    HapticFeedback.selectionClick();
    setState(() => _step = s);
  }

  void _next() => _go(_path[_index + 1]);

  void _back() {
    if (_index > 0) _go(_path[_index - 1]);
  }

  void _startFresh() {
    setState(() => _restored = false);
    _go(_Step.look);
  }

  Future<void> _restore() async {
    if (_restoring) return;
    setState(() => _restoring = true);
    final ok = await restoreBackupFromFile(context, ref);
    if (!mounted) return;
    setState(() {
      _restoring = false;
      if (ok) _restored = true;
    });
    if (ok) _go(_Step.accounts);
  }

  Future<void> _finish() async {
    HapticFeedback.mediumImpact();
    await Onboarding.finish();
    AppRouter.router.go(AppRouter.home);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: NeuTheme.background(context),
      body: PopScope(
        canPop: _step == _Step.welcome,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _Progress(
                visible: _step != _Step.welcome && _step != _Step.done,
                // The welcome page is not counted.
                count: _path.length - 2,
                index: _index - 1,
              ),
              Expanded(
                // Pages fade out softly where they scroll under the buttons.
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (r) => LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black,
                      Colors.black,
                      Colors.black.withAlpha(0),
                    ],
                    stops: [0, 1 - 28 / r.height.clamp(28, double.infinity), 1],
                  ).createShader(r),
                  child: AnimatedSwitcher(
                  duration: NeuTheme.animSlow,
                  switchInCurve: NeuTheme.animCurve,
                  switchOutCurve: NeuTheme.animCurve,
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topCenter,
                    children: [...previous, ?current],
                  ),
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, 0.03), end: Offset.zero).animate(a),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(key: ValueKey(_step), child: _page()),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 16 + bottom),
                child: _bottomBar(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _page() => switch (_step) {
        _Step.welcome => const _WelcomePage(),
        _Step.start => _StartPage(
            onNew: _startFresh,
            onRestore: _restore,
            restoring: _restoring,
          ),
        _Step.look => const _LookPage(),
        _Step.player => const _PlayerPage(),
        _Step.listening => const _ListeningPage(),
        _Step.accounts => _AccountsPage(restored: _restored),
        _Step.done => const _DonePage(),
      };

  Widget _bottomBar() {
    final connected = ref.watch(authProvider.select((s) => s.isSignedIn)) ||
        ref.watch(spotifyAuthProvider.select((s) => s.isAuthenticated));
    final Widget bar = switch (_step) {
      _Step.welcome => NeuButton.accent(
          key: const ValueKey('start'),
          expanded: true,
          borderRadius: 22,
          onPressed: _next,
          child: const Text('Get started'),
        ),
      _Step.done => NeuButton.accent(
          key: const ValueKey('finish'),
          expanded: true,
          borderRadius: 22,
          onPressed: _finish,
          child: const Text('Start listening'),
        ),
      _Step.start => Row(
          key: const ValueKey('back-only'),
          children: [
            NeuButton(borderRadius: 22, onPressed: _back, child: const Text('Back')),
          ],
        ),
      _ => Row(
          key: const ValueKey('back-next'),
          children: [
            NeuButton(borderRadius: 22, onPressed: _back, child: const Text('Back')),
            const SizedBox(width: 14),
            Expanded(
              child: NeuButton.accent(
                expanded: true,
                borderRadius: 22,
                onPressed: _next,
                child: AnimatedSwitcher(
                  duration: NeuTheme.animFast,
                  child: Text(
                    _step == _Step.accounts && !connected ? 'Skip for now' : 'Continue',
                    key: ValueKey(_step == _Step.accounts && !connected),
                  ),
                ),
              ),
            ),
          ],
        ),
    };
    return AnimatedSwitcher(duration: NeuTheme.animDuration, child: bar);
  }
}

/// Dots for the steps, the current one a wider accent pill.
class _Progress extends StatelessWidget {
  final bool visible;
  final int count;
  final int index;
  const _Progress({required this.visible, required this.count, required this.index});

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: NeuTheme.animDuration,
      child: SizedBox(
        height: 40,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: NeuTheme.animDuration,
                curve: NeuTheme.springCurve,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: i == index ? 26 : 8,
                height: 8,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  color: i <= index ? accent : NeuTheme.divider(context),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A step's scrolling page: a small label, the title and a line of text,
/// then the step's own content, each part sliding in after the last.
class _StepPage extends StatelessWidget {
  final String label;
  final String title;
  final String text;
  final List<Widget> children;
  const _StepPage({
    required this.label,
    required this.title,
    required this.text,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        FadeSlideIn(child: Text(label, style: NeuTheme.label(context))),
        const SizedBox(height: 10),
        FadeSlideIn(
          index: 1,
          child: Text(title, style: NeuTheme.display(context, size: 26, letterSpacing: 0.8)),
        ),
        const SizedBox(height: 10),
        FadeSlideIn(
          index: 2,
          child: Text(text, style: NeuTheme.body(context, size: 15, color: NeuTheme.onSurfaceVariant(context))),
        ),
        const SizedBox(height: 24),
        for (var i = 0; i < children.length; i++)
          FadeSlideIn(index: 3 + i, child: children[i]),
      ],
    );
  }
}

/// A neumorphic group of settings.
class _Card extends StatelessWidget {
  final List<Widget> children;
  const _Card({required this.children});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: NeuContainer(
        borderRadius: 26,
        distance: 6,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  final String? trailing;
  const _Label(this.text, {this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(child: Text(text, style: NeuTheme.label(context))),
          if (trailing != null)
            AnimatedSwitcher(
              duration: NeuTheme.animFast,
              child: Text(trailing!,
                  key: ValueKey(trailing),
                  style: NeuTheme.caption(context, size: 12.5)),
            ),
        ],
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _Toggle({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: () {
        HapticFeedback.selectionClick();
        onChanged(!value);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 22, color: value ? NeuTheme.accentColor(context) : NeuTheme.onSurfaceVariant(context)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: NeuTheme.body(context, size: 15, weight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: NeuTheme.caption(context, size: 12.5)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            NeuSwitch(
              value: value,
              onChanged: (v) {
                HapticFeedback.selectionClick();
                onChanged(v);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Caption extends StatelessWidget {
  final String text;
  const _Caption(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: AnimatedSwitcher(
        duration: NeuTheme.animFast,
        child: Text(text,
            key: ValueKey(text),
            style: NeuTheme.caption(context, size: 12.5)),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Pages

class _WelcomePage extends StatelessWidget {
  const _WelcomePage();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const FadeSlideIn(
              child: Breathing(child: FlipsideMark(size: 150)),
            ),
            const SizedBox(height: 40),
            FadeSlideIn(
              index: 1,
              child: Text('WELCOME TO', style: NeuTheme.label(context)),
            ),
            const SizedBox(height: 10),
            FadeSlideIn(
              index: 2,
              child: Text('FLIPSIDE',
                  style: NeuTheme.display(context, size: 36, letterSpacing: 3)),
            ),
            const SizedBox(height: 16),
            FadeSlideIn(
              index: 3,
              child: Text(
                'YouTube Music, softly. Take a minute to make it yours: '
                'pick a look, choose how you listen and sign in.',
                textAlign: TextAlign.center,
                style: NeuTheme.body(context, size: 15.5, color: NeuTheme.onSurfaceVariant(context)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StartPage extends StatelessWidget {
  final VoidCallback onNew;
  final VoidCallback onRestore;
  final bool restoring;
  const _StartPage({required this.onNew, required this.onRestore, required this.restoring});

  @override
  Widget build(BuildContext context) {
    return _StepPage(
      label: 'GETTING STARTED',
      title: 'NEW HERE?',
      text: 'Start fresh, or bring your settings back from a Flipside backup file.',
      children: [
        _ChoiceCard(
          icon: Icons.waving_hand_rounded,
          title: "I'm new to Flipside",
          text: 'Pick your look, your player and how you listen, then sign in.',
          onTap: onNew,
        ),
        const SizedBox(height: 18),
        _ChoiceCard(
          icon: Icons.settings_backup_restore_rounded,
          title: 'I have a backup',
          text: restoring
              ? 'Opening your files…'
              : 'Bring back your look, equalizer, searches and Sonar chats from a backup file.',
          onTap: onRestore,
        ),
      ],
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  final VoidCallback onTap;
  const _ChoiceCard({
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    return Pressable(
      onTap: onTap,
      child: NeuContainer(
        borderRadius: 26,
        distance: 8,
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            NeuContainer(
              width: 54,
              height: 54,
              borderRadius: 27,
              isInset: true,
              child: Icon(icon, color: accent, size: 26),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: NeuTheme.body(context, size: 16.5, weight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  AnimatedSwitcher(
                    duration: NeuTheme.animFast,
                    child: Text(text,
                        key: ValueKey(text),
                        style: NeuTheme.caption(context, size: 13).copyWith(height: 1.4)),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, color: NeuTheme.onSurfaceVariant(context)),
          ],
        ),
      ),
    );
  }
}

class _LookPage extends ConsumerWidget {
  const _LookPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(appearanceProvider);
    final lookN = ref.read(appearanceProvider.notifier);
    final mode = ref.watch(themeProvider);
    final tint = look.tint.clamp(0, NeuTheme.tints.length - 1);

    return _StepPage(
      label: 'APPEARANCE',
      title: 'YOUR LOOK',
      text: 'Everything here changes as you tap. You can fine-tune it later in '
          'Settings, under Appearance.',
      children: [
        const Center(child: LivePreview(height: 300)),
        const SizedBox(height: 26),
        _Card(children: [
          const _Label('THEME'),
          NeuTabs(
            margin: EdgeInsets.zero,
            labels: const ['System', 'Light', 'Dark'],
            index: switch (mode) {
              ThemeMode.light => 1,
              ThemeMode.dark => 2,
              _ => 0,
            },
            onChanged: (v) => ref
                .read(themeProvider.notifier)
                .setTheme([ThemeMode.system, ThemeMode.light, ThemeMode.dark][v]),
          ),
          const SizedBox(height: 8),
          _Toggle(
            icon: Icons.contrast_rounded,
            title: 'AMOLED black',
            subtitle: 'Pure black background in dark mode',
            value: look.amoled,
            onChanged: (v) => lookN.update((s) => s.copyWith(amoled: v)),
          ),
        ]),
        _Card(children: [
          _Label('BACKGROUND TINT', trailing: NeuTheme.tints[tint].$1),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (var i = 0; i < NeuTheme.tints.length; i++)
                _TintSwatch(
                  light: NeuTheme.tints[i].$2,
                  dark: NeuTheme.tints[i].$3,
                  selected: tint == i,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    lookN.update((s) => s.copyWith(tint: i));
                  },
                ),
            ],
          ),
        ]),
        _Card(children: [
          _Toggle(
            icon: Icons.palette_outlined,
            title: 'Color from artwork',
            subtitle: 'The accent follows the song that is playing',
            value: look.accentMode == AccentMode.dynamic,
            onChanged: (v) => lookN.update(
                (s) => s.copyWith(accentMode: v ? AccentMode.dynamic : AccentMode.fixed)),
          ),
          AnimatedSize(
            duration: NeuTheme.animDuration,
            curve: NeuTheme.animCurve,
            child: look.accentMode == AccentMode.fixed
                ? Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 4),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final c in NeuTheme.accentPresets)
                          _AccentSwatch(
                            color: c,
                            selected: look.fixedAccent.toARGB32() == c.toARGB32(),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              lookN.update((s) => s.copyWith(fixedAccent: c));
                            },
                          ),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          const SizedBox(height: 4),
          _Toggle(
            icon: Icons.blur_on_rounded,
            title: 'Glass navigation',
            subtitle: 'Frosted glass under the nav bar and mini player',
            value: look.glassChrome,
            onChanged: (v) => lookN.update((s) => s.copyWith(glassChrome: v)),
          ),
        ]),
      ],
    );
  }
}

class _TintSwatch extends StatelessWidget {
  final Color light;
  final Color dark;
  final bool selected;
  final VoidCallback onTap;
  const _TintSwatch({
    required this.light,
    required this.dark,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return NeuContainer(
      width: 44,
      height: 44,
      borderRadius: 22,
      isPressed: selected,
      onTap: onTap,
      padding: const EdgeInsets.all(7),
      child: AnimatedContainer(
        duration: NeuTheme.animFast,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? NeuTheme.accentColor(context) : NeuTheme.divider(context),
            width: selected ? 2 : 1,
          ),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [light, light, dark, dark],
            stops: const [0, 0.5, 0.5, 1],
          ),
        ),
      ),
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  const _AccentSwatch({required this.color, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return NeuContainer(
      width: 44,
      height: 44,
      borderRadius: 22,
      isPressed: selected,
      onTap: onTap,
      padding: const EdgeInsets.all(8),
      child: AnimatedContainer(
        duration: NeuTheme.animFast,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: AnimatedOpacity(
          opacity: selected ? 1 : 0,
          duration: NeuTheme.animFast,
          child: Icon(Icons.check_rounded, size: 16, color: NeuTheme.onAccentColor(context)),
        ),
      ),
    );
  }
}

class _PlayerPage extends ConsumerWidget {
  const _PlayerPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(appearanceProvider);
    final lookN = ref.read(appearanceProvider.notifier);
    return _StepPage(
      label: 'PLAYER',
      title: 'YOUR PLAYER',
      text: 'Pick how the full player and the mini player look. The previews use '
          'the colors you just chose.',
      children: [
        _Card(children: [
          _Label('PLAYER STYLE', trailing: playerStyleLabel(look.playerStyle)),
          StylePicker<PlayerStyle>(
            values: PlayerStyle.values,
            selected: look.playerStyle,
            label: playerStyleLabel,
            preview: (v, accent, bg, ink) => PlayerStylePreview(v, accent, bg, ink),
            onChanged: (v) => lookN.update((s) => s.copyWith(playerStyle: v)),
          ),
        ]),
        _Card(children: [
          _Label('MINI PLAYER', trailing: miniStyleLabel(look.miniPlayerStyle)),
          StylePicker<MiniPlayerStyle>(
            values: MiniPlayerStyle.values,
            selected: look.miniPlayerStyle,
            label: miniStyleLabel,
            preview: (v, accent, bg, ink) => MiniStylePreview(v, accent, bg, ink),
            onChanged: (v) => lookN.update((s) => s.copyWith(miniPlayerStyle: v)),
          ),
        ]),
        _Card(children: [
          _Toggle(
            icon: Icons.swipe_rounded,
            title: 'Swipe the cover to skip',
            subtitle: 'Swipe left or right on the artwork for the next or last song',
            value: look.swipeToSkip,
            onChanged: (v) => lookN.update((s) => s.copyWith(swipeToSkip: v)),
          ),
          _Toggle(
            icon: Icons.favorite_border_rounded,
            title: 'Double-tap to like',
            subtitle: 'Double-tap the artwork to like the song',
            value: look.doubleTapLike,
            onChanged: (v) => lookN.update((s) => s.copyWith(doubleTapLike: v)),
          ),
        ]),
      ],
    );
  }
}

class _ListeningPage extends ConsumerWidget {
  const _ListeningPage();

  static const _wifi = [AudioQuality.medium, AudioQuality.high, AudioQuality.best, AudioQuality.max];
  static const _mobile = [AudioQuality.low, AudioQuality.medium, AudioQuality.high, AudioQuality.best];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(homeSourceProvider);
    final settings = ref.watch(settingsProvider);
    final pb = ref.watch(playbackSettingsProvider);
    final pbN = ref.read(playbackSettingsProvider.notifier);
    final look = ref.watch(appearanceProvider);

    int indexIn(List<AudioQuality> list, AudioQuality q) {
      final i = list.indexOf(q);
      return i >= 0 ? i : (q.index > list.last.index ? list.length - 1 : 0);
    }

    return _StepPage(
      label: 'LISTENING',
      title: 'HOW YOU LISTEN',
      text: 'Sensible defaults are already set. Change what you like; it is all in '
          'Settings later.',
      children: [
        _Card(children: [
          const _Label('HOME FEED'),
          NeuTabs(
            margin: EdgeInsets.zero,
            labels: const ['Both', 'YouTube', 'Spotify'],
            index: source.index,
            onChanged: (v) => ref.read(homeSourceProvider.notifier).set(HomeSource.values[v]),
          ),
          _Caption(switch (source) {
            HomeSource.meshed => 'YouTube Music and Spotify mixed in one feed',
            HomeSource.youtube => 'Only YouTube Music',
            HomeSource.spotify => 'Only Spotify (needs Spotify connected)',
          }),
        ]),
        _Card(children: [
          const _Label('QUALITY ON WI-FI'),
          NeuTabs(
            margin: EdgeInsets.zero,
            labels: const ['Normal', 'High', 'Best', 'Max'],
            index: indexIn(_wifi, settings.audioQuality),
            onChanged: (v) => ref.read(settingsProvider.notifier).setAudioQuality(_wifi[v]),
          ),
          _Caption(AppSettings.qualityLabel(settings.audioQuality)),
          const SizedBox(height: 18),
          const _Label('QUALITY ON MOBILE DATA'),
          NeuTabs(
            margin: EdgeInsets.zero,
            labels: const ['Low', 'Normal', 'High', 'Best'],
            index: indexIn(_mobile, pb.mobileQuality),
            onChanged: (v) => pbN.update((s) => s.copyWith(mobileQuality: _mobile[v])),
          ),
          _Caption(AppSettings.qualityLabel(pb.mobileQuality)),
        ]),
        _Card(children: [
          _Toggle(
            icon: Icons.explicit_outlined,
            title: 'Hide explicit songs',
            subtitle: 'Leave out songs marked explicit, and pick clean versions',
            value: pb.hideExplicit,
            onChanged: (v) => pbN.update((s) => s.copyWith(hideExplicit: v)),
          ),
          _Toggle(
            icon: Icons.animation_rounded,
            title: 'Motion artwork on mobile data',
            subtitle: 'Covers that move, with a lighter stream off Wi-Fi',
            value: look.animatedArtworkOnMobile,
            onChanged: (v) =>
                ref.read(appearanceProvider.notifier).update((s) => s.copyWith(animatedArtworkOnMobile: v)),
          ),
        ]),
      ],
    );
  }
}

class _AccountsPage extends ConsumerWidget {
  final bool restored;
  const _AccountsPage({required this.restored});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final yt = ref.watch(authProvider);
    final sp = ref.watch(spotifyAuthProvider);
    return _StepPage(
      label: 'ACCOUNTS',
      title: 'SIGN IN',
      text: 'Optional. Signing in brings your playlists, likes and mixes. Flipside '
          'talks to each service directly; nothing goes through a Flipside server.',
      children: [
        if (restored)
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: NeuContainer(
              borderRadius: 22,
              isInset: true,
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(Icons.check_circle_rounded, color: NeuTheme.accentColor(context)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Settings restored. Backups hold no sign-ins, so connect your '
                      'accounts again here.',
                      style: NeuTheme.body(context, size: 13.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        _AccountCard(
          source: FlipSource.youtube,
          name: 'YouTube Music',
          text: 'Your library, likes, history and mixes. Plays count in your history.',
          connected: yt.isSignedIn,
          busy: yt.isLoading,
          account: yt.accountName,
          onConnect: () => connectYouTube(context, ref),
        ),
        const SizedBox(height: 18),
        _AccountCard(
          source: FlipSource.spotify,
          name: 'Spotify',
          text: 'Your playlists, saved albums and Home, read-only. Songs play through '
              'their YouTube Music match.',
          connected: sp.isAuthenticated,
          busy: sp.isLoading,
          account: sp.accountName,
          onConnect: () => connectSpotify(context, ref),
        ),
      ],
    );
  }
}

class _AccountCard extends StatelessWidget {
  final FlipSource source;
  final String name;
  final String text;
  final bool connected;
  final bool busy;
  final String? account;
  final VoidCallback onConnect;
  const _AccountCard({
    required this.source,
    required this.name,
    required this.text,
    required this.connected,
    required this.busy,
    required this.account,
    required this.onConnect,
  });

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    return NeuContainer(
      borderRadius: 26,
      distance: 8,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ServiceLogo(source: source, size: 34),
              const SizedBox(width: 14),
              Expanded(
                child: Text(name, style: NeuTheme.body(context, size: 17, weight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(text, style: NeuTheme.caption(context, size: 13).copyWith(height: 1.4)),
          const SizedBox(height: 16),
          AnimatedSwitcher(
            duration: NeuTheme.animDuration,
            child: connected
                ? Row(
                    key: const ValueKey('on'),
                    children: [
                      Icon(Icons.check_circle_rounded, color: accent, size: 22),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          account == null || account!.isEmpty ? 'Connected' : 'Connected as $account',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.body(context, size: 14.5, weight: FontWeight.w600, color: accent),
                        ),
                      ),
                    ],
                  )
                : NeuButton.accent(
                    key: ValueKey('off$busy'),
                    expanded: true,
                    borderRadius: 18,
                    onPressed: busy ? null : onConnect,
                    child: Text(busy ? 'Checking…' : 'Connect $name'),
                  ),
          ),
        ],
      ),
    );
  }
}

class _DonePage extends StatelessWidget {
  const _DonePage();

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: NeuTheme.animSlow,
              curve: NeuTheme.springCurve,
              builder: (context, t, child) => Transform.scale(scale: 0.6 + 0.4 * t, child: child),
              child: NeuContainer(
                width: 112,
                height: 112,
                borderRadius: 56,
                distance: 10,
                child: Icon(Icons.check_rounded, size: 56, color: accent),
              ),
            ),
            const SizedBox(height: 32),
            FadeSlideIn(
              index: 1,
              child: Text("YOU'RE ALL SET",
                  textAlign: TextAlign.center,
                  style: NeuTheme.display(context, size: 28, letterSpacing: 1)),
            ),
            const SizedBox(height: 12),
            FadeSlideIn(
              index: 2,
              child: Text(
                'Everything you picked is saved, and lives in Settings with much more.',
                textAlign: TextAlign.center,
                style: NeuTheme.body(context, size: 15, color: NeuTheme.onSurfaceVariant(context)),
              ),
            ),
            const SizedBox(height: 28),
            const FadeSlideIn(
              index: 3,
              child: _Tip(
                icon: Icons.mic_none_rounded,
                text: 'Hold the round orb next to the nav to name a song playing around you.',
              ),
            ),
            const FadeSlideIn(
              index: 4,
              child: _Tip(
                icon: Icons.forum_outlined,
                text: 'Tap the orb for Sonar, the assistant. Add a free API key in '
                    'Settings, under Assistant.',
              ),
            ),
            const FadeSlideIn(
              index: 5,
              child: _Tip(
                icon: Icons.settings_backup_restore_rounded,
                text: 'Save a backup in Settings to take your setup to a new phone.',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Tip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NeuContainer(
            width: 40,
            height: 40,
            borderRadius: 20,
            isInset: true,
            child: Icon(icon, size: 20, color: NeuTheme.accentColor(context)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text(text, style: NeuTheme.body(context, size: 14)),
            ),
          ),
        ],
      ),
    );
  }
}
