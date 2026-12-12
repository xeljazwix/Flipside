import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which feed Home displays: a meshed mix of YouTube Music and Spotify
/// (default), or either service on its own.
enum HomeSource { meshed, youtube, spotify }

class MusicSourceNotifier extends StateNotifier<HomeSource> {
  MusicSourceNotifier() : super(HomeSource.meshed) {
    _load();
  }

  // New key for the 3-way meshed default so existing users pick up the new
  // default cleanly.
  static const _key = 'home.source.v2';

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString(_key);
      if (!mounted || v == null) return;
      state = switch (v) {
        'youtube' => HomeSource.youtube,
        'spotify' => HomeSource.spotify,
        _ => HomeSource.meshed,
      };
    } catch (e) {
      debugPrint('[MusicSource] load failed: $e');
    }
  }

  Future<void> set(HomeSource s) async {
    if (s == state) return;
    state = s;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, s.name);
    } catch (e) {
      debugPrint('[MusicSource] save failed: $e');
    }
  }
}

final homeSourceProvider =
    StateNotifierProvider<MusicSourceNotifier, HomeSource>(
        (ref) => MusicSourceNotifier());
