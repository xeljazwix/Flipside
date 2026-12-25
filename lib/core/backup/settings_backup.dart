import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../player/eq_profiles.dart';
import '../sonar/sonar_models.dart';

const kBackupType = 'flipside-backup';

class BackupContents {
  final DateTime? created;

  final String? appIcon;

  /// Preference values by key, already checked against what the app uses.
  final Map<String, Object> prefs;

  final List<SonarChat> sonarChats;

  final Map<SonarProvider, String> sonarKeys;

  const BackupContents({
    this.created,
    this.appIcon,
    required this.prefs,
    this.sonarChats = const [],
    this.sonarKeys = const {},
  });

  int get eqProfiles => EqProfile.decodeList(prefs['playback.eqProfiles'] as String?).length;

  int get searches => (prefs['search.history'] as List<String>?)?.length ?? 0;
}

/// Settings backup: every user setting in one JSON file, and back. Sonar chats are included
/// unless the user turns that off; Sonar API keys only when the user turns that on (the file
/// is plain text). Not covered, on purpose: the account sign-in (kept in secure storage), the
/// saved playback session, caches and downloads.
class SettingsBackup {
  SettingsBackup._();

  static const _keys = {
    'theme_mode',
    'search.history',
    'recognize.history',
    'audioQuality',
    'syncedLyricsEnabled',
    'lyricsFontSize',
    'downloadQuality',
    'maxCacheSizeMb',
    'gaplessPlayback',
    'updates.checkOnStart',
    'lyrics.shareDesign',
  };
  static const _prefixes = ['appearance.', 'playback.', 'sonar.', 'recap.'];

  static bool _owned(String key) => _keys.contains(key) || _prefixes.any(key.startsWith);

  /// The backup file's text. [sonarChats] and [sonarKeys] are added when
  /// given (the caller applies the user's choices).
  static Future<String> create({
    String? appIcon,
    List<SonarChat>? sonarChats,
    Map<SonarProvider, String>? sonarKeys,
  }) async {
    final p = await SharedPreferences.getInstance();
    final prefs = <String, Object>{};
    for (final k in p.getKeys().where(_owned).toList()..sort()) {
      final v = p.get(k);
      final entry = switch (v) {
        bool b => {'t': 'bool', 'v': b},
        int i => {'t': 'int', 'v': i},
        double d => {'t': 'double', 'v': d},
        String s => {'t': 'string', 'v': s},
        List l => {'t': 'list', 'v': l.whereType<String>().toList()},
        _ => null,
      };
      if (entry != null) prefs[k] = entry;
    }
    final chats = sonarChats ?? const [];
    final keys = sonarKeys ?? const {};
    return const JsonEncoder.withIndent('  ').convert({
      'type': kBackupType,
      'version': 1,
      'created': DateTime.now().toIso8601String(),
      'appIcon': ?appIcon,
      'prefs': prefs,
      if (chats.isNotEmpty || keys.isNotEmpty)
        'sonar': {
          if (chats.isNotEmpty) 'chats': [for (final c in chats) c.toJson()],
          if (keys.isNotEmpty) 'keys': {for (final e in keys.entries) e.key.name: e.value},
        },
    });
  }

  static List<SonarChat> _chats(Object? sonar) {
    final raw = sonar is Map ? sonar['chats'] : null;
    return [
      if (raw is List)
        for (final c in raw) ?SonarChat.fromJson(c),
    ];
  }

  static Map<SonarProvider, String> _sonarKeys(Object? sonar) {
    final raw = sonar is Map ? sonar['keys'] : null;
    return {
      if (raw is Map)
        for (final e in raw.entries)
          if ((SonarProvider.parse('${e.key}'), e.value)
              case (final p?, final String v) when v.trim().isNotEmpty)
            p: v.trim(),
    };
  }

  /// Reads a backup file. Throws a [FormatException] with a readable message
  /// when it is not one.
  static BackupContents parse(String text) {
    final Object? j;
    try {
      j = jsonDecode(text.trim().replaceFirst('﻿', ''));
    } catch (_) {
      throw const FormatException('This is not a Flipside backup');
    }
    if (j is Map && j['type'] == kEqExportType) {
      throw const FormatException(
          'This file holds equalizer profiles. Import it from the Equalizer instead');
    }
    if (j is! Map || j['type'] != kBackupType || j['prefs'] is! Map) {
      throw const FormatException('This is not a Flipside backup');
    }
    final version = j['version'];
    if (version is int && version > 1) {
      throw const FormatException('This backup is from a newer Flipside. Update the app first');
    }
    final prefs = <String, Object>{};
    for (final e in (j['prefs'] as Map).entries) {
      final k = e.key;
      final entry = e.value;
      if (k is! String || !_owned(k) || entry is! Map) continue;
      final v = entry['v'];
      final value = switch (entry['t']) {
        'bool' when v is bool => v,
        'int' when v is num && v == v.roundToDouble() => v.toInt(),
        'double' when v is num => v.toDouble(),
        'string' when v is String => v,
        'list' when v is List => v.whereType<String>().toList(),
        _ => null,
      };
      if (value != null) prefs[k] = value;
    }
    if (prefs.isEmpty) throw const FormatException('This backup has no settings in it');
    final icon = j['appIcon'];
    return BackupContents(
      created: DateTime.tryParse(j['created'] as String? ?? ''),
      appIcon: icon is String ? icon : null,
      prefs: prefs,
      sonarChats: _chats(j['sonar']),
      sonarKeys: _sonarKeys(j['sonar']),
    );
  }

  /// Writes [b] over the current settings. Settings missing from the backup
  /// go back to their defaults. The providers must reload afterwards.
  static Future<void> restore(BackupContents b) async {
    final p = await SharedPreferences.getInstance();
    for (final k in p.getKeys().where(_owned).toList()) {
      if (!b.prefs.containsKey(k)) await p.remove(k);
    }
    for (final e in b.prefs.entries) {
      final v = e.value;
      switch (v) {
        case bool b:
          await p.setBool(e.key, b);
        case int i:
          await p.setInt(e.key, i);
        case double d:
          await p.setDouble(e.key, d);
        case String s:
          await p.setString(e.key, s);
        case List<String> l:
          await p.setStringList(e.key, l);
      }
    }
  }
}
