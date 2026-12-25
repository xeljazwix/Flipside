import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/support/platform.dart';
import '../../core/networking/app_router.dart';
import '../../core/support/app_info.dart';
import '../../core/support/links.dart';
import '../../core/support/updates.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/common.dart';
import '../../core/ui/kit/detail_scaffold.dart';
import '../../core/ui/kit/motion.dart';
import '../../core/ui/kit/sheets.dart';
import '../../core/ui/kit/skeleton.dart';
import '../../core/ui/kit/social_logo.dart';
import '../../core/ui/widgets/neu_button.dart';
import '../../core/ui/widgets/neu_container.dart';
import '../../core/ui/widgets/neu_switch.dart';
import '../sonar/widgets/sonar_message.dart' show SonarMarkdownView;
import 'about_widgets.dart';

enum UpdateSheetOutcome { dismissed, skipped, startedDownload }

/// Runs startup sheets in strict sequence after the launch intro settles:
/// 1. Post-update GitHub changelog for the newly installed version (once per upgrade).
/// 2. Available update prompt (if enabled and newer version exists).
/// 3. Every-3-days GitHub star + Discord community prompt, waiting until any
///    update prompt is closed — and skipped when the user starts downloading an update.
Future<void> checkForUpdateOnStart() async {
  try {
    await Future<void>.delayed(const Duration(milliseconds: 3500));
    var info = await AppInfo.load();
    if (info.version == '?') {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      info = await AppInfo.load();
    }

    // Fetch GitHub releases once so both the post-update changelog and the
    // update offer share the same response without duplicate requests.
    List<Release>? releases;
    try {
      releases = await Updates.fetch();
    } catch (_) {
      releases = null;
    }

    if (!await _waitForNavigator()) return;

    // 1. Post-update "What's new" changelog for the version the user just installed.
    final changelog = await Updates.postUpdateChangelog(
      info,
      cachedReleases: releases,
    );
    if (changelog != null) {
      await Updates.markVersionSeen(info.version);
      await showChangelogSheet(changelog);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }

    // 2. Newer version available on GitHub.
    final update = await Updates.startupOffer(
      info,
      cachedReleases: releases,
    );
    if (update != null && await _waitForNavigator()) {
      final outcome = await showUpdateSheet(update);
      // Do not show the community sheet on top of an in-progress download/install.
      if (outcome == UpdateSheetOutcome.startedDownload) return;
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }

    // 3. Support & community sheet (GitHub star + Discord), once every 3 days.
    if (await CommunityPrompt.shouldShow() && await _waitForNavigator()) {
      await CommunityPrompt.markShown();
      await showCommunitySheet();
    }
  } catch (e) {
    debugPrint('[Updates] startup popups failed: $e');
  }
}

