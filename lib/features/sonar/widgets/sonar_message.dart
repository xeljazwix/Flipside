import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/networking/app_router.dart';
import '../../../core/sonar/sonar_chat.dart';
import '../../../core/sonar/sonar_markdown.dart';
import '../../../core/sonar/sonar_models.dart';
import '../../../core/sonar/sonar_store.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/sonar_orb.dart';
import '../../../core/ui/kit/toast.dart';
import '../../../core/ui/widgets/neu_button.dart';
import '../../../core/ui/widgets/neu_container.dart';
import 'sonar_cards.dart';

class SonarUserBubble extends StatelessWidget {
  final SonarMessage message;
  final VoidCallback? onLongPress;

  const SonarUserBubble({super.key, required this.message, this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final on = NeuTheme.onAccentColor(context);
    final images = message.images;
    return Align(
      alignment: Alignment.centerRight,
      child: LayoutBuilder(builder: (context, box) {
        return ConstrainedBox(
          constraints: BoxConstraints(maxWidth: box.maxWidth * 0.82),
          child: GestureDetector(
            onLongPress: onLongPress,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (images.isNotEmpty)
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final n in images) _SentImage(name: n, size: images.length == 1 ? 184 : 112),
                    ],
                  ),
                if (images.isNotEmpty && message.text.isNotEmpty) const SizedBox(height: 8),
                if (message.text.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 11, 16, 12),
                    decoration: BoxDecoration(
                      gradient: NeuTheme.accentConvex(accent),
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(22),
                        topRight: Radius.circular(22),
                        bottomLeft: Radius.circular(22),
                        bottomRight: Radius.circular(8),
                      ),
                      boxShadow: NeuTheme.accentShadows(NeuTheme.surface(context), accent, 40),
                    ),
                    child: Text(message.text, style: NeuTheme.body(context, size: 15, color: on)),
                  ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

/// An image the user sent. Chats restored from a backup have no images, so a
/// placeholder shows.
class _SentImage extends StatefulWidget {
  final String name;
  final double size;
  const _SentImage({required this.name, required this.size});

  @override
  State<_SentImage> createState() => _SentImageState();
}

class _SentImageState extends State<_SentImage> {
  late final Future<File> _file = SonarImageStore.instance.file(widget.name);

  void _view(File f) {
    final ctx = AppRouter.navigatorContext ?? context;
    showGeneralDialog<void>(
      context: ctx,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withAlpha(235),
      transitionDuration: NeuTheme.animDuration,
      pageBuilder: (c, _, _) => GestureDetector(
        onTap: () => Navigator.of(c).pop(),
        child: SafeArea(
          child: Center(
            child: InteractiveViewer(maxScale: 5, child: Image.file(f)),
          ),
        ),
      ),
      transitionBuilder: (c, a, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: NeuTheme.animCurve),
        child: ScaleTransition(
          scale: Tween(begin: 0.94, end: 1.0).animate(CurvedAnimation(parent: a, curve: NeuTheme.animCurve)),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final radius = BorderRadius.circular(18);
    Widget placeholder({bool missing = false}) => Container(
          width: s,
          height: s,
          decoration: BoxDecoration(color: NeuTheme.surfaceVariant(context), borderRadius: radius),
          child: missing
              ? Icon(Icons.hide_image_outlined, color: NeuTheme.onSurfaceVariant(context))
              : null,
        );
    return FutureBuilder<File>(
      future: _file,
      builder: (context, snap) {
        final f = snap.data;
        if (f == null) return placeholder(missing: snap.hasError);
        return Pressable(
          onTap: () => _view(f),
          child: ClipRRect(
            borderRadius: radius,
            child: Image.file(
              f,
              width: s,
              height: s,
              fit: BoxFit.cover,
              cacheWidth: (s * MediaQuery.devicePixelRatioOf(context)).round(),
              errorBuilder: (_, _, _) => placeholder(missing: true),
              frameBuilder: (context, child, frame, sync) => sync
                  ? child
                  : AnimatedOpacity(
                      opacity: frame == null ? 0 : 1,
                      duration: NeuTheme.animFast,
                      child: child,
                    ),
            ),
          ),
        );
      },
    );
  }
}

class SonarAnswer extends StatelessWidget {
  final SonarMessage message;

  final bool live;
  final SonarPhase phase;

  /// The last message of the chat (it can be retried or written again).
  final bool last;

  final VoidCallback? onRetry;
  final VoidCallback? onLongPress;

  final String? activity;

  const SonarAnswer({
    super.key,
    required this.message,
    required this.live,
    required this.phase,
    required this.last,
    this.onRetry,
    this.onLongPress,
    this.activity,
  });

  static List<Widget> _body(SonarMessage m, {required bool live, required bool last}) {
    final out = <Widget>[];
    var at = 0;
    for (final x in SonarCardMarker.any.allMatches(m.text)) {
      final chunk = m.text.substring(at, x.start).trim();
      if (chunk.isNotEmpty) out.add(SonarMarkdownView(text: chunk));
      final i = int.parse(x.group(2)!);
      if (x.group(1) == 'pics') {
        if (i < m.pictures.length && m.pictures[i].items.isNotEmpty) {
          out.add(SonarPicturesView(key: ValueKey('${m.id}:p$i'), group: m.pictures[i]));
        }
      } else if (x.group(1) == 'ask') {
        if (i < m.questions.length && m.questions[i].question.isNotEmpty) {
          out.add(SonarQuestionCard(
            key: ValueKey('${m.id}:q$i'),
            messageId: m.id,
            index: i,
            question: m.questions[i],
            open: last && !live,
          ));
        }
      } else if (x.group(1) == 'draft') {
        if (i < m.drafts.length && m.drafts[i].title.isNotEmpty) {
          out.add(SonarDraftCard(
            key: ValueKey('${m.id}:d$i'),
            messageId: m.id,
            index: i,
            draft: m.drafts[i],
            live: live,
          ));
        }
      } else if (i < m.cards.length && m.cards[i].items.isNotEmpty) {
        out.add(SonarCardsView(key: ValueKey('${m.id}:$i'), group: m.cards[i]));
      }
      at = x.end;
    }
    final rest = m.text.substring(at).trim();
    if (rest.isNotEmpty) out.add(SonarMarkdownView(text: rest));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final m = message;
    final thinkingNow = live && phase == SonarPhase.thinking;
    final working = live && phase == SonarPhase.working;
    final waiting = live && !m.hasContent && phase == SonarPhase.waiting;
    // Between rounds (the next request, a rate-limit wait, showing cards)
    // the answer already has text: the dots go under it.
    final waitingMore = live &&
        m.hasContent &&
        (phase == SonarPhase.waiting || (working && activity == null));
    final showThinking = m.thinking.isNotEmpty || m.thinkingMs != null || thinkingNow;
    final showSteps = m.steps.isNotEmpty || (working && activity != null);
    final mood = !live
        ? OrbMood.idle
        : phase == SonarPhase.writing
            ? OrbMood.speaking
            : OrbMood.thinking;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: live ? null : onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SonarOrb(size: 28, mood: mood, animate: live),
              const SizedBox(width: 8),
              Text('Sonar', style: NeuTheme.body(context, size: 13.5, weight: FontWeight.w700)),
              if (m.model != null)
                Flexible(
                  child: Text(
                    '  ·  ${m.model}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.caption(context, size: 12),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: AnimatedSize(
              duration: NeuTheme.animDuration,
              curve: NeuTheme.animCurve,
              alignment: Alignment.topLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showThinking)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ThinkingBlock(
                        text: m.thinking,
                        ms: m.thinkingMs,
                        live: thinkingNow,
                      ),
                    ),
                  if (showSteps)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _Steps(steps: m.steps, active: working ? activity : null),
                    ),
                  if (waiting) const _TypingDots(),
                  ..._body(m, live: live, last: last),
                  if (waitingMore)
                    const Padding(padding: EdgeInsets.only(top: 6), child: _TypingDots()),
                  if (m.notice != null) _Note(icon: Icons.info_outline_rounded, text: m.notice!),
                  if (m.stopped && m.error == null) const _Note(icon: Icons.stop_circle_outlined, text: 'Stopped'),
                  if (m.error != null)
                    _ErrorCard(message: m.error!, onRetry: last ? onRetry : null),
                  if (!live && last && m.error == null && m.hasContent)
                    _AnswerActions(text: SonarCardMarker.forCopy(m), onRegenerate: onRetry),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Thinking…" while the model reasons, with the latest of its reasoning
/// running underneath; "Thought for 6 s" afterwards, which opens to show
/// all of it.
class _ThinkingBlock extends StatefulWidget {
  final String text;
  final int? ms;
  final bool live;

  const _ThinkingBlock({required this.text, required this.ms, required this.live});

  @override
  State<_ThinkingBlock> createState() => _ThinkingBlockState();
}

class _ThinkingBlockState extends State<_ThinkingBlock> {
  bool _open = false;

  String get _label {
    if (widget.live) return 'Thinking…';
    final ms = widget.ms;
    if (ms == null) return 'Thought it over';
    final s = (ms / 1000).round();
    if (s < 1) return 'Thought for a moment';
    if (s < 60) return 'Thought for $s s';
    return 'Thought for ${s ~/ 60} min ${s % 60} s';
  }

  String get _tail {
    final t = widget.text.trim().replaceAll(RegExp(r'\s+'), ' ').replaceAll('**', '');
    return t.length <= 140 ? t : '…${t.substring(t.length - 140)}';
  }

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final muted = NeuTheme.onSurfaceVariant(context);
    final canOpen = !widget.live && widget.text.trim().isNotEmpty;
    final header = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.psychology_alt_outlined, size: 17, color: widget.live ? accent : muted),
        const SizedBox(width: 6),
        Flexible(
          child: widget.live
              ? Breathing(
                  child: Text(_label,
                      style: NeuTheme.body(context, size: 13, weight: FontWeight.w600, color: accent)),
                )
              : Text(_label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NeuTheme.body(context, size: 13, weight: FontWeight.w600, color: muted)),
        ),
        if (canOpen)
          AnimatedRotation(
            turns: _open ? 0.5 : 0,
            duration: NeuTheme.animDuration,
            curve: NeuTheme.animCurve,
            child: Icon(Icons.expand_more_rounded, size: 18, color: muted),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: canOpen
              ? () {
                  HapticFeedback.selectionClick();
                  setState(() => _open = !_open);
                }
              : null,
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: header),
        ),
        if (widget.live && _tail.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 23),
            child: AnimatedSwitcher(
              duration: NeuTheme.animFast,
              child: Text(
                _tail,
                key: ValueKey(_tail.length ~/ 40),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: NeuTheme.caption(context, size: 12.5).copyWith(fontStyle: FontStyle.italic),
              ),
            ),
          ),
        AnimatedSize(
          duration: NeuTheme.animDuration,
          curve: NeuTheme.animCurve,
          alignment: Alignment.topLeft,
          child: _open && canOpen
              ? Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: NeuTheme.insetDecoration(NeuTheme.surface(context), radius: 18),
                  child: SonarMarkdownView(text: widget.text, size: 13, muted: true),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots();

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    return SizedBox(
      height: 22,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Builder(builder: (context) {
                final t = (_c.value - i * 0.16) % 1.0;
                final up = math.sin(math.pi * (t / 0.5).clamp(0.0, 1.0));
                return Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 6),
                  transform: Matrix4.translationValues(0, -5 * up, 0),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: 0.45 + 0.55 * up),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

/// What Sonar looked up for this answer: the running step pulses; done
/// steps fold into one line when there are several.
class _Steps extends StatefulWidget {
  final List<String> steps;
  final String? active;
  const _Steps({required this.steps, this.active});

  @override
  State<_Steps> createState() => _StepsState();
}

class _StepsState extends State<_Steps> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final muted = NeuTheme.onSurfaceVariant(context);
    final accent = NeuTheme.accentColor(context);
    Widget row(IconData icon, String text, Color color) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 7),
              Flexible(
                child: Text(text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.caption(context, size: 12.5, color: color)),
              ),
            ],
          ),
        );
    final steps = widget.steps;
    final fold = steps.length > 2 && widget.active == null;
    return AnimatedSize(
      duration: NeuTheme.animDuration,
      curve: NeuTheme.animCurve,
      alignment: Alignment.topLeft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (fold && !_open)
            Pressable(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _open = true);
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: row(Icons.travel_explore_rounded, 'Looked up ${steps.length} things', muted)),
                  Icon(Icons.expand_more_rounded, size: 16, color: muted),
                ],
              ),
            )
          else
            for (final s in steps) row(Icons.check_circle_outline_rounded, s, muted),
          if (widget.active != null)
            Breathing(child: row(Icons.travel_explore_rounded, '${widget.active}…', accent)),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Note({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final muted = NeuTheme.onSurfaceVariant(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(icon, size: 15, color: muted),
          const SizedBox(width: 6),
          Flexible(child: Text(text, style: NeuTheme.caption(context, size: 12.5))),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const _ErrorCard({required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: NeuContainer(
        borderRadius: 20,
        distance: 4,
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, color: NeuTheme.error, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Text(message, style: NeuTheme.body(context, size: 13.5)),
            ),
            if (onRetry != null) ...[
              const SizedBox(width: 10),
              NeuButton.accent(
                borderRadius: 16,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                onPressed: onRetry,
                child: const Text('Retry', style: TextStyle(fontSize: 13)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AnswerActions extends StatelessWidget {
  final String text;
  final VoidCallback? onRegenerate;
  const _AnswerActions({required this.text, this.onRegenerate});

  @override
  Widget build(BuildContext context) {
    final muted = NeuTheme.onSurfaceVariant(context);
    Widget action(IconData icon, String label, VoidCallback onTap) => Pressable(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: muted),
                const SizedBox(width: 5),
                Text(label, style: NeuTheme.caption(context, size: 12)),
              ],
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Builder(
            builder: (context) => action(Icons.content_copy_rounded, 'Copy', () {
              Clipboard.setData(ClipboardData(text: SonarMarkdown.plain(text)));
              showAnchoredToast(context, 'Copied');
            }),
          ),
          if (onRegenerate != null) action(Icons.refresh_rounded, 'Again', onRegenerate!),
        ],
      ),
    );
  }
}

class SonarMarkdownView extends StatelessWidget {
  final String text;
  final double size;

  final bool muted;

  const SonarMarkdownView({super.key, required this.text, this.size = 15, this.muted = false});

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final color = muted ? NeuTheme.onSurfaceVariant(context) : NeuTheme.onSurface(context);
    final base = NeuTheme.body(context, size: size, color: color, height: 1.45);
    final blocks = SonarMarkdown.parse(text);

    TextSpan spans(String s, {TextStyle? style}) {
      final st = style ?? base;
      return TextSpan(children: [
        for (final x in SonarMarkdown.inline(s))
          TextSpan(
            text: x.text,
            style: st.copyWith(
              fontWeight: x.bold ? FontWeight.w700 : null,
              fontStyle: x.italic ? FontStyle.italic : null,
              color: x.link != null ? accent : null,
              decoration: x.link != null ? TextDecoration.underline : null,
              decorationColor: accent.withValues(alpha: 0.5),
              backgroundColor: x.code ? NeuTheme.surfaceVariant(context) : null,
              fontSize: x.code ? size - 1 : null,
            ),
          ),
      ]);
    }

    final children = <Widget>[];
    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      final prev = i == 0 ? null : blocks[i - 1].type;
      final listy = b.type == MdBlockType.bullet || b.type == MdBlockType.numbered;
      final gap = i == 0
          ? 0.0
          : listy && (prev == MdBlockType.bullet || prev == MdBlockType.numbered)
              ? 5.0
              : b.type == MdBlockType.heading
                  ? 14.0
                  : 9.0;
      children.add(SizedBox(height: gap));
      children.add(switch (b.type) {
        MdBlockType.paragraph => Text.rich(spans(b.text)),
        MdBlockType.heading => Text.rich(spans(
            b.text,
            style: NeuTheme.body(context,
                size: switch (b.level) {
                  1 => size + 4,
                  2 => size + 2,
                  _ => size + 0.5,
                },
                weight: FontWeight.w800,
                color: color,
                height: 1.3),
          )),
        MdBlockType.bullet || MdBlockType.numbered => Padding(
            padding: EdgeInsets.only(left: 16.0 * b.level),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: b.type == MdBlockType.numbered ? 24 : 16,
                  child: b.type == MdBlockType.numbered
                      ? Text('${b.number}.',
                          style: NeuTheme.body(context,
                              size: size, weight: FontWeight.w700, color: accent, height: 1.45))
                      : Padding(
                          padding: EdgeInsets.only(top: size * 0.62),
                          child: Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: b.level == 0 ? accent : accent.withValues(alpha: 0.5),
                            ),
                          ),
                        ),
                ),
                Expanded(child: Text.rich(spans(b.text))),
              ],
            ),
          ),
        MdBlockType.quote => Container(
            padding: const EdgeInsets.only(left: 12, top: 2, bottom: 2),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: accent.withValues(alpha: 0.6), width: 3)),
            ),
            child: Text.rich(spans(b.text,
                style: base.copyWith(
                    fontStyle: FontStyle.italic, color: NeuTheme.onSurfaceVariant(context)))),
          ),
        MdBlockType.code => Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: NeuTheme.insetDecoration(NeuTheme.surface(context), radius: 14),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(b.text, style: NeuTheme.body(context, size: size - 2, color: color)),
            ),
          ),
        MdBlockType.rule => Container(height: 1, color: NeuTheme.divider(context)),
      });
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
  }
}
