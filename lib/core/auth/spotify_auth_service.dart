import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'spotify_session.dart';

/// Persists the Spotify session in secure storage, alongside the YouTube
/// `YTSession`.
class SpotifyAuthService {
  static const _storage = FlutterSecureStorage();
  static const _keySession = 'spotify_session';

  static Future<void> saveSession(SpotifySession session) async {
    await _storage.write(key: _keySession, value: session.encode());
  }

  static Future<SpotifySession?> loadSession() async {
    final session = SpotifySession.decode(await _safeRead(_keySession));
    return session;
  }

  static Future<String?> _safeRead(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (e) {
      final first = e.toString().split('\n').first;
      debugPrint('[SpotifyAuth] stored "$key" unreadable, removing it: $first');
      try {
        await _storage.delete(key: key);
      } catch (_) {}
      return null;
    }
  }

  static Future<void> clearSession() async {
    await _storage.delete(key: _keySession);
    debugPrint('[SpotifyAuth] session cleared');
  }
}
