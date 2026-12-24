import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/youtube_music_service.dart';
import '../../core/networking/app_router.dart';
import '../../core/player/player_provider.dart';
import '../../core/recap/play_log.dart';
import '../../core/recap/recap.dart';
import '../../core/recap/recap_provider.dart';
import '../../core/support/platform.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/artwork.dart';
import '../../core/ui/kit/common.dart';
import '../../core/ui/kit/detail_scaffold.dart';
import '../../core/ui/kit/motion.dart';
import '../../core/ui/kit/navigation.dart';
import '../../core/ui/kit/skeleton.dart';
import '../../core/ui/widgets/neu_button.dart';
import '../../core/ui/widgets/neu_container.dart';
import '../../core/ui/widgets/neu_icon_button.dart';
import 'recap_story.dart';

/// The real photo of an artist, by YouTube Music id. Kept while the app runs.
final artistPhotoProvider = FutureProvider.family<String?, String>((ref, id) async {
  final artist = await YouTubeMusicService.instance.getArtist(id);
  return artist?.thumbnailUrl;
});

/// An artist's photo; the cover of their most played song until it is there.
String? artistPhotoOf(WidgetRef ref, ArtistStat a) {
  final id = a.id;
  if (id == null || id.isEmpty) return a.thumbnail;
  return ref.watch(artistPhotoProvider(id)).valueOrNull ?? a.thumbnail;
}

/// What you listened to in a week, month or year, from the play log on this
/// device.
class RecapScreen extends ConsumerStatefulWidget {
  const RecapScreen({super.key});

  @override
  ConsumerState<RecapScreen> createState() => _RecapScreenState();
}

class _RecapScreenState extends ConsumerState<RecapScreen> {
  late RecapPeriod _period = _current(RecapKind.week);

  static RecapPeriod _current(RecapKind kind) =>
      RecapPeriod.containing(kind, wallOf(DateTime.now()));

  void _show(RecapPeriod p) => setState(() => _period = p);

  void _play(Recap r, [int from = 0]) =>
      ref.read(playerProvider.notifier).playCollection(r.topTracks, startIndex: from);

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final async = ref.watch(recapProvider(_period));
    final first = ref.watch(firstRecapMonthProvider).valueOrNull;
    final now = wallOf(DateTime.now());
    final finished = _period.isFinished(now);
    final accent = NeuTheme.accentColor(context);
    final recap = async.valueOrNull;

    return DetailScaffold(
      title: 'Recap',
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, top + 70, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('YOUR LISTENING', style: NeuTheme.label(context)),
                const SizedBox(height: 6),
                Text('RECAP', style: NeuTheme.display(context, size: 28)),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: NeuTabs(
            labels: [for (final k in RecapKind.values) k.label],
            index: _period.kind.index,
            onChanged: (i) => _show(_current(RecapKind.values[i])),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Row(
              children: [
                NeuIconButton(
                  icon: Icons.chevron_left_rounded,
                  size: 42,
                  tooltip: 'Earlier',
                  onPressed: first != null && _period.start.isAfter(first)
                      ? () => _show(_period.previous)
                      : null,
                ),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: NeuTheme.animDuration,
                    child: Column(
                      key: ValueKey(_period),
                      children: [
                        Text(
                          _period.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: NeuTheme.body(context, size: 16, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          finished ? 'Finished' : 'So far',
                          style: NeuTheme.caption(context,
                              size: 12.5, color: finished ? null : accent),
                        ),
                      ],
                    ),
                  ),
                ),
                NeuIconButton(
                  icon: Icons.chevron_right_rounded,
                  size: 42,
                  tooltip: 'Later',
                  onPressed: finished ? () => _show(_period.next) : null,
                ),
              ],
            ),
          ),
        ),
        if (recap == null && async.hasError)
          SliverToBoxAdapter(
            child: MessageState.error(onAction: () => ref.invalidate(recapProvider(_period))),
          )
        else if (recap == null)
          const SliverToBoxAdapter(child: _RecapSkeleton())
        else if (recap.isEmpty)
          SliverToBoxAdapter(
            child: MessageState(
              icon: Icons.insights_rounded,
              title: finished
                  ? 'Nothing played that ${_period.kind.noun}'
                  : 'Nothing played this ${_period.kind.noun} yet',
              message: ref.watch(keepHistoryProvider)
                  ? 'Flipside counts the songs you play on this $deviceNoun. '
                      'Play some music and your recap fills up as you go.'
                  : 'Your listening history is off. Turn it on in Settings, History.',
            ),
          )
        else
          SliverToBoxAdapter(
            child: _RecapBody(
              key: ValueKey(_period),
              recap: recap,
              onPlay: (i) => _play(recap, i),
            ),
          ),
      ],
    );
  }
}

