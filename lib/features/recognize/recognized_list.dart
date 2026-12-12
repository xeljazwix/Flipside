import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/player/player_provider.dart';
import '../../core/recognize/recognize_history.dart';
import '../../core/recognize/recognize_provider.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/ui/kit/artwork.dart';
import '../../core/ui/kit/common.dart';
import '../../core/ui/kit/motion.dart';
import '../../core/ui/kit/sheets.dart';
import '../../core/ui/widgets/neu_icon_button.dart';
import 'recognize_page.dart';

class RecognizedSliver extends ConsumerWidget {
  const RecognizedSliver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(recognizeHistoryProvider);
    if (list.isEmpty) {
      return SliverToBoxAdapter(
        child: MessageState(
          icon: Icons.mic_none_rounded,
          title: 'Nothing recognized yet',
          message: 'Songs you recognize with the mic show up here.',
          actionLabel: 'Listen',
          onAction: () => showRecognize(),
        ),
      );
    }
    final now = DateTime.now();
    return SliverMainAxisGroup(slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Row(
            children: [
              Icon(Icons.graphic_eq_rounded, size: 18, color: NeuTheme.accentColor(context)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  list.length == 1 ? '1 song recognized' : '${list.length} songs recognized',
                  style: NeuTheme.caption(context, size: 13),
                ),
              ),
              Builder(
                builder: (anchor) => NeuIconButton(
                  icon: Icons.mic_none_rounded,
                  size: 50,
                  isAccent: true,
                  tooltip: 'Recognize a song',
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    showRecognize(from: anchor);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      SliverList.builder(
        itemCount: list.length,
        itemBuilder: (c, i) => _RecognizedTile(song: list[i], now: now),
      ),
    ]);
  }
}

class _RecognizedTile extends ConsumerWidget {
  final RecognizedSong song;
  final DateTime now;
  const _RecognizedTile({required this.song, required this.now});

  Future<void> _play(BuildContext context, WidgetRef ref) async {
    final history = ref.read(recognizeHistoryProvider.notifier);
    final player = ref.read(playerProvider.notifier);
    var track = song.track;
    if (track == null) {
      track = await RecognizeNotifier.lookUp(song.match);
      history.setTrack(song.match, track);
    }
    if (track != null) {
      player.playTrack(track);
    } else if (context.mounted) {
      showToast(context, 'Not on YouTube Music', error: true);
    }
  }

  void _options(BuildContext context, WidgetRef ref) {
    final m = song.match;
    showNeuSheet<void>((ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 6, 24, 10),
              child: Row(
                children: [
                  Artwork(url: m.coverUrl, width: 52, height: 52, radius: 12),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(m.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NeuTheme.body(ctx, size: 16, weight: FontWeight.w700)),
                        Text(m.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NeuTheme.caption(ctx, size: 13)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SheetAction(
              icon: Icons.play_arrow_rounded,
              label: 'Play',
              onTap: () {
                Navigator.of(ctx).pop();
                _play(context, ref);
              },
            ),
            SheetAction(
              icon: Icons.forum_outlined,
              label: 'Ask Sonar about it',
              onTap: () {
                Navigator.of(ctx).pop();
                askSonarAbout(ref, m);
              },
            ),
            if (song.track != null)
              SheetAction(
                icon: Icons.more_horiz_rounded,
                label: 'More options',
                onTap: () {
                  Navigator.of(ctx).pop();
                  showTrackOptions(song.track!);
                },
              ),
            SheetAction(
              icon: Icons.delete_outline_rounded,
              label: 'Remove from this list',
              onTap: () {
                Navigator.of(ctx).pop();
                ref.read(recognizeHistoryProvider.notifier).remove(song);
              },
            ),
          ],
        ));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = song.match;
    return Pressable(
      pressedScale: 0.98,
      onTap: () => _play(context, ref),
      onLongPress: () => _options(context, ref),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 7, 8, 7),
        child: Row(
          children: [
            Artwork(url: m.coverUrl, width: 52, height: 52, radius: 12),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.body(context, size: 15, weight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text('${m.artist} • ${RecognizedSong.when(song.at, now)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.caption(context, size: 13)),
                ],
              ),
            ),
            NeuIconButton(
              icon: Icons.more_vert_rounded,
              size: 40,
              tooltip: 'Options',
              onPressed: () => _options(context, ref),
            ),
          ],
        ),
      ),
    );
  }
}
