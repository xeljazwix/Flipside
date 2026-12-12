import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/file_io.dart';
import '../../../core/player/playback_settings.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/common.dart';
import '../../../core/ui/kit/sheets.dart';
import '../../../core/ui/widgets/neu_button.dart';
import '../../../core/ui/widgets/neu_text_field.dart';
import 'dj_controls.dart';

class EqProfilesPanel extends ConsumerWidget {
  const EqProfilesPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(playbackSettingsProvider);
    final n = ref.read(playbackSettingsProvider.notifier);
    final profiles = s.eqProfiles;

    Widget action(IconData icon, String label, VoidCallback onTap) => Expanded(
          child: NeuButton(
            borderRadius: 16,
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            onPressed: onTap,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 17, color: NeuTheme.onSurface(context)),
                  const SizedBox(width: 6),
                  Text(label, style: NeuTheme.body(context, size: 13, weight: FontWeight.w700)),
                ],
              ),
            ),
          ),
        );

    const perRow = 4;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            action(Icons.add_rounded, 'Save', () => _save(context, ref)),
            const SizedBox(width: 10),
            action(Icons.file_open_outlined, 'Import', () => _import(context, ref)),
            if (profiles.isNotEmpty) ...[
              const SizedBox(width: 10),
              action(Icons.ios_share_rounded, 'Export all', () => _export(context, profiles)),
            ],
          ],
        ),
        const SizedBox(height: 16),
        AnimatedSize(
          duration: NeuTheme.animDuration,
          curve: NeuTheme.animCurve,
          alignment: Alignment.topCenter,
          child: profiles.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'Save the sound you dialed in as your own pad, or import one: '
                    'Flipside, AutoEq, Equalizer APO and Wavelet files work.',
                    textAlign: TextAlign.center,
                    style: NeuTheme.caption(context, size: 12),
                  ),
                )
              : Column(
                  children: [
                    for (var r = 0; r * perRow < profiles.length; r++)
                      Padding(
                        padding: EdgeInsets.only(top: r == 0 ? 0 : 10),
                        child: Row(
                          children: [
                            for (var c = 0; c < perRow; c++) ...[
                              if (c > 0) const SizedBox(width: 10),
                              Expanded(
                                child: r * perRow + c < profiles.length
                                    ? Builder(builder: (context) {
                                        final p = profiles[r * perRow + c];
                                        return DjPad(
                                          label: p.name,
                                          active: s.eqEnabled && s.eqPreset == p.name,
                                          onTap: () => n.applyProfile(p),
                                          onLongPress: () => _options(context, ref, p),
                                        );
                                      })
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    const SizedBox(height: 12),
                    Text('Tap to load · hold for options',
                        textAlign: TextAlign.center,
                        style: NeuTheme.caption(context, size: 11.5)),
                  ],
                ),
        ),
      ],
    );
  }

static Future<void> _save(BuildContext context, WidgetRef ref) async {
    final n = ref.read(playbackSettingsProvider.notifier);
    final s = ref.read(playbackSettingsProvider);
    final current = s.eqProfiles.where((p) => p.name == s.eqPreset).firstOrNull;
    final name = await _askName(
      title: 'SAVE PROFILE',
      initial: current?.name ?? n.uniqueName('My sound'),
      action: 'Save',
      validate: (v) => kEqPresets.keys.any((k) => k.toLowerCase() == v.toLowerCase())
          ? 'That name belongs to a preset'
          : null,
    );
    if (name == null) return;
    n.saveProfile(name);
    if (context.mounted) showToast(context, 'Saved “$name”', icon: Icons.graphic_eq_rounded);
  }

  static Future<void> _import(BuildContext context, WidgetRef ref) async {
    final PickedText? file;
    try {
      file = await FileIO.openText();
    } on PlatformException {
      if (context.mounted) showToast(context, "Couldn't read that file", error: true);
      return;
    }
    if (file == null || !context.mounted) return;
    final List<EqProfile> found;
    try {
      found = parseEqProfiles(file.text, fileName: file.name);
    } on FormatException catch (e) {
      showToast(context, e.message, error: true);
      return;
    }
    final n = ref.read(playbackSettingsProvider.notifier);
    final added = n.addProfiles(found);
    if (added.length == 1) {
      n.applyProfile(added.first);
      showToast(context, 'Imported “${added.first.name}”', icon: Icons.file_download_done_rounded);
    } else {
      showToast(context, 'Imported ${added.length} profiles', icon: Icons.file_download_done_rounded);
    }
  }

  static Future<void> _export(BuildContext context, List<EqProfile> profiles) async {
    final name = profiles.length == 1
        ? 'flipside-eq-${_slug(profiles.first.name)}.json'
        : 'flipside-eq-profiles.json';
    final ok = await FileIO.saveText(name, exportEqProfiles(profiles));
    if (ok == null || !context.mounted) return;
    showToast(
      context,
      ok
          ? (profiles.length == 1 ? 'Profile exported' : '${profiles.length} profiles exported')
          : "Couldn't save the file",
      icon: Icons.ios_share_rounded,
      error: !ok,
    );
  }

  static String _slug(String s) {
    final slug = s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');
    return slug.isEmpty ? 'profile' : slug;
  }

  static void _options(BuildContext context, WidgetRef ref, EqProfile p) {
    final n = ref.read(playbackSettingsProvider.notifier);
    showNeuSheet((ctx) {
      void close() => Navigator.of(ctx).pop();
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 14),
          Text(p.name.toUpperCase(),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: NeuTheme.label(ctx)),
          const SizedBox(height: 6),
          SheetAction(
            icon: Icons.play_arrow_rounded,
            label: 'Load',
            onTap: () {
              close();
              n.applyProfile(p);
            },
          ),
          SheetAction(
            icon: Icons.save_as_outlined,
            label: 'Update with the current sound',
            onTap: () {
              close();
              n.saveProfile(p.name);
              showToast(context, 'Updated “${p.name}”', icon: Icons.graphic_eq_rounded);
            },
          ),
          SheetAction(
            icon: Icons.drive_file_rename_outline_rounded,
            label: 'Rename',
            onTap: () async {
              close();
              final name = await _askName(
                title: 'RENAME PROFILE',
                initial: p.name,
                action: 'Rename',
                validate: (v) =>
                    n.nameTaken(v, except: p.name) ? 'A preset or profile already has that name' : null,
              );
              if (name != null) n.renameProfile(p, name);
            },
          ),
          SheetAction(
            icon: Icons.ios_share_rounded,
            label: 'Export',
            onTap: () {
              close();
              _export(context, [p]);
            },
          ),
          SheetAction(
            icon: Icons.delete_outline_rounded,
            label: 'Delete',
            color: NeuTheme.error,
            onTap: () async {
              close();
              final ok = await _confirmDelete(p.name);
              if (ok != true) return;
              n.deleteProfile(p);
              if (context.mounted) showToast(context, 'Deleted “${p.name}”');
            },
          ),
          const SizedBox(height: 10),
        ],
      );
    });
  }

  static Future<bool?> _confirmDelete(String name) => showNeuSheet<bool>((ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Delete “$name”?',
                textAlign: TextAlign.center,
                style: NeuTheme.body(ctx, size: 16, weight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('Export it first if you might want it back.',
                textAlign: TextAlign.center, style: NeuTheme.caption(ctx, size: 13)),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: NeuButton(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: const Text('Cancel', style: TextStyle(fontSize: 14)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: NeuButton(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    textColor: NeuTheme.error,
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: const Text('Delete', style: TextStyle(fontSize: 14)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ));

  static Future<String?> _askName({
    required String title,
    required String initial,
    required String action,
    String? Function(String name)? validate,
  }) =>
      showNeuSheet<String>((ctx) => _NameSheet(
            title: title,
            initial: initial,
            action: action,
            validate: validate,
          ));
}

class _NameSheet extends StatefulWidget {
  final String title;
  final String initial;
  final String action;
  final String? Function(String name)? validate;

  const _NameSheet({
    required this.title,
    required this.initial,
    required this.action,
    this.validate,
  });

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final TextEditingController _c = TextEditingController(text: widget.initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _c.text.trim();
    if (v.isEmpty) {
      setState(() => _error = 'Give it a name');
      return;
    }
    if (v.length > 40) {
      setState(() => _error = 'Keep it under 40 characters');
      return;
    }
    final problem = widget.validate?.call(v);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, textAlign: TextAlign.center, style: NeuTheme.label(context)),
            const SizedBox(height: 16),
            NeuTextField(
              controller: _c,
              autofocus: true,
              hintText: 'Profile name',
              prefixIcon: Icons.graphic_eq_rounded,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _submit(),
            ),
            AnimatedSize(
              duration: NeuTheme.animFast,
              child: _error == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 8, left: 6),
                      child: Text(_error!,
                          style: NeuTheme.caption(context, size: 12.5, color: NeuTheme.error)),
                    ),
            ),
            const SizedBox(height: 16),
            NeuButton.accent(
              borderRadius: 18,
              padding: const EdgeInsets.symmetric(vertical: 14),
              onPressed: _submit,
              child: Text(widget.action, style: const TextStyle(fontSize: 14)),
            ),
          ],
        ),
      ),
    );
  }
}
