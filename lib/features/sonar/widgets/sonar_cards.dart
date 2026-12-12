import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/music_models.dart';
import '../../../core/player/player_provider.dart';
import '../../../core/sonar/sonar_chat.dart';
import '../../../core/sonar/sonar_models.dart';
import '../../../core/sonar/sonar_toolbox.dart';
import '../../../core/sonar/sonar_tools.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/artwork.dart';
import '../../../core/ui/kit/media_card.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/navigation.dart';
import '../../../core/ui/kit/toast.dart';
import '../../../core/ui/kit/sheets.dart';
import '../../../core/ui/kit/track_tile.dart';
import '../../../core/ui/widgets/neu_button.dart';
import '../../../core/ui/widgets/neu_container.dart';
import '../../../core/ui/widgets/neu_text_field.dart';

/// Music Sonar showed in an answer: songs as a list that plays (the group
/// becomes the queue), albums, artists and playlists as cards that open
/// their page.
class SonarCardsView extends ConsumerWidget {
  final SonarCardGroup group;
  const SonarCardsView({super.key, required this.group});

  static const _cardWidth = 128.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = [for (final c in group.items) SonarTools.itemOf(c)];
    final songs = items.whereType<FlipTrack>().toList();
    final others = items.where((i) => i is! FlipTrack).toList();
    final hasCircle = others.any((i) => i is FlipArtist);
    final title = group.title;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null || songs.length > 1)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title ?? 'Songs',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.body(context, size: 15.5, weight: FontWeight.w700),
                    ),
                  ),
                  if (songs.length > 1) ...[
                    const SizedBox(width: 10),
                    NeuButton.accent(
                      borderRadius: 16,
                      padding: const EdgeInsets.fromLTRB(10, 7, 14, 7),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        ref
                            .read(playerProvider.notifier)
                            .playTrack(songs.first, queue: songs, queueIndex: 0);
                      },
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.play_arrow_rounded, size: 18),
                          SizedBox(width: 4),
                          Text('Play all', style: TextStyle(fontSize: 13)),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (songs.isNotEmpty)
            NeuContainer(
              borderRadius: 24,
              distance: 4,
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  for (final t in songs)
                    TrackTile(track: t, onTap: () => openItem(ref, t, siblings: songs)),
                ],
              ),
            ),
          if (songs.isNotEmpty && others.isNotEmpty) const SizedBox(height: 14),
          if (others.isNotEmpty)
            SizedBox(
              height: _cardWidth + (hasCircle ? 62 : 80) + 14,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
                itemCount: others.length,
                separatorBuilder: (_, _) => const SizedBox(width: 16),
                itemBuilder: (context, i) =>
                    MediaCard(item: others[i], width: _cardWidth, siblings: others),
              ),
            ),
        ],
      ),
    );
  }
}

/// A playlist Sonar proposed. Nothing changes until the listener taps the save
/// button, which is the confirmation.
class SonarDraftCard extends ConsumerStatefulWidget {
  final String messageId;
  final int index;
  final SonarDraft draft;

  /// The answer is still being written; saving waits until it is done.
  final bool live;

  const SonarDraftCard({
    super.key,
    required this.messageId,
    required this.index,
    required this.draft,
    this.live = false,
  });

  @override
  ConsumerState<SonarDraftCard> createState() => _SonarDraftCardState();
}

class _SonarDraftCardState extends ConsumerState<SonarDraftCard> {
  bool _saving = false;
  bool _all = false;

  /// Songs shown before "Show all".
  static const _folded = 6;

  SonarChatNotifier get _chat => ref.read(sonarChatProvider.notifier);

  void _set(SonarDraft d) => _chat.updateDraft(widget.messageId, widget.index, d);

