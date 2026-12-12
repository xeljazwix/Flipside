import 'package:flutter/material.dart';

import '../../theme/neumorphic_theme.dart';
import '../widgets/neu_button.dart';
import '../widgets/neu_container.dart';
import 'motion.dart';

export 'toast.dart';

class SectionHeader extends StatelessWidget {
  final String title;
  final String? strapline;
  final VoidCallback? onMore;
  final EdgeInsetsGeometry padding;

  const SectionHeader({
    super.key,
    required this.title,
    this.strapline,
    this.onMore,
    this.padding = const EdgeInsets.fromLTRB(20, 8, 12, 14),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (strapline != null && strapline!.isNotEmpty) ...[
                  Text(strapline!.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.caption(context, size: 11).copyWith(
                          letterSpacing: 1.4, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                ],
                Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.display(context, size: 18, letterSpacing: 0.6)),
              ],
            ),
          ),
          if (onMore != null)
            Pressable(
              onTap: onMore,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('See all',
                        style: NeuTheme.body(context,
                            size: 13,
                            weight: FontWeight.w600,
                            color: NeuTheme.accentColor(context))),
                    Icon(Icons.chevron_right_rounded,
                        size: 18, color: NeuTheme.accentColor(context)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class MessageState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const MessageState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  const MessageState.error({
    super.key,
    this.message = 'Check your connection and try again.',
    this.onAction,
  })  : icon = Icons.cloud_off_rounded,
        title = "Couldn't load this",
        actionLabel = 'Retry';

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
        child: FadeSlideIn(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              NeuContainer(
                width: 84,
                height: 84,
                borderRadius: 42,
                child: Icon(icon, size: 36, color: NeuTheme.accentColor(context)),
              ),
              const SizedBox(height: 22),
              Text(title,
                  textAlign: TextAlign.center,
                  style: NeuTheme.body(context, size: 17, weight: FontWeight.w700)),
              if (message != null) ...[
                const SizedBox(height: 8),
                Text(message!,
                    textAlign: TextAlign.center,
                    style: NeuTheme.caption(context, size: 14)),
              ],
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 22),
                NeuButton.accent(
                  onPressed: onAction,
                  borderRadius: 26,
                  child: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class NeuTabs extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final EdgeInsetsGeometry margin;

  const NeuTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.margin = const EdgeInsets.symmetric(horizontal: 20),
  });

  @override
  Widget build(BuildContext context) {
    final base = NeuTheme.surface(context);
    return Padding(
      padding: margin,
      child: Container(
        height: 46,
        padding: const EdgeInsets.all(5),
        decoration: NeuTheme.insetDecoration(base, radius: 23),
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth / labels.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: NeuTheme.animDuration,
                curve: NeuTheme.animCurve,
                left: w * index,
                top: 0,
                bottom: 0,
                width: w,
                child: Container(
                  decoration: BoxDecoration(
                    color: base,
                    gradient: NeuTheme.convexOn(base),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: NeuTheme.raisedOn(base, intensity: 0.8, distance: 3),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < labels.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onChanged(i),
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: NeuTheme.animFast,
                            style: NeuTheme.body(
                              context,
                              size: 13,
                              weight: i == index ? FontWeight.w700 : FontWeight.w500,
                              color: i == index
                                  ? NeuTheme.accentColor(context)
                                  : NeuTheme.onSurfaceVariant(context),
                            ),
                            child: Text(labels[i],
                                maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        }),
      ),
    );
  }
}

class NeuChips extends StatelessWidget {
  final List<String> labels;
  final int? selected;
  final ValueChanged<int> onTap;
  final EdgeInsetsGeometry padding;

  const NeuChips({
    super.key,
    required this.labels,
    required this.selected,
    required this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 20),
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 50,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding.add(const EdgeInsets.symmetric(vertical: 6)),
        clipBehavior: Clip.none,
        itemCount: labels.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final sel = i == selected;
          return NeuContainer(
            onTap: () => onTap(i),
            isPressed: sel,
            borderRadius: 19,
            distance: 3,
            intensity: 0.85,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: Text(
                labels[i],
                style: NeuTheme.body(context,
                    size: 13,
                    weight: sel ? FontWeight.w700 : FontWeight.w500,
                    color: sel
                        ? NeuTheme.accentColor(context)
                        : NeuTheme.onSurface(context)),
              ),
            ),
          );
        },
      ),
    );
  }
}

class ExplicitBadge extends StatelessWidget {
  const ExplicitBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 5),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: NeuTheme.onSurfaceVariant(context).withAlpha(60),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text('E',
          style: NeuTheme.body(context,
              size: 9, weight: FontWeight.w800, color: NeuTheme.onSurface(context))),
    );
  }
}

String formatDuration(Duration? d) {
  if (d == null) return '';
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

