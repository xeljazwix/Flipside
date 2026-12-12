import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/stream_service.dart';
import 'eq_profiles.dart';

export 'eq_profiles.dart';

enum Normalization { off, quiet, normal, loud }

enum NotiButton { none, like, shuffle, repeat, rewind, forward, close }

const kBoostMaxDb = 12.0;

const kSeekSteps = <int>[5, 10, 15, 30];

const kEqPresets = <String, List<double>>{
  'Flat': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  'Bass': [6, 5, 4, 2, 0, 0, 0, 0, 0, 0],
  'Vocal': [-2, -2, -1, 1, 3, 4, 3, 1, 0, -1],
  'Treble': [0, 0, 0, 0, 0, 1, 2, 4, 5, 6],
  'Acoustic': [3, 3, 2, 1, 1, 1, 2, 3, 2, 1],
  'Electronic': [5, 4, 1, 0, -2, 1, 0, 1, 4, 5],
  'Rock': [4, 3, 2, 0, -1, -1, 1, 2, 3, 4],
  'Late night': [-3, -2, -1, 0, 1, 1, 0, -1, -2, -3],
};

class PlaybackSettings {
  final double crossfade;

  /// No crossfade between consecutive tracks of the same album, so live
  /// albums and continuous mixes stay seamless.
  final bool smartCrossfade;

  final bool fades;

  final bool trimSilence;

  final Normalization normalization;

  final bool eqEnabled;

  final List<double> eqBands;

  final String eqPreset;

  final List<EqProfile> eqProfiles;

  final double bass;

  final double width;

  /// Extra gain on top of everything else, in dB (0 = off). Loud masters
  /// can clip with it.
  final double boostDb;

  final bool resumeSession;
  final bool hideExplicit;
  final bool pauseOnDisconnect;
  final bool resumeOnReconnect;

  final bool pauseOnMute;

  final bool sleepFade;

  final int seekStep;

  /// Streaming quality on metered networks (Wi-Fi uses the main setting).
  final AudioQuality mobileQuality;

  final bool preloadNext;

  final bool cacheMusic;

  final bool cacheOnMobile;

  final NotiButton notiLeft;
  final NotiButton notiRight;

  final bool jiosaavnEnabled;

  /// Whether swiping Flipside away from the recent apps also stops the
  /// music and shuts the app down. When off, music that is playing keeps
  /// playing; a paused or closed player always shuts down.
  final bool stopOnSwipe;

  const PlaybackSettings({
    this.crossfade = 0,
    this.smartCrossfade = true,
    this.fades = true,
    this.trimSilence = false,
    this.normalization = Normalization.normal,
    this.eqEnabled = false,
    this.eqBands = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    this.eqPreset = 'Flat',
    this.eqProfiles = const [],
    this.bass = 0,
    this.width = 0,
    this.boostDb = 0,
    this.resumeSession = true,
    this.hideExplicit = false,
    this.pauseOnDisconnect = true,
    this.resumeOnReconnect = false,
    this.pauseOnMute = false,
    this.sleepFade = true,
    this.seekStep = 10,
    this.mobileQuality = AudioQuality.medium,
    this.preloadNext = true,
    this.cacheMusic = true,
    this.cacheOnMobile = false,
    this.notiLeft = NotiButton.like,
    this.notiRight = NotiButton.shuffle,
    this.jiosaavnEnabled = true,
    this.stopOnSwipe = false,
  });

  bool get hasEffects =>
      (eqEnabled && eqBands.any((g) => g != 0)) || bass > 0.001 || width > 0.001;

  PlaybackSettings copyWith({
    double? crossfade,
    bool? smartCrossfade,
    bool? fades,
    bool? trimSilence,
    Normalization? normalization,
    bool? eqEnabled,
    List<double>? eqBands,
    String? eqPreset,
    List<EqProfile>? eqProfiles,
    double? bass,
    double? width,
    double? boostDb,
    bool? resumeSession,
    bool? hideExplicit,
    bool? pauseOnDisconnect,
    bool? resumeOnReconnect,
    bool? pauseOnMute,
    bool? sleepFade,
    int? seekStep,
    AudioQuality? mobileQuality,
    bool? preloadNext,
    bool? cacheMusic,
    bool? cacheOnMobile,
    NotiButton? notiLeft,
    NotiButton? notiRight,
    bool? jiosaavnEnabled,
    bool? stopOnSwipe,
  }) =>
      PlaybackSettings(
        crossfade: crossfade ?? this.crossfade,
        smartCrossfade: smartCrossfade ?? this.smartCrossfade,
        fades: fades ?? this.fades,
        trimSilence: trimSilence ?? this.trimSilence,
        normalization: normalization ?? this.normalization,
        eqEnabled: eqEnabled ?? this.eqEnabled,
        eqBands: eqBands ?? this.eqBands,
        eqPreset: eqPreset ?? this.eqPreset,
        eqProfiles: eqProfiles ?? this.eqProfiles,
        bass: bass ?? this.bass,
        width: width ?? this.width,
        boostDb: boostDb ?? this.boostDb,
        resumeSession: resumeSession ?? this.resumeSession,
        hideExplicit: hideExplicit ?? this.hideExplicit,
        pauseOnDisconnect: pauseOnDisconnect ?? this.pauseOnDisconnect,
        resumeOnReconnect: resumeOnReconnect ?? this.resumeOnReconnect,
        pauseOnMute: pauseOnMute ?? this.pauseOnMute,
        sleepFade: sleepFade ?? this.sleepFade,
        seekStep: seekStep ?? this.seekStep,
        mobileQuality: mobileQuality ?? this.mobileQuality,
        preloadNext: preloadNext ?? this.preloadNext,
        cacheMusic: cacheMusic ?? this.cacheMusic,
        cacheOnMobile: cacheOnMobile ?? this.cacheOnMobile,
        notiLeft: notiLeft ?? this.notiLeft,
        notiRight: notiRight ?? this.notiRight,
        jiosaavnEnabled: jiosaavnEnabled ?? this.jiosaavnEnabled,
        stopOnSwipe: stopOnSwipe ?? this.stopOnSwipe,
      );
}

