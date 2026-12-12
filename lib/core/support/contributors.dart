import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'links.dart';

class Contributor {
  final String login;
  final String avatarUrl;
  final String profileUrl;
  final int contributions;

  const Contributor({
    required this.login,
    required this.avatarUrl,
    required this.profileUrl,
    required this.contributions,
  });
}

/// What the About page shows under Contributors.
sealed class ContributorsState {
  const ContributorsState();
}

class ContributorsLoaded extends ContributorsState {
  final List<Contributor> people;
  const ContributorsLoaded(this.people);
}

/// The repository is private or does not exist yet (GitHub answers 404).
class ContributorsUnavailable extends ContributorsState {
  const ContributorsUnavailable();
}

class ContributorsFailed extends ContributorsState {
  const ContributorsFailed();
}

class Contributors {
  static const _cacheKey = 'about.contributors';
  static const _cacheTimeKey = 'about.contributors.time';
  static const _maxAge = Duration(hours: 12);

  /// Parses GitHub's contributors list: people only (no bots), the owner
  /// left out because the About page shows them as the developer, most
  /// commits first.
  static List<Contributor> parse(String body, {String owner = Links.owner}) {
    final data = jsonDecode(body);
    if (data is! List) return const [];
    final out = <Contributor>[];
    for (final e in data) {
      if (e is! Map) continue;
      final login = e['login'];
      if (login is! String || login.isEmpty) continue;
      if (e['type'] != 'User' || login.endsWith('[bot]')) continue;
      if (login.toLowerCase() == owner.toLowerCase()) continue;
      out.add(Contributor(
        login: login,
        avatarUrl: e['avatar_url'] is String ? e['avatar_url'] as String : '',
        profileUrl: e['html_url'] is String
            ? e['html_url'] as String
            : 'https://github.com/$login',
        contributions: e['contributions'] is num ? (e['contributions'] as num).toInt() : 0,
      ));
    }
    out.sort((a, b) => b.contributions.compareTo(a.contributions));
    return out;
  }

  /// Fresh from GitHub at most every [_maxAge]; the last good list is used
  /// offline. The anonymous API allows 60 requests an hour per network.
  static Future<ContributorsState> load({bool force = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_cacheKey);
    final age = DateTime.now().millisecondsSinceEpoch - (prefs.getInt(_cacheTimeKey) ?? 0);
    if (!force && cached != null && age < _maxAge.inMilliseconds) {
      return ContributorsLoaded(parse(cached));
    }
    try {
      final res = await http.get(Uri.parse(Links.contributorsApi), headers: {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'Flipside/1.0 (music player app)',
      }).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        await prefs.setString(_cacheKey, res.body);
        await prefs.setInt(_cacheTimeKey, DateTime.now().millisecondsSinceEpoch);
        return ContributorsLoaded(parse(res.body));
      }
      // 204: a repository with no commits yet.
      if (res.statusCode == 204) return const ContributorsLoaded([]);
      if (res.statusCode == 404) return const ContributorsUnavailable();
    } catch (_) {
      // Offline or timed out: fall back to the cache below.
    }
    if (cached != null) return ContributorsLoaded(parse(cached));
    return const ContributorsFailed();
  }
}

final contributorsProvider =
    FutureProvider.autoDispose<ContributorsState>((ref) => Contributors.load());
