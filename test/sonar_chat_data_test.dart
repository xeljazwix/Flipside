import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flipside/core/backup/settings_backup.dart';
import 'package:flipside/core/sonar/sonar_markdown.dart';
import 'package:flipside/core/sonar/sonar_models.dart';
import 'package:flipside/core/sonar/sonar_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('markdown blocks', () {
    test('headings, lists, numbers, quotes, rules and code', () {
      final b = SonarMarkdown.parse('## Rainy day\n'
          'A few picks:\n'
          '\n'
          '- **Teardrop** — Massive Attack\n'
          '  - from *Mezzanine*\n'
          '1. Roads — Portishead\n'
          '2) Hope There\'s Someone\n'
          '> quiet\n'
          '---\n'
          '```\n'
          'code here\n'
          '```');
      expect(b.map((x) => x.type), [
        MdBlockType.heading,
        MdBlockType.paragraph,
        MdBlockType.bullet,
        MdBlockType.bullet,
        MdBlockType.numbered,
        MdBlockType.numbered,
        MdBlockType.quote,
        MdBlockType.rule,
        MdBlockType.code,
      ]);
      expect(b[0].level, 2);
      expect(b[0].text, 'Rainy day');
      expect(b[3].level, 1);
      expect(b[5].number, '2');
      expect(b[8].text, 'code here');
    });

    test('an unclosed code fence (still streaming) holds the rest', () {
      final b = SonarMarkdown.parse('Look:\n```\nline one\nline two');
      expect(b.last.type, MdBlockType.code);
      expect(b.last.text, 'line one\nline two');
    });

    test('a bold line is a paragraph, not a list item', () {
      expect(SonarMarkdown.parse('**Bold start** here').single.type, MdBlockType.paragraph);
    });
  });

  group('markdown inline', () {
    test('bold, italic, code and links', () {
      final s = SonarMarkdown.inline('Play **Angel** by *Massive Attack*, `remastered`, '
          'see [their page](https://example.com/ma).');
      expect(s.map((x) => '$x'), [
        ':Play ',
        'B:Angel',
        ': by ',
        'I:Massive Attack',
        ':, ',
        'C:remastered',
        ':, see ',
        'L:their page',
        ':.',
      ]);
      expect(s[7].link, 'https://example.com/ma');
    });

    test('snake_case words and lone stars stay plain', () {
      expect(SonarMarkdown.inline('my_song_name and 5 * 3').single.text, 'my_song_name and 5 * 3');
    });

    test('italic inside bold', () {
      final s = SonarMarkdown.inline('**big *small* big**');
      expect(s.map((x) => '$x'), ['B:big ', 'BI:small', 'B: big']);
    });

    test('plain text for copying', () {
      expect(SonarMarkdown.plain('# Picks\n- **One** — A\n2. Two'), 'Picks\n• One — A\n2. Two');
    });
  });

  group('chats', () {
    test('titles come from the first line, cut at a word', () {
      expect(SonarChat.titleFrom('  Songs like Teardrop\nmore'), 'Songs like Teardrop');
      final long = SonarChat.titleFrom(
          'Make me a long playlist for a slow rainy Sunday morning with coffee and records');
      expect(long.length, lessThanOrEqualTo(49));
      expect(long.endsWith('…'), isTrue);
      expect(long, startsWith('Make me a long playlist for a slow rainy'));
      expect(SonarChat.titleFrom('   '), 'New chat');
    });

    test('a chat survives a JSON round trip', () {
      final at = DateTime(2026, 12, 5, 10, 30);
      final chat = SonarChat(
        id: 'abc123',
        title: 'Rainy',
        created: at,
        updated: at,
        pinned: true,
        messages: [
          SonarMessage(id: 'u1', role: SonarRole.user, text: 'Hi', at: at),
          SonarMessage(
            id: 'a1',
            role: SonarRole.assistant,
            text: 'Hello',
            at: at,
            thinking: 'hmm',
            thinkingMs: 1200,
            provider: 'gemini',
            model: 'gemini-2.5-flash',
            stopped: true,
          ),
        ],
      );
      final back = SonarChat.fromJson(chat.toJson())!;
      expect(back.toJson(), chat.toJson());
      expect(back.messages[1].thinkingMs, 1200);
      expect(back.pinned, isTrue);
    });

    test('history groups: pinned first, then by last use, with search', () {
      final now = DateTime(2026, 12, 5, 15);
      SonarChat c(String id, DateTime at, {bool pinned = false, String text = ''}) => SonarChat(
            id: id,
            title: id,
            created: at,
            updated: at,
            pinned: pinned,
            messages: [SonarMessage(id: 'm$id', role: SonarRole.user, text: text, at: at)],
          );
      final chats = [
        c('old', DateTime(2026, 9, 1)),
        c('pin', DateTime(2026, 1, 1), pinned: true),
        c('today', DateTime(2026, 12, 5, 9), text: 'rainy jazz'),
        c('yday', DateTime(2026, 12, 4, 23)),
        c('week', DateTime(2026, 12, 1)),
        c('month', DateTime(2026, 11, 20)),
      ];
      final g = groupChats(chats, now);
      expect([for (final (label, list) in g) '$label:${list.map((x) => x.id).join(',')}'], [
        'Pinned:pin',
        'Today:today',
        'Yesterday:yday',
        'This week:week',
        'This month:month',
        'Older:old',
      ]);
      expect(groupChats(chats, now, query: 'JAZZ').single.$2.single.id, 'today');
    });

    test('ids that could leave the chats folder are refused', () {
      expect(SonarChat.fromJson({'id': '../evil', 'title': 'x'}), isNull);
      expect(SonarChat.fromJson({'id': 'a/b'}), isNull);
      expect(SonarChat.fromJson({'id': 'ok1', 'messages': [1, {'bad': true}]})!.messages, isEmpty);
    });
  });

  test('backups carry Sonar settings, and chats and keys only when given', () async {
    SharedPreferences.setMockInitialValues({
      'sonar.provider': 'groq',
      'sonar.thinking': 'high',
      'sonar_models.groq': '[]',
    });
    final plain = SettingsBackup.parse(await SettingsBackup.create());
    expect(plain.prefs['sonar.provider'], 'groq');
    expect(plain.prefs['sonar.thinking'], 'high');
    expect(plain.prefs.containsKey('sonar_models.groq'), isFalse);
    expect(plain.sonarChats, isEmpty);
    expect(plain.sonarKeys, isEmpty);

    final at = DateTime(2026, 3, 1);
    final full = SettingsBackup.parse(await SettingsBackup.create(
      sonarChats: [
        SonarChat(id: 'c1', title: 'Moods', created: at, updated: at, messages: [
          SonarMessage(id: 'm1', role: SonarRole.user, text: 'Hi', at: at),
        ]),
      ],
      sonarKeys: {SonarProvider.groq: 'test-key'},
    ));
    expect(full.sonarChats.single.messages.single.text, 'Hi');
    expect(full.sonarKeys, {SonarProvider.groq: 'test-key'});

    final odd = SettingsBackup.parse(jsonEncode({
      'type': kBackupType,
      'prefs': {
        'sonar.persona': {'t': 'string', 'v': 'brief'},
      },
      'sonar': {
        'keys': {'nope': 'x', 'gemini': '  ', 'openai': 5},
        'chats': 'not a list',
      },
    }));
    expect(odd.sonarKeys, isEmpty);
    expect(odd.sonarChats, isEmpty);
  });

  test('the store saves, lists newest first and deletes', () async {
    final dir = await Directory.systemTemp.createTemp('sonar_store');
    addTearDown(() => dir.delete(recursive: true));
    final store = SonarStore.at(dir);
    SonarChat chat(String id, int day) => SonarChat(
          id: id,
          title: id,
          created: DateTime(2026, 1, day),
          updated: DateTime(2026, 1, day),
        );
    await store.save(chat('old', 1));
    await store.save(chat('new', 9));
    await File('${dir.path}/broken.json').writeAsString('{not json');
    expect((await store.loadAll()).map((c) => c.id), ['new', 'old']);
    await store.delete('old');
    expect((await store.loadAll()).map((c) => c.id), ['new']);
    await store.import([chat('old', 1)]);
    expect((await store.loadAll()), hasLength(2));
    await store.deleteAll();
    expect(await store.loadAll(), isEmpty);
  });

  test('the image store keeps readable formats and reads them back as base64', () async {
    final dir = await Directory.systemTemp.createTemp('sonar_images');
    addTearDown(() => dir.delete(recursive: true));
    final store = SonarImageStore.at(dir);
    final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46]);
    final name = (await store.save(jpeg))!;
    expect(name, matches(RegExp(r'^[a-z0-9]+\.jpg$')));
    final img = (await store.read(name))!;
    expect(img.mime, 'image/jpeg');
    // Worked out with Python's base64 module.
    expect(img.data, '/9j/4AAQSkZJRg==');
    // HEIC is refused; a missing file reads as null.
    expect(await store.save(Uint8List.fromList([0, 0, 0, 24, 102, 116, 121, 112, 104, 101, 105, 99])), isNull);
    expect(await store.read('gone.jpg'), isNull);
    await store.delete([name]);
    expect(await store.read(name), isNull);
    await store.save(jpeg);
    await store.deleteAll();
    expect(dir.listSync(), isEmpty);
  });
}
