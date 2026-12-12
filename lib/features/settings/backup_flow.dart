import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/backup/settings_backup.dart';
import '../../core/files/file_io.dart';
import '../../core/player/playback_settings.dart';
import '../../core/recognize/recognize_history.dart';
import '../../core/sonar/sonar_chat.dart';
import '../../core/sonar/sonar_settings.dart';
import '../../core/sonar/sonar_store.dart';
import '../../core/theme/app_icon.dart';
import '../../core/theme/appearance_provider.dart';
import '../../core/theme/neumorphic_theme.dart';
import '../../core/theme/theme_provider.dart';
import '../../core/ui/kit/sheets.dart';
import '../../core/ui/kit/toast.dart';
import '../../core/ui/widgets/neu_button.dart';
import '../search/providers/search_history.dart';
import 'providers/settings_provider.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _two(int n) => n.toString().padLeft(2, '0');

/// Picks a backup file, shows what it holds, and after the user confirms
/// writes it over the current settings and reloads every settings provider,
/// so the change shows at once. True when a backup was restored.
///
/// Used by Settings > Backup and by the first-launch onboarding.
Future<bool> restoreBackupFromFile(BuildContext context, WidgetRef ref) async {
  final PickedText? file;
  try {
    file = await FileIO.openText();
  } on PlatformException {
    if (context.mounted) showToast(context, "Couldn't read that file", error: true);
    return false;
  }
  if (file == null || !context.mounted) return false;
  final BackupContents backup;
  try {
    backup = SettingsBackup.parse(file.text);
  } on FormatException catch (e) {
    showToast(context, e.message, error: true);
    return false;
  }

  final c = backup.created;
  final details = [
    if (c != null)
      'Saved ${c.day} ${_months[c.month - 1]} ${c.year}, ${_two(c.hour)}:${_two(c.minute)}',
    if (backup.eqProfiles > 0)
      '${backup.eqProfiles} equalizer profile${backup.eqProfiles == 1 ? '' : 's'}',
    if (backup.searches > 0) '${backup.searches} recent searches',
    if (backup.sonarChats.isNotEmpty)
      '${backup.sonarChats.length} Sonar chat${backup.sonarChats.length == 1 ? '' : 's'}',
    if (backup.sonarKeys.isNotEmpty)
      'API keys for ${backup.sonarKeys.keys.map((p) => p.label).join(', ')}',
  ];
  final ok = await showNeuSheet<bool>((ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.settings_backup_restore_rounded,
                size: 30, color: NeuTheme.accentColor(ctx)),
            const SizedBox(height: 10),
            Text('Restore this backup?',
                style: NeuTheme.body(ctx, size: 17, weight: FontWeight.w700)),
            const SizedBox(height: 6),
            for (final line in details)
              Text(line, textAlign: TextAlign.center, style: NeuTheme.caption(ctx, size: 13)),
            const SizedBox(height: 10),
            Text('Your current settings will be replaced.',
                textAlign: TextAlign.center, style: NeuTheme.body(ctx, size: 13.5)),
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
                  child: NeuButton.accent(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: const Text('Restore', style: TextStyle(fontSize: 14)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ));
  if (ok != true || !context.mounted) return false;

  await SettingsBackup.restore(backup);
  // Chats are added to the ones on this phone (same chat: the backup's
  // copy wins); keys in the backup replace the saved ones.
  if (backup.sonarChats.isNotEmpty) await SonarStore.instance.import(backup.sonarChats);
  for (final e in backup.sonarKeys.entries) {
    await SonarKeys.write(e.key, e.value);
  }
  if (!context.mounted) return true;
  // Every settings provider reads its values again, so the restore shows
  // at once (theme, player, equalizer...) without a restart.
  await Future.wait([
    ref.read(appearanceProvider.notifier).reload(),
    ref.read(playbackSettingsProvider.notifier).reload(),
    ref.read(settingsProvider.notifier).reload(),
    ref.read(themeProvider.notifier).reload(),
    ref.read(searchHistoryProvider.notifier).reload(),
    ref.read(recognizeHistoryProvider.notifier).reload(),
    ref.read(sonarSettingsProvider.notifier).reload(),
    ref.read(sonarChatProvider.notifier).reload(),
  ]);
  if (!context.mounted) return true;
  final icon = AppIconVariant.values.where((v) => v.native == backup.appIcon).firstOrNull;
  if (icon != null && icon != ref.read(appIconProvider)) {
    await ref.read(appIconProvider.notifier).select(icon);
  }
  if (context.mounted) {
    showToast(context, 'Settings restored', icon: Icons.settings_backup_restore_rounded);
  }
  return true;
}
