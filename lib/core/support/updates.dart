import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_info.dart';
import 'links.dart';
import 'platform.dart';

/// A published GitHub release of Flipside.
class Release {
  final String tag;
  final List<int> version;
  final String name;
  final String notes;
  final String pageUrl;

  /// The APK attached to the release, when there is one.
  final String? apkUrl;
  final DateTime? published;

  const Release({
    required this.tag,
    required this.version,
    required this.name,
    required this.notes,
    required this.pageUrl,
    this.apkUrl,
    this.published,
  });

  String get versionLabel => version.join('.');

  /// Where "Download" goes: the APK itself, else the release page.
  String get downloadUrl => onIPhone ? pageUrl : apkUrl ?? pageUrl;
}

class Updates {
  static const checkOnStartKey = 'updates.checkOnStart';
  static const _lastCheckKey = 'updates.lastCheck';
  static const _skippedKey = 'updates.skipped';
  static const _lastSeenVersionKey = 'updates.lastSeenVersion';

  /// "v1.2.0", "1.2", "1.2.0+5" or "Flipside 1.2.0-beta" to [1, 2, 0].
  /// Null when the text holds no version number.
  static List<int>? parseVersion(String text) {
    final m = RegExp(r'(\d+)(?:\.(\d+))?(?:\.(\d+))?').firstMatch(text);
    if (m == null) return null;
    return [for (var g = 1; g <= 3; g++) int.tryParse(m.group(g) ?? '0') ?? 0];
  }

  /// Negative when [a] is older than [b], zero when equal.
  static int compare(List<int> a, List<int> b) {
    for (var n = 0; n < 3; n++) {
      final d = (n < a.length ? a[n] : 0) - (n < b.length ? b[n] : 0);
      if (d != 0) return d;
    }
    return 0;
  }

  /// Parses GitHub's release list, newest first, leaving out drafts,
  /// pre-releases and tags without a version number.
  static List<Release> parseReleases(String body) {
    final data = jsonDecode(body);
    if (data is! List) return const [];
    final out = <Release>[];
    for (final e in data) {
      if (e is! Map || e['draft'] == true || e['prerelease'] == true) continue;
      final tag = e['tag_name'];
      if (tag is! String) continue;
      final version = parseVersion(tag);
      if (version == null) continue;
      String? apk;
      final assets = e['assets'];
      if (assets is List) {
        for (final a in assets) {
          if (a is Map && '${a['name']}'.toLowerCase().endsWith('.apk')) {
            apk = a['browser_download_url'] as String?;
            break;
          }
        }
      }
      final name = e['name'];
      out.add(Release(
        tag: tag,
        version: version,
        name: name is String && name.trim().isNotEmpty ? name.trim() : tag,
        notes: e['body'] is String ? (e['body'] as String).trim() : '',
        pageUrl: e['html_url'] is String ? e['html_url'] as String : '${Links.repoUrl}/releases',
        apkUrl: apk,
        published: DateTime.tryParse('${e['published_at']}'),
      ));
    }
    out.sort((a, b) => compare(b.version, a.version));
    return out;
  }

  /// Releases newer than [current], newest first.
  static List<Release> newerThan(List<Release> releases, List<int> current) =>
      releases.where((r) => compare(r.version, current) > 0).toList();

  /// Release matching [current], or null when none matches.
  static Release? findReleaseForVersion(List<Release> releases, List<int> current) {
    for (final r in releases) {
      if (compare(r.version, current) == 0) return r;
    }
    return null;
  }

  /// Recent releases from GitHub. Throws on network errors; an empty list
  /// when the repository has no releases or is private.
  static Future<List<Release>> fetch() async {
    final res = await http.get(Uri.parse(Links.releasesApi), headers: {
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'Flipside/1.0 (music player app)',
    }).timeout(const Duration(seconds: 12));
    if (res.statusCode == 404) return const [];
    if (res.statusCode != 200) throw UpdateException(res.statusCode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastCheckKey, DateTime.now().millisecondsSinceEpoch);
    return parseReleases(res.body);
  }

