import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/artwork.dart';
import '../../settings/providers/download_provider.dart';

/// Downloads that run, wait or failed, above the finished ones.
class DownloadQueueSliver extends ConsumerWidget {
  const DownloadQueueSliver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(downloadProvider).values.where((s) => s.listed).toList();
    final notifier = ref.read(downloadProvider.notifier);
    final left = all.where((s) => s.isDownloading).length;
    return SliverMainAxisGroup(slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(left > 0 ? 'DOWNLOADING' : 'NOT DOWNLOADED', style: NeuTheme.label(context)),
                    if (left > 0)
                      Text('$left ${left == 1 ? 'song' : 'songs'} left',
                          style: NeuTheme.caption(context, size: 12.5)),
                  ],
                ),
              ),
              if (left > 1)
                TextButton(onPressed: notifier.cancelAll, child: const Text('Cancel all')),
            ],
          ),
        ),
      ),
      SliverList.builder(
        itemCount: all.length,
        itemBuilder: (_, i) => _Row(key: ValueKey(all[i].track!.id), item: all[i]),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 20)),
    ]);
  }
}

class _Row extends ConsumerWidget {
  final DownloadState item;
  const _Row({super.key, required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = item.track!;
    final notifier = ref.read(downloadProvider.notifier);
    final accent = NeuTheme.accentColor(context);
    final failed = item.error != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 10, 6),
      child: Row(
        children: [
          Artwork.square(t.thumbnailUrl, size: 46, radius: 10),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.body(context, size: 14.5, weight: FontWeight.w600)),
                const SizedBox(height: 4),
                if (failed || item.isWaiting)
                  Text(failed ? item.error! : 'Waiting',
                      style: NeuTheme.caption(context,
                          size: 12.5, color: failed ? NeuTheme.error : null))
                else
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: item.progress > 0 ? item.progress : null,
                            minHeight: 5,
                            color: accent,
                            backgroundColor: accent.withAlpha(40),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text('${(item.progress * 100).round()}%',
                          style: NeuTheme.caption(context, size: 12)),
                    ],
                  ),
              ],
            ),
          ),
          if (failed)
            IconButton(
              tooltip: 'Try again',
              onPressed: () => notifier.retry(t.id),
              icon: Icon(Icons.refresh_rounded, color: accent),
            ),
          IconButton(
            tooltip: failed ? 'Dismiss' : 'Cancel',
            onPressed: () => failed ? notifier.dismiss(t.id) : notifier.cancel(t.id),
            icon: Icon(Icons.close_rounded, color: NeuTheme.onSurfaceVariant(context)),
          ),
        ],
      ),
    );
  }
}