Future<bool> _waitForNavigator() async {
  for (var i = 0; i < 16; i++) {
    final ctx = AppRouter.navigatorContext;
    if (ctx != null && ctx.mounted) return true;
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  return false;
}

Future<UpdateSheetOutcome> showUpdateSheet(Release release) async {
  final result = await showNeuSheet<UpdateSheetOutcome>(
    (c) => _UpdateSheet(release: release),
  );
  return result ?? UpdateSheetOutcome.dismissed;
}

Future<void> showChangelogSheet(Release release) =>
    showNeuSheet<void>((c) => _ChangelogSheet(release: release));

Future<void> showCommunitySheet() =>
    showNeuSheet<void>((c) => const _CommunitySheet());

class _UpdateSheet extends StatelessWidget {
  final Release release;
  const _UpdateSheet({required this.release});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: NeuTheme.insetDecoration(NeuTheme.surface(context), radius: 23),
                child: Icon(Icons.system_update_rounded, color: NeuTheme.accentColor(context)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('UPDATE AVAILABLE', style: NeuTheme.label(context)),
                    const SizedBox(height: 2),
                    Text('Flipside ${release.versionLabel}',
                        style: NeuTheme.body(context, size: 18, weight: FontWeight.w800)),
                  ],
                ),
              ),
            ],
          ),
          if (release.notes.isNotEmpty) ...[
            const SizedBox(height: 16),
            Flexible(
              child: Container(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                decoration: NeuTheme.insetDecoration(NeuTheme.surface(context), radius: 20),
                child: SingleChildScrollView(
                  child: SonarMarkdownView(text: release.notes, size: 13.5),
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          NeuButton.accent(
            expanded: true,
            height: 50,
            borderRadius: 25,
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.of(context).pop(UpdateSheetOutcome.startedDownload);
              openLink(context, release.downloadUrl);
            },
            child: Text(release.apkUrl != null && !onIPhone ? 'Download update' : 'Open release page'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: NeuButton(
                  height: 44,
                  borderRadius: 22,
                  onPressed: () => Navigator.of(context).pop(UpdateSheetOutcome.dismissed),
                  child: const Center(child: Text('Later')),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: NeuButton(
                  height: 44,
                  borderRadius: 22,
                  onPressed: () {
                    Updates.skip(release);
                    Navigator.of(context).pop(UpdateSheetOutcome.skipped);
                  },
                  child: const Center(child: Text('Skip this version')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChangelogSheet extends StatelessWidget {
  final Release release;
  const _ChangelogSheet({required this.release});

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: NeuTheme.insetDecoration(NeuTheme.surface(context), radius: 23),
                child: Icon(Icons.new_releases_rounded, color: accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("WHAT'S NEW", style: NeuTheme.label(context)),
                    const SizedBox(height: 2),
                    Text(
                      'Updated to ${release.versionLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.body(context, size: 18, weight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (release.notes.isNotEmpty) ...[
            const SizedBox(height: 16),
            Flexible(
              child: Container(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.48),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                decoration: NeuTheme.insetDecoration(NeuTheme.surface(context), radius: 20),
                child: SingleChildScrollView(
                  child: SonarMarkdownView(text: release.notes, size: 13.5),
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          NeuButton.accent(
            expanded: true,
            height: 50,
            borderRadius: 25,
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.of(context).pop();
            },
            child: const Text('Got it'),
          ),
          const SizedBox(height: 8),
          Center(
            child: Pressable(
              onTap: () {
                HapticFeedback.selectionClick();
                Navigator.of(context).pop();
                openLink(context, release.pageUrl);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Text(
                  'View full release on GitHub',
                  style: NeuTheme.body(context, size: 13, weight: FontWeight.w600, color: accent),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CommunitySheet extends StatelessWidget {
  const _CommunitySheet();

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: NeuTheme.insetDecoration(NeuTheme.surface(context), radius: 23),
                child: Breathing(
                  child: Icon(Icons.star_rounded, color: accent, size: 24),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('SUPPORT FLIPSIDE', style: NeuTheme.label(context)),
                    const SizedBox(height: 2),
                    Text(
                      'Enjoying Flipside?',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.body(context, size: 18, weight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Flipside is free and open source. Leaving a star on GitHub helps '
            'more people find it, and our Discord is the best place to chat, '
            'share ideas, or get help.',
            style: NeuTheme.caption(context, size: 13.5).copyWith(height: 1.45),
          ),
          const SizedBox(height: 18),
          NeuButton.accent(
            expanded: true,
            height: 50,
            borderRadius: 25,
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.of(context).pop();
              openLink(context, Links.repoUrl);
            },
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
                  const Text('Star on GitHub'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          NeuButton(
            expanded: true,
            height: 48,
            borderRadius: 24,
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.of(context).pop();
              openLink(context, Links.discord);
            },
            child: const Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SocialLogo(social: Social.discord, size: 18),
                  SizedBox(width: 10),
                  Text('Join Discord community'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Pressable(
              onTap: () {
                HapticFeedback.selectionClick();
                Navigator.of(context).pop();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Text(
                  'Maybe later',
                  style: NeuTheme.caption(context, size: 13),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Settings > About > Updates: the installed version, a manual check, the
/// startup check switch and the changelog of recent releases.
class UpdatesScreen extends ConsumerWidget {
  const UpdatesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(appInfoProvider).valueOrNull;
    final releases = ref.watch(releasesProvider);
    final onStart = ref.watch(checkOnStartProvider);
    final current = Updates.parseVersion(info?.version ?? '');
    var i = 0;

    return DetailScaffold(
      title: 'Updates',
      slivers: [
        const SliverToBoxAdapter(child: AboutHeader('UPDATES')),
        SliverToBoxAdapter(
          child: AboutBlock(
            index: i++,
            child: _StatusCard(
              current: info?.version,
              releases: releases,
              currentVersion: current,
              onCheck: () => ref.invalidate(releasesProvider),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: AboutBlock(
            index: i++,
            child: AboutCard(children: [
              AboutRow(
                leading: const AboutIcon(Icons.autorenew_rounded),
                title: 'Check when Flipside starts',
                subtitle: 'Look for a new version on GitHub at launch',
                onTap: () {
                  HapticFeedback.selectionClick();
                  ref.read(checkOnStartProvider.notifier).set(!onStart);
                },
                trailing: NeuSwitch(
                  value: onStart,
                  onChanged: (v) => ref.read(checkOnStartProvider.notifier).set(v),
                ),
              ),
              AboutRow(
                leading: const AboutIcon(Icons.open_in_new_rounded),
                title: 'All releases on GitHub',
                onTap: () => openLink(context, Links.releases),
              ),
            ]),
          ),
        ),
        SliverToBoxAdapter(
          child: AboutBlock(
            index: i++,
            label: 'CHANGELOG',
            child: releases.when(
              loading: () => const _ChangelogSkeleton(),
              error: (_, _) => MessageState.error(onAction: () => ref.invalidate(releasesProvider)),
              data: (list) => list.isEmpty
                  ? const MessageState(
                      icon: Icons.new_releases_outlined,
                      title: 'No releases yet',
                      message: 'Release notes show up here once a version is published.',
                    )
                  : Column(
                      children: [
                        for (final r in list.take(10))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: _ReleaseCard(
                              release: r,
                              installed: current != null && Updates.compare(r.version, current) == 0,
                            ),
                          ),
                      ],
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusCard extends StatelessWidget {
  final String? current;
  final List<int>? currentVersion;
  final AsyncValue<List<Release>> releases;
  final VoidCallback onCheck;
  const _StatusCard({
    required this.current,
    required this.currentVersion,
    required this.releases,
    required this.onCheck,
  });

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final newer = currentVersion == null
        ? const <Release>[]
        : Updates.newerThan(releases.valueOrNull ?? const [], currentVersion!);
    final (IconData icon, String title, String text) = releases.isLoading
        ? (Icons.sync_rounded, 'Checking…', 'Looking for a new version on GitHub')
        : releases.hasError
            ? (Icons.cloud_off_rounded, "Couldn't check", 'Check your connection and try again')
            : newer.isNotEmpty
                ? (
                    Icons.new_releases_rounded,
                    'Flipside ${newer.first.versionLabel} is out',
                    'You have ${current ?? 'an older version'}'
                  )
                : (Icons.verified_rounded, "You're up to date", 'Version ${current ?? ''}');

    return NeuContainer(
      borderRadius: 28,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: NeuTheme.insetDecoration(NeuTheme.surface(context), radius: 32),
            child: AnimatedSwitcher(
              duration: NeuTheme.animDuration,
              child: Icon(icon, key: ValueKey(icon), size: 30, color: accent),
            ),
          ),
          const SizedBox(height: 14),
          Text(title,
              textAlign: TextAlign.center,
              style: NeuTheme.body(context, size: 17, weight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(text, textAlign: TextAlign.center, style: NeuTheme.caption(context, size: 13)),
          const SizedBox(height: 18),
          if (newer.isNotEmpty)
            NeuButton.accent(
              expanded: true,
              height: 48,
              borderRadius: 24,
              onPressed: () => showUpdateSheet(newer.first),
              child: const Text('See the update'),
            )
          else
            NeuButton(
              expanded: true,
              height: 48,
              borderRadius: 24,
              onPressed: releases.isLoading ? null : onCheck,
              child: const Text('Check for updates'),
            ),
        ],
      ),
    );
  }
}

class _ReleaseCard extends StatelessWidget {
  final Release release;
  final bool installed;
  const _ReleaseCard({required this.release, required this.installed});

  @override
  Widget build(BuildContext context) {
    final date = release.published;
    final when = date == null
        ? ''
        : '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    return NeuContainer(
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(release.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.body(context, size: 16, weight: FontWeight.w800)),
              ),
              if (installed) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: NeuTheme.accentColor(context),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text('Installed',
                      style: NeuTheme.caption(context,
                          size: 11, color: NeuTheme.onAccentColor(context))),
                ),
              ],
              const Spacer(),
              Text(when, style: NeuTheme.caption(context, size: 12)),
            ],
          ),
          if (release.notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            SonarMarkdownView(text: release.notes, size: 13.5, muted: true),
          ],
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: Pressable(
              onTap: () => openLink(context, release.pageUrl),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text('View on GitHub',
                    style: NeuTheme.body(context,
                        size: 13, weight: FontWeight.w700, color: NeuTheme.accentColor(context))),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChangelogSkeleton extends StatelessWidget {
  const _ChangelogSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Shimmer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBox(width: 160, height: 16),
          SizedBox(height: 12),
          SkeletonBox(width: double.infinity, height: 12),
          SizedBox(height: 8),
          SkeletonBox(width: 240, height: 12),
          SizedBox(height: 8),
          SkeletonBox(width: 200, height: 12),
        ],
      ),
    );
  }
}