class _RecapBody extends ConsumerWidget {
  final Recap recap;
  final ValueChanged<int> onPlay;
  const _RecapBody({super.key, required this.recap, required this.onPlay});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = recap;
    var i = 0;
    Widget block(Widget child) => FadeSlideIn(
          index: i++,
          child: Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 22), child: child),
        );
    Widget card(String title, Widget child, {String? caption}) => block(NeuContainer(
          borderRadius: 26,
          padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(title, style: NeuTheme.display(context, size: 14)),
              ),
              if (caption != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                  child: Text(caption, style: NeuTheme.caption(context, size: 13)),
                ),
              const SizedBox(height: 12),
              child,
            ],
          ),
        ));

    return Column(
      children: [
        block(Column(
          children: [
            NeuButton.accent(
              expanded: true,
              borderRadius: 26,
              onPressed: () => openRecapStory(r),
              child: const _IconLabel(Icons.auto_stories_rounded, 'Play your story'),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: NeuButton(
                    borderRadius: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
                    onPressed: () => onPlay(0),
                    child: const _IconLabel(Icons.play_arrow_rounded, 'Top songs'),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: NeuButton(
                    borderRadius: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
                    onPressed: () => openRecapStory(r, summary: true),
                    child: const _IconLabel(Icons.ios_share_rounded, 'Share'),
                  ),
                ),
              ],
            ),
          ],
        )),
        block(Column(
          children: [
            _TileRow([
              _Tile('MINUTES', formatMinutes(r.listened), r.changeText, accent: true),
              _Tile('SONGS', formatCount(r.songs), playsText(r.plays)),
            ]),
            const SizedBox(height: 14),
            _TileRow([
              _Tile('ARTISTS', formatCount(r.artistCount),
                  r.newArtists > 0 ? '${formatCount(r.newArtists)} new to you' : null),
              _Tile('DAYS', formatCount(r.daysListened),
                  r.longestStreak > 1 ? '${formatCount(r.longestStreak)} in a row at best' : null),
            ]),
          ],
        )),
        card(
          'TOP SONGS',
          Column(
            children: [
              for (final (n, s) in r.topSongs.indexed)
                _RankRow(
                  rank: n + 1,
                  image: s.thumbnail,
                  title: s.title,
                  subtitle: s.artist,
                  trailing: playsText(s.plays),
                  onTap: () => onPlay(n),
                ),
            ],
          ),
        ),
        card(
          'TOP ARTISTS',
          Column(
            children: [
              for (final (n, a) in r.topArtists.take(5).indexed)
                _RankRow(
                  rank: n + 1,
                  image: artistPhotoOf(ref, a),
                  circle: true,
                  title: a.name,
                  subtitle: '${formatMinutes(a.listened)} min · ${countText(a.songs, 'song')}',
                  onTap: () => (a.id ?? '').isNotEmpty
                      ? AppRouter.router.push('/artist/${a.id}')
                      : openArtistByName(a.name),
                ),
            ],
          ),
        ),
        block(NeuContainer(
          width: double.infinity,
          borderRadius: 26,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('YOUR LISTENING TYPE', style: NeuTheme.label(context)),
              const SizedBox(height: 8),
              Text(r.type.name.toUpperCase(),
                  style: NeuTheme.display(context, size: 20, color: NeuTheme.accentColor(context))),
              const SizedBox(height: 8),
              Text(r.type.line, style: NeuTheme.caption(context, size: 14)),
            ],
          ),
        )),
        card(
          'THROUGH THE DAY',
          RecapBars.hours(r.byHour),
          caption: r.peakHour < 0 ? null : 'Most listening around ${hourName(r.peakHour)}',
        ),
        card(
          'THROUGH THE WEEK',
          RecapBars.weekdays(r.byWeekday),
          caption: r.busiestDay == null
              ? null
              : 'Busiest day: ${dayName(r.busiestDay!)}, ${formatMinutes(r.busiestDayListened)} min',
        ),
        if (r.topAlbums.isNotEmpty)
          card(
            'TOP ALBUMS',
            Column(
              children: [
                for (final (n, a) in r.topAlbums.indexed)
                  _RankRow(
                    rank: n + 1,
                    image: a.thumbnail,
                    title: a.title,
                    subtitle: '${isolated(a.artist)} · ${formatMinutes(a.listened)} min',
                    onTap: (a.id ?? '').isEmpty
                        ? null
                        : () => AppRouter.router.push('/album/${a.id}'),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _IconLabel extends StatelessWidget {
  final IconData icon;
  final String text;
  const _IconLabel(this.icon, this.text);

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 9),
          Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      );
}

class _TileRow extends StatelessWidget {
  final List<Widget> tiles;
  const _TileRow(this.tiles);

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: tiles[0]),
            const SizedBox(width: 14),
            Expanded(child: tiles[1]),
          ],
        ),
      );
}

class _Tile extends StatelessWidget {
  final String label;
  final String value;
  final String? detail;
  final bool accent;
  const _Tile(this.label, this.value, this.detail, {this.accent = false});

  @override
  Widget build(BuildContext context) => NeuContainer(
        borderRadius: 24,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: NeuTheme.label(context, color: NeuTheme.onSurfaceVariant(context))),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value,
                  style: NeuTheme.display(context,
                      size: 28, color: accent ? NeuTheme.accentColor(context) : null)),
            ),
            if (detail != null) ...[
              const SizedBox(height: 6),
              Text(detail!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NeuTheme.caption(context, size: 12.5)),
            ],
          ],
        ),
      );
}

