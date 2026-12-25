import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/networking/app_router.dart';
import '../../core/player/player_provider.dart';
import '../../core/recap/play_log.dart';
import '../../core/recap/recap.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/artwork.dart';
import '../../core/ui/kit/blurred_artwork.dart';
import '../../core/ui/kit/motion.dart';
import 'export_buttons.dart';
import 'recap_screen.dart';
import 'share_card.dart';

enum StorySlide { intro, minutes, topSong, topSongs, topArtist, topArtists, peak, type, summary }

/// The slides [r] has something to say on.
List<StorySlide> storySlides(Recap r) => [
      StorySlide.intro,
      StorySlide.minutes,
      if (r.topSongs.isNotEmpty) StorySlide.topSong,
      if (r.topSongs.length > 1) StorySlide.topSongs,
      if (r.topArtists.isNotEmpty) StorySlide.topArtist,
      if (r.topArtists.length > 1) StorySlide.topArtists,
      if (r.peakHour >= 0) StorySlide.peak,
      StorySlide.type,
      StorySlide.summary,
    ];

/// Opens the full-screen story, above the player. [summary] starts on the last
/// slide, the card to share.
Future<void> openRecapStory(Recap recap, {bool summary = false}) async {
  final navigator = AppRouter.rootNavigatorKey.currentState;
  if (navigator == null) return;
  final prefs = await SharedPreferences.getInstance();
  final format =
      prefs.getString(_formatKey) == 'story' ? RecapFormat.story : RecapFormat.post;
  await navigator.push(PageRouteBuilder<void>(
    transitionDuration: NeuTheme.animDuration,
    reverseTransitionDuration: NeuTheme.animDuration,
    pageBuilder: (_, _, _) => RecapStory(recap: recap, startAtSummary: summary, format: format),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  ));
}

const _formatKey = 'recap.shareFormat';
const _soft = Color(0xC0FFFFFF);
const _faint = Color(0x4DFFFFFF);

class RecapStory extends ConsumerStatefulWidget {
  final Recap recap;
  final bool startAtSummary;
  final RecapFormat format;
  const RecapStory({
    super.key,
    required this.recap,
    this.startAtSummary = false,
    this.format = RecapFormat.post,
  });

  @override
  ConsumerState<RecapStory> createState() => _RecapStoryState();
}

class _RecapStoryState extends ConsumerState<RecapStory> with SingleTickerProviderStateMixin {
  static const _palettes = [
    (Color(0xFF1B1446), Color(0xFF5B3FD6)),
    (Color(0xFF052A2E), Color(0xFF0E9384)),
    (Color(0xFF3A0B2E), Color(0xFFD6336C)),
    (Color(0xFF2B1205), Color(0xFFE8590C)),
    (Color(0xFF08172E), Color(0xFF1C7ED6)),
    (Color(0xFF0B2414), Color(0xFF2F9E44)),
  ];

  late final _slides = storySlides(widget.recap);
  late int _index = widget.startAtSummary ? _slides.length - 1 : 0;
  late RecapFormat _format = widget.format;
  bool _paused = false;