  Future<void> _save() async {
    if (_saving || widget.live) return;
    HapticFeedback.selectionClick();
    final d = widget.draft;
    setState(() => _saving = true);
    String? error;
    try {
      await _chat.saveDraft(widget.messageId, widget.index);
    } on SonarDraftException catch (e) {
      error = e.message;
    } catch (_) {
      error = "Couldn't save the playlist. Try again.";
    }
    if (!mounted) return;
    setState(() => _saving = false);
    final n = d.songs.length;
    showToast(
      context,
      error ?? (d.isNew ? 'Created "${d.title}"' : 'Added ${n == 1 ? 'a song' : '$n songs'} to ${d.title}'),
      icon: error == null ? Icons.playlist_add_check_rounded : Icons.error_outline_rounded,
      error: error != null,
    );
  }

  void _open() {
    final d = widget.draft;
    final id = d.savedId ?? d.playlistId;
    if (id == null) return;
    openItem(ref, FlipPlaylist(id: id, title: d.title));
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final accent = NeuTheme.accentColor(context);
    final muted = NeuTheme.onSurfaceVariant(context);
    final pending = d.status == SonarDraftStatus.pending;
    final tracks = [for (final c in d.songs) SonarTools.itemOf(c) as FlipTrack];
    final shown = _all || tracks.length <= _folded + 1 ? tracks : tracks.take(_folded).toList();
    final n = tracks.length;
    final songs = n == 1 ? '1 song' : '$n songs';

    Widget song(FlipTrack t, int i) => Pressable(
          onTap: () => openItem(ref, t, siblings: tracks),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Artwork.square(t.thumbnailUrl, size: 42, radius: 10),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NeuTheme.body(context, size: 14, weight: FontWeight.w600)),
                      Text(t.artistName,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: NeuTheme.caption(context, size: 12.5)),
                    ],
                  ),
                ),
                // A draft keeps at least one song.
                if (pending && n > 1)
                  Pressable(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _set(d.copyWith(songs: [...d.songs]..removeAt(i)));
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(Icons.remove_circle_outline_rounded, size: 20, color: muted),
                    ),
                  ),
              ],
            ),
          ),
        );

    final Widget footer = switch (d.status) {
      SonarDraftStatus.pending => Row(
          children: [
            NeuButton(
              borderRadius: 16,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              onPressed: _saving
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      _set(d.copyWith(status: SonarDraftStatus.dismissed));
                    },
              child: const Text('Dismiss', style: TextStyle(fontSize: 13)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: NeuButton.accent(
                borderRadius: 16,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                onPressed: _saving || widget.live ? null : _save,
                child: _saving
                    ? const Breathing(child: Text('Saving…', style: TextStyle(fontSize: 13)))
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(d.isNew ? Icons.playlist_add_rounded : Icons.playlist_add_check_rounded, size: 18),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              d.isNew ? 'Create playlist' : 'Add $songs',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      SonarDraftStatus.saved => Row(
          children: [
            Icon(Icons.check_circle_rounded, size: 18, color: accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                d.isNew ? 'Saved to your library' : 'Added $songs',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NeuTheme.body(context, size: 13.5, weight: FontWeight.w600),
              ),
            ),
            NeuButton(
              borderRadius: 16,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              onPressed: _open,
              child: const Text('Open', style: TextStyle(fontSize: 13)),
            ),
          ],
        ),
      SonarDraftStatus.dismissed => Row(
          children: [
            Icon(Icons.do_not_disturb_on_outlined, size: 18, color: muted),
            const SizedBox(width: 8),
            Expanded(child: Text('Dismissed', style: NeuTheme.caption(context, size: 13))),
            Pressable(
              onTap: () {
                HapticFeedback.selectionClick();
                _set(d.copyWith(status: SonarDraftStatus.pending));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text('Undo', style: NeuTheme.body(context, size: 13, weight: FontWeight.w700, color: accent)),
              ),
            ),
          ],
        ),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: NeuContainer(
        borderRadius: 24,
        distance: 4,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: AnimatedSize(
          duration: NeuTheme.animDuration,
          curve: NeuTheme.animCurve,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: NeuTheme.insetDecoration(NeuTheme.surface(context), radius: 14),
                    child: Icon(Icons.queue_music_rounded, color: accent, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.isNew ? 'NEW PLAYLIST · ${songs.toUpperCase()}' : 'ADD TO PLAYLIST',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: NeuTheme.label(context)),
                        const SizedBox(height: 3),
                        Text(d.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: NeuTheme.body(context, size: 16, weight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ],
              ),
              if (d.description != null) ...[
                const SizedBox(height: 8),
                Text(d.description!,
                    maxLines: 3, overflow: TextOverflow.ellipsis, style: NeuTheme.caption(context, size: 13)),
              ],
              if (d.status != SonarDraftStatus.dismissed) ...[
                const SizedBox(height: 8),
                for (var i = 0; i < shown.length; i++) song(shown[i], i),
                if (shown.length < tracks.length)
                  Pressable(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _all = true);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Show all $n',
                              style: NeuTheme.body(context, size: 13, weight: FontWeight.w600, color: accent)),
                          Icon(Icons.expand_more_rounded, size: 18, color: accent),
                        ],
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              footer,
            ],
          ),
        ),
      ),
    );
  }
}