class _RankRow extends StatelessWidget {
  final int rank;
  final String? image;
  final bool circle;
  final String title;
  final String subtitle;
  final String? trailing;
  final VoidCallback? onTap;
  const _RankRow({
    required this.rank,
    required this.image,
    this.circle = false,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Row(
            children: [
              SizedBox(
                width: 26,
                child: Text(
                  '$rank',
                  textAlign: TextAlign.center,
                  style: NeuTheme.body(context,
                      size: 14.5,
                      weight: FontWeight.w700,
                      color: rank == 1
                          ? NeuTheme.accentColor(context)
                          : NeuTheme.onSurfaceVariant(context)),
                ),
              ),
              const SizedBox(width: 8),
              Artwork.square(
                image,
                size: 46,
                radius: 10,
                circle: circle,
                placeholderIcon: circle ? Icons.person_rounded : Icons.music_note_rounded,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NeuTheme.body(context, size: 14.5, weight: FontWeight.w600)),
                    Text(subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NeuTheme.caption(context, size: 12.5)),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 10),
                Text(trailing!, style: NeuTheme.caption(context, size: 12.5)),
              ],
            ],
          ),
        ),
      );
}

/// Listening time as bars, the longest in the accent. Tap a bar for its
/// minutes.
class RecapBars extends StatefulWidget {
  final List<double> values;
  final String Function(int) name;

  /// The caption under a bar; null for none.
  final String? Function(int) caption;
  final double height;
  final Color? accent;
  final Color? rest;
  final Color? text;

  const RecapBars({
    super.key,
    required this.values,
    required this.name,
    required this.caption,
    this.height = 110,
    this.accent,
    this.rest,
    this.text,
  });

  factory RecapBars.hours(List<double> values,
          {double height = 110, Color? accent, Color? rest, Color? text}) =>
      RecapBars(
        values: values,
        name: hourName,
        caption: (i) => i % 6 == 0 ? hourName(i) : null,
        height: height,
        accent: accent,
        rest: rest,
        text: text,
      );

  factory RecapBars.weekdays(List<double> values) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return RecapBars(values: values, name: (i) => days[i], caption: (i) => days[i]);
  }

  @override
  State<RecapBars> createState() => _RecapBarsState();
}

class _RecapBarsState extends State<RecapBars> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final values = widget.values;
    final most = values.reduce(math.max);
    final peak = values.indexOf(most);
    final accent = widget.accent ?? NeuTheme.accentColor(context);
    final rest = widget.rest ?? NeuTheme.onSurfaceVariant(context).withAlpha(60);
    final text = widget.text ?? NeuTheme.onSurfaceVariant(context);
    final gap = values.length > 12 ? 3.0 : 8.0;
    final caption = NeuTheme.caption(context, size: 11, color: text);
    final picked = _picked;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 20,
            child: Text(
              picked == null
                  ? ''
                  : '${widget.name(picked)}: ${formatCount(values[picked])} min',
              textAlign: TextAlign.center,
              style: NeuTheme.body(context, size: 12.5, weight: FontWeight.w700, color: accent),
            ),
          ),
          SizedBox(
            height: widget.height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < values.length; i++)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _picked = _picked == i ? null : i),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: gap / 2),
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: still ? 1 : 0, end: 1),
                            duration: Duration(milliseconds: 600 + i * (values.length > 12 ? 22 : 45)),
                            curve: NeuTheme.animCurve,
                            builder: (_, t, _) => Container(
                              height: math.max(
                                  3, widget.height * (most <= 0 ? 0 : values[i] / most) * t),
                              decoration: BoxDecoration(
                                color: (i == peak && most > 0) || i == picked ? accent : rest,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 16,
            child: LayoutBuilder(
              builder: (_, box) {
                final step = box.maxWidth / values.length;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (var i = 0; i < values.length; i++)
                      if (widget.caption(i) case final label?)
                        Positioned(
                          left: i * step,
                          width: values.length > 12 ? step * 6 : step,
                          child: Text(
                            label,
                            maxLines: 1,
                            textAlign: values.length > 12 ? TextAlign.left : TextAlign.center,
                            style: caption,
                          ),
                        ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The page's blocks while the plays are read.
class _RecapSkeleton extends StatelessWidget {
  const _RecapSkeleton();

  @override
  Widget build(BuildContext context) => const Shimmer(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            children: [
              SkeletonBox(width: double.infinity, height: 50, radius: 26),
              SizedBox(height: 14),
              SkeletonBox(width: double.infinity, height: 46, radius: 24),
              SizedBox(height: 22),
              SkeletonBox(width: double.infinity, height: 110, radius: 24),
              SizedBox(height: 14),
              SkeletonBox(width: double.infinity, height: 110, radius: 24),
              SizedBox(height: 22),
              SkeletonBox(width: double.infinity, height: 320, radius: 26),
            ],
          ),
        ),
      );
}
