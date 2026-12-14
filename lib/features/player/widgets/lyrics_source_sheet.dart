import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/lyrics_service.dart';
import '../../../core/api/lyrics_sources.dart';
import '../../../core/player/lyrics_provider.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/glass.dart';
import '../../../core/ui/kit/liquid.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/sheets.dart';

/// A small glass pill over the lyrics naming their source and timing.
/// Tapping it opens [showLyricsSources].
class LyricsSourcePill extends ConsumerWidget {
  const LyricsSourcePill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyrics = ref.watch(lyricsProvider);
    final result = lyrics.result;
    final show = result != null && result.hasAnyLyrics;
    final more = lyrics.options.length > 1 || lyrics.searching;
    return AnimatedSwitcher(
      duration: NeuTheme.animDuration,
      switchInCurve: NeuTheme.animCurve,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: 0.85, end: 1.0).animate(a), child: child),
      ),
      child: !show
          ? const SizedBox.shrink(key: ValueKey('none'))
          : Pressable(
              key: ValueKey(result.source),
              onTap: () {
                HapticFeedback.selectionClick();
                showLyricsSources();
              },
              child: Glass(
                radius: 16,
                liquid: LiquidTarget.playerControls,
                padding: const EdgeInsets.fromLTRB(12, 7, 9, 7),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_timingIcon(LyricsTiming.of(result)), size: 14, color: NeuTheme.accentColor(context)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        result.source,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NeuTheme.body(context, size: 12, weight: FontWeight.w700, color: NeuTheme.onSurface(context)),
                      ),
                    ),
                    if (more) ...[
                      const SizedBox(width: 2),
                      Icon(Icons.unfold_more_rounded, size: 16, color: NeuTheme.onSurfaceVariant(context)),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}

IconData _timingIcon(LyricsTiming t) => switch (t) {
      LyricsTiming.word => Icons.graphic_eq_rounded,
      LyricsTiming.line => Icons.subject_rounded,
      LyricsTiming.plain => Icons.notes_rounded,
    };

/// Lists every source that found the current song, best first, and lets
/// the listener pick one. Sources still looking show a loading row.
Future<void> showLyricsSources() => showNeuSheet<void>((context) => const _LyricsSources());

class _LyricsSources extends ConsumerWidget {
  const _LyricsSources();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyrics = ref.watch(lyricsProvider);
    final current = lyrics.result?.source;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(0, 14, 0, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
            child: Text('LYRICS SOURCE', style: NeuTheme.label(context)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
            child: Text(
              'Best first. Your pick is kept for this song until the app closes.',
              style: NeuTheme.caption(context),
            ),
          ),
          for (final (i, o) in lyrics.options.indexed)
            FadeSlideIn(
              index: i,
              child: _SourceRow(
                result: o,
                selected: o.source == current,
                onTap: () {
                  ref.read(lyricsProvider.notifier).choose(o.source);
                  Navigator.of(context).pop();
                },
              ),
            ),
          AnimatedSize(
            duration: NeuTheme.animDuration,
            curve: NeuTheme.animCurve,
            child: lyrics.searching
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: NeuTheme.accentColor(context)),
                        ),
                        const SizedBox(width: 18),
                        Text('Checking other sources…', style: NeuTheme.body(context, size: 14, color: NeuTheme.onSurfaceVariant(context))),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  final LyricsResult result;
  final bool selected;
  final VoidCallback onTap;

  const _SourceRow({required this.result, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final timing = LyricsTiming.of(result);
    return InkWell(
      onTap: selected
          ? null
          : () {
              HapticFeedback.selectionClick();
              onTap();
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        child: Row(
          children: [
            Icon(_timingIcon(timing), size: 22, color: selected ? accent : NeuTheme.onSurfaceVariant(context)),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    result.source,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.body(
                      context,
                      size: 15,
                      weight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? accent : NeuTheme.onSurface(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(timing.label, style: NeuTheme.caption(context)),
                ],
              ),
            ),
            AnimatedOpacity(
              opacity: selected ? 1 : 0,
              duration: NeuTheme.animFast,
              child: Icon(Icons.check_rounded, size: 20, color: accent),
            ),
          ],
        ),
      ),
    );
  }
}
