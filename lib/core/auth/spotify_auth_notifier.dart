import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/spotify_parser.dart';
import '../api/spotify_service.dart';
import 'auth_service.dart';
import 'spotify_auth_service.dart';
import 'spotify_session.dart';

class SpotifyAuthState {
  final bool isAuthenticated;
  final bool isLoading;

  /// A stored session is in use but Spotify could not be reached to check
  /// it. It is kept and used again later.
  final bool isUnverified;

  final String? accountName;
  final String? accountProfileUrl;
  final String? error;

  const SpotifyAuthState({
    this.isAuthenticated = false,
    this.isLoading = false,
    this.isUnverified = false,
    this.accountName,
    this.accountProfileUrl,
    this.error,
  });

  factory SpotifyAuthState.connected(
    SpotifySession s, {
    bool unverified = false,
  }) =>
      SpotifyAuthState(
        isAuthenticated: true,
        isUnverified: unverified,
        accountName: s.accountName,
        accountProfileUrl: s.accountProfileUrl,
      );

  SpotifyAuthState copyWith({bool? isLoading, String? error}) =>
      SpotifyAuthState(
        isAuthenticated: isAuthenticated,
        isLoading: isLoading ?? this.isLoading,
        isUnverified: isUnverified,
        accountName: accountName,
        accountProfileUrl: accountProfileUrl,
        error: error,
      );
}

/// Spotify sign-in with the web player's `sp_dc` + `sp_key` cookies,
/// exchanged via `open.spotify.com/api/token`.
///
/// The session is kept in `flutter_secure_storage` and only cleared when
/// Spotify rejects it (anonymous/revoked cookie), never on network errors.
class SpotifyAuthNotifier extends StateNotifier<SpotifyAuthState> {
  SpotifyAuthNotifier() : super(const SpotifyAuthState(isLoading: true)) {
    _sp.onSessionChanged = (s) => SpotifyAuthService.saveSession(s);
    _sp.onRejected =
        () => _clear(error: 'Spotify signed you out. Connect again.');
    _init();
  }

  SpotifyService get _sp => SpotifyService.instance;

  Future<void> _init() async {
    final session = await SpotifyAuthService.loadSession();
    if (!mounted) return;
    if (session == null || !session.hasCredentials) {
      state = const SpotifyAuthState();
      return;
    }
    _sp.setSession(session);
    // Show the stored account right away; verify/refresh in the background.
    state = SpotifyAuthState.connected(session, unverified: true);
    await _verify(session);
  }

  Future<void> _verify(SpotifySession session) async {
    try {
      var active = session;
      if (active.isExpiringSoon && active.spDc.isNotEmpty) {
        active = await _sp.fetchAccessToken(
          spDc: active.spDc,
          spKey: active.spKey,
        );
      }
      final me = await _sp.getMe();
      final current = _sp.session ?? active;
      final images = me['images'];
      final updated = current.copyWith(
        accountName: me['display_name']?.toString() ?? me['id']?.toString(),
        accountProfileUrl:
            images is List && images.isNotEmpty && images.first is Map
                ? (images.first as Map)['url']?.toString()
                : null,
      );
      _sp.setSession(updated);
      await SpotifyAuthService.saveSession(updated);
      if (mounted) state = SpotifyAuthState.connected(updated);
    } on SpotifyException catch (e) {
      debugPrint('[SpotifyAuth] verify failed: $e');
      if (e.kind == SpotifyErrorKind.rejected) {
        await _clear(error: 'Spotify signed you out. Connect again.');
      } else if (mounted) {
        state = SpotifyAuthState.connected(
          _sp.session ?? session,
          unverified: true,
        );
      }
    } catch (e) {
      debugPrint('[SpotifyAuth] verify error: $e');
      if (mounted) {
        state = SpotifyAuthState.connected(
          _sp.session ?? session,
          unverified: true,
        );
      }
    }
  }

  Future<void> recheck() async {
    final s = _sp.session;
    if (s != null) await _verify(s);
  }

  Future<bool> signIn(SpotifyLoginCapture capture) async {
    if (!capture.hasData) return false;
    state = state.copyWith(isLoading: true, error: null);
    try {
      final SpotifySession session;
      if (capture.spDc.isNotEmpty) {
        session = await _sp.fetchAccessToken(
          spDc: capture.spDc,
          spKey: capture.spKey,
        );
      } else {
        session = SpotifySession(
          accessToken: capture.accessToken ?? '',
          expiresAtMs: capture.expiresAtMs ??
              (DateTime.now().millisecondsSinceEpoch + 3600000),
        );
        _sp.setSession(session);
      }
      await SpotifyAuthService.saveSession(session);
      await _verify(session);
      debugPrint('[SpotifyAuth] signIn SUCCESS');
      return mounted && state.isAuthenticated;
    } on SpotifyException catch (e) {
      debugPrint('[SpotifyAuth] signIn FAILED: $e');
      if (mounted) {
        state = state.copyWith(
          isLoading: false,
          error: e.kind == SpotifyErrorKind.network
              ? "Couldn't reach Spotify. Check your connection."
              : e.message,
        );
      }
      return false;
    } catch (e) {
      debugPrint('[SpotifyAuth] signIn FAILED: $e');
      if (mounted) {
        state = state.copyWith(
          isLoading: false,
          error: 'Spotify sign-in failed.',
        );
      }
      return false;
    }
  }

  Future<({bool ok, String? error})> signInWithManualToken(
    String tokenInput, {
    String manualSpKey = '',
  }) async {
    final parsed = SpotifyParser.parseCookieInput(
      tokenInput,
      manualKey: manualSpKey,
    );
    if (parsed.spDc.isEmpty) {
      const msg = 'sp_dc token could not be found. Please check your input.';
      state = state.copyWith(isLoading: false, error: msg);
      return (ok: false, error: msg);
    }

    state = state.copyWith(isLoading: true, error: null);
    try {
      final session = await _sp.fetchAccessToken(
        spDc: parsed.spDc,
        spKey: parsed.spKey,
      );
      await SpotifyAuthService.saveSession(session);
      await _verify(session);
      final ok = mounted && state.isAuthenticated;
      return (ok: ok, error: ok ? null : state.error);
    } on SpotifyException catch (e) {
      debugPrint('[SpotifyAuth] manual signIn FAILED: $e');
      final msg = e.kind == SpotifyErrorKind.network
          ? "Couldn't reach Spotify. Check your connection."
          : (e.message.toLowerCase().contains('anonymous')
              ? 'Invalid or expired sp_dc token. Please copy a fresh one.'
              : e.message);
      if (mounted) state = state.copyWith(isLoading: false, error: msg);
      return (ok: false, error: msg);
    } catch (e) {
      debugPrint('[SpotifyAuth] manual signIn FAILED: $e');
      const msg = 'Spotify authentication failed. Check your token.';
      if (mounted) state = state.copyWith(isLoading: false, error: msg);
      return (ok: false, error: msg);
    }
  }

  Future<void> signOut() => _clear();

  Future<void> _clear({String? error}) async {
    await SpotifyAuthService.clearSession();
    await AuthService.clearWebViewSession();
    _sp.clear();
    if (mounted) state = SpotifyAuthState(error: error);
    debugPrint('[SpotifyAuth] signed out');
  }
}

final spotifyAuthProvider =
    StateNotifierProvider<SpotifyAuthNotifier, SpotifyAuthState>((ref) {
  return SpotifyAuthNotifier();
});
