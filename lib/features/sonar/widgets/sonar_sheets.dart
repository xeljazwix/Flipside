import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/support/platform.dart';
import '../../../core/networking/app_router.dart';
import '../../../core/sonar/sonar_chat.dart';
import '../../../core/sonar/sonar_client.dart';
import '../../../core/sonar/sonar_markdown.dart';
import '../../../core/sonar/sonar_models.dart';
import '../../../core/sonar/sonar_settings.dart';
import '../../../core/sonar/sonar_toolbox.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/common.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/sheets.dart';
import '../../../core/ui/kit/sonar_orb.dart';
import '../../../core/ui/widgets/neu_button.dart';
import '../../../core/ui/widgets/neu_container.dart';
import '../../../core/ui/widgets/neu_icon_button.dart';
import '../../../core/ui/widgets/neu_text_field.dart';

/// Keeps a sheet's content above the keyboard.
Widget _aboveKeyboard(BuildContext context, Widget child) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: child,
    );

Widget _sheetTitle(BuildContext context, String label, {String? caption, Widget? trailing}) =>
    Padding(
      padding: const EdgeInsets.fromLTRB(22, 14, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: NeuTheme.label(context)),
                if (caption != null) ...[
                  const SizedBox(height: 4),
                  Text(caption,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.caption(context, size: 12.5)),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );

/// Picks the provider and the model of each mode. Opens on [mode]'s model,
/// or the mode in use.
Future<void> showSonarModelPicker({SonarMode? mode}) =>
    showNeuSheet<void>((ctx) => _ModelPicker(mode: mode));

enum _Filter { all, free, vision, thinking }

class _ModelPicker extends ConsumerStatefulWidget {
  final SonarMode? mode;
  const _ModelPicker({this.mode});

  @override
  ConsumerState<_ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends ConsumerState<_ModelPicker> {
  String _query = '';
  _Filter _filter = _Filter.all;
  bool _refreshing = false;

  late SonarMode _slot = widget.mode ?? ref.read(sonarSettingsProvider).mode;

  Future<void> _refresh(SonarProvider p) async {
    setState(() => _refreshing = true);
    try {
      await SonarModelCache.refresh(p);
      ref.invalidate(sonarModelsProvider(p));
    } on SonarException catch (e) {
      if (mounted) showToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sonarSettingsProvider);
    final p = s.provider;
    final h = MediaQuery.sizeOf(context).height;
    final filters = [
      _Filter.all,
      if (p == SonarProvider.openrouter) _Filter.free,
      _Filter.vision,
      _Filter.thinking,
    ];

    Widget body;
    if (!s.ready) {
      body = _NoKey(provider: p);
    } else {
      body = ref.watch(sonarModelsProvider(p)).when(
            loading: () => const _Loading(text: 'Loading models…'),
            error: (e, _) => Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text(e is SonarException ? e.message : "Couldn't load the models",
                      textAlign: TextAlign.center, style: NeuTheme.body(context, size: 14)),
                  const SizedBox(height: 14),
                  NeuButton.accent(
                    borderRadius: 18,
                    onPressed: () => ref.invalidate(sonarModelsProvider(p)),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
            data: (models) {
              final q = _query.trim().toLowerCase();
              final shown = models.where((m) {
                if (q.isNotEmpty &&
                    !m.name.toLowerCase().contains(q) &&
                    !m.id.toLowerCase().contains(q)) {
                  return false;
                }
                return switch (_filter) {
                  _Filter.all => true,
                  _Filter.free => m.free,
                  _Filter.vision => m.vision,
                  _Filter.thinking => m.thinking,
                };
              }).toList();
              final fast = _slot == SonarMode.fast;
              final picked = fast ? s.fastModelOf(p) : s.model;
              // Fast mode can keep the Thinking model (with thinking off).
              final same = fast && q.isEmpty && _filter == _Filter.all
                  ? SonarModel(id: s.model, name: 'Same as Thinking')
                  : null;
              if (shown.isEmpty && same == null) {
                return Padding(
                  padding: const EdgeInsets.all(28),
                  child: Text('No models match', style: NeuTheme.caption(context, size: 14)),
                );
              }
              return ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                itemCount: shown.length + (same == null ? 0 : 1),
                itemBuilder: (context, i) {
                  if (same != null && i == 0) {
                    return _ModelRow(
                      model: same,
                      selected: picked == null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        ref.read(sonarSettingsProvider.notifier).setFastModel(p, null);
                        Navigator.of(context).pop();
                      },
                    );
                  }
                  final m = shown[i - (same == null ? 0 : 1)];
                  return _ModelRow(
                    model: m,
                    selected: m.id == picked,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      final n = ref.read(sonarSettingsProvider.notifier);
                      if (fast) {
                        n.setFastModel(p, m.id);
                      } else {
                        n.setModel(p, m.id);
                      }
                      Navigator.of(context).pop();
                    },
                  );
                },
              );
            },
          );
    }

    return _aboveKeyboard(
      context,
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: h * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _sheetTitle(
              context,
              'MODEL',
              caption: _slot == SonarMode.fast
                  ? 'Fast mode answers without thinking. A smaller model answers sooner.'
                  : 'Sonar uses your own API key. ${p.note}.',
              trailing: s.ready
                  ? NeuIconButton(
                      icon: Icons.refresh_rounded,
                      size: 40,
                      tooltip: 'Refresh the list',
                      onPressed: _refreshing ? null : () => _refresh(p),
                    )
                  : null,
            ),
            NeuChips(
              labels: [for (final x in SonarProvider.values) x.label],
              selected: SonarProvider.values.indexOf(p),
              onTap: (i) {
                HapticFeedback.selectionClick();
                ref.read(sonarSettingsProvider.notifier).setProvider(SonarProvider.values[i]);
                setState(() {
                  _query = '';
                  _filter = _Filter.all;
                });
              },
            ),
            if (s.ready) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: NeuTabs(
                  labels: [for (final m in SonarMode.values) '${m.label} model'],
                  index: _slot.index,
                  margin: EdgeInsets.zero,
                  onChanged: (k) {
                    HapticFeedback.selectionClick();
                    setState(() => _slot = SonarMode.values[k]);
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: NeuTextField(
                  hintText: 'Search models',
                  prefixIcon: Icons.search_rounded,
                  borderRadius: 18,
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              NeuChips(
                labels: [
                  for (final f in filters)
                    switch (f) {
                      _Filter.all => 'All',
                      _Filter.free => 'Free',
                      _Filter.vision => 'Sees images',
                      _Filter.thinking => 'Thinks',
                    },
                ],
                selected: filters.indexOf(_filter),
                onTap: (i) => setState(() => _filter = filters[i]),
              ),
            ],
            Flexible(child: body),
          ],
        ),
      ),
    );
  }
}

