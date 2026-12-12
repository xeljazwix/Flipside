import 'dart:convert';

/// A Spotify web-player session, saved to `flutter_secure_storage`. Holds the `sp_dc` (and
/// optional `sp_key`) cookies from the login WebView or manual entry, plus the short-lived
/// `accessToken` minted from `open.spotify.com/api/token`. No developer Client ID is needed.
class SpotifySession {
  final String spDc;
  final String spKey;
  final String accessToken;
  final int expiresAtMs;
  final String? accountName;
  final String? accountProfileUrl;

  const SpotifySession({
    this.spDc = '',
    this.spKey = '',
    required this.accessToken,
    required this.expiresAtMs,
    this.accountName,
    this.accountProfileUrl,
  });

  bool get hasCredentials => spDc.isNotEmpty || accessToken.isNotEmpty;

  /// True when the access token is missing or within 60s of expiring.
  bool get isExpired =>
      accessToken.isEmpty ||
      DateTime.now().millisecondsSinceEpoch >= expiresAtMs - 60000;

  /// True when the access token is missing or within 5 minutes of expiring.
  bool get isExpiringSoon =>
      accessToken.isEmpty ||
      DateTime.now().millisecondsSinceEpoch >= expiresAtMs - 300000;

  Map<String, dynamic> toJson() => {
        'v': 2,
        'spDc': spDc,
        'spKey': spKey,
        'accessToken': accessToken,
        'expiresAtMs': expiresAtMs,
        'accountName': accountName,
        'accountProfileUrl': accountProfileUrl,
      };

  String encode() => jsonEncode(toJson());

  static SpotifySession? decode(String? stored) {
    if (stored == null || stored.trim().isEmpty) return null;
    try {
      final map = jsonDecode(stored.trim());
      if (map is! Map) return null;
      // Legacy PKCE v1 sessions have no sp_dc; drop them so the user
      // reconnects cleanly via the new WebView flow.
      final spDc = map['spDc']?.toString() ?? '';
      final accessToken = map['accessToken']?.toString() ?? '';
      if (spDc.isEmpty && map.containsKey('refreshToken')) return null;
      if (spDc.isEmpty && accessToken.isEmpty) return null;
      return SpotifySession(
        spDc: spDc,
        spKey: map['spKey']?.toString() ?? '',
        accessToken: accessToken,
        expiresAtMs: (map['expiresAtMs'] as num?)?.toInt() ?? 0,
        accountName: map['accountName']?.toString(),
        accountProfileUrl: map['accountProfileUrl']?.toString(),
      );
    } catch (_) {
      return null;
    }
  }

  SpotifySession copyWith({
    String? spDc,
    String? spKey,
    String? accessToken,
    int? expiresAtMs,
    String? accountName,
    String? accountProfileUrl,
  }) =>
      SpotifySession(
        spDc: spDc ?? this.spDc,
        spKey: spKey ?? this.spKey,
        accessToken: accessToken ?? this.accessToken,
        expiresAtMs: expiresAtMs ?? this.expiresAtMs,
        accountName: accountName ?? this.accountName,
        accountProfileUrl: accountProfileUrl ?? this.accountProfileUrl,
      );
}

class SpotifyLoginCapture {
  final String spDc;
  final String spKey;
  final String? accessToken;
  final int? expiresAtMs;

  const SpotifyLoginCapture({
    this.spDc = '',
    this.spKey = '',
    this.accessToken,
    this.expiresAtMs,
  });

  bool get hasData =>
      spDc.isNotEmpty || (accessToken != null && accessToken!.isNotEmpty);
}