  /// The time left on this slide.
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  )..addStatusListener((s) {
      if (s == AnimationStatus.completed) _go(_index + 1);
    });

  bool get _last => _index == _slides.length - 1;

  @override
  void initState() {
    super.initState();
    if (!_last) _clock.forward();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (i < 0 || i >= _slides.length || i == _index) return;
    setState(() {
      _index = i;
      _paused = false;
    });
    _clock.value = 0;
    if (!_last) _clock.forward();
  }

  void _togglePause() {
    setState(() => _paused = !_paused);
    _paused ? _clock.stop() : _clock.forward();
  }

  Future<void> _pickFormat(RecapFormat f) async {
    HapticFeedback.selectionClick();
    setState(() => _format = f);
    await (await SharedPreferences.getInstance()).setString(_formatKey, f.name);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.recap;
    final slide = _slides[_index];
    final (from, to) = _palettes[_index % _palettes.length];
    final art = switch (slide) {
      StorySlide.topSong => r.topSongs.first.thumbnail,
      StorySlide.topArtist => artistPhotoOf(ref, r.topArtists.first),
      _ => null,
    };

    return AnnotatedRegion(
      value: SystemUiOverlayStyle.light,
      child: Material(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedContainer(
              duration: NeuTheme.animSlow,
              curve: NeuTheme.animCurve,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [from, to],
                  stops: const [0.1, 1],
                ),
              ),
            ),
            AnimatedSwitcher(
              duration: NeuTheme.animSlow,
              child: art == null
                  ? const SizedBox.expand()
                  : Stack(
                      key: ValueKey(art),
                      fit: StackFit.expand,
                      children: [
                        BlurredArtwork(url: art, blur: 0.12),
                        const ColoredBox(color: Color(0xA6080810)),
                      ],
                    ),
            ),
            if (slide != StorySlide.summary)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => _go(_index +
                    (d.localPosition.dx < MediaQuery.sizeOf(context).width / 3 ? -1 : 1)),
                onLongPressStart: (_) => _clock.stop(),
                onLongPressEnd: (_) {
                  if (!_paused) _clock.forward();
                },
                onVerticalDragEnd: (d) {
                  if ((d.primaryVelocity ?? 0) > 500) Navigator.of(context).pop();
                },
              ),
            SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
                    child: Row(
                      children: [
                        Expanded(child: _progress()),
                        const SizedBox(width: 6),
                        if (!_last)
                          _topButton(_paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                              _paused ? 'Continue' : 'Pause', _togglePause),
                        _topButton(Icons.close_rounded, 'Close', () => Navigator.of(context).pop()),
                      ],
                    ),
                  ),
                  Expanded(
                    child: slide == StorySlide.summary
                        ? _summary(r)
                        : IgnorePointer(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(28, 12, 28, 28),
                              child: Center(
                                // Long names on a small phone shrink instead
                                // of running off the screen.
                                child: LayoutBuilder(
                                  builder: (_, box) => FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: SizedBox(
                                      width: box.maxWidth,
                                      child: Column(
                                        key: ValueKey(slide),
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          for (final (i, w) in _content(slide, r).indexed)
                                            FadeSlideIn(
                                              key: ValueKey((slide, i)),
                                              index: i * 2,
                                              offsetY: 26,
                                              child: Padding(
                                                padding: const EdgeInsets.only(bottom: 16),
                                                child: w,
                                              ),
                                            ),
                                        ],
                                      ),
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
          ],
        ),
      ),
    );
  }

  Widget _topButton(IconData icon, String tooltip, VoidCallback onTap) => IconButton(
        onPressed: onTap,
        tooltip: tooltip,
        icon: Icon(icon, color: Colors.white),
      );

  Widget _progress() => AnimatedBuilder(
        animation: _clock,
        builder: (_, _) => Row(
          children: [
            for (var i = 0; i < _slides.length; i++)
              Expanded(
                child: Container(
                  height: 4,
                  margin: const EdgeInsets.only(right: 4),
                  alignment: Alignment.centerLeft,
                  decoration:
                      BoxDecoration(color: _faint, borderRadius: BorderRadius.circular(2)),
                  child: FractionallySizedBox(
                    widthFactor: i < _index || _last
                        ? 1
                        : i == _index
                            ? _clock.value
                            : 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                          color: Colors.white, borderRadius: BorderRadius.circular(2)),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _kicker(String t) => Text(
        t.toUpperCase(),
        style: NeuTheme.body(context, size: 13.5, weight: FontWeight.w700, color: _soft)
            .copyWith(letterSpacing: 2),
      );

  /// Display type; one line shrinks to fit, more lines wrap.
  Widget _big(String t, double size, {int lines = 1}) {
    final style = NeuTheme.display(context, size: size, color: Colors.white, letterSpacing: 0.4);
    final text = Text(t.toUpperCase(),
        maxLines: lines, overflow: TextOverflow.ellipsis, style: style);
    return lines == 1
        ? FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: text)
        : text;
  }

  Widget _text(String t, {bool soft = false}) => Text(
        t,
        style: NeuTheme.body(context,
            size: 18, weight: FontWeight.w600, color: soft ? _soft : Colors.white),
      );

  List<Widget> _content(StorySlide slide, Recap r) {
    final name = r.period.name(wallOf(DateTime.now()));
    final noun = r.period.kind.noun;
    switch (slide) {
      case StorySlide.intro:
        return [
          _kicker('Your $noun in music'),
          _big(r.period.label, 40, lines: 3),
          _text(r.finished ? "Here's how $name sounded." : "Here's $name so far."),
        ];
      case StorySlide.minutes:
        final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        final minutes = (r.listened / 60).floorToDouble();
        return [
          _kicker('You listened for'),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: still ? minutes : 0, end: minutes),
            duration: const Duration(milliseconds: 1400),
            curve: Curves.easeOutCubic,
            builder: (_, v, _) => _big(formatCount(v), 84),
          ),
          _big('minutes', 30),
          _text(r.changeText ?? 'Across ${playsText(r.plays)} and ${countText(r.songs, 'song')}.'),
        ];
      case StorySlide.topSong:
        final s = r.topSongs.first;
        return [
          Artwork.square(s.thumbnail, size: 220, radius: 18),
          _kicker('Your top song of $name'),
          _big(s.title, 30, lines: 3),
          _text(s.artist),
          _text('${playsText(s.plays)} · ${formatMinutes(s.listened)} minutes', soft: true),
        ];
      case StorySlide.topSongs:
        return [
          _kicker('Your top songs'),
          for (final (i, s) in r.topSongs.take(5).indexed)
            _ranked(i, s.thumbnail, s.title, '${isolated(s.artist)} · ${playsText(s.plays)}'),
        ];
      case StorySlide.topArtist:
        final a = r.topArtists.first;
        return [
          Artwork.square(artistPhotoOf(ref, a),
              size: 220, circle: true, placeholderIcon: Icons.person_rounded),
          _kicker('Your top artist'),
          _big(a.name, 34, lines: 2),
          _text('${formatMinutes(a.listened)} minutes across ${countText(a.songs, 'song')}'),
          if (r.artistCount > 1)
            _text('Out of ${countText(r.artistCount, 'artist')} $name.', soft: true),
        ];
      case StorySlide.topArtists:
        return [
          _kicker('Your top artists'),
          for (final (i, a) in r.topArtists.take(5).indexed)
            _ranked(i, artistPhotoOf(ref, a), a.name, '${formatMinutes(a.listened)} min',
                circle: true),
          if (r.newArtists > 0)
            _text('${countText(r.newArtists, 'artist')} you had never played before.', soft: true),
        ];
      case StorySlide.peak:
        final busiest = r.busiestDay;
        return [
          _kicker('Your listening peaked around'),
          _big(hourName(r.peakHour), 58),
          RecapBars.hours(r.byHour,
              height: 160, accent: Colors.white, rest: _faint, text: _soft),
          _text(
            busiest != null && r.period.kind != RecapKind.week
                ? 'Your biggest day was ${dayName(busiest)}, with '
                    '${formatMinutes(r.busiestDayListened)} minutes.'
                : r.longestStreak > 1
                    ? 'You played music ${r.longestStreak} days in a row.'
                    : 'Music on ${countText(r.daysListened, 'day')}.',
            soft: true,
          ),
        ];
      case StorySlide.type:
        return [
          _kicker('Your listening type'),
          _big(r.type.name, 42, lines: 3),
          _text(r.type.line),
        ];
      case StorySlide.summary:
        return const [];
    }
  }

  Widget _ranked(int i, String? image, String title, String detail, {bool circle = false}) => Row(
        children: [
          SizedBox(
            width: 38,
            child: Text('${i + 1}',
                style: NeuTheme.display(context, size: 24, color: i == 0 ? Colors.white : _soft)),
          ),
          Artwork.square(
            image,
            size: 58,
            radius: 10,
            circle: circle,
            placeholderIcon: circle ? Icons.person_rounded : Icons.music_note_rounded,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.body(context,
                        size: 18, weight: FontWeight.w700, color: Colors.white)),
                const SizedBox(height: 2),
                Text(detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.body(context, size: 14, color: _soft)),
              ],
            ),
          ),
        ],
      );

  Widget _summary(Recap r) {
    final card = RecapCard(r, _format);
    final export = CardExport(
      context,
      card,
      what: 'Recap image',
      fileName: 'Flipside Recap ${r.period.label}${_format == RecapFormat.story ? ' story' : ''}',
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      child: Column(
        children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: NeuTheme.animSlow,
              switchInCurve: NeuTheme.springCurve,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: CurvedAnimation(parent: a, curve: const Interval(0, 0.5)),
                child: ScaleTransition(scale: Tween(begin: 0.86, end: 1.0).animate(a), child: child),
              ),
              child: Center(key: ValueKey(_format), child: ShareCardView(card)),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final f in RecapFormat.values)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: StoryChip(f.label, selected: f == _format, onTap: () => _pickFormat(f)),
                ),
            ],
          ),
          const SizedBox(height: 14),
          CardActions(export: export),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: StoryButton(Icons.play_arrow_rounded, 'Play top songs', () {
                  ref.read(playerProvider.notifier).playCollection(r.topTracks);
                  Navigator.of(context).pop();
                }),
              ),
              const SizedBox(width: 10),
              Expanded(child: StoryButton(Icons.replay_rounded, 'Watch again', () => _go(0))),
            ],
          ),
        ],
      ),
    );
  }
}