class _ModelRow extends StatelessWidget {
  final SonarModel model;
  final bool selected;
  final VoidCallback onTap;

  const _ModelRow({required this.model, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    return Pressable(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        decoration: selected
            ? BoxDecoration(
                color: accent.withAlpha(30),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: accent.withAlpha(70)),
              )
            : null,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(model.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.body(context,
                          size: 14.5,
                          weight: FontWeight.w700,
                          color: selected ? accent : null)),
                  if (model.name != model.id)
                    Text(model.id,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NeuTheme.caption(context, size: 11.5)),
                  if (model.free || model.vision || model.thinking)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (model.free) const _Badge(icon: Icons.money_off_rounded, label: 'Free'),
                          if (model.vision) const _Badge(icon: Icons.image_outlined, label: 'Images'),
                          if (model.thinking)
                            const _Badge(icon: Icons.psychology_alt_outlined, label: 'Thinks'),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (selected) Icon(Icons.check_circle_rounded, color: accent, size: 22),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final IconData icon;
  final String label;
  const _Badge({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final muted = NeuTheme.onSurfaceVariant(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: NeuTheme.divider(context)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: muted),
          const SizedBox(width: 4),
          Text(label, style: NeuTheme.caption(context, size: 11)),
        ],
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  final String text;
  const _Loading({required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SonarOrb(size: 56, mood: OrbMood.thinking),
            const SizedBox(height: 10),
            Text(text, style: NeuTheme.caption(context, size: 13)),
          ],
        ),
      );
}

class _NoKey extends StatelessWidget {
  final SonarProvider provider;
  const _NoKey({required this.provider});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Add your ${provider.label} API key to see its models.',
                textAlign: TextAlign.center, style: NeuTheme.body(context, size: 14)),
            const SizedBox(height: 14),
            NeuButton.accent(
              borderRadius: 18,
              onPressed: () {
                Navigator.of(context).pop();
                showSonarKeySheet(provider);
              },
              child: const Text('Add a key'),
            ),
          ],
        ),
      );
}

