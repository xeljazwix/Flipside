import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/support/app_info.dart';
import '../../core/support/links.dart';
import '../../core/support/updates.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/common.dart';
import '../../core/ui/kit/detail_scaffold.dart';
import '../../core/ui/kit/motion.dart';
import '../../core/ui/kit/sheets.dart';
import '../../core/ui/kit/skeleton.dart';
import '../../core/ui/widgets/neu_button.dart';
import '../../core/ui/widgets/neu_container.dart';
import '../../core/ui/widgets/neu_switch.dart';
import '../sonar/widgets/sonar_message.dart' show SonarMarkdownView;
import 'about_widgets.dart';

/// Looks for a newer release a little after launch and offers it in a
/// sheet. Quiet on any failure.
Future<void> checkForUpdateOnStart() async {
  await Future<void>.delayed(const Duration(seconds: 6));
  final release = await Updates.startupOffer(await AppInfo.load());
  if (release != null) showUpdateSheet(release);
}

void showUpdateSheet(Release release) {
  showNeuSheet<void>((c) => _UpdateSheet(release: release));
}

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
              Navigator.of(context).pop();
              openLink(context, release.downloadUrl);
            },
            child: Text(release.apkUrl != null ? 'Download update' : 'Open release page'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: NeuButton(
                  height: 44,
                  borderRadius: 22,
                  onPressed: () => Navigator.of(context).pop(),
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
                    Navigator.of(context).pop();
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
                subtitle: 'Look for a new version about once a day',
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