/// Share, save and copy for a card, in white on any backdrop.
class CardActions extends StatelessWidget {
  final CardExport export;
  const CardActions({super.key, required this.export});

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
              child: StoryButton(Icons.ios_share_rounded, 'Share', export.share, filled: true)),
          const SizedBox(width: 10),
          Expanded(child: StoryButton(Icons.download_rounded, 'Save', export.save)),
          const SizedBox(width: 10),
          Expanded(child: StoryButton(Icons.copy_rounded, 'Copy', export.copy)),
        ],
      );
}

class StoryButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool filled;
  const StoryButton(this.icon, this.label, this.onTap, {super.key, this.filled = false});

  @override
  Widget build(BuildContext context) {
    final ink = filled ? const Color(0xFF16123A) : Colors.white;
    return Pressable(
      onTap: onTap,
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: filled ? Colors.white : const Color(0x2EFFFFFF),
          borderRadius: BorderRadius.circular(23),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 19, color: ink),
            const SizedBox(width: 7),
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NeuTheme.body(context, size: 13.5, weight: FontWeight.w700, color: ink)),
            ),
          ],
        ),
      ),
    );
  }
}

class StoryChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const StoryChip(this.label, {super.key, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: NeuTheme.animFast,
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? Colors.white : const Color(0x2EFFFFFF),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(
            label,
            style: NeuTheme.body(context,
                size: 13,
                weight: FontWeight.w600,
                color: selected ? const Color(0xFF16123A) : Colors.white),
          ),
        ),
      );
}

/// The largest whole range a tap on line [index] leaves picked: an end of the
/// range lets go of itself, a neighbour joins it (up to [max]), anything else
/// starts over there.
({int first, int last}) pickLine(int index, {required int first, required int last, int max = 5}) {
  final length = last - first + 1;
  if (length > 1 && index == first) return (first: first + 1, last: last);
  if (length > 1 && index == last) return (first: first, last: last - 1);
  if (index == first - 1 && length < max) return (first: index, last: last);
  if (index == last + 1 && length < max) return (first: first, last: index);
  if (index < first || index > last || length == 1) return (first: index, last: index);
  return (first: math.min(first, last), last: last);
}
