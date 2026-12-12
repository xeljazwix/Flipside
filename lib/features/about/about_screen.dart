import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/networking/app_router.dart';
import '../../core/support/app_info.dart';
import '../../core/support/contributors.dart';
import '../../core/support/links.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/artwork.dart';
import '../../core/ui/kit/detail_scaffold.dart';
import '../../core/ui/kit/flipside_mark.dart';
import '../../core/ui/kit/motion.dart';
import '../../core/ui/kit/skeleton.dart';
import '../../core/ui/kit/social_logo.dart';
import '../../core/ui/widgets/neu_button.dart';
import '../../core/ui/widgets/neu_container.dart';
import 'about_widgets.dart';

class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(appInfoProvider).valueOrNull;
    var i = 0;

    return DetailScaffold(
      title: 'About',
      slivers: [
        const SliverToBoxAdapter(child: AboutHeader('ABOUT')),
        SliverToBoxAdapter(child: AboutBlock(index: i++, child: _AppCard(info: info))),
        SliverToBoxAdapter(
            child: AboutBlock(index: i++, label: 'DEVELOPER', child: const _DeveloperCard())),
        SliverToBoxAdapter(
          child: AboutBlock(index: i++, label: 'SUPPORT FLIPSIDE', child: const _SponsorCard()),
        ),
        SliverToBoxAdapter(
          child: AboutBlock(
            index: i++,
            label: 'COMMUNITY',
            child: AboutCard(children: [
              AboutRow(
                leading: const SocialLogo(social: Social.discord, size: 24),
                title: 'Discord server',
                subtitle: 'Chat, ask questions, share ideas',
                onTap: () => openLink(context, Links.discord),
              ),
              AboutRow(
                leading: const SocialLogo(social: Social.github, size: 24),
                title: 'Source code',
                subtitle: Links.repo,
                onTap: () => openLink(context, Links.repoUrl),
              ),
            ]),
          ),
        ),
        SliverToBoxAdapter(
          child: AboutBlock(index: i++, label: 'CONTRIBUTORS', child: const _ContributorsCard()),
        ),
        SliverToBoxAdapter(
          child: AboutBlock(
            index: i++,
            label: 'APP',
            child: AboutCard(children: [
              AboutRow(
                leading: const AboutIcon(Icons.system_update_rounded),
                title: 'Updates and changelog',
                subtitle: 'Check for a new version, see what changed',
                onTap: () => AppRouter.router.push(AppRouter.updates),
              ),
              AboutRow(
                leading: const AboutIcon(Icons.bug_report_outlined),
                title: 'Report a bug',
                subtitle: 'Opens a GitHub issue with your device and log',
                onTap: () => AppRouter.router.push('${AppRouter.report}?kind=bug'),
              ),
              AboutRow(
                leading: const AboutIcon(Icons.lightbulb_outline_rounded),
                title: 'Send feedback',
                subtitle: 'Ideas and suggestions',
                onTap: () => AppRouter.router.push('${AppRouter.report}?kind=feedback'),
              ),
              AboutRow(
                leading: const AboutIcon(Icons.favorite_outline_rounded),
                title: 'Credits and licenses',
                subtitle: 'The projects and services Flipside builds on',
                onTap: () => AppRouter.router.push(AppRouter.credits),
              ),
              AboutRow(
                leading: const AboutIcon(Icons.shield_outlined),
                title: 'Privacy',
                subtitle: 'No accounts, no tracking, no Flipside server',
                onTap: () => AppRouter.router.push(AppRouter.privacy),
              ),
            ]),
          ),
        ),
        SliverToBoxAdapter(
          child: FadeSlideIn(
            index: i++,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(32, 0, 32, 8),
              child: Text(
                'Free and open source under the MIT License. Flipside is an '
                'independent project and is not affiliated with YouTube, Google '
                'or Spotify.',
                textAlign: TextAlign.center,
                style: NeuTheme.caption(context, size: 12),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AppCard extends StatelessWidget {
  final AppInfo? info;
  const _AppCard({required this.info});

  @override
  Widget build(BuildContext context) {
    return NeuContainer(
      borderRadius: 28,
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
      child: Center(
        child: Column(
          children: [
            const FlipsideLogo(markSize: 52),
            const SizedBox(height: 14),
            Text('YouTube Music, softly',
                style: NeuTheme.body(context, size: 14, weight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(
              info == null ? ' ' : 'Version ${info!.versionLabel}',
              style: NeuTheme.caption(context, size: 12.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeveloperCard extends StatelessWidget {
  const _DeveloperCard();

  @override
  Widget build(BuildContext context) {
    final surface = NeuTheme.surface(context);
    return NeuContainer(
      borderRadius: 28,
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: NeuTheme.insetDecoration(surface, radius: 40),
                child: const Artwork.square(
                  Links.developerAvatar,
                  size: 64,
                  circle: true,
                  placeholderIcon: Icons.person_rounded,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(Links.developerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NeuTheme.body(context, size: 19, weight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text('Creator and developer',
                        style: NeuTheme.caption(context, size: 13)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _SocialPill(
                  social: Social.x,
                  label: Links.xHandle,
                  onTap: () => openLink(context, Links.x),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _SocialPill(
                  social: Social.github,
                  label: Links.owner,
                  onTap: () => openLink(context, Links.githubProfile),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SocialPill extends StatelessWidget {
  final Social social;
  final String label;
  final VoidCallback onTap;
  const _SocialPill({required this.social, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return NeuButton(
      onPressed: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      borderRadius: 23,
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SocialLogo(social: social, size: 18),
            const SizedBox(width: 8),
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NeuTheme.body(context, size: 13.5, weight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}

class _SponsorCard extends StatelessWidget {
  const _SponsorCard();

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    return NeuContainer(
      borderRadius: 28,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: NeuTheme.insetDecoration(NeuTheme.surface(context), radius: 23),
                child: Breathing(
                  child: Icon(Icons.favorite_rounded, color: accent, size: 22),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Flipside is free, with no ads. If you enjoy it, you can help '
                  'keep it going on GitHub Sponsors.',
                  style: NeuTheme.caption(context, size: 13).copyWith(height: 1.4),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          NeuButton.accent(
            expanded: true,
            height: 48,
            borderRadius: 24,
            onPressed: () => openLink(context, Links.sponsors),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SocialLogo(
                    social: Social.github,
                    size: 18,
                    color: NeuTheme.onAccentColor(context),
                  ),
                  const SizedBox(width: 10),
                  const Text('Sponsor on GitHub'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ContributorsCard extends ConsumerWidget {
  const _ContributorsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(contributorsProvider);
    final Widget body = state.when(
      loading: () => const _ContributorSkeleton(),
      error: (_, _) => _retry(context, ref),
      data: (s) => switch (s) {
        ContributorsLoaded(:final people) when people.isNotEmpty => _grid(context, people),
        ContributorsFailed() => _retry(context, ref),
        _ => _invite(context),
      },
    );
    return NeuContainer(
      borderRadius: 26,
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
      child: AnimatedSize(
        duration: NeuTheme.animDuration,
        curve: NeuTheme.animCurve,
        alignment: Alignment.topCenter,
        child: AnimatedSwitcher(duration: NeuTheme.animDuration, child: body),
      ),
    );
  }

  Widget _grid(BuildContext context, List<Contributor> people) {
    return Column(
      key: const ValueKey('grid'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Thank you to everyone who helped build Flipside.',
            textAlign: TextAlign.center, style: NeuTheme.caption(context, size: 13)),
        const SizedBox(height: 16),
        LayoutBuilder(builder: (context, c) {
          final perRow = (c.maxWidth / 86).floor().clamp(3, 6);
          final w = c.maxWidth / perRow;
          return Wrap(
            runSpacing: 16,
            children: [
              for (final (n, p) in people.indexed)
                SizedBox(
                  width: w,
                  child: FadeSlideIn(index: n, child: _ContributorTile(person: p)),
                ),
            ],
          );
        }),
      ],
    );
  }

  Widget _invite(BuildContext context) {
    return Column(
      key: const ValueKey('invite'),
      children: [
        Icon(Icons.groups_rounded, size: 34, color: NeuTheme.accentColor(context)),
        const SizedBox(height: 10),
        Text('No contributors yet',
            style: NeuTheme.body(context, size: 15, weight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('Help out with code, ideas or bug reports and your name shows up here.',
            textAlign: TextAlign.center, style: NeuTheme.caption(context, size: 13)),
        const SizedBox(height: 14),
        NeuButton.accent(
          onPressed: () => openLink(context, Links.contributing),
          borderRadius: 22,
          child: const Text('How to contribute'),
        ),
      ],
    );
  }

  Widget _retry(BuildContext context, WidgetRef ref) {
    return Column(
      key: const ValueKey('retry'),
      children: [
        Icon(Icons.cloud_off_rounded, size: 30, color: NeuTheme.onSurfaceVariant(context)),
        const SizedBox(height: 10),
        Text("Couldn't load contributors",
            style: NeuTheme.body(context, size: 15, weight: FontWeight.w700)),
        const SizedBox(height: 12),
        NeuButton(
          onPressed: () => ref.invalidate(contributorsProvider),
          borderRadius: 22,
          child: const Text('Retry'),
        ),
      ],
    );
  }
}

class _ContributorTile extends StatelessWidget {
  final Contributor person;
  const _ContributorTile({required this.person});

  @override
  Widget build(BuildContext context) {
    final surface = NeuTheme.surface(context);
    final commits = person.contributions == 1 ? '1 commit' : '${person.contributions} commits';
    return Pressable(
      onTap: () => openLink(context, person.profileUrl),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: surface,
              boxShadow: NeuTheme.raisedOn(surface, intensity: 0.8, distance: 3),
            ),
            child: Artwork.square(
              person.avatarUrl.isEmpty ? null : '${person.avatarUrl}&s=160',
              size: 54,
              circle: true,
              placeholderIcon: Icons.person_rounded,
            ),
          ),
          const SizedBox(height: 8),
          Text(person.login,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: NeuTheme.body(context, size: 12.5, weight: FontWeight.w700)),
          Text(commits,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NeuTheme.caption(context, size: 11)),
        ],
      ),
    );
  }
}

class _ContributorSkeleton extends StatelessWidget {
  const _ContributorSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      key: const ValueKey('loading'),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (var n = 0; n < 4; n++)
            const Column(
              children: [
                SkeletonBox(width: 58, height: 58, circle: true),
                SizedBox(height: 8),
                SkeletonBox(width: 50, height: 10),
              ],
            ),
        ],
      ),
    );
  }
}
