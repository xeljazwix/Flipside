import 'dart:convert';

import 'package:flipside/core/debug/app_log.dart';
import 'package:flipside/core/support/contributors.dart';
import 'package:flipside/core/support/issue_report.dart';
import 'package:flipside/core/support/updates.dart';
import 'package:flipside/core/ui/kit/social_logo.dart';
import 'package:flipside/core/ui/kit/source_badge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('svg arcs', () {
    test('sweep flag 1 draws the upper half from left to right', () {
      final b = parseSvgPath('M0 12 A12 12 0 0 1 24 12 Z').getBounds();
      expect(b.top, closeTo(0, 0.05));
      expect(b.bottom, closeTo(12, 0.05));
      expect(b.left, closeTo(0, 0.05));
      expect(b.right, closeTo(24, 0.05));
    });

    test('sweep flag 0 draws the lower half', () {
      final b = parseSvgPath('M0 12 A12 12 0 0 0 24 12 Z').getBounds();
      expect(b.top, closeTo(12, 0.05));
      expect(b.bottom, closeTo(24, 0.05));
    });

    test('packed flags and relative arcs (minified paths)', () {
      final b = parseSvgPath('M0 12a12 12 0 0124 0z').getBounds();
      expect(b.top, closeTo(0, 0.05));
      expect(b.right, closeTo(24, 0.05));
    });

    test('Discord mark: body filled, eyes left open', () {
      final p = socialPaths[Social.discord]!;
      final b = p.getBounds();
      // First arc ends at y = 4.3698 - 1.5152 (the top of the mark).
      expect(b.top, closeTo(2.85, 0.2));
      expect(b.bottom, inInclusiveRange(20.5, 21.5));
      expect(b.width, greaterThan(23));
      expect(p.contains(const Offset(12, 7)), isTrue);
      expect(p.contains(const Offset(8.02, 12.9)), isFalse);
      expect(p.contains(const Offset(16.0, 12.9)), isFalse);
    });

    test('X and GitHub marks fill the 24 unit box', () {
      for (final s in [Social.x, Social.github]) {
        final b = socialPaths[s]!.getBounds();
        expect(b.left, greaterThanOrEqualTo(-0.01));
        expect(b.right, lessThanOrEqualTo(24.01));
        expect(b.height, greaterThan(21));
      }
    });
  });

  group('log scrubbing', () {
    test('hides bearer tokens and session cookies', () {
      final out = AppLog.scrub(
          'GET /v1/me Authorization: Bearer BQDxk2.abc-DEF_123 cookie sp_dc=AQB9xYz123; SAPISID=abc/DEF');
      expect(out, isNot(contains('BQDxk2')));
      expect(out, isNot(contains('AQB9xYz123')));
      expect(out, isNot(contains('abc/DEF')));
      expect(out, contains('sp_dc=[hidden]'));
    });

    test('hides provider keys, key params and emails', () {
      final out = AppLog.scrub('[Sonar] 401 with sk-ant-api03-AbCdEfGhIjKl and '
          'AIzaSyD-1234567890abcdefghijk; url ?key=AIzaXyZ&alt=sse; user me@example.com');
      expect(out, isNot(contains('sk-ant-api03')));
      expect(out, isNot(contains('AIzaSyD')));
      expect(out, isNot(contains('AIzaXyZ')));
      expect(out, isNot(contains('me@example.com')));
      expect(out, contains('alt=sse'));
    });

    test('replaces stream URLs, keeps ordinary lines', () {
      final out = AppLog.scrub(
          '[Stream] https://rr3---sn-4g5e.googlevideo.com/videoplayback?ip=1.2.3.4&sig=xyz ok');
      expect(out, '[Stream] [stream url] ok');
      expect(AppLog.scrub('[Player] skipped to track 4'), '[Player] skipped to track 4');
    });

    test('lastLines keeps the end', () {
      expect(AppLog.lastLines('a\nb\nc\nd\n', 2), 'c\nd');
      expect(AppLog.lastLines('a\nb', 5), 'a\nb');
    });
  });

  group('issue link', () {
    test('bug report fills the form fields by id', () {
      final uri = IssueReport.build(
        kind: ReportKind.bug,
        title: 'Lyrics stop scrolling',
        comment: 'They freeze after the chorus.',
        steps: '1. Open lyrics',
        device: 'App: Flipside 2.0.0 (1)',
        log: 'line one\nline two',
      );
      expect(uri.host, 'github.com');
      expect(uri.path, '/xeljazwix/Flipside/issues/new');
      final q = uri.queryParameters;
      expect(q['template'], 'bug_report.yml');
      expect(q['title'], 'Lyrics stop scrolling');
      expect(q['description'], 'They freeze after the chorus.');
      expect(q['steps'], '1. Open lyrics');
      expect(q['device'], 'App: Flipside 2.0.0 (1)');
      expect(q['logs'], 'line one\nline two');
    });

    test('feedback uses its own template and no log', () {
      final uri = IssueReport.build(
          kind: ReportKind.feedback, title: '', comment: 'Add playback speed', log: 'x');
      final q = uri.queryParameters;
      expect(q['template'], 'feedback.yml');
      expect(q['title'], '[Feedback] ');
      expect(q['feedback'], 'Add playback speed');
      expect(q.containsKey('logs'), isFalse);
      expect(q.containsKey('steps'), isFalse);
    });

    test('long logs are cut from the start to fit the link', () {
      final log = List.generate(3000, (n) => '12:00:00.000 [Player] event number $n').join('\n');
      final uri = IssueReport.build(
          kind: ReportKind.bug, title: 't', comment: 'c', log: log);
      expect(uri.toString().length, lessThanOrEqualTo(IssueReport.maxLength));
      final logs = uri.queryParameters['logs']!;
      expect(logs, contains('event number 2999'));
      expect(logs, isNot(contains('event number 0\n')));
      expect(logs, startsWith('[earlier lines cut'));
    });
  });

  group('contributors', () {
    // Shape of GET /repos/{owner}/{repo}/contributors.
    final body = jsonEncode([
      {
        'login': 'xeljazwix',
        'id': 1,
        'avatar_url': 'https://avatars.githubusercontent.com/u/1?v=4',
        'html_url': 'https://github.com/xeljazwix',
        'type': 'User',
        'contributions': 420,
      },
      {
        'login': 'dependabot[bot]',
        'id': 2,
        'avatar_url': 'https://avatars.githubusercontent.com/in/29110?v=4',
        'html_url': 'https://github.com/apps/dependabot',
        'type': 'Bot',
        'contributions': 12,
      },
      {
        'login': 'alice',
        'id': 3,
        'avatar_url': 'https://avatars.githubusercontent.com/u/3?v=4',
        'html_url': 'https://github.com/alice',
        'type': 'User',
        'contributions': 3,
      },
      {
        'login': 'bob',
        'id': 4,
        'avatar_url': 'https://avatars.githubusercontent.com/u/4?v=4',
        'html_url': 'https://github.com/bob',
        'type': 'User',
        'contributions': 17,
      },
    ]);

    test('people only, owner left out, most commits first', () {
      final list = Contributors.parse(body);
      expect(list.map((c) => c.login), ['bob', 'alice']);
      expect(list.first.contributions, 17);
      expect(list.first.profileUrl, 'https://github.com/bob');
    });

    test('unexpected bodies give an empty list', () {
      expect(Contributors.parse('{"message":"Not Found"}'), isEmpty);
      expect(Contributors.parse('[]'), isEmpty);
    });
  });

  group('updates', () {
    test('version numbers from tags', () {
      expect(Updates.parseVersion('v1.2.3'), [1, 2, 3]);
      expect(Updates.parseVersion('1.4'), [1, 4, 0]);
      expect(Updates.parseVersion('1.0.0+7'), [1, 0, 0]);
      expect(Updates.parseVersion('Flipside 2.10.1-beta'), [2, 10, 1]);
      expect(Updates.parseVersion('nightly'), isNull);
    });

    test('comparison is numeric, not alphabetical', () {
      expect(Updates.compare([1, 10, 0], [1, 9, 0]), greaterThan(0));
      expect(Updates.compare([1, 0, 0], [1, 0, 0]), 0);
      expect(Updates.compare([0, 9, 9], [1, 0, 0]), lessThan(0));
    });

    // Shape of GET /repos/{owner}/{repo}/releases.
    final body = jsonEncode([
      {
        'tag_name': 'v1.1.0',
        'name': 'Flipside 1.1',
        'body': '- Faster search\n- Fixed lyrics',
        'html_url': 'https://github.com/xeljazwix/Flipside/releases/tag/v1.1.0',
        'draft': false,
        'prerelease': false,
        'published_at': '2027-01-05T10:00:00Z',
        'assets': [
          {'name': 'checksums.txt', 'browser_download_url': 'https://x/checksums.txt'},
          {'name': 'Flipside-1.1.0.apk', 'browser_download_url': 'https://x/Flipside-1.1.0.apk'},
        ],
      },
      {
        'tag_name': 'v1.2.0-rc1',
        'name': '',
        'body': '',
        'html_url': 'https://github.com/xeljazwix/Flipside/releases/tag/v1.2.0-rc1',
        'draft': false,
        'prerelease': true,
        'assets': [],
      },
      {
        'tag_name': 'v1.0.0',
        'name': '',
        'body': 'First release',
        'html_url': 'https://github.com/xeljazwix/Flipside/releases/tag/v1.0.0',
        'draft': false,
        'prerelease': false,
        'published_at': '2026-12-20T10:00:00Z',
        'assets': [],
      },
      {'tag_name': 'v9.0.0', 'draft': true, 'prerelease': false},
    ]);

    test('releases: drafts and pre-releases left out, newest first', () {
      final list = Updates.parseReleases(body);
      expect(list.map((r) => r.tag), ['v1.1.0', 'v1.0.0']);
      expect(list.first.name, 'Flipside 1.1');
      expect(list.first.apkUrl, 'https://x/Flipside-1.1.0.apk');
      expect(list.first.downloadUrl, 'https://x/Flipside-1.1.0.apk');
      expect(list.first.published, DateTime.utc(2027, 1, 5, 10));
      expect(list.last.name, 'v1.0.0');
      expect(list.last.downloadUrl, list.last.pageUrl);
    });

    test('only newer releases are offered', () {
      final list = Updates.parseReleases(body);
      expect(Updates.newerThan(list, [1, 0, 0]).map((r) => r.tag), ['v1.1.0']);
      expect(Updates.newerThan(list, [1, 1, 0]), isEmpty);
      expect(Updates.parseReleases('{"message":"Not Found"}'), isEmpty);
    });

    test('finds matching release for installed version', () {
      final list = Updates.parseReleases(body);
      expect(Updates.findReleaseForVersion(list, [1, 1, 0])?.tag, 'v1.1.0');
      expect(Updates.findReleaseForVersion(list, [1, 0, 0])?.tag, 'v1.0.0');
      expect(Updates.findReleaseForVersion(list, [2, 0, 0]), isNull);
    });

    test('community prompt repeats every 3 days', () {
      final now = DateTime.utc(2026, 12, 20, 12, 0);
      expect(CommunityPrompt.isDue(lastShownMs: null, now: now), isTrue);
      final twoDaysAgo = now.subtract(const Duration(days: 2, hours: 23));
      expect(
        CommunityPrompt.isDue(lastShownMs: twoDaysAgo.millisecondsSinceEpoch, now: now),
        isFalse,
      );
      final threeDaysAgo = now.subtract(const Duration(days: 3));
      expect(
        CommunityPrompt.isDue(lastShownMs: threeDaysAgo.millisecondsSinceEpoch, now: now),
        isTrue,
      );
    });
  });
}