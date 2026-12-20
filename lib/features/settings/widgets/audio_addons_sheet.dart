import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/audio_addon_service.dart';
import '../../../core/player/playback_settings.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/common.dart';
import '../../../core/ui/kit/dolby_icon.dart';
import '../../../core/ui/kit/lossless_icon.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/sheets.dart';
import '../../../core/ui/widgets/neu_button.dart';
import '../../../core/ui/widgets/neu_container.dart';
import '../../../core/ui/widgets/neu_text_field.dart';

/// Opens a sheet to add an HTTP audio add-on by `manifest.json` URL, inspect
/// its manifest, and pick one of its advertised audio qualities — or edit /
/// remove an existing add-on.
Future<void> showAddAudioAddonSheet({AudioAddon? existing}) =>
    showNeuSheet<void>((ctx) => _AudioAddonSheet(existing: existing));

class _AudioAddonSheet extends ConsumerStatefulWidget {
  final AudioAddon? existing;
  const _AudioAddonSheet({this.existing});

  @override
  ConsumerState<_AudioAddonSheet> createState() => _AudioAddonSheetState();
}

class _AudioAddonSheetState extends ConsumerState<_AudioAddonSheet> {
  late final TextEditingController _url = TextEditingController(
    text: widget.existing?.manifestUrl ?? '',
  );
  AudioAddon? _loaded;
  String? _selectedQuality;
  bool _checking = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    if (ex != null) {
      _loaded = ex;
      _selectedQuality = ex.selectedQuality;
    }
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _fetchManifest() async {
    final raw = _url.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = 'Paste a manifest.json URL first');
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final fetched = await AudioAddonService.instance.fetchManifest(raw);
      if (!mounted) return;
      final keepCurrent = _selectedQuality != null &&
          fetched.qualityOptions.any((o) => o.value == _selectedQuality);
      setState(() {
        _loaded = fetched.copyWith(
          enabled: widget.existing?.enabled ?? true,
        );
        _selectedQuality = keepCurrent ? _selectedQuality : fetched.selectedQuality;
        _checking = false;
      });
    } on FormatException catch (e) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _error = e.message;
      });
    }
  }

  void _save() {
    final addon = _loaded;
    if (addon == null) return;
    final saved = addon.copyWith(selectedQuality: _selectedQuality);
    ref.read(playbackSettingsProvider.notifier).upsertAddon(saved);
    AudioAddonService.instance.clearCache();
    Navigator.of(context).pop();
    showToast(
      context,
      '${widget.existing == null ? 'Added' : 'Updated'} ${saved.name}',
      icon: Icons.check_circle_outline_rounded,
    );
  }

  void _remove() {
    final ex = widget.existing;
    if (ex == null) return;
    ref.read(playbackSettingsProvider.notifier).removeAddon(ex.id);
    AudioAddonService.instance.clearCache();
    Navigator.of(context).pop();
    showToast(
      context,
      'Removed ${ex.name}',
      icon: Icons.delete_outline_rounded,
    );
  }

  bool _looksDolby(AddonQualityOption opt) {
    final s = '${opt.label} ${opt.value}'.toLowerCase();
    return s.contains('dolby') || s.contains('atmos') || s.contains('eac3') || s.contains('ac4');
  }

  bool _looksLossless(AddonQualityOption opt) {
    final s = '${opt.label} ${opt.value}'.toLowerCase();
    return s.contains('lossless') || s.contains('flac') || s.contains('hi_res') || s.contains('hi-res') || s.contains('24');
  }

  @override
  Widget build(BuildContext context) {
    final accent = NeuTheme.accentColor(context);
    final muted = NeuTheme.onSurfaceVariant(context);
    final loaded = _loaded;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                LosslessIcon(size: 16, color: accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.existing == null ? 'ADD AUDIO ADD-ON' : 'EDIT AUDIO ADD-ON',
                    style: NeuTheme.label(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Paste any HTTP audio add-on manifest URL (manifest.json) to stream lossless or high-resolution audio.',
              style: NeuTheme.caption(context, size: 12.5),
            ),
            const SizedBox(height: 14),
            NeuTextField(
              controller: _url,
              hintText: 'https://your-host.example/manifest.json',
              prefixIcon: Icons.link_rounded,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _fetchManifest(),
            ),
            const SizedBox(height: 12),
            NeuButton(
              borderRadius: 18,
              padding: const EdgeInsets.symmetric(vertical: 12),
              onPressed: _checking ? null : _fetchManifest,
              child: Text(
                _checking
                    ? 'Checking manifest…'
                    : loaded == null
                        ? 'Load manifest'
                        : 'Refresh manifest',
                style: NeuTheme.body(context, size: 14, weight: FontWeight.w600),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: NeuTheme.caption(context, size: 12.5).copyWith(color: NeuTheme.error),
              ),
            ],
            AnimatedSize(
              duration: NeuTheme.animDuration,
              curve: NeuTheme.animCurve,
              alignment: Alignment.topCenter,
              child: loaded == null
                  ? const SizedBox(width: double.infinity)
                  : FadeSlideIn(
                      index: 0,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: 16),
                          NeuContainer(
                            isInset: true,
                            borderRadius: 20,
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        loaded.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: NeuTheme.body(
                                          context,
                                          size: 15,
                                          weight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    if (loaded.version.isNotEmpty)
                                      Text(
                                        'v${loaded.version}',
                                        style: NeuTheme.caption(context, size: 12),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  loaded.hostLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NeuTheme.caption(context, size: 12).copyWith(color: accent),
                                ),
                                if (loaded.description.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    loaded.description,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: NeuTheme.caption(context, size: 12),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (loaded.qualityOptions.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            Text('QUALITY FROM MANIFEST', style: NeuTheme.label(context)),
                            const SizedBox(height: 8),
                            for (final opt in loaded.qualityOptions)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Pressable(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() => _selectedQuality = opt.value);
                                  },
                                  child: NeuContainer(
                                    borderRadius: 18,
                                    isPressed: _selectedQuality == opt.value,
                                    distance: 3,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 11,
                                    ),
                                    child: Row(
                                      children: [
                                        if (_looksDolby(opt))
                                          DolbyIcon(
                                            size: 12,
                                            color: _selectedQuality == opt.value ? accent : muted,
                                          )
                                        else if (_looksLossless(opt))
                                          LosslessIcon(
                                            size: 14,
                                            color: _selectedQuality == opt.value ? accent : muted,
                                          )
                                        else
                                          Icon(
                                            Icons.graphic_eq_rounded,
                                            size: 18,
                                            color: _selectedQuality == opt.value ? accent : muted,
                                          ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            opt.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: NeuTheme.body(
                                              context,
                                              size: 14,
                                              weight: _selectedQuality == opt.value
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: _selectedQuality == opt.value
                                                  ? accent
                                                  : NeuTheme.onSurface(context),
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          _selectedQuality == opt.value
                                              ? Icons.radio_button_checked_rounded
                                              : Icons.radio_button_off_rounded,
                                          size: 20,
                                          color: _selectedQuality == opt.value ? accent : muted,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                          const SizedBox(height: 14),
                          NeuButton.accent(
                            borderRadius: 18,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            onPressed: _save,
                            child: Text(
                              widget.existing == null ? 'Save add-on' : 'Save changes',
                              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
            if (widget.existing != null) ...[
              const SizedBox(height: 10),
              Pressable(
                onTap: () {
                  HapticFeedback.selectionClick();
                  _remove();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.delete_outline_rounded, size: 18, color: NeuTheme.error),
                      const SizedBox(width: 8),
                      Text(
                        'Remove add-on',
                        style: NeuTheme.body(
                          context,
                          size: 14,
                          weight: FontWeight.w600,
                          color: NeuTheme.error,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