/// Pictures Sonar showed: one large, or a row to scroll. Artist photos are
/// round. Tapping one opens it bigger.
class SonarPicturesView extends StatelessWidget {
  final SonarPictureGroup group;
  const SonarPicturesView({super.key, required this.group});

  static const _size = 150.0;

  void _open(SonarPicture p) => showNeuSheet<void>((ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(p.round ? 200 : 24),
              child: AspectRatio(
                aspectRatio: 1,
                child: Artwork(url: p.url, circle: p.round, radius: 24, fit: BoxFit.cover),
              ),
            ),
            if (p.caption != null) ...[
              const SizedBox(height: 14),
              Text(p.caption!,
                  textAlign: TextAlign.center,
                  style: NeuTheme.body(ctx, size: 15, weight: FontWeight.w600)),
            ],
            if (p.source != null) ...[
              const SizedBox(height: 4),
              Text(p.source!, style: NeuTheme.caption(ctx, size: 12)),
            ],
          ],
        ),
      ));

  Widget _caption(BuildContext context, SonarPicture p, {bool center = false}) => Column(
        crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          if (p.caption != null)
            Text(
              p.caption!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: center ? TextAlign.center : TextAlign.start,
              style: NeuTheme.body(context, size: 13, weight: FontWeight.w600),
            ),
          if (p.source != null)
            Text(p.source!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NeuTheme.caption(context, size: 11)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final items = group.items;
    if (items.isEmpty) return const SizedBox.shrink();
    if (items.length == 1) {
      final p = items.first;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Pressable(
          onTap: () => _open(p),
          child: p.round
              ? Row(
                  children: [
                    NeuContainer(
                      borderRadius: 100,
                      distance: 4,
                      padding: const EdgeInsets.all(4),
                      child: Artwork.square(p.url, size: 112, circle: true),
                    ),
                    const SizedBox(width: 16),
                    Expanded(child: _caption(context, p)),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NeuContainer(
                      borderRadius: 24,
                      distance: 4,
                      padding: const EdgeInsets.all(4),
                      child: AspectRatio(
                        aspectRatio: 16 / 10,
                        child: Artwork(url: p.url, radius: 20),
                      ),
                    ),
                    if (p.caption != null || p.source != null) ...[
                      const SizedBox(height: 8),
                      Padding(padding: const EdgeInsets.only(left: 4), child: _caption(context, p)),
                    ],
                  ],
                ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: SizedBox(
        height: _size + 56,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: const EdgeInsets.fromLTRB(2, 4, 2, 0),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (context, i) {
            final p = items[i];
            return Pressable(
              onTap: () => _open(p),
              child: SizedBox(
                width: _size,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    NeuContainer(
                      borderRadius: p.round ? _size : 22,
                      distance: 3,
                      padding: const EdgeInsets.all(3),
                      child: Artwork.square(p.url, size: _size - 6, radius: 19, circle: p.round),
                    ),
                    const SizedBox(height: 8),
                    _caption(context, p, center: true),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A question Sonar asked: choices to tap, and Other to type an answer.
/// The answer is sent as the listener's message. Once answered (or when a
/// newer message exists) the card only shows what was picked.
class SonarQuestionCard extends ConsumerStatefulWidget {
  final String messageId;
  final int index;
  final SonarQuestion question;

  /// It can still be answered (the newest answer, nothing running).
  final bool open;

  const SonarQuestionCard({
    super.key,
    required this.messageId,
    required this.index,
    required this.question,
    required this.open,
  });

  @override
  ConsumerState<SonarQuestionCard> createState() => _SonarQuestionCardState();
}

class _SonarQuestionCardState extends ConsumerState<SonarQuestionCard> {
  final _picked = <String>{};
  final _other = TextEditingController();
  bool _typing = false;

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  bool get _live => widget.open && widget.question.answer == null;

  void _send(String answer) {
    if (!_live || answer.trim().isEmpty) return;
    HapticFeedback.selectionClick();
    ref.read(sonarChatProvider.notifier).answerQuestion(widget.messageId, widget.index, answer);
  }

  void _tap(String option) {
    if (!_live) return;
    if (widget.question.multiple) {
      HapticFeedback.selectionClick();
      setState(() => _picked.contains(option) ? _picked.remove(option) : _picked.add(option));
    } else {
      _send(option);
    }
  }

  Widget _pill(String label, {required bool selected, required VoidCallback? onTap, IconData? icon}) {
    final accent = NeuTheme.accentColor(context);
    return NeuContainer(
      onTap: onTap,
      isPressed: selected,
      borderRadius: 19,
      distance: 3,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: selected ? accent : NeuTheme.onSurfaceVariant(context)),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: NeuTheme.body(
                context,
                size: 13.5,
                weight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? accent : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.question;
    final answer = q.answer;
    final answeredOther = answer != null && !q.options.contains(answer) &&
        !(q.multiple && answer.split(', ').every(q.options.contains));
    bool chosen(String o) =>
        _picked.contains(o) || answer == o || (q.multiple && (answer?.split(', ').contains(o) ?? false));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: NeuContainer(
        borderRadius: 24,
        distance: 4,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.help_outline_rounded, size: 20, color: NeuTheme.accentColor(context)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(q.question,
                      style: NeuTheme.body(context, size: 15, weight: FontWeight.w700)),
                ),
              ],
            ),
            if (q.multiple && _live) ...[
              const SizedBox(height: 4),
              Text('Pick any', style: NeuTheme.caption(context, size: 12)),
            ],
            const SizedBox(height: 12),
            Opacity(
              opacity: _live || answer != null ? 1 : 0.5,
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final o in q.options)
                    _pill(o, selected: chosen(o), onTap: _live ? () => _tap(o) : null),
                  if (q.allowOther)
                    _pill(
                      answeredOther ? answer : 'Other…',
                      icon: Icons.edit_rounded,
                      selected: _typing || answeredOther,
                      onTap: _live ? () => setState(() => _typing = !_typing) : null,
                    ),
                ],
              ),
            ),
            AnimatedSize(
              duration: NeuTheme.animDuration,
              curve: NeuTheme.animCurve,
              alignment: Alignment.topLeft,
              child: _live && _typing
                  ? Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: NeuTextField(
                        controller: _other,
                        hintText: 'Type your answer',
                        autofocus: true,
                        borderRadius: 18,
                        suffixIcon: Icons.arrow_upward_rounded,
                        onSuffixTap: () => _send(_other.text),
                        onSubmitted: _send,
                        textInputAction: TextInputAction.send,
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            if (q.multiple && _live && _picked.isNotEmpty) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: NeuButton.accent(
                  borderRadius: 18,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  onPressed: () => _send([for (final o in q.options) if (_picked.contains(o)) o].join(', ')),
                  child: const Text('Send', style: TextStyle(fontSize: 14)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
