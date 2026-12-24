import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/lyrics_service.dart';
import '../../core/models/music_models.dart';
import '../../core/networking/app_router.dart';
import '../../core/recap/recap.dart' show isolated;
import '../../core/theme/neumorphic_theme.dart';
import '../recap/export_buttons.dart';
import '../recap/recap_story.dart';
import '../recap/share_card.dart';

/// The lines of [result] worth sharing, without breaks and empty rows.
/// [start] is where [at] (the line playing or held) ends up among them.
({List<String> lines, int start}) shareableLines(LyricsResult result, {Duration? at}) {
  final lines = <String>[];
  var start = 0;
  if (result.hasSyncedLyrics) {
    for (final l in result.syncedLines!) {
      final text = l.text.trim();
      if (text.isEmpty || text == '♪') continue;
      if (at != null && l.timestamp <= at) start = lines.length;
      lines.add(text);
    }
  } else {
    lines.addAll([
      for (final l in (result.plainLyrics ?? '').split('\n'))
        if (l.trim().isNotEmpty) l.trim(),
    ]);
  }
  return (lines: lines, start: start);
}

/// Opens the lyric card editor for [track], on the line at [at].
Future<void> openLyricShare(FlipTrack track, LyricsResult result, {Duration? at}) async {
  final navigator = AppRouter.rootNavigatorKey.currentState;
  final (:lines, :start) = shareableLines(result, at: at);
  if (navigator == null || lines.isEmpty) return;
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getInt(_designKey) ?? 0;
  await navigator.push(PageRouteBuilder<void>(
    transitionDuration: NeuTheme.animDuration,
    reverseTransitionDuration: NeuTheme.animDuration,
    pageBuilder: (_, _, _) => LyricShareScreen(
      track: track,
      lines: lines,
      start: start,
      design: LyricDesign.values[saved.clamp(0, LyricDesign.values.length - 1)],
    ),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  ));
}

const _designKey = 'lyrics.shareDesign';
const _maxLines = 5;

/// Pick up to five lines in a row and a design, then share, save or copy the
/// picture.
class LyricShareScreen extends StatefulWidget {
  final FlipTrack track;
  final List<String> lines;
  final int start;
  final LyricDesign design;
  const LyricShareScreen({
    super.key,
    required this.track,
    required this.lines,
    this.start = 0,
    this.design = LyricDesign.colour,
  });

  @override
  State<LyricShareScreen> createState() => _LyricShareScreenState();
}

class _LyricShareScreenState extends State<LyricShareScreen> {
  late int _first = widget.start.clamp(0, widget.lines.length - 1);
  late int _last = _first;
  late LyricDesign _design = widget.design;
  Color _tone = kFallbackTone;
  final _startKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    coverTone(widget.track.thumbnailUrl).then((c) {
      if (c != null && mounted) setState(() => _tone = c);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _startKey.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.3);
    });
  }

  void _pick(int i) {
    HapticFeedback.selectionClick();
    final r = pickLine(i, first: _first, last: _last, max: _maxLines);
    setState(() {
      _first = r.first;
      _last = r.last;
    });
  }

  Future<void> _setDesign(LyricDesign d) async {
    setState(() => _design = d);
    await (await SharedPreferences.getInstance()).setInt(_designKey, d.index);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.track;
    final card = LyricCard(t, widget.lines.sublist(_first, _last + 1), _design, _tone);
    final count = _last - _first + 1;
    const soft = Color(0xB3FFFFFF);

    return AnnotatedRegion(
      value: SystemUiOverlayStyle.light,
      child: Material(
        color: const Color(0xFF101015),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('SHARE LYRICS',
                              style: NeuTheme.display(context, size: 16, color: Colors.white)),
                          const SizedBox(height: 3),
                          Text('${isolated(t.title)} · ${isolated(t.artistName)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NeuTheme.caption(context, size: 13, color: soft)),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, color: Colors.white),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 5,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: AnimatedSwitcher(
                    duration: NeuTheme.animDuration,
                    child: Center(
                      key: ValueKey(_design),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: ColoredBox(
                          // Shows where a sticker is see-through.
                          color: const Color(0xFF24242C),
                          child: ShareCardView(card),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final d in LyricDesign.values)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child:
                            StoryChip(d.label, selected: d == _design, onTap: () => _setDesign(d)),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('LINES', style: NeuTheme.label(context, color: soft)),
                    ),
                    Text(count >= _maxLines ? '$count of $_maxLines, the most' : '$count of $_maxLines',
                        style: NeuTheme.caption(context, size: 12.5, color: soft)),
                  ],
                ),
              ),
              Expanded(
                flex: 3,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, l) in widget.lines.indexed)
                        GestureDetector(
                          key: i == widget.start ? _startKey : null,
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _pick(i),
                          child: AnimatedContainer(
                            duration: NeuTheme.animFast,
                            margin: const EdgeInsets.only(bottom: 2),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            decoration: BoxDecoration(
                              color: i >= _first && i <= _last
                                  ? Colors.white.withAlpha(38)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              l,
                              textDirection: textDirectionOf(l),
                              style: NeuTheme.body(context,
                                  size: 15,
                                  weight: FontWeight.w600,
                                  color: i >= _first && i <= _last ? Colors.white : soft),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: CardActions(
                  export: CardExport(context, card,
                      what: 'Lyric card', fileName: '${t.title} lyrics'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
