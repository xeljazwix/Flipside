import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../api/youtube_music_service.dart';
import '../api/ytmusic_http_client.dart';
import 'yt_session.dart';

/// Persists the YouTube Music session in secure storage.
class AuthService {
  static const _storage = FlutterSecureStorage();
  static const _keySession = 'ytm_session';

  /// Pre-v2 storage: `{"cookie": "..."}` only.
  static const _keyLegacyCookies = 'ytm_cookies';

  static Future<void> saveSession(YTSession session) async {
    await _storage.write(key: _keySession, value: session.encode());
    await _storage.delete(key: _keyLegacyCookies);
    debugPrint('[Auth] session saved (cookie ${session.cookie.length} chars, '
        'visitorData=${session.visitorData != null}, '
        'dataSyncId=${session.dataSyncId != null}, '
        'authUser=${session.authUser})');
  }

  /// Load the stored session, migrating the legacy cookie-only format.
  ///
  /// An entry that cannot be decrypted (e.g. restored from a device backup
  /// after the Keystore key changed) is deleted, so the next sign-in can
  /// save a fresh one instead of failing the same way every launch.
  static Future<YTSession?> loadSession() async {
    final session = YTSession.decode(await _safeRead(_keySession));
    if (session != null) return session;

    final legacy = YTSession.decode(await _safeRead(_keyLegacyCookies));
    if (legacy != null && legacy.hasAuthCookie) {
      debugPrint('[Auth] migrating legacy cookie-only session');
      await saveSession(legacy);
      return legacy;
    }
    return null;
  }

  static Future<String?> _safeRead(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (e) {
      final first = e.toString().split('\n').first;
      debugPrint('[Auth] stored "$key" unreadable, removing it: $first');
      try {
        await _storage.delete(key: key);
      } catch (_) {}
      return null;
    }
  }

  static Future<void> clearSession() async {
    await _storage.delete(key: _keySession);
    await _storage.delete(key: _keyLegacyCookies);
    debugPrint('[Auth] session cleared');
  }

  /// Clear the WebView cookie jar so a stale Google session does not
  /// silently auto-restore on the next login attempt.
  static Future<void> clearWebViewSession() async {
    try {
      await WebViewCookieManager().clearCookies();
    } catch (e) {
      debugPrint('[Auth] webview cookie clear failed: $e');
    }
  }
}

class AuthState {
  final bool isSignedIn;
  final bool isLoading;

  /// True when a stored session is in use but could not be verified because
  /// YouTube was unreachable. The session is kept and re-checked later.
  final bool isUnverified;

  final String? error;

  final String? accountName;
  final String? accountEmail;
  final String? accountHandle;
  final String? accountPhotoUrl;

  const AuthState({
    this.isSignedIn = false,
    this.isLoading = false,
    this.isUnverified = false,
    this.error,
    this.accountName,
    this.accountEmail,
    this.accountHandle,
    this.accountPhotoUrl,
  });

  factory AuthState.signedIn(YTSession s, {bool unverified = false}) =>
      AuthState(
        isSignedIn: true,
        isUnverified: unverified,
        accountName: s.accountName,
        accountEmail: s.accountEmail,
        accountHandle: s.accountHandle,
        accountPhotoUrl: s.accountPhotoUrl,
      );

  AuthState copyWith({bool? isLoading, String? error}) => AuthState(
        isSignedIn: isSignedIn,
        isLoading: isLoading ?? this.isLoading,
        isUnverified: isUnverified,
        error: error,
        accountName: accountName,
        accountEmail: accountEmail,
        accountHandle: accountHandle,
        accountPhotoUrl: accountPhotoUrl,
      );
}

class AuthNotifier extends StateNotifier<AuthState> {
  AuthNotifier() : super(const AuthState(isLoading: true)) {
    YouTubeMusicService.instance.onSessionExpired = _handleSessionExpired;
    _init();
  }

  YTSession? _session;

  /// Set while a not-yet-saved session is being checked, so a 401 on it does
  /// not wipe the session that is currently stored.
  bool _checkingCandidate = false;

  Future<void> _init() async {
    try {
      final session = await AuthService.loadSession();
      debugPrint('[Auth] init: hasStoredSession=${session != null}');

      await YouTubeMusicService.instance.initialize(session: session);

      if (session == null || !session.hasAuthCookie) {
        if (mounted) state = const AuthState();
        return;
      }
      _session = session;

      final check = await YouTubeMusicService.instance.validateSession();
      if (!mounted) return;
      switch (check) {
        case SessionCheck.valid:
          state = AuthState.signedIn(session);
          debugPrint('[Auth] init complete, session valid');
          unawaited(_refreshAccountInfo());
        case SessionCheck.unreachable:
          // Offline or YouTube hiccup: keep the session, never discard it.
          state = AuthState.signedIn(session, unverified: true);
          debugPrint('[Auth] init: YouTube unreachable, keeping session');
        case SessionCheck.invalid:
          debugPrint('[Auth] stored session rejected — clearing');
          await _clearEverything();
          if (mounted) {
            state = const AuthState(
              error: 'Session expired — please sign in again',
            );
          }
      }
    } catch (e) {
      debugPrint('[Auth] init error: $e');
      // Keep whatever is stored; the next launch will retry.
      if (mounted) {
        state = _session != null
            ? AuthState.signedIn(_session!, unverified: true)
            : const AuthState();
      }
    }
  }

