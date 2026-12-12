import 'dart:convert';

/// Everything needed for authenticated InnerTube requests, mirroring the official web client:
///  - [cookie]: the full `Cookie` header for music.youtube.com. Must contain
///    `SAPISID` (or one of its `__Secure-*PAPISID` variants) so a
///    `SAPISIDHASH` authorization header can be computed per request.
///  - [visitorData]: `ytcfg.VISITOR_DATA`, sent as `X-Goog-Visitor-Id` and in
///    the request context. Personalization and some playback clients depend
///    on it.
///  - [dataSyncId]: `ytcfg.DATASYNC_ID`, sent as `context.user.onBehalfOfUser`
///    so brand-account / channel identities resolve correctly.
///  - [authUser]: `ytcfg.SESSION_INDEX`, sent as `X-Goog-AuthUser` (index of
///    the Google account when several are signed in).
class YTSession {
  final String cookie;
  final String? visitorData;
  final String? dataSyncId;
  final String authUser;

  final String? accountName;
  final String? accountEmail;
  final String? accountHandle;
  final String? accountPhotoUrl;

  const YTSession({
    required this.cookie,
    this.visitorData,
    this.dataSyncId,
    this.authUser = '0',
    this.accountName,
    this.accountEmail,
    this.accountHandle,
    this.accountPhotoUrl,
  });

  static const _sapisidCookieNames = [
    'SAPISID',
    '__Secure-3PAPISID',
    '__Secure-1PAPISID',
  ];

  String? get sapisid => sapisidFromCookie(cookie);

  bool get hasAuthCookie => sapisid != null;

  static String? sapisidFromCookie(String? cookie) {
    if (cookie == null || cookie.isEmpty) return null;
    final map = parseCookieString(cookie);
    for (final name in _sapisidCookieNames) {
      final v = map[name];
      if (v != null && v.isNotEmpty) return v;
    }
    return null;
  }

  static Map<String, String> parseCookieString(String cookie) {
    final out = <String, String>{};
    for (final part in cookie.split(';')) {
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final name = part.substring(0, idx).trim();
      final value = part.substring(idx + 1).trim();
      if (name.isNotEmpty) out[name] = value;
    }
    return out;
  }

  /// `DATASYNC_ID` looks like `<brandOrPrimaryId>||<primaryId>` (or
  /// `<primaryId>||` for a primary account). `onBehalfOfUser` takes the part
  /// before `||`, falling back to the part after it.
  static String? sanitizeDataSyncId(String? raw) {
    final v = _configValue(raw);
    if (v == null) return null;
    final before = v.split('||').first.trim();
    if (before.isNotEmpty) return before;
    final after = v.contains('||') ? v.substring(v.indexOf('||') + 2).trim() : '';
    return after.isEmpty ? null : after;
  }

  static String? sanitizeVisitorData(String? raw) {
    final v = _configValue(raw);
    if (v == null) return null;
    final cleaned = v.replaceAll(RegExp(r'\s'), '');
    return cleaned.isEmpty ? null : cleaned;
  }

  static String sanitizeAuthUser(String? raw) {
    final digits = (raw ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    return digits.isEmpty ? '0' : digits;
  }

  /// Treat JS stringifications of missing values as absent.
  static String? _configValue(String? raw) {
    if (raw == null) return null;
    final t = raw.trim();
    if (t.isEmpty || t == 'null' || t == 'undefined') return null;
    return t;
  }

  YTSession copyWith({
    String? cookie,
    String? visitorData,
    String? dataSyncId,
    String? authUser,
    String? accountName,
    String? accountEmail,
    String? accountHandle,
    String? accountPhotoUrl,
  }) =>
      YTSession(
        cookie: cookie ?? this.cookie,
        visitorData: visitorData ?? this.visitorData,
        dataSyncId: dataSyncId ?? this.dataSyncId,
        authUser: authUser ?? this.authUser,
        accountName: accountName ?? this.accountName,
        accountEmail: accountEmail ?? this.accountEmail,
        accountHandle: accountHandle ?? this.accountHandle,
        accountPhotoUrl: accountPhotoUrl ?? this.accountPhotoUrl,
      );

  Map<String, dynamic> toJson() => {
        'v': 2,
        'cookie': cookie,
        'visitorData': visitorData,
        'dataSyncId': dataSyncId,
        'authUser': authUser,
        'accountName': accountName,
        'accountEmail': accountEmail,
        'accountHandle': accountHandle,
        'accountPhotoUrl': accountPhotoUrl,
      };

  String encode() => jsonEncode(toJson());

  /// Decode a stored session. Accepts the current format, the legacy
  /// `{"cookie": "..."}` map, and a bare cookie string.
  static YTSession? decode(String? stored) {
    if (stored == null || stored.trim().isEmpty) return null;
    final trimmed = stored.trimLeft();
    if (!trimmed.startsWith('{')) {
      return YTSession(cookie: stored.trim());
    }
    try {
      final map = jsonDecode(trimmed);
      if (map is! Map) return null;
      final cookie = (map['cookie'] ?? map['Cookie'])?.toString();
      if (cookie == null || cookie.isEmpty) return null;
      return YTSession(
        cookie: cookie,
        visitorData: sanitizeVisitorData(map['visitorData']?.toString()),
        dataSyncId: sanitizeDataSyncId(map['dataSyncId']?.toString()),
        authUser: sanitizeAuthUser(map['authUser']?.toString()),
        accountName: map['accountName']?.toString(),
        accountEmail: map['accountEmail']?.toString(),
        accountHandle: map['accountHandle']?.toString(),
        accountPhotoUrl: map['accountPhotoUrl']?.toString(),
      );
    } catch (_) {
      return null;
    }
  }
}

class YTAccountInfo {
  final String name;
  final String? email;
  final String? handle;
  final String? photoUrl;

  const YTAccountInfo({
    required this.name,
    this.email,
    this.handle,
    this.photoUrl,
  });
}

class LoginCapture {
  final String cookie;
  final String? visitorData;
  final String? dataSyncId;
  final String authUser;

  const LoginCapture({
    required this.cookie,
    this.visitorData,
    this.dataSyncId,
    this.authUser = '0',
  });
}