/// Adds, replaces or removes a provider's API key. A new key is checked by
/// loading the provider's model list with it.
Future<void> showSonarKeySheet(SonarProvider provider) =>
    showNeuSheet<void>((ctx) => _KeySheet(provider: provider));

class _KeySheet extends ConsumerStatefulWidget {
  final SonarProvider provider;
  const _KeySheet({required this.provider});

  @override
  ConsumerState<_KeySheet> createState() => _KeySheetState();
}

class _KeySheetState extends ConsumerState<_KeySheet> {
  final _c = TextEditingController();
  bool _hidden = true;
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save({bool force = false}) async {
    final key = _c.text.trim();
    if (key.isEmpty) return;
    final p = widget.provider;
    setState(() {
      _checking = true;
      _error = null;
    });
    final n = ref.read(sonarSettingsProvider.notifier);
    if (!force) {
      try {
        final models = await SonarClient.models(p, key);
        await SonarModelCache.write(p, models);
        ref.invalidate(sonarModelsProvider(p));
        await n.saveKey(p, key);
        // Keep the chosen model when the key offers it, otherwise take the
        // provider's suggestion or the first model on the list.
        final current = ref.read(sonarSettingsProvider).modelOf(p);
        if (models.isNotEmpty && !models.any((m) => m.id == current)) {
          final pick = models.where((m) => m.id == p.defaultModel).firstOrNull ?? models.first;
          await n.setModel(p, pick.id);
        }
        if (!mounted) return;
        Navigator.of(context).pop();
        showToast(context, 'Connected to ${p.label} · ${models.length} models',
            icon: Icons.check_circle_outline_rounded);
      } on SonarException catch (e) {
        if (mounted) {
          setState(() {
            _checking = false;
            _error = e.message;
          });
        }
      }
      return;
    }
    await n.saveKey(p, key);
    if (!mounted) return;
    Navigator.of(context).pop();
    showToast(context, '${p.label} key saved');
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.provider;
    final saved = ref.watch(sonarSettingsProvider.select((s) => s.keys.contains(p)));
    return _aboveKeyboard(
      context,
      SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _sheetTitle(context, '${p.label.toUpperCase()} API KEY',
                caption: saved
                    ? 'A key is saved. Paste a new one to replace it.'
                    : 'Stored on this $deviceNoun in secure storage. Only sent to ${p.label}.'),
            const SizedBox(height: 6),
            NeuTextField(
              controller: _c,
              hintText: 'Paste your key',
              prefixIcon: Icons.key_rounded,
              suffixIcon: _hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
              onSuffixTap: () => setState(() => _hidden = !_hidden),
              obscureText: _hidden,
              borderRadius: 18,
              onSubmitted: (_) => _save(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: NeuTheme.body(context, size: 13, color: NeuTheme.error)),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: NeuButton(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    onPressed: () => launchUrl(Uri.parse(p.keyUrl), mode: LaunchMode.externalApplication),
                    child: const Text('Get a key', style: TextStyle(fontSize: 14)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: NeuButton.accent(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    onPressed: _checking ? null : () => _save(force: _error != null),
                    child: Text(
                      _checking
                          ? 'Checking…'
                          : _error != null
                              ? 'Save anyway'
                              : 'Save',
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                ),
              ],
            ),
            if (saved) ...[
              const SizedBox(height: 6),
              SheetAction(
                icon: Icons.delete_outline_rounded,
                color: NeuTheme.error,
                label: 'Remove the saved key',
                onTap: () async {
                  await ref.read(sonarSettingsProvider.notifier).removeKey(p);
                  if (context.mounted) Navigator.of(context).pop();
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> showSonarHistory() => showNeuSheet<void>((ctx) => const _History());

class _History extends ConsumerStatefulWidget {
  const _History();

  @override
  ConsumerState<_History> createState() => _HistoryState();
}

class _HistoryState extends ConsumerState<_History> {
  String _query = '';

  static String _when(DateTime d, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    final days = today.difference(day).inDays;
    String two(int n) => n.toString().padLeft(2, '0');
    if (days <= 0) return '${two(d.hour)}:${two(d.minute)}';
    if (days < 7) return const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1];
    return '${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]}';
  }

  void _chatActions(SonarChat chat) {
    final n = ref.read(sonarChatProvider.notifier);
    showNeuSheet<void>((ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _sheetTitle(ctx, 'CHAT', caption: chat.title),
            SheetAction(
              icon: Icons.edit_outlined,
              label: 'Rename',
              onTap: () {
                Navigator.of(ctx).pop();
                _rename(chat);
              },
            ),
            SheetAction(
              icon: chat.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
              label: chat.pinned ? 'Unpin' : 'Pin to the top',
              onTap: () {
                n.togglePin(chat.id);
                Navigator.of(ctx).pop();
              },
            ),
            SheetAction(
              icon: Icons.delete_outline_rounded,
              color: NeuTheme.error,
              label: 'Delete',
              onTap: () {
                n.deleteChat(chat.id);
                Navigator.of(ctx).pop();
              },
            ),
            const SizedBox(height: 10),
          ],
        ));
  }

  void _rename(SonarChat chat) {
    final c = TextEditingController(text: chat.title);
    showNeuSheet<void>((ctx) => _aboveKeyboard(
          ctx,
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sheetTitle(ctx, 'RENAME'),
                NeuTextField(
                  controller: c,
                  autofocus: true,
                  borderRadius: 18,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (v) {
                    ref.read(sonarChatProvider.notifier).rename(chat.id, v);
                    Navigator.of(ctx).pop();
                  },
                ),
                const SizedBox(height: 14),
                NeuButton.accent(
                  borderRadius: 18,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  onPressed: () {
                    ref.read(sonarChatProvider.notifier).rename(chat.id, c.text);
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('Save', style: TextStyle(fontSize: 14)),
                ),
              ],
            ),
          ),
        )).whenComplete(c.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(sonarChatProvider);
    final now = DateTime.now();
    final groups = groupChats(st.chats, now, query: _query);
    final h = MediaQuery.sizeOf(context).height;
    final accent = NeuTheme.accentColor(context);

    return _aboveKeyboard(
      context,
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: h * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _sheetTitle(
              context,
              'CHATS',
              caption: '${st.chats.length} saved',
              trailing: NeuButton.accent(
                borderRadius: 18,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                onPressed: () {
                  ref.read(sonarChatProvider.notifier).newChat();
                  Navigator.of(context).pop();
                },
                child: const Text('New chat', style: TextStyle(fontSize: 13)),
              ),
            ),
            if (st.chats.length > 6)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
                child: NeuTextField(
                  hintText: 'Search chats',
                  prefixIcon: Icons.search_rounded,
                  borderRadius: 18,
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
            Flexible(
              child: groups.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(30),
                      child: Text(st.chats.isEmpty ? 'No chats yet' : 'Nothing matches',
                          style: NeuTheme.caption(context, size: 14)),
                    )
                  : ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                      children: [
                        for (final (label, chats) in groups) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
                            child: Text(label.toUpperCase(), style: NeuTheme.label(context)),
                          ),
                          for (final c in chats)
                            Pressable(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                ref.read(sonarChatProvider.notifier).open(c.id);
                                Navigator.of(context).pop();
                              },
                              onLongPress: () => _chatActions(c),
                              child: Container(
                                margin: const EdgeInsets.symmetric(vertical: 2),
                                padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                                decoration: c.id == st.currentId
                                    ? BoxDecoration(
                                        color: accent.withAlpha(30),
                                        borderRadius: BorderRadius.circular(18),
                                      )
                                    : null,
                                child: Row(
                                  children: [
                                    if (c.pinned)
                                      Padding(
                                        padding: const EdgeInsets.only(right: 8),
                                        child: Icon(Icons.push_pin_rounded, size: 16, color: accent),
                                      ),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(c.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: NeuTheme.body(context,
                                                  size: 14.5, weight: FontWeight.w600)),
                                          if (c.messages.isNotEmpty)
                                            Text(
                                              SonarMarkdown.plain(SonarCardMarker.forCopy(c.messages.last))
                                                  .replaceAll('\n', ' '),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: NeuTheme.caption(context, size: 12.5),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(_when(c.updated, now), style: NeuTheme.caption(context, size: 12)),
                                    NeuIconButton(
                                      icon: Icons.more_vert_rounded,
                                      size: 36,
                                      tooltip: 'More',
                                      onPressed: () => _chatActions(c),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

void showSonarMessageActions(
  SonarMessage m, {
  required VoidCallback? onRegenerate,
  required VoidCallback onDelete,
}) {
  showNeuSheet<void>((ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          SheetAction(
            icon: Icons.content_copy_rounded,
            label: 'Copy',
            onTap: () {
              Clipboard.setData(ClipboardData(
                  text: m.isUser ? m.text : SonarMarkdown.plain(SonarCardMarker.forCopy(m))));
              Navigator.of(ctx).pop();
              showToast(ctx, 'Copied');
            },
          ),
          if (onRegenerate != null)
            SheetAction(
              icon: Icons.refresh_rounded,
              label: 'Write this answer again',
              onTap: () {
                Navigator.of(ctx).pop();
                onRegenerate();
              },
            ),
          SheetAction(
            icon: Icons.delete_outline_rounded,
            color: NeuTheme.error,
            label: 'Delete message',
            onTap: () {
              Navigator.of(ctx).pop();
              onDelete();
            },
          ),
          const SizedBox(height: 10),
        ],
      ));
}

/// Search's "Ask Sonar": a question built from what was typed, with quick
/// ways to ask it. Asking starts a new chat and opens the Sonar tab.
Future<void> showAskSonar(String query) =>
    showNeuSheet<void>((ctx) => _AskSheet(query: query.trim().replaceAll(RegExp(r'\s+'), ' ')));

/// The quick ways to ask: a chip's label and the question it writes. With a
/// search, they are built around it; without one, they start a question.
List<(String, String)> askIdeas(String q) => q.isEmpty
    ? const [
        ('For a mood', 'Find songs for this mood: '),
        ('Something new', 'Find me something new, based on what I like.'),
        ('From lyrics', 'Find the song with these lyrics: '),
        ('A playlist', 'Make me a playlist for '),
      ]
    : [
        ('Songs like this', 'Find songs like “$q”.'),
        ('Find this song', 'Find the song I mean. I remember: $q'),
        ('About the artist', 'Tell me about $q and where to start.'),
        ('Make a playlist', 'Make me a playlist around “$q”.'),
      ];

class _AskSheet extends ConsumerStatefulWidget {
  final String query;
  const _AskSheet({required this.query});

  @override
  ConsumerState<_AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends ConsumerState<_AskSheet> {
  late final _ideas = askIdeas(widget.query);
  late int? _picked = widget.query.isEmpty ? null : 0;
  late final _c = TextEditingController(text: _picked == null ? '' : _ideas[_picked!].$2);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _c.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _pick(int i) {
    HapticFeedback.selectionClick();
    final text = _ideas[i].$2;
    setState(() => _picked = i);
    _c.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    // Questions that end open ("…lyrics: ") wait for the rest.
    if (text.endsWith(' ')) _focus.requestFocus();
  }

  void _ask() {
    final s = ref.read(sonarSettingsProvider);
    if (!s.ready) {
      Navigator.of(context).pop();
      showSonarKeySheet(s.provider);
      return;
    }
    final t = _c.text.trim();
    if (t.isEmpty) return;
    HapticFeedback.selectionClick();
    final chat = ref.read(sonarChatProvider.notifier);
    Navigator.of(context).pop();
    chat.newChat();
    AppRouter.selectTab(3);
    chat.send(t);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sonarSettingsProvider);
    final busy = ref.watch(sonarChatProvider.select((x) => x.busy));
    return _aboveKeyboard(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sheetTitle(
            context,
            'ASK SONAR',
            caption: s.ready ? '${s.provider.label} · ${s.activeModel}' : 'Add an API key to start',
            trailing: const SonarOrb(size: 34, animate: false),
          ),
          NeuChips(
            labels: [for (final i in _ideas) i.$1],
            selected: _picked,
            onTap: _pick,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: NeuTextField(
              controller: _c,
              focusNode: _focus,
              autofocus: widget.query.isEmpty,
              hintText: 'Ask anything about music',
              minLines: 2,
              maxLines: 5,
              borderRadius: 22,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              textCapitalization: TextCapitalization.sentences,
            ),
          ),
          if (busy)
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
              child: Text('Sonar is answering in another chat. Asking stops that answer.',
                  style: NeuTheme.caption(context, size: 12.5)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: SizedBox(
              width: double.infinity,
              child: NeuButton.accent(
                borderRadius: 20,
                padding: const EdgeInsets.symmetric(vertical: 14),
                onPressed: !s.loaded || (s.ready && _c.text.trim().isEmpty) ? null : _ask,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(s.ready ? Icons.arrow_upward_rounded : Icons.key_rounded, size: 18),
                    const SizedBox(width: 8),
                    Text(s.ready ? 'Ask' : 'Add ${s.provider.label} key',
                        style: const TextStyle(fontSize: 14)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A card that asks for setup (used by Settings and the Sonar tab).
class SonarSetupCard extends ConsumerWidget {
  const SonarSetupCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(sonarSettingsProvider.select((s) => s.provider));
    return NeuContainer(
      borderRadius: 26,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Connect a model', style: NeuTheme.body(context, size: 16, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
            'Sonar runs on your own API key. ${p.label}: ${p.note.toLowerCase()}. '
            'Gemini and OpenRouter have free options.',
            style: NeuTheme.caption(context, size: 13),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: NeuButton(
                  borderRadius: 18,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  onPressed: showSonarModelPicker,
                  child: Text('Change service', style: const TextStyle(fontSize: 13.5)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: NeuButton.accent(
                  borderRadius: 18,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  onPressed: () => showSonarKeySheet(p),
                  child: Text('Add ${p.label} key',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Adds, replaces or removes the Firecrawl key Sonar uses to search the
/// web. A new key is checked with a one-result search.
Future<void> showWebSearchKeySheet() => showNeuSheet<void>((ctx) => const _WebKeySheet());

class _WebKeySheet extends ConsumerStatefulWidget {
  const _WebKeySheet();

  @override
  ConsumerState<_WebKeySheet> createState() => _WebKeySheetState();
}

class _WebKeySheetState extends ConsumerState<_WebKeySheet> {
  final _c = TextEditingController();
  bool _hidden = true;
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save({bool force = false}) async {
    final key = _c.text.trim();
    if (key.isEmpty) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    final problem = force ? null : await SonarToolbox.checkWebKey(key);
    if (!mounted) return;
    if (problem != null) {
      setState(() {
        _checking = false;
        _error = problem;
      });
      return;
    }
    await ref.read(sonarSettingsProvider.notifier).saveWebKey(key);
    if (!mounted) return;
    Navigator.of(context).pop();
    showToast(context, force ? 'Web search key saved' : 'Web search is on',
        icon: Icons.check_circle_outline_rounded);
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(sonarSettingsProvider.select((s) => s.webKey));
    return _aboveKeyboard(
      context,
      SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _sheetTitle(context, 'WEB SEARCH',
                caption: saved
                    ? 'A Firecrawl key is saved. Paste a new one to replace it.'
                    : 'Lets Sonar search the whole web with Firecrawl. The free plan '
                        'covers about 500 searches a month, no card needed. The key '
                        'stays on this $deviceNoun and is only sent to Firecrawl.'),
            const SizedBox(height: 6),
            NeuTextField(
              controller: _c,
              hintText: 'Paste your Firecrawl key',
              prefixIcon: Icons.key_rounded,
              suffixIcon: _hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
              onSuffixTap: () => setState(() => _hidden = !_hidden),
              obscureText: _hidden,
              borderRadius: 18,
              onSubmitted: (_) => _save(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: NeuTheme.body(context, size: 13, color: NeuTheme.error)),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: NeuButton(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    onPressed: () => launchUrl(Uri.parse('https://www.firecrawl.dev/app/api-keys'),
                        mode: LaunchMode.externalApplication),
                    child: const Text('Get a key', style: TextStyle(fontSize: 14)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: NeuButton.accent(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    onPressed: _checking ? null : () => _save(force: _error != null),
                    child: Text(
                      _checking
                          ? 'Checking…'
                          : _error != null
                              ? 'Save anyway'
                              : 'Save',
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                ),
              ],
            ),
            if (saved) ...[
              const SizedBox(height: 6),
              SheetAction(
                icon: Icons.delete_outline_rounded,
                color: NeuTheme.error,
                label: 'Remove the saved key',
                onTap: () async {
                  await ref.read(sonarSettingsProvider.notifier).removeWebKey();
                  if (context.mounted) Navigator.of(context).pop();
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