  Future<void> revalidate() async {
    final s = _session;
    if (s == null) return;
    final check = await YouTubeMusicService.instance.validateSession();
    if (!mounted) return;
    if (check == SessionCheck.valid) {
      state = AuthState.signedIn(s);
      unawaited(_refreshAccountInfo());
    } else if (check == SessionCheck.invalid) {
      await _handleSessionExpired();
    }
  }

  Future<void> _refreshAccountInfo() async {
    final s = _session;
    if (s == null) return;
    try {
      final info = await YouTubeMusicService.instance.fetchAccountInfo();
      if (info == null || !mounted || _session != s) return;
      final updated = s.copyWith(
        accountName: info.name,
        accountEmail: info.email,
        accountHandle: info.handle,
        accountPhotoUrl: info.photoUrl,
      );
      _session = updated;
      await AuthService.saveSession(updated);
      if (mounted) state = AuthState.signedIn(updated);
    } catch (e) {
      debugPrint('[Auth] account info refresh failed: $e');
    }
  }

  Future<bool> signIn(LoginCapture capture) async {
    debugPrint('[Auth] signIn: cookie ${capture.cookie.length} chars, '
        'visitorData=${capture.visitorData != null}, '
        'dataSyncId=${capture.dataSyncId != null}, authUser=${capture.authUser}');
    state = state.copyWith(isLoading: true);

    final candidate = YTSession(
      cookie: capture.cookie,
      visitorData: YTSession.sanitizeVisitorData(capture.visitorData),
      dataSyncId: YTSession.sanitizeDataSyncId(capture.dataSyncId),
      authUser: YTSession.sanitizeAuthUser(capture.authUser),
    );

    if (!candidate.hasAuthCookie) {
      state = state.copyWith(
        isLoading: false,
        error: 'Sign-in incomplete — no session cookie found',
      );
      return false;
    }

    final previous = _session;
    _checkingCandidate = true;
    try {
      await YouTubeMusicService.instance.initialize(session: candidate);

      // Account info doubles as the session check: a signed-in response
      // always carries the active account header.
      final YTAccountInfo? info;
      try {
        info = await YouTubeMusicService.instance.fetchAccountInfo();
      } on YTRequestException catch (e) {
        await YouTubeMusicService.instance.initialize(session: previous);
        state = state.copyWith(
          isLoading: false,
          error: e.kind == YTErrorKind.network
              ? 'No connection — check your internet and try again'
              : 'YouTube did not accept the session (${e.statusCode ?? e.kind.name})',
        );
        return false;
      }

      if (info == null) {
        await YouTubeMusicService.instance.initialize(session: previous);
        state = state.copyWith(
          isLoading: false,
          error: 'YouTube did not accept the session — try again',
        );
        return false;
      }

      final session = candidate.copyWith(
        accountName: info.name,
        accountEmail: info.email,
        accountHandle: info.handle,
        accountPhotoUrl: info.photoUrl,
      );
      await AuthService.saveSession(session);
      _session = session;
      state = AuthState.signedIn(session);
      debugPrint('[Auth] signIn SUCCESS');
      return true;
    } catch (e) {
      debugPrint('[Auth] signIn FAILED: $e');
      await YouTubeMusicService.instance.initialize(session: previous);
      state = state.copyWith(isLoading: false, error: 'Sign-in failed: $e');
      return false;
    } finally {
      _checkingCandidate = false;
    }
  }

  Future<void> signOut() async {
    await _clearEverything();
    if (mounted) state = const AuthState();
    debugPrint('[Auth] signed out');
  }

  bool _expiring = false;

  Future<void> _handleSessionExpired() async {
    if (_checkingCandidate || _expiring || _session == null) return;
    _expiring = true;
    try {
      debugPrint('[Auth] session rejected by YouTube (401) — signing out');
      await _clearEverything();
      if (mounted) {
        state = const AuthState(error: 'Session expired — please sign in again');
      }
    } finally {
      _expiring = false;
    }
  }

  Future<void> _clearEverything() async {
    _session = null;
    await AuthService.clearSession();
    await AuthService.clearWebViewSession();
    try {
      await YouTubeMusicService.instance.initialize();
    } catch (_) {}
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  return AuthNotifier();
});
