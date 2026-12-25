import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/youtube_music_service.dart';
import '../../library/library_actions.dart';
import '../../models/music_models.dart';
import '../../theme/neumorphic_theme.dart';
import '../widgets/neu_icon_button.dart';
import 'common.dart';

/// [raised] draws it as a neumorphic round button; [glass] is the frosted
/// variant, for artwork or tinted backdrops. Otherwise a bare icon.
class LikeButton extends ConsumerStatefulWidget {
  final FlipTrack track;
  final double size;
  final bool raised;
  final bool glass;

  const LikeButton({
    super.key,
    required this.track,
    this.size = 24,
    this.raised = false,
    this.glass = false,
  });

  @override
  ConsumerState<LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends ConsumerState<LikeButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  Future<void> _toggle(bool liked) async {
    final onSpotify = ref.read(likesOnSpotifyProvider);
    if (!YouTubeMusicService.instance.isAuthenticated && !onSpotify) {
      showAnchoredToast(context, 'Sign in from Library to like songs',
          icon: Icons.lock_outline_rounded);
      return;
    }
    if (!liked) {
      HapticFeedback.mediumImpact();
      _pop.forward(from: 0);
    }
    final r = await ref
        .read(libraryActionsProvider.notifier)
        .toggleSongLike(widget.track, currentlyLiked: liked);
    if (!mounted) return;
    if (r == null) {
      showAnchoredToast(context, "Couldn't update your likes");
    } else {
      final list = onSpotify ? 'Liked Songs on Spotify' : 'Liked Music';
      showAnchoredToast(context, r ? 'Added to $list' : 'Removed from $list',
          emphasis: r,
          icon: r ? Icons.favorite_rounded : Icons.heart_broken_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final liked = ref.watch(isSongLikedProvider(widget.track.id));
    final color = liked ? NeuTheme.accentColor(context) : null;
    final icon = liked ? Icons.favorite_rounded : Icons.favorite_border_rounded;

    Widget pop(Widget child) => AnimatedBuilder(
          animation: _pop,
          builder: (context, c) {
            final t = _pop.value;
            final s = t == 0 ? 1.0 : 1 + 0.35 * Curves.elasticOut.transform(t) * (1 - t);
            return Transform.scale(scale: s, child: c);
          },
          child: child,
        );

    if (widget.raised) {
      return pop(NeuIconButton(
        icon: icon,
        size: widget.size,
        isHeld: liked,
        glass: widget.glass,
        iconColor: color,
        onPressed: () => _toggle(liked),
      ));
    }
    return pop(IconButton(
      onPressed: () => _toggle(liked),
      icon: AnimatedSwitcher(
        duration: NeuTheme.animFast,
        transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
        child: Icon(icon,
            key: ValueKey(liked),
            size: widget.size,
            color: color ?? NeuTheme.onSurfaceVariant(context)),
      ),
    ));
  }
}