class PlaybackSettingsNotifier extends StateNotifier<PlaybackSettings> {
  PlaybackSettingsNotifier() : super(const PlaybackSettings()) {
    _load();
  }

  static const _p = 'playback.';

  /// Reads everything again (after a backup was restored). A pending save
  /// of the old values is dropped first.
  Future<void> reload() {
    _saveTimer?.cancel();
    return _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    T pick<T extends Enum>(List<T> values, String key, T fallback) {
      final i = p.getInt('$_p$key');
      return i == null || i < 0 || i >= values.length ? fallback : values[i];
    }

    const d = PlaybackSettings();
    final bands = p.getString('${_p}eqBands')?.split(',').map(double.tryParse).toList();
    state = PlaybackSettings(
      crossfade: p.getDouble('${_p}crossfade') ?? d.crossfade,
      smartCrossfade: p.getBool('${_p}smartCrossfade') ?? d.smartCrossfade,
      fades: p.getBool('${_p}fades') ?? d.fades,
      trimSilence: p.getBool('${_p}trimSilence') ?? d.trimSilence,
      normalization: pick(Normalization.values, 'normalization', d.normalization),
      eqEnabled: p.getBool('${_p}eqEnabled') ?? d.eqEnabled,
      eqBands: bands != null && bands.length == kEqBands.length && !bands.contains(null)
          ? bands.cast<double>()
          : d.eqBands,
      eqPreset: p.getString('${_p}eqPreset') ?? d.eqPreset,
      eqProfiles: EqProfile.decodeList(p.getString('${_p}eqProfiles')),
      bass: p.getDouble('${_p}bass') ?? d.bass,
      width: p.getDouble('${_p}width') ?? d.width,
      boostDb: (p.getDouble('${_p}boostDb') ?? d.boostDb).clamp(0.0, kBoostMaxDb),
      resumeSession: p.getBool('${_p}resumeSession') ?? d.resumeSession,
      hideExplicit: p.getBool('${_p}hideExplicit') ?? d.hideExplicit,
      pauseOnDisconnect: p.getBool('${_p}pauseOnDisconnect') ?? d.pauseOnDisconnect,
      resumeOnReconnect: p.getBool('${_p}resumeOnReconnect') ?? d.resumeOnReconnect,
      pauseOnMute: p.getBool('${_p}pauseOnMute') ?? d.pauseOnMute,
      sleepFade: p.getBool('${_p}sleepFade') ?? d.sleepFade,
      seekStep: kSeekSteps.contains(p.getInt('${_p}seekStep'))
          ? p.getInt('${_p}seekStep')!
          : d.seekStep,
      mobileQuality: pick(AudioQuality.values, 'mobileQuality', d.mobileQuality),
      preloadNext: p.getBool('${_p}preloadNext') ?? d.preloadNext,
      cacheMusic: p.getBool('${_p}cacheMusic') ?? d.cacheMusic,
      cacheOnMobile: p.getBool('${_p}cacheOnMobile') ?? d.cacheOnMobile,
      notiLeft: pick(NotiButton.values, 'notiLeft', d.notiLeft),
      notiRight: pick(NotiButton.values, 'notiRight', d.notiRight),
      jiosaavnEnabled: p.getBool('${_p}jiosaavnEnabled') ?? d.jiosaavnEnabled,
      stopOnSwipe: p.getBool('${_p}stopOnSwipe') ?? d.stopOnSwipe,
    );
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    final s = state;
    await Future.wait([
      p.setDouble('${_p}crossfade', s.crossfade),
      p.setBool('${_p}smartCrossfade', s.smartCrossfade),
      p.setBool('${_p}fades', s.fades),
      p.setBool('${_p}trimSilence', s.trimSilence),
      p.setInt('${_p}normalization', s.normalization.index),
      p.setBool('${_p}eqEnabled', s.eqEnabled),
      p.setString('${_p}eqBands', s.eqBands.map((g) => g.toStringAsFixed(1)).join(',')),
      p.setString('${_p}eqPreset', s.eqPreset),
      p.setString('${_p}eqProfiles', EqProfile.encodeList(s.eqProfiles)),
      p.setDouble('${_p}bass', s.bass),
      p.setDouble('${_p}width', s.width),
      p.setDouble('${_p}boostDb', s.boostDb),
      p.setBool('${_p}resumeSession', s.resumeSession),
      p.setBool('${_p}hideExplicit', s.hideExplicit),
      p.setBool('${_p}pauseOnDisconnect', s.pauseOnDisconnect),
      p.setBool('${_p}resumeOnReconnect', s.resumeOnReconnect),
      p.setBool('${_p}pauseOnMute', s.pauseOnMute),
      p.setBool('${_p}sleepFade', s.sleepFade),
      p.setInt('${_p}seekStep', s.seekStep),
      p.setInt('${_p}mobileQuality', s.mobileQuality.index),
      p.setBool('${_p}preloadNext', s.preloadNext),
      p.setBool('${_p}cacheMusic', s.cacheMusic),
      p.setBool('${_p}cacheOnMobile', s.cacheOnMobile),
      p.setInt('${_p}notiLeft', s.notiLeft.index),
      p.setInt('${_p}notiRight', s.notiRight.index),
      p.setBool('${_p}jiosaavnEnabled', s.jiosaavnEnabled),
      p.setBool('${_p}stopOnSwipe', s.stopOnSwipe),
    ]);
  }

