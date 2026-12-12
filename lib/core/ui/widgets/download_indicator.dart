import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../theme/neumorphic_theme.dart';
import '../../../features/settings/providers/download_provider.dart';

class DownloadIndicator extends ConsumerWidget {
  final String videoId;
  final double size;

  const DownloadIndicator({
    super.key,
    required this.videoId,
    this.size = 18,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The provider is seeded from the downloads folder at startup; watch
    // only this track's entry so other tracks' progress doesn't rebuild it.
    final downloadState = ref.watch(downloadProvider.select((m) => m[videoId]));

    if (downloadState == null) return const SizedBox.shrink();

    if (downloadState.isDownloading) {
      return SizedBox(
        width: size,
        height: size,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          value: downloadState.progress > 0 ? downloadState.progress : null,
          color: NeuTheme.accentColor(context),
        ),
      );
    }

    if (downloadState.isDownloaded) {
      return Icon(
        Icons.download_done_rounded,
        size: size,
        color: NeuTheme.accentColor(context),
      );
    }

    return const SizedBox.shrink();
  }
}
