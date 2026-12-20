import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/api/stream_service.dart';

class AppSettings {
  final AudioQuality audioQuality;
  final bool syncedLyricsEnabled;
  final int lyricsFontSize; // 0=small, 1=medium, 2=large
  final AudioQuality downloadQuality;
  final int maxCacheSizeMb;
  final bool gaplessPlayback;

  const AppSettings({
    this.audioQuality = AudioQuality.best,
    this.syncedLyricsEnabled = true,
    this.lyricsFontSize = 1,
    this.downloadQuality = AudioQuality.high,
    this.maxCacheSizeMb = 500,
    this.gaplessPlayback = true,
  });

  AppSettings copyWith({
    AudioQuality? audioQuality,
    bool? syncedLyricsEnabled,
    int? lyricsFontSize,
    AudioQuality? downloadQuality,
    int? maxCacheSizeMb,
    bool? gaplessPlayback,
  }) {
    return AppSettings(
      audioQuality: audioQuality ?? this.audioQuality,
      syncedLyricsEnabled: syncedLyricsEnabled ?? this.syncedLyricsEnabled,
      lyricsFontSize: lyricsFontSize ?? this.lyricsFontSize,
      downloadQuality: downloadQuality ?? this.downloadQuality,
      maxCacheSizeMb: maxCacheSizeMb ?? this.maxCacheSizeMb,
      gaplessPlayback: gaplessPlayback ?? this.gaplessPlayback,
    );
  }

  static String qualityLabel(AudioQuality q) => switch (q) {
        AudioQuality.low => 'Low · 48 kbps AAC',
        AudioQuality.medium => 'Normal · 70 kbps Opus',
        AudioQuality.high => 'High · 128 kbps AAC',
        AudioQuality.best => 'Best · 160 kbps Opus',
        AudioQuality.max => 'Max · 320 kbps AAC',
        AudioQuality.lossless => 'Lossless · FLAC',
      };

  String get audioQualityLabel => qualityLabel(audioQuality);

  String get downloadQualityLabel => qualityLabel(downloadQuality);

  String get lyricsFontSizeLabel {
    switch (lyricsFontSize) {
      case 0: return 'Small';
      case 2: return 'Large';
      default: return 'Medium';
    }
  }

  double get lyricsFontSizeValue {
    switch (lyricsFontSize) {
      case 0: return 14.0;
      case 2: return 22.0;
      default: return 18.0;
    }
  }
}

class SettingsNotifier extends StateNotifier<AppSettings> {
  SettingsNotifier() : super(const AppSettings()) {
    _load();
  }

  Future<void> reload() => _load();

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    state = AppSettings(
      audioQuality: AudioQuality.values[
          (prefs.getInt('audioQuality') ?? 3).clamp(0, AudioQuality.values.length - 1)],
      syncedLyricsEnabled: prefs.getBool('syncedLyricsEnabled') ?? true,
      lyricsFontSize: prefs.getInt('lyricsFontSize') ?? 1,
      downloadQuality: AudioQuality.values[
          (prefs.getInt('downloadQuality') ?? 2).clamp(0, AudioQuality.values.length - 1)],
      maxCacheSizeMb: prefs.getInt('maxCacheSizeMb') ?? 500,
      gaplessPlayback: prefs.getBool('gaplessPlayback') ?? true,
    );
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('audioQuality', state.audioQuality.index);
    await prefs.setBool('syncedLyricsEnabled', state.syncedLyricsEnabled);
    await prefs.setInt('lyricsFontSize', state.lyricsFontSize);
    await prefs.setInt('downloadQuality', state.downloadQuality.index);
    await prefs.setInt('maxCacheSizeMb', state.maxCacheSizeMb);
    await prefs.setBool('gaplessPlayback', state.gaplessPlayback);
  }

  void setAudioQuality(AudioQuality quality) {
    state = state.copyWith(audioQuality: quality);
    _save();
  }

  void setSyncedLyricsEnabled(bool value) {
    state = state.copyWith(syncedLyricsEnabled: value);
    _save();
  }

  void setLyricsFontSize(int size) {
    state = state.copyWith(lyricsFontSize: size.clamp(0, 2));
    _save();
  }

  void setDownloadQuality(AudioQuality quality) {
    state = state.copyWith(downloadQuality: quality);
    _save();
  }

  void setMaxCacheSize(int mb) {
    state = state.copyWith(maxCacheSizeMb: mb);
    _save();
  }

  void setGaplessPlayback(bool value) {
    state = state.copyWith(gaplessPlayback: value);
    _save();
  }
}

final settingsProvider = StateNotifierProvider<SettingsNotifier, AppSettings>((ref) {
  return SettingsNotifier();
});