  /// Returns the release notes for the just-installed version after an upgrade,
  /// or null on a fresh install, same version, or when no notes exist yet.
  static Future<Release?> postUpdateChangelog(
    AppInfo info, {
    List<Release>? cachedReleases,
  }) async {
    final current = parseVersion(info.version);
    if (current == null) return null;
    final prefs = await SharedPreferences.getInstance();
    final lastSeen = prefs.getString(_lastSeenVersionKey);
    // First run with version tracking records the installed version without
    // claiming the user just updated.
    if (lastSeen == null || lastSeen.trim().isEmpty) {
      await prefs.setString(_lastSeenVersionKey, info.version);
      return null;
    }
    final prev = parseVersion(lastSeen);
    if (prev != null && compare(current, prev) <= 0) return null;
    if (prev == null && lastSeen == info.version) return null;

    final List<Release> releases;
    if (cachedReleases != null) {
      releases = cachedReleases;
    } else {
      try {
        releases = await fetch();
      } catch (_) {
        // Keep lastSeen unchanged so offline upgrades still show notes once back online.
        return null;
      }
    }

    final match = findReleaseForVersion(releases, current);
    if (match != null && match.notes.isNotEmpty) return match;

    // Published list does not have this version (e.g. local dev build ahead of
    // GitHub releases) or has empty notes: mark seen so we do not re-check.
    await prefs.setString(_lastSeenVersionKey, info.version);
    return null;
  }

  static Future<void> markVersionSeen(String version) async =>
      (await SharedPreferences.getInstance()).setString(_lastSeenVersionKey, version);

  /// The update to offer at startup, or null. Runs on every launch when the
  /// user left startup checks on, and never offers a version they chose to skip.
  static Future<Release?> startupOffer(
    AppInfo info, {
    List<Release>? cachedReleases,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(checkOnStartKey) ?? true)) return null;
    final current = parseVersion(info.version);
    if (current == null) return null;
    try {
      final releases = cachedReleases ?? await fetch();
      final newer = newerThan(releases, current);
      if (newer.isEmpty || prefs.getString(_skippedKey) == newer.first.tag) return null;
      return newer.first;
    } catch (_) {
      return null;
    }
  }

  static Future<void> skip(Release r) async =>
      (await SharedPreferences.getInstance()).setString(_skippedKey, r.tag);
}

/// Cadence tracker for the startup GitHub star and Discord community sheet.
class CommunityPrompt {
  static const lastShownKey = 'community.lastPromptAt';
  static const interval = Duration(days: 3);

  static bool isDue({required int? lastShownMs, required DateTime now}) {
    if (lastShownMs == null) return true;
    final last = DateTime.fromMillisecondsSinceEpoch(lastShownMs);
    return now.difference(last) >= interval;
  }

  static Future<bool> shouldShow() async {
    final prefs = await SharedPreferences.getInstance();
    return isDue(lastShownMs: prefs.getInt(lastShownKey), now: DateTime.now());
  }

  static Future<void> markShown() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(lastShownKey, DateTime.now().millisecondsSinceEpoch);
  }
}

class UpdateException implements Exception {
  final int status;
  const UpdateException(this.status);
}

/// Whether Flipside looks for a new version when it starts.
class CheckOnStartNotifier extends StateNotifier<bool> {
  CheckOnStartNotifier() : super(true) {
    SharedPreferences.getInstance().then((p) {
      if (mounted) state = p.getBool(Updates.checkOnStartKey) ?? true;
    });
  }

  Future<void> set(bool value) async {
    state = value;
    await (await SharedPreferences.getInstance()).setBool(Updates.checkOnStartKey, value);
  }
}

final checkOnStartProvider =
    StateNotifierProvider<CheckOnStartNotifier, bool>((ref) => CheckOnStartNotifier());

/// The release list for the Updates page.
final releasesProvider = FutureProvider.autoDispose<List<Release>>((ref) => Updates.fetch());
