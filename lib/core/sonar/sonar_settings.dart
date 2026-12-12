import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sonar_client.dart';
import 'sonar_models.dart';

/// API keys for the AI providers, in secure storage (never in plain
/// preferences). They go into a settings backup only when the user opts in.
class SonarKeys {
  SonarKeys._();

  static const _storage = FlutterSecureStorage();
  static String _name(SonarProvider p) => 'sonar.key.${p.name}';

  static Future<String?> read(SonarProvider p) async {
    try {
      final v = await _storage.read(key: _name(p));
      return v == null || v.trim().isEmpty ? null : v.trim();
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(SonarProvider p, String key) =>
      _storage.write(key: _name(p), value: key.trim());

  static Future<void> delete(SonarProvider p) => _storage.delete(key: _name(p));

  /// The Firecrawl key for web search, kept apart from the AI providers'
  /// keys. Never backed up.
  static const _web = 'sonar.key.firecrawl';

  static Future<String?> readWeb() async {
    try {
      final v = await _storage.read(key: _web);
      return v == null || v.trim().isEmpty ? null : v.trim();
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeWeb(String key) => _storage.write(key: _web, value: key.trim());
  static Future<void> deleteWeb() => _storage.delete(key: _web);

  static Future<Map<SonarProvider, String>> all() async => {
        for (final p in SonarProvider.values) p: ?await read(p),
      };
}

class SonarSettings {
  final SonarProvider provider;

  final Map<SonarProvider, String> models;

  /// The model each provider uses in Fast mode; the chosen model when unset.
  final Map<SonarProvider, String> fastModels;

  final SonarMode mode;
  final ThinkingLevel thinking;
  final SonarPersona persona;

  final bool showTab;

  final bool backupChats;

  /// Backups include the API keys (off by default: the file is plain text).
  final bool backupKeys;

  /// Sonar may read the library (liked songs, playlists, albums, artists)
  /// and send a summary of it to the AI service.
  final bool useLibrary;

  final bool useWikipedia;

  final Set<SonarProvider> keys;

  final bool webKey;

  final bool loaded;

  const SonarSettings({
    this.provider = SonarProvider.gemini,
    this.models = const {},
    this.fastModels = const {},
    this.mode = SonarMode.thinking,
    this.thinking = ThinkingLevel.medium,
    this.persona = SonarPersona.balanced,
    this.showTab = true,
    this.backupChats = true,
    this.backupKeys = false,
    this.useLibrary = true,
    this.useWikipedia = true,
    this.keys = const {},
    this.webKey = false,
    this.loaded = false,
  });

  String modelOf(SonarProvider p) => models[p] ?? p.defaultModel;
  String get model => modelOf(provider);

  String? fastModelOf(SonarProvider p) => fastModels[p];

  String modelFor(SonarMode m) =>
      m == SonarMode.fast ? fastModels[provider] ?? model : model;

  String get activeModel => modelFor(mode);

  ThinkingLevel get activeThinking => mode == SonarMode.fast ? ThinkingLevel.off : thinking;

  bool get ready => keys.contains(provider);

  SonarSettings copyWith({
    SonarProvider? provider,
    Map<SonarProvider, String>? models,
    Map<SonarProvider, String>? fastModels,
    SonarMode? mode,
    ThinkingLevel? thinking,
    SonarPersona? persona,
    bool? showTab,
    bool? backupChats,
    bool? backupKeys,
    bool? useLibrary,
    bool? useWikipedia,
    Set<SonarProvider>? keys,
    bool? webKey,
  }) =>
      SonarSettings(
        provider: provider ?? this.provider,
        models: models ?? this.models,
        fastModels: fastModels ?? this.fastModels,
        mode: mode ?? this.mode,
        thinking: thinking ?? this.thinking,
        persona: persona ?? this.persona,
        showTab: showTab ?? this.showTab,
        backupChats: backupChats ?? this.backupChats,
        backupKeys: backupKeys ?? this.backupKeys,
        useLibrary: useLibrary ?? this.useLibrary,
        useWikipedia: useWikipedia ?? this.useWikipedia,
        keys: keys ?? this.keys,
        webKey: webKey ?? this.webKey,
        loaded: loaded,
      );
}

class SonarSettingsNotifier extends StateNotifier<SonarSettings> {
  SonarSettingsNotifier() : super(const SonarSettings()) {
    reload();
  }

  static const _provider = 'sonar.provider';
  static const _modelPrefix = 'sonar.model.';
  static const _fastModelPrefix = 'sonar.fastModel.';
  static const _mode = 'sonar.mode';
  static const _thinking = 'sonar.thinking';
  static const _persona = 'sonar.persona';
  static const _tab = 'sonar.tab';
  static const _backupChats = 'sonar.backupChats';
  static const _backupKeys = 'sonar.backupKeys';
  static const _useLibrary = 'sonar.useLibrary';
  static const _useWikipedia = 'sonar.useWikipedia';

  Future<void> reload() async {
    final p = await SharedPreferences.getInstance();
    final keys = <SonarProvider>{
      for (final pr in SonarProvider.values)
        if (await SonarKeys.read(pr) != null) pr,
    };
    final webKey = await SonarKeys.readWeb() != null;
    if (!mounted) return;
    state = SonarSettings(
      provider: SonarProvider.parse(p.getString(_provider)) ?? SonarProvider.gemini,
      models: {
        for (final pr in SonarProvider.values)
          if (p.getString('$_modelPrefix${pr.name}') case final m? when m.isNotEmpty) pr: m,
      },
      fastModels: {
        for (final pr in SonarProvider.values)
          if (p.getString('$_fastModelPrefix${pr.name}') case final m? when m.isNotEmpty) pr: m,
      },
      mode: SonarMode.parse(p.getString(_mode)),
      thinking: ThinkingLevel.parse(p.getString(_thinking)),
      persona: SonarPersona.parse(p.getString(_persona)),
      showTab: p.getBool(_tab) ?? true,
      backupChats: p.getBool(_backupChats) ?? true,
      backupKeys: p.getBool(_backupKeys) ?? false,
      useLibrary: p.getBool(_useLibrary) ?? true,
      useWikipedia: p.getBool(_useWikipedia) ?? true,
      keys: keys,
      webKey: webKey,
      loaded: true,
    );
  }

  Future<void> setProvider(SonarProvider v) async {
    state = state.copyWith(provider: v);
    (await SharedPreferences.getInstance()).setString(_provider, v.name);
  }

  Future<void> setModel(SonarProvider pr, String id) async {
    state = state.copyWith(models: {...state.models, pr: id});
    (await SharedPreferences.getInstance()).setString('$_modelPrefix${pr.name}', id);
  }

  Future<void> setFastModel(SonarProvider pr, String? id) async {
    final next = {...state.fastModels};
    if (id == null) {
      next.remove(pr);
    } else {
      next[pr] = id;
    }
    state = state.copyWith(fastModels: next);
    final prefs = await SharedPreferences.getInstance();
    if (id == null) {
      await prefs.remove('$_fastModelPrefix${pr.name}');
    } else {
      await prefs.setString('$_fastModelPrefix${pr.name}', id);
    }
  }

  Future<void> setMode(SonarMode v) async {
    state = state.copyWith(mode: v);
    (await SharedPreferences.getInstance()).setString(_mode, v.name);
  }

  Future<void> setThinking(ThinkingLevel v) async {
    state = state.copyWith(thinking: v);
    (await SharedPreferences.getInstance()).setString(_thinking, v.name);
  }

  Future<void> setPersona(SonarPersona v) async {
    state = state.copyWith(persona: v);
    (await SharedPreferences.getInstance()).setString(_persona, v.name);
  }

  Future<void> setShowTab(bool v) async {
    state = state.copyWith(showTab: v);
    (await SharedPreferences.getInstance()).setBool(_tab, v);
  }

  Future<void> setBackupChats(bool v) async {
    state = state.copyWith(backupChats: v);
    (await SharedPreferences.getInstance()).setBool(_backupChats, v);
  }

  Future<void> setBackupKeys(bool v) async {
    state = state.copyWith(backupKeys: v);
    (await SharedPreferences.getInstance()).setBool(_backupKeys, v);
  }

  Future<void> setUseLibrary(bool v) async {
    state = state.copyWith(useLibrary: v);
    (await SharedPreferences.getInstance()).setBool(_useLibrary, v);
  }

  Future<void> setUseWikipedia(bool v) async {
    state = state.copyWith(useWikipedia: v);
    (await SharedPreferences.getInstance()).setBool(_useWikipedia, v);
  }

  Future<void> saveKey(SonarProvider pr, String key) async {
    await SonarKeys.write(pr, key);
    if (!mounted) return;
    state = state.copyWith(keys: {...state.keys, pr});
  }

  Future<void> saveWebKey(String key) async {
    await SonarKeys.writeWeb(key);
    if (!mounted) return;
    state = state.copyWith(webKey: true);
  }

  Future<void> removeWebKey() async {
    await SonarKeys.deleteWeb();
    if (!mounted) return;
    state = state.copyWith(webKey: false);
  }

  Future<void> removeKey(SonarProvider pr) async {
    await SonarKeys.delete(pr);
    if (!mounted) return;
    state = state.copyWith(keys: {...state.keys}..remove(pr));
  }
}

final sonarSettingsProvider =
    StateNotifierProvider<SonarSettingsNotifier, SonarSettings>((ref) => SonarSettingsNotifier());

/// The model lists of the providers, cached in preferences (outside the
/// backed-up `sonar.` prefix) so the picker opens instantly.
class SonarModelCache {
  SonarModelCache._();

  static String _key(SonarProvider p) => 'sonar_models.${p.name}';

  static Future<List<SonarModel>?> read(SonarProvider p) async {
    final raw = (await SharedPreferences.getInstance()).getString(_key(p));
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw);
      if (j is! List) return null;
      return [for (final m in j) ?SonarModel.fromJson(m)];
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(SonarProvider p, List<SonarModel> models) async =>
      (await SharedPreferences.getInstance())
          .setString(_key(p), jsonEncode([for (final m in models) m.toJson()]));

  static Future<List<SonarModel>> refresh(SonarProvider p) async {
    final key = await SonarKeys.read(p);
    if (key == null) throw const SonarException('Add an API key first.');
    final list = await SonarClient.models(p, key);
    await write(p, list);
    return list;
  }
}

final sonarModelsProvider =
    FutureProvider.autoDispose.family<List<SonarModel>, SonarProvider>((ref, p) async {
  final cached = await SonarModelCache.read(p);
  if (cached != null && cached.isNotEmpty) return cached;
  return SonarModelCache.refresh(p);
});