  Timer? _saveTimer;

  void update(PlaybackSettings Function(PlaybackSettings s) change) {
    state = change(state);
    // Faders and knobs change many times a second while dragged; write
    // once they settle.
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), _save);
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    super.dispose();
  }

  /// Set one band (switching the EQ on); the preset becomes 'Custom' unless
  /// it still matches a preset or profile.
  void setBand(int index, double db) {
    final bands = List<double>.from(state.eqBands)..[index] = db;
    update((s) => s.copyWith(eqBands: bands, eqPreset: _presetFor(bands), eqEnabled: true));
  }

  void applyPreset(String name) {
    final gains = kEqPresets[name];
    if (gains == null) return;
    update((s) => s.copyWith(eqBands: List<double>.from(gains), eqPreset: name, eqEnabled: true));
  }

  String _presetFor(List<double> bands) {
    bool same(List<double> a) {
      for (var i = 0; i < bands.length; i++) {
        if ((a[i] - bands[i]).abs() > 0.05) return false;
      }
      return true;
    }

    for (final e in kEqPresets.entries) {
      if (same(e.value)) return e.key;
    }
    for (final p in state.eqProfiles) {
      if (same(p.bands)) return p.name;
    }
    return 'Custom';
  }

bool nameTaken(String name, {String? except}) {
    final n = name.trim().toLowerCase();
    if (except != null && n == except.trim().toLowerCase()) return false;
    return kEqPresets.keys.any((k) => k.toLowerCase() == n) ||
        state.eqProfiles.any((p) => p.name.toLowerCase() == n);
  }

  /// [name], or "name 2", "name 3"... if it is taken.
  String uniqueName(String name) {
    final base = name.trim().isEmpty ? 'My sound' : name.trim();
    if (!nameTaken(base)) return base;
    for (var i = 2;; i++) {
      final n = '$base $i';
      if (!nameTaken(n)) return n;
    }
  }

  void saveProfile(String name) {
    final s = state;
    final p = EqProfile(
      name: name.trim(),
      bands: List<double>.from(s.eqBands),
      bass: s.bass,
      width: s.width,
    );
    final rest = s.eqProfiles.where((e) => e.name.toLowerCase() != p.name.toLowerCase());
    update((x) => x.copyWith(eqProfiles: [...rest, p], eqPreset: p.name, eqEnabled: true));
  }

  void applyProfile(EqProfile p) {
    update((s) => s.copyWith(
          eqBands: List<double>.from(p.bands),
          eqPreset: p.name,
          eqEnabled: true,
          bass: p.bass ?? s.bass,
          width: p.width ?? s.width,
        ));
  }

  void renameProfile(EqProfile p, String name) {
    final n = name.trim();
    if (n.isEmpty) return;
    update((s) => s.copyWith(
          eqProfiles: [for (final e in s.eqProfiles) identical(e, p) ? e.copyWith(name: n) : e],
          eqPreset: s.eqPreset == p.name ? n : s.eqPreset,
        ));
  }

  void deleteProfile(EqProfile p) {
    update((s) => s.copyWith(
          eqProfiles: s.eqProfiles.where((e) => !identical(e, p)).toList(),
          eqPreset: s.eqPreset == p.name ? 'Custom' : s.eqPreset,
        ));
  }

  List<EqProfile> addProfiles(List<EqProfile> incoming) {
    final added = <EqProfile>[];
    for (final p in incoming) {
      final named = p.copyWith(name: uniqueName(p.name));
      added.add(named);
      // Each one goes in before the next name is checked.
      state = state.copyWith(eqProfiles: [...state.eqProfiles, named]);
    }
    update((s) => s);
    return added;
  }
}

final playbackSettingsProvider =
    StateNotifierProvider<PlaybackSettingsNotifier, PlaybackSettings>(
  (ref) => PlaybackSettingsNotifier(),
);
