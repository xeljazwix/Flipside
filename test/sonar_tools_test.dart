import 'dart:convert';

import 'package:flipside/core/models/music_models.dart';
import 'package:flipside/core/sonar/sonar_models.dart';
import 'package:flipside/core/sonar/sonar_sse.dart';
import 'package:flipside/core/sonar/sonar_tools.dart';
import 'package:flipside/core/sonar/sonar_wire.dart';
import 'package:flutter_test/flutter_test.dart';

/// Feeds a raw event stream to a parser and returns it with the answer text.
(SonarStreamParser, String) _parse(SonarProvider p, String raw, {int round = 0}) {
  final parser = SonarStreamParser(p, round: round);
  final sse = SseParser();
  final text = StringBuffer();
  void take(List<SonarDelta> ds) {
    for (final d in ds) {
      if (d is SonarText) text.write(d.text);
    }
  }

  for (final line in const LineSplitter().convert(raw)) {
    final e = sse.addLine(line);
    if (e != null) take(parser.add(e));
  }
  final last = sse.close();
  if (last != null) take(parser.add(last));
  take(parser.close());
  return (parser, text.toString());
}

SonarRequest _chat(SonarProvider p, {bool toolsOff = false, List<Map<String, Object?>> extra = const []}) =>
    SonarWire.chat(
      provider: p,
      key: 'test-key',
      model: switch (p) {
        SonarProvider.anthropic => 'claude-opus-5-5',
        SonarProvider.gemini => 'gemini-2.5-flash',
        _ => 'gpt-5-mini',
      },
      system: 'sys',
      turns: const [SonarTurn(SonarRole.user, 'Rainy jazz please')],
      thinking: ThinkingLevel.medium,
      canThink: true,
      tools: SonarTools.specs(library: true),
      extra: extra,
      toolsOff: toolsOff,
    );

const _teardrop = FlipTrack(
  id: 'u7K72X4eo_s',
  title: 'Teardrop',
  artistName: 'Massive Attack',
  artists: [FlipArtistRef(name: 'Massive Attack', id: 'UCx')],
  albumName: 'Mezzanine',
  albumId: 'MPREb_abc',
  thumbnailUrl: 'https://lh3.googleusercontent.com/t=w120-h120',
  duration: Duration(seconds: 330),
);

void main() {
  group('requests with tools', () {
    final extra = [
      {'role': 'assistant', 'content': 'x'},
    ];

    test('OpenAI style: functions, "none" on the last round, earlier rounds appended', () {
      final b = _chat(SonarProvider.openai, toolsOff: true, extra: extra).body!;
      final tools = b['tools'] as List;
      expect(tools, hasLength(7));
      expect((tools.first as Map)['type'], 'function');
      expect(((tools.first as Map)['function'] as Map)['name'], 'search_music');
      expect(b['tool_choice'], 'none');
      expect((b['messages'] as List).last, extra.last);
    });

    test('Claude: input schemas and tool_choice none', () {
      final b = _chat(SonarProvider.anthropic, toolsOff: true, extra: extra).body!;
      final first = (b['tools'] as List).first as Map;
      expect(first['name'], 'search_music');
      expect((first['input_schema'] as Map)['type'], 'object');
      expect(b['tool_choice'], {'type': 'none'});
      expect((b['messages'] as List).last, extra.last);
    });

    test('Gemini: function declarations and mode NONE', () {
      final b = _chat(SonarProvider.gemini, toolsOff: true, extra: extra).body!;
      final decl = ((b['tools'] as List).first as Map)['functionDeclarations'] as List;
      expect(decl.map((d) => (d as Map)['name']),
          ['search_music', 'get_details', 'get_library', 'show_results', 'show_images', 'ask_choice', 'draft_playlist']);
      expect(b['toolConfig'], {
        'functionCallingConfig': {'mode': 'NONE'},
      });
      expect((b['contents'] as List).last, extra.last);
    });

    test('no tools: no tool fields', () {
      final b = SonarWire.chat(
        provider: SonarProvider.groq,
        key: 'k',
        model: 'llama-3.3-70b-versatile',
        system: 's',
        turns: const [SonarTurn(SonarRole.user, 'hi')],
        thinking: ThinkingLevel.off,
        canThink: false,
      ).body!;
      expect(b.containsKey('tools'), isFalse);
      expect(b.containsKey('tool_choice'), isFalse);
    });

    test('the library tool, and adding to own playlists, only when shared', () {
      final off = SonarTools.specs(library: false);
      expect(off.map((t) => t.name),
          ['search_music', 'get_details', 'show_results', 'show_images', 'ask_choice', 'draft_playlist']);
      expect(SonarTools.specs(library: false, lookups: true).map((t) => t.name),
          containsAll(['search_wikipedia', 'search_news', 'latest_releases', 'find_images']));
      Map<String, Object?> props(List<SonarToolSpec> s) =>
          (s.last.schema['properties'] as Map).cast<String, Object?>();
      expect(props(off).containsKey('playlist_id'), isFalse);
      expect(props(SonarTools.specs(library: true)).containsKey('playlist_id'), isTrue);
    });
  });

  group('tool calls in streams', () {
    test('OpenAI style: arguments streamed in pieces, two calls', () {
      final (p, text) = _parse(SonarProvider.openai, '''
data: {"choices":[{"index":0,"delta":{"role":"assistant","content":null,"tool_calls":[{"index":0,"id":"call_abc","type":"function","function":{"name":"search_music","arguments":""}}]},"finish_reason":null}]}

data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"{\\"query\\":\\"night"}}]},"finish_reason":null}]}

data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":" drive\\"}"}}]},"finish_reason":null}]}

data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":1,"id":"call_def","type":"function","function":{"name":"get_library","arguments":"{\\"section\\":\\"artists\\"}"}}]},"finish_reason":null}]}

data: {"choices":[{"index":0,"delta":{},"finish_reason":"tool_calls"}]}

data: [DONE]
''');
      expect(text, isEmpty);
      final calls = p.toolCalls;
      expect(calls.map((c) => c.id), ['call_abc', 'call_def']);
      expect(calls.first.name, 'search_music');
      expect(calls.first.args, {'query': 'night drive'});
      expect(calls.last.args, {'section': 'artists'});
      final m = p.assistantMessage();
      expect(m['role'], 'assistant');
      expect(m['content'], isNull);
      final tc = (m['tool_calls'] as List).first as Map;
      expect(tc['id'], 'call_abc');
      expect(jsonDecode((tc['function'] as Map)['arguments'] as String), {'query': 'night drive'});
    });

    test('a call without an id gets one that is unique to its round', () {
      final (p, _) = _parse(SonarProvider.groq, '''
data: {"choices":[{"index":0,"delta":{"tool_calls":[{"function":{"name":"search_music","arguments":{"query":"x"}}}]}}]}

data: [DONE]
''', round: 2);
      expect(p.toolCalls.single.id, 'sonar_2_0');
      expect(p.toolCalls.single.args, {'query': 'x'});
    });

    test('Claude: thinking with its signature, text and a tool call go back as they came', () {
      final (p, text) = _parse(SonarProvider.anthropic, '''
event: content_block_start
data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}

event: content_block_delta
data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"They want rainy jazz."}}

event: content_block_delta
data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"EqQBCgIYAhIM"}}

event: content_block_stop
data: {"type":"content_block_stop","index":0}

event: content_block_start
data: {"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}

event: content_block_delta
data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"Let me look."}}

event: content_block_stop
data: {"type":"content_block_stop","index":1}

event: content_block_start
data: {"type":"content_block_start","index":2,"content_block":{"type":"tool_use","id":"toolu_01A","name":"search_music","input":{}}}

event: content_block_delta
data: {"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":""}}

event: content_block_delta
data: {"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":"{\\"query\\": \\"rainy"}}

event: content_block_delta
data: {"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":" jazz\\", \\"type\\": \\"songs\\"}"}}

event: content_block_stop
data: {"type":"content_block_stop","index":2}

event: message_delta
data: {"type":"message_delta","delta":{"stop_reason":"tool_use"},"usage":{"output_tokens":89}}

event: message_stop
data: {"type":"message_stop"}
''');
      expect(text, 'Let me look.');
      expect(p.toolCalls.single.id, 'toolu_01A');
      expect(p.toolCalls.single.args, {'query': 'rainy jazz', 'type': 'songs'});
      expect(p.assistantMessage(), {
        'role': 'assistant',
        'content': [
          {'type': 'thinking', 'thinking': 'They want rainy jazz.', 'signature': 'EqQBCgIYAhIM'},
          {'type': 'text', 'text': 'Let me look.'},
          {
            'type': 'tool_use',
            'id': 'toolu_01A',
            'name': 'search_music',
            'input': {'query': 'rainy jazz', 'type': 'songs'},
          },
        ],
      });
    });

    test('Gemini: signed call kept whole, text joined, unsigned thoughts dropped', () {
      final (p, text) = _parse(SonarProvider.gemini, '''
data: {"candidates":[{"content":{"parts":[{"text":"Thinking about moods","thought":true}],"role":"model"}}]}

data: {"candidates":[{"content":{"parts":[{"text":"Searching "}],"role":"model"}}]}

data: {"candidates":[{"content":{"parts":[{"text":"now."}],"role":"model"}}]}

data: {"candidates":[{"content":{"parts":[{"functionCall":{"name":"search_music","args":{"query":"bossa nova","type":"albums"}},"thoughtSignature":"CiQB0e2Kb"}],"role":"model"},"finishReason":"STOP"}]}
''');
      expect(text, 'Searching now.');
      final call = p.toolCalls.single;
      expect(call.id, 'sonar_0_0');
      expect(call.args, {'query': 'bossa nova', 'type': 'albums'});
      expect(p.assistantMessage(), {
        'role': 'model',
        'parts': [
          {'text': 'Searching now.'},
          {
            'functionCall': {
              'name': 'search_music',
              'args': {'query': 'bossa nova', 'type': 'albums'},
            },
            'thoughtSignature': 'CiQB0e2Kb',
          },
        ],
      });
    });
  });

  group('tool results', () {
    const result = '{"results":[]}';

    test('OpenAI style: a tool message per call', () {
      expect(
        SonarWire.toolResults(SonarProvider.openrouter,
            const [SonarToolCall(id: 'call_1', name: 'search_music')], const [result]),
        [
          {'role': 'tool', 'tool_call_id': 'call_1', 'content': result},
        ],
      );
    });

    test('Claude: one user message of tool_result blocks', () {
      expect(
        SonarWire.toolResults(SonarProvider.anthropic,
            const [SonarToolCall(id: 'toolu_1', name: 'search_music')], const [result]),
        [
          {
            'role': 'user',
            'content': [
              {'type': 'tool_result', 'tool_use_id': 'toolu_1', 'content': result},
            ],
          },
        ],
      );
    });

    test('Gemini: decoded results, ids only when Gemini gave them', () {
      final r = SonarWire.toolResults(
        SonarProvider.gemini,
        const [
          SonarToolCall(id: 'sonar_0_0', name: 'search_music'),
          SonarToolCall(id: 'fc-7', name: 'get_library'),
        ],
        const [result, 'plain text'],
      );
      expect(r, [
        {
          'role': 'user',
          'parts': [
            {
              'functionResponse': {
                'name': 'search_music',
                'response': {
                  'result': {'results': []},
                },
              },
            },
            {
              'functionResponse': {
                'id': 'fc-7',
                'name': 'get_library',
                'response': {'result': 'plain text'},
              },
            },
          ],
        },
      ]);
    });
  });

  group('cards', () {
    test('every kind survives the trip to JSON and back', () {
      final items = <Object>[
        _teardrop,
        const FlipAlbum(
          id: '4LH4d3cOWNNsVw41Gqt2kv',
          title: 'Mezzanine',
          artistName: 'Massive Attack',
          year: '1998',
          type: 'Album',
          source: FlipSource.spotify,
        ),
        const FlipArtist(id: 'UCx', name: 'Portishead', thumbnailUrl: 'https://x/a.jpg'),
        const FlipPlaylist(id: 'PL1', title: 'Rainy', author: 'Ana', trackCount: 24),
      ];
      for (final item in items) {
        final back = SonarTools.itemOf(SonarCard.fromJson(SonarTools.cardOf(item).toJson())!);
        expect(SonarTools.keyOf(back), SonarTools.keyOf(item));
        expect(SonarTools.itemJson(back), SonarTools.itemJson(item));
      }
      final t = SonarTools.itemOf(SonarTools.cardOf(_teardrop)) as FlipTrack;
      expect(t.thumbnailUrl, _teardrop.thumbnailUrl);
      expect(t.duration, const Duration(seconds: 330));
    });

    test('what the model reads is short', () {
      expect(SonarTools.songJson(_teardrop), {
        'id': 'u7K72X4eo_s',
        'title': 'Teardrop',
        'artist': 'Massive Attack',
        'album': 'Mezzanine',
        'length': '5:30',
      });
    });

    test('markers: notes for the model, lists for copying, cards kept in JSON', () {
      final at = DateTime(2026, 12, 5);
      final m = SonarMessage(
        id: 'a1',
        role: SonarRole.assistant,
        text: 'Here you go.\n\n[[cards:0]]\n\nEnjoy!',
        at: at,
        steps: const ['Searched songs for “rainy jazz”'],
        cards: [
          SonarCardGroup(title: 'Rainy', items: [
            SonarTools.cardOf(_teardrop),
            SonarTools.cardOf(const FlipAlbum(id: 'MPREb_abc', title: 'Mezzanine', artistName: 'Massive Attack')),
          ]),
        ],
      );
      expect(SonarCardMarker.forHistory(m),
          'Here you go.\n\n[Flipside note: shown as cards: Teardrop — Massive Attack; Mezzanine — Massive Attack]\n\nEnjoy!');
      expect(SonarCardMarker.forCopy(m),
          'Here you go.\n\n**Rainy**\n- Teardrop — Massive Attack\n- Mezzanine — Massive Attack\n\nEnjoy!');
      expect(SonarCardMarker.strip(m.text), 'Here you go.\n\nEnjoy!');
      final back = SonarMessage.fromJson(jsonDecode(jsonEncode(m.toJson())))!;
      expect(back.toJson(), m.toJson());
      expect(back.cards.single.items.first.title, 'Teardrop');
      expect(back.hasContent, isTrue);
    });
  });

  group('steps and taste', () {
    test('labels say what a tool does, and showing cards is not a step', () {
      expect(
        SonarTools.label(const SonarToolCall(
            id: '1', name: 'search_music', args: {'query': 'bossa nova', 'type': 'albums'})),
        ('Searching albums for “bossa nova”', 'Searched albums for “bossa nova”'),
      );
      expect(SonarTools.label(const SonarToolCall(id: '2', name: 'get_library', args: {'section': 'liked_songs'}))?.$2,
          'Read your liked songs');
      expect(SonarTools.label(const SonarToolCall(id: '3', name: 'show_results')), isNull);
    });

    test('the taste summary counts liked artists and lists the rest', () {
      const portishead = FlipTrack(id: 'p1', title: 'Roads', artistName: 'Portishead');
      final taste = SonarTools.taste(
        liked: [_teardrop, portishead, _teardrop.copyWith(id: 'x2', title: 'Angel')],
        artists: const [FlipArtist(id: 'a', name: 'Massive Attack'), FlipArtist(id: 'b', name: 'Bonobo')],
        playlists: const [FlipPlaylist(id: 'p', title: 'Late night')],
      )!;
      expect(taste.split('\n'), [
        'Most liked artists: Massive Attack (2), Portishead (1)',
        'Also follows: Bonobo',
        'Recently liked: Teardrop — Massive Attack; Roads — Portishead; Angel — Massive Attack',
        'Their playlists: Late night',
      ]);
      expect(SonarTools.taste(), isNull);
    });

    test('the system prompt explains the tools and carries the taste', () {
      final withTools = SonarWire.systemPrompt(
        persona: SonarPersona.balanced,
        now: DateTime(2026, 12, 5),
        tools: true,
        taste: 'Most liked artists: Bonobo (3)',
      );
      expect(withTools, contains('show_results'));
      expect(withTools, contains('About the listener'));
      expect(withTools, contains('Bonobo (3)'));
      final plain = SonarWire.systemPrompt(persona: SonarPersona.brief, now: DateTime(2026, 12, 5));
      expect(plain, isNot(contains('show_results')));
      expect(plain, isNot(contains('About the listener')));
      expect(plain, contains('2026-12-05'));
      expect(withTools, contains('draft_playlist'));
      expect(plain, isNot(contains('draft_playlist')));
    });
  });

  group('images', () {
    const jpeg = SonarImage('image/jpeg', '/9j/4AAQSkZJRg==');
    const png = SonarImage('image/png', 'iVBORw0KGgo=');
    SonarRequest ask(SonarProvider p, List<SonarTurn> turns) => SonarWire.chat(
          provider: p,
          key: 'k',
          model: switch (p) {
            SonarProvider.anthropic => 'claude-opus-5-5',
            SonarProvider.gemini => 'gemini-2.5-flash',
            _ => 'gpt-5-mini',
          },
          system: 'sys',
          turns: turns,
          thinking: ThinkingLevel.off,
          canThink: false,
        );
    const turns = [
      SonarTurn(SonarRole.user, 'What album is this?', images: [jpeg]),
      SonarTurn(SonarRole.assistant, 'Mezzanine.'),
      SonarTurn(SonarRole.user, '', images: [png]),
    ];

    test('OpenAI style: data URLs first, then the text', () {
      for (final p in [SonarProvider.openai, SonarProvider.openrouter, SonarProvider.groq]) {
        final msgs = ask(p, turns).body!['messages'] as List;
        expect(msgs[1], {
          'role': 'user',
          'content': [
            {
              'type': 'image_url',
              'image_url': {'url': 'data:image/jpeg;base64,/9j/4AAQSkZJRg=='},
            },
            {'type': 'text', 'text': 'What album is this?'},
          ],
        });
        expect(msgs[2], {'role': 'assistant', 'content': 'Mezzanine.'});
        // An image on its own is kept, with no empty text part.
        expect(msgs[3], {
          'role': 'user',
          'content': [
            {
              'type': 'image_url',
              'image_url': {'url': 'data:image/png;base64,iVBORw0KGgo='},
            },
          ],
        });
      }
    });

    test('Claude: base64 image blocks, then the text', () {
      final msgs = ask(SonarProvider.anthropic, turns).body!['messages'] as List;
      expect(msgs.first, {
        'role': 'user',
        'content': [
          {
            'type': 'image',
            'source': {'type': 'base64', 'media_type': 'image/jpeg', 'data': '/9j/4AAQSkZJRg=='},
          },
          {'type': 'text', 'text': 'What album is this?'},
        ],
      });
      expect(msgs[1], {'role': 'assistant', 'content': 'Mezzanine.'});
    });

    test('Gemini: inline data parts, then the text', () {
      final contents = ask(SonarProvider.gemini, turns).body!['contents'] as List;
      expect(contents.first, {
        'role': 'user',
        'parts': [
          {
            'inlineData': {'mimeType': 'image/jpeg', 'data': '/9j/4AAQSkZJRg=='},
          },
          {'text': 'What album is this?'},
        ],
      });
      expect(contents.last, {
        'role': 'user',
        'parts': [
          {
            'inlineData': {'mimeType': 'image/png', 'data': 'iVBORw0KGgo='},
          },
        ],
      });
    });

    test('normalize keeps image-only turns and joins images of merged turns', () {
      final n = SonarWire.normalize(const [
        SonarTurn(SonarRole.user, '', images: [jpeg]),
        SonarTurn(SonarRole.user, 'Both of these', images: [png]),
        SonarTurn(SonarRole.assistant, 'Ok', images: [jpeg]),
      ]);
      expect(n, hasLength(2));
      expect(n.first.text, 'Both of these');
      expect(n.first.images.map((i) => i.mime), ['image/jpeg', 'image/png']);
      // Answers never carry images.
      expect(n.last.images, isEmpty);
    });

    test('formats are read from the first bytes', () {
      expect(SonarImages.mimeOf(const [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46]), 'image/jpeg');
      expect(SonarImages.mimeOf(const [137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82]), 'image/png');
      expect(SonarImages.mimeOf(const [82, 73, 70, 70, 36, 0, 0, 0, 87, 69, 66, 80, 86, 80, 56, 32]), 'image/webp');
      expect(SonarImages.mimeOf(const [71, 73, 70, 56, 57, 97]), 'image/gif');
      // HEIC ("....ftypheic") and too-short data are refused.
      expect(SonarImages.mimeOf(const [0, 0, 0, 24, 102, 116, 121, 112, 104, 101, 105, 99]), isNull);
      expect(SonarImages.mimeOf(const [0xFF, 0xD8]), isNull);
      expect(SonarImages.extOf('image/webp'), 'webp');
      expect(SonarImages.mimeOfName('abc.png'), 'image/png');
      expect(SonarImages.mimeOfName('abc.jpg'), 'image/jpeg');
    });

    test('messages keep image names, never paths', () {
      final m = SonarMessage.fromJson({
        'id': 'u1',
        'role': 'user',
        'text': '',
        'images': ['mq1k2x.jpg', '../../secret.jpg', 'a/b.png', 'ok-1.webp', 'x.exe'],
      })!;
      expect(m.images, ['mq1k2x.jpg', 'ok-1.webp']);
      expect(m.hasContent, isTrue);
      expect(SonarMessage.fromJson(jsonDecode(jsonEncode(m.toJson())))!.images, m.images);
    });
  });

  group('playlist drafts', () {
    const roads = FlipTrack(id: 'p1', title: 'Roads', artistName: 'Portishead');
    const mine = FlipPlaylist(id: 'PLmine', title: 'Late night');
    const theirs = FlipPlaylist(id: 'PLtheirs', title: 'Trip hop classics');
    const spotify = FlipPlaylist(id: '37i9', title: 'Chill', source: FlipSource.spotify);
    final seen = <String, Object>{
      'song:${_teardrop.id}': _teardrop,
      'song:p1': roads,
      'playlist:PLmine': mine,
      'playlist:PLtheirs': theirs,
      'playlist:37i9': spotify,
    };
    final own = {'PLmine'};
    Map<String, Object?> json(String s) => (jsonDecode(s) as Map).cast<String, Object?>();

    test('a new playlist from songs the tools returned', () {
      final r = SonarTools.draftFrom({
        'title': 'Bristol nights',
        'description': 'Trip hop after dark',
        'song_ids': ['u7K72X4eo_s', 'p1', 'p1', 'made-up'],
      }, seen: seen, own: own);
      final d = r.draft!;
      expect(d.isNew, isTrue);
      expect(d.title, 'Bristol nights');
      expect(d.description, 'Trip hop after dark');
      expect(d.songs.map((c) => c.id), ['u7K72X4eo_s', 'p1']);
      expect(d.status, SonarDraftStatus.pending);
      final out = json(r.result);
      expect(out['drafted'], 2);
      expect(out['not_found'], ['made-up']);
      expect(out['note'], contains('Nothing has changed yet'));
    });

    test("adding to a playlist only works for the listener's own ones", () {
      final add = SonarTools.draftFrom({
        'song_ids': ['p1'],
        'playlist_id': 'PLmine',
        'description': 'ignored',
      }, seen: seen, own: own);
      expect(add.draft!.isNew, isFalse);
      expect(add.draft!.title, 'Late night');
      expect(add.draft!.description, isNull);

      for (final id in ['PLtheirs', 'PLunknown', '37i9']) {
        final r = SonarTools.draftFrom({
          'song_ids': ['p1'],
          'playlist_id': id,
        }, seen: seen, own: own);
        expect(r.draft, isNull, reason: id);
        expect(json(r.result)['error'], isA<String>(), reason: id);
      }
    });

    test('a draft needs songs and, when new, a title', () {
      expect(SonarTools.draftFrom({'title': 'x', 'song_ids': []}, seen: seen, own: own).draft, isNull);
      expect(SonarTools.draftFrom({'title': 'x', 'song_ids': ['nope']}, seen: seen, own: own).draft, isNull);
      expect(SonarTools.draftFrom({'song_ids': ['p1']}, seen: seen, own: own).draft, isNull);
      expect(SonarTools.canTakeSongs('LM'), isFalse);
      expect(SonarTools.canTakeSongs('RDAMVMxyz'), isFalse);
      expect(SonarTools.canTakeSongs('PLabc'), isTrue);
    });

    test('at most ${SonarTools.maxDraftSongs} songs', () {
      final many = <String, Object>{
        for (var i = 0; i < 120; i++) 'song:s$i': FlipTrack(id: 's$i', title: 'Song $i', artistName: 'A'),
      };
      final r = SonarTools.draftFrom({
        'title': 'Long',
        'song_ids': [for (var i = 0; i < 120; i++) 's$i'],
      }, seen: many, own: const {});
      expect(r.draft!.songs, hasLength(SonarTools.maxDraftSongs));
    });

    test('drafts in history, copies and saved chats', () {
      final draft = SonarDraft(
        title: 'Bristol nights',
        songs: [SonarTools.cardOf(_teardrop), SonarTools.cardOf(roads)],
      );
      final m = SonarMessage(
        id: 'a2',
        role: SonarRole.assistant,
        text: 'Here is a start.\n\n[[draft:0]]\n\nSave it if you like it.',
        at: DateTime(2026, 12, 7),
        drafts: [draft],
      );
      expect(SonarCardMarker.forHistory(m),
          'Here is a start.\n\n[Flipside note: Drafted a new playlist “Bristol nights” with 2 songs: '
          'Teardrop — Massive Attack; Roads — Portishead. The listener has not saved it yet.]'
          '\n\nSave it if you like it.');
      expect(SonarCardMarker.forCopy(m),
          'Here is a start.\n\n**New playlist: Bristol nights**\n- Teardrop — Massive Attack\n'
          '- Roads — Portishead\n\nSave it if you like it.');
      expect(SonarCardMarker.strip(m.text), 'Here is a start.\n\nSave it if you like it.');

      final saved = m.copyWith(drafts: [draft.copyWith(status: SonarDraftStatus.saved, savedId: 'PLnew')]);
      expect(SonarCardMarker.forHistory(saved), contains('The listener saved it.'));
      final back = SonarMessage.fromJson(jsonDecode(jsonEncode(saved.toJson())))!;
      expect(back.toJson(), saved.toJson());
      expect(back.drafts.single.status, SonarDraftStatus.saved);
      expect(back.drafts.single.savedId, 'PLnew');
      expect(back.hasContent, isTrue);

      // A draft that can't be read keeps its place but is not drawn.
      final broken = SonarMessage.fromJson({
        'id': 'a3',
        'role': 'assistant',
        'text': '[[draft:0]]',
        'drafts': [
          {'songs': []},
        ],
      })!;
      expect(broken.drafts.single.title, isEmpty);
      expect(SonarCardMarker.forHistory(broken), isEmpty);
    });

    test('adding to a playlist reads differently', () {
      final d = SonarDraft(title: 'Late night', playlistId: 'PLmine', songs: [SonarTools.cardOf(roads)]);
      expect(d.note, '[Flipside note: Drafted adding 1 song to the playlist “Late night”: Roads — Portishead. '
          'The listener has not saved it yet.]');
      expect(SonarDraft.fromJson(d.copyWith(status: SonarDraftStatus.dismissed).toJson())!.status,
          SonarDraftStatus.dismissed);
    });
  });

  group('copied notes', () {
    const roads = FlipTrack(id: 'p1', title: 'Roads', artistName: 'Portishead');
    const okok = FlipTrack(
      id: 'k9',
      title: 'OK OK (Hamdi remix)',
      artistName: 'Hamdi',
      artists: [FlipArtistRef(name: 'Hamdi'), FlipArtistRef(name: 'Fred again..')],
    );
    const album = FlipAlbum(id: 'MPREb_abc', title: 'Mezzanine', artistName: 'Massive Attack');

    test('a note the model wrote itself becomes real cards', () {
      final groups = <SonarCardGroup>[];
      String show(SonarCardGroup g) {
        groups.add(g);
        return SonarCardMarker.of(groups.length - 1);
      }

      // The wording seen on the phone, and the current one.
      final out = SonarTools.recoverCards(
        'Fresh picks:\n\n(Shown as cards: Roads — Portishead; OK OK (Hamdi remix) — Hamdi, Fred again.., '
        'Danny Brown; Made Up — Nobody)\n\nEnjoy.',
        [_teardrop, roads, okok, album],
        show,
      );
      expect(out, 'Fresh picks:\n\n[[cards:0]]\n\nEnjoy.');
      expect(groups.single.items.map((c) => c.id), ['p1', 'k9']);

      final again = SonarTools.recoverCards(
        '[Flipside note: shown as cards: Mezzanine — Massive Attack]',
        [album],
        show,
      );
      expect(again, '[[cards:1]]');
      expect(groups.last.items.single.type, SonarCardType.album);
    });

    test('a note that matches nothing is dropped, other text is left alone', () {
      expect(
        SonarTools.recoverCards('A\n\n(Shown as cards: Ghost — Nobody)\n\nB', [roads], (_) => 'x').contains('Ghost'),
        isFalse,
      );
      const plain = 'Try (Roads) by Portishead.';
      expect(SonarTools.recoverCards(plain, [roads], (_) => 'x'), plain);
    });

    test('the prompt tells the model the notes are not its to write', () {
      final p = SonarWire.systemPrompt(persona: SonarPersona.balanced, now: DateTime(2026, 12, 7), tools: true);
      expect(p, contains('[Flipside note: …]'));
      expect(p, contains('Never write them yourself'));
    });
  });

  group('request budget', () {
    SonarToolCall call(String name) => SonarToolCall(id: name, name: name, args: const {});

    test('cards or a draft shown cleanly end the answer', () {
      expect(SonarTools.endsAnswer([call(SonarTools.show)], ['{"shown":3}']), isTrue);
      expect(
        SonarTools.endsAnswer(
            [call(SonarTools.show), call(SonarTools.draft)], ['{"shown":2}', '{"draft":1,"songs":4}']),
        isTrue,
      );
    });

    test('a search, an error or made-up ids need another round', () {
      expect(SonarTools.endsAnswer([call(SonarTools.search)], ['{"results":[]}']), isFalse);
      expect(SonarTools.endsAnswer([call(SonarTools.show), call(SonarTools.search)], ['{"shown":1}', '{}']),
          isFalse);
      expect(SonarTools.endsAnswer([call(SonarTools.show)], ['{"error":"Give the items to show."}']), isFalse);
      expect(SonarTools.endsAnswer([call(SonarTools.show)], ['{"shown":1,"not_found":["x"]}']), isFalse);
      expect(SonarTools.endsAnswer(const [], const []), isFalse);
    });

    test('rate limit waits are read from each provider', () {
      expect(SonarWire.retryAfter({'retry-after': '7'}, ''), const Duration(seconds: 7));
      // Gemini puts it in the error details.
      expect(
        SonarWire.retryAfter(const {}, '{"error":{"code":429,"details":[{"@type":"type.googleapis.com/google.rpc.RetryInfo","retryDelay":"17s"}]}}'),
        const Duration(seconds: 17),
      );
      // Groq and OpenAI write it in the message.
      expect(
        SonarWire.retryAfter(const {}, 'Rate limit reached for model on tokens per minute (TPM). Please try again in 7.66s.'),
        const Duration(milliseconds: 7660),
      );
      expect(SonarWire.retryAfter(const {}, 'Please try again in 1m2.5s.'), const Duration(milliseconds: 62500));
      expect(SonarWire.retryAfter(const {}, 'Please try again in 450ms.'), const Duration(milliseconds: 450));
      expect(SonarWire.retryAfter(const {}, 'quota exceeded'), isNull);
    });
  });

  group('wikipedia', () {
    test('offered only when on, and labelled while it runs', () {
      expect(SonarTools.specs(library: false).map((t) => t.name), isNot(contains(SonarTools.wiki)));
      expect(SonarTools.specs(library: false, lookups: true).map((t) => t.name), contains(SonarTools.wiki));
      final label = SonarTools.label(const SonarToolCall(id: '1', name: SonarTools.wiki, args: {'query': 'Views Drake'}));
      expect(label?.$1, 'Looking up “Views Drake” on Wikipedia');
    });

    test('asks for the opening of the best articles as plain text', () {
      final u = SonarTools.wikiUri('Views Drake album');
      expect(u.host, 'en.wikipedia.org');
      expect(u.queryParameters['gsrsearch'], 'Views Drake album');
      expect(u.queryParameters['exintro'], '1');
      expect(u.queryParameters['explaintext'], '1');
    });

    test('reads the articles in search order and cuts long openings', () {
      // The shape of a real response (formatversion=2), shortened.
      final long = '${'Views is the fourth studio album by Canadian rapper Drake. ' * 30}End';
      final json = {
        'batchcomplete': true,
        'query': {
          'pages': [
            {'pageid': 1, 'title': 'Drake (musician)', 'index': 2, 'extract': 'Aubrey Drake Graham is a Canadian rapper.', 'fullurl': 'https://en.wikipedia.org/wiki/Drake_(musician)'},
            {'pageid': 2, 'title': 'Views (album)', 'index': 1, 'extract': long, 'fullurl': 'https://en.wikipedia.org/wiki/Views_(album)'},
            {'pageid': 3, 'title': 'Empty', 'index': 3, 'extract': ''},
          ],
        },
      };
      final r = jsonDecode(SonarTools.wikiResults(json)) as Map;
      final results = r['results'] as List;
      expect(results.map((x) => x['title']), ['Views (album)', 'Drake (musician)']);
      final summary = results.first['summary'] as String;
      expect(summary.length, lessThanOrEqualTo(SonarTools.wikiChars));
      expect(summary.endsWith('Drake.'), isTrue);
      expect(results.last['url'], 'https://en.wikipedia.org/wiki/Drake_(musician)');
    });

    test('says so when nothing is found', () {
      final r = jsonDecode(SonarTools.wikiResults({'batchcomplete': true})) as Map;
      expect(r['results'], isEmpty);
      expect(r['note'], isNotNull);
    });
  });

  group('free lookups', () {
    test('news: the search feed with a period, headlines without the source suffix', () {
      final u = SonarTools.newsUri('Drake', within: 'week');
      expect(u.host, 'news.google.com');
      expect(u.queryParameters['q'], 'Drake when:7d');
      expect(SonarTools.newsUri('Drake').queryParameters['q'], 'Drake when:30d');
      // An item as the real feed sends it, shortened.
      const rss = '<rss><channel><title>"Drake" - Google News</title>'
          '<item><title>Drake faces skeptical appeals court in ‘Not Like Us’ defamation case - Reuters</title>'
          '<link>https://news.google.com/rss/articles/abc?oc=5</link>'
          '<pubDate>Fri, 04 Dec 2026 18:03:09 GMT</pubDate>'
          '<source url="https://www.reuters.com">Reuters</source></item>'
          '<item><title>Tour dates &amp; tickets - Billboard</title>'
          '<pubDate>Thu, 3 Dec 2026 09:00:00 GMT</pubDate><source url="https://www.billboard.com">Billboard</source></item>'
          '</channel></rss>';
      final r = (jsonDecode(SonarTools.newsResults(rss)) as Map)['results'] as List;
      expect(r, hasLength(2));
      expect(r.first['headline'], 'Drake faces skeptical appeals court in ‘Not Like Us’ defamation case');
      expect(r.first['source'], 'Reuters');
      expect(r.first['date'], '2026-12-04');
      expect(r.last['headline'], 'Tour dates & tickets');
      expect(r.last['date'], '2026-12-03');
      expect((jsonDecode(SonarTools.newsResults('<rss></rss>')) as Map)['note'], isNotNull);
    });

    test('releases: the artist with the same name, newest releases first', () {
      final search = {
        'data': [
          {'id': 1, 'name': 'Drake Bell', 'picture_xl': 'https://cdn-images.dzcdn.net/images/artist/a/1000x1000.jpg'},
          {'id': 246791, 'name': 'Drake', 'picture_xl': 'https://cdn-images.dzcdn.net/images/artist/b/1000x1000.jpg'},
        ],
      };
      final a = SonarTools.deezerArtist(search, 'drake')!;
      expect(a.id, 246791);
      expect(a.picture, contains('/artist/b/'));
      // Deezer's placeholder for artists without a photo has an empty hash.
      final none = SonarTools.deezerArtist({
        'data': [
          {'id': 9, 'name': 'X', 'picture_xl': 'https://cdn-images.dzcdn.net/images/artist//1000x1000.jpg'},
        ],
      }, 'X')!;
      expect(none.picture, isNull);
      expect(SonarTools.deezerArtist({'data': []}, 'Drake'), isNull);
      expect(SonarTools.deezerAlbumsUri(246791).path, '/artist/246791/albums');

      final albums = {
        'data': [
          {'id': 1, 'title': 'For All The Dogs', 'record_type': 'album', 'release_date': '2023-10-06'},
          {'id': 983217461, 'title': 'HABIBTI', 'record_type': 'album', 'release_date': '2026-05-15'},
          {'id': 3, 'title': 'Single One', 'record_type': 'single', 'release_date': '2025-01-10'},
        ],
      };
      final r = jsonDecode(SonarTools.releasesResults(albums, 'Drake')) as Map;
      expect((r['releases'] as List).map((x) => x['title']), ['HABIBTI', 'Single One', 'For All The Dogs']);
      expect((r['releases'] as List)[1]['kind'], 'single');
    });

    test('wikipedia articles carry a picture id when a picture is registered', () {
      final json = {
        'query': {
          'pages': [
            {
              'pageid': 1,
              'title': 'Drake (musician)',
              'index': 1,
              'extract': 'Aubrey Drake Graham is a Canadian rapper.',
              'thumbnail': {'source': 'https://upload.wikimedia.org/a/640px-Drake.jpg', 'width': 640, 'height': 800},
            },
          ],
        },
      };
      final pics = <SonarPicture>[];
      final r = jsonDecode(SonarTools.wikiResults(json, picture: (p) {
        pics.add(p);
        return 'pic1';
      })) as Map;
      expect((r['results'] as List).first['picture_id'], 'pic1');
      expect(pics.single.url, 'https://upload.wikimedia.org/a/640px-Drake.jpg');
      expect(pics.single.source, 'Wikipedia');
      expect(SonarTools.wikiUri('x').queryParameters['prop'], contains('pageimages'));
    });
  });

  group('pictures, questions and named music', () {
    SonarToolCall call(String name) => SonarToolCall(id: name, name: name, args: const {});

    test('pictures and questions end the answer like cards', () {
      expect(SonarTools.endsAnswer([call(SonarTools.showImages), call(SonarTools.ask)], ['{"shown":1}', '{"asked":true}']),
          isTrue);
      expect(SonarTools.endsAnswer([call(SonarTools.findImages)], ['{"pictures":[]}']), isFalse);
    });

    test('messages keep their pictures and questions through JSON', () {
      final m = SonarMessage(
        id: 'a',
        role: SonarRole.assistant,
        text: 'Here.\n\n[[pics:0]]\n\n[[ask:0]]',
        at: DateTime(2026, 12, 10),
        pictures: const [
          SonarPictureGroup([SonarPicture('https://x.test/d.jpg', caption: 'Drake', source: 'Deezer', round: true)]),
        ],
        questions: const [
          SonarQuestion(question: 'What mood?', options: ['Chill', 'Hype'], answer: 'Chill'),
        ],
      );
      final back = SonarMessage.fromJson(jsonDecode(jsonEncode(m.toJson())) as Map<String, dynamic>)!;
      final p = back.pictures.single.items.single;
      expect((p.url, p.caption, p.source, p.round), ('https://x.test/d.jpg', 'Drake', 'Deezer', true));
      final q = back.questions.single;
      expect((q.question, q.answer, q.allowOther), ('What mood?', 'Chill', true));
      expect(q.options, ['Chill', 'Hype']);
      // Only https pictures come back.
      expect(SonarPicture.fromJson({'url': 'http://x.test/a.jpg'}), isNull);
    });

    test('markers become notes for the model and text for copying', () {
      final m = SonarMessage(
        id: 'a',
        role: SonarRole.assistant,
        text: 'Look.\n\n[[pics:0]]\n\n[[ask:0]]',
        at: DateTime(2026, 12, 10),
        pictures: const [
          SonarPictureGroup([SonarPicture('https://x.test/d.jpg', caption: 'Drake')]),
        ],
        questions: const [
          SonarQuestion(question: 'What mood?', options: ['Chill', 'Hype']),
        ],
      );
      final h = SonarCardMarker.forHistory(m);
      expect(h, contains('[Flipside note: showed pictures: Drake]'));
      expect(h, contains('asked “What mood?” with the choices Chill / Hype / Other'));
      expect(h, contains('has not answered'));
      final c = SonarCardMarker.forCopy(m);
      expect(c, isNot(contains('[[')));
      expect(c, contains('- Chill'));
    });

    test('music named in the text becomes cards in the order it is named', () {
      final song = FlipTrack(id: 's1', title: 'Passionfruit', artistName: 'Drake');
      final other = FlipTrack(id: 's2', title: 'Nice For What', artistName: 'Drake');
      final album = FlipAlbum(id: 'MPRE1', title: 'Views', artistName: 'Drake');
      final drake = FlipArtist(id: 'UC1', name: 'Drake');
      final sza = FlipArtist(id: 'UC2', name: 'SZA');
      final cards = SonarTools.namedIn(
        'Try **SZA** for something softer, or Drake\'s *Views* and "Passionfruit".',
        [song, other, album, drake, sza],
      );
      expect(cards.map((c) => c.title), ['SZA', 'Views', 'Passionfruit']);
      // A short or unrelated name never matches inside another word.
      expect(SonarTools.namedIn('Overviews of the scene.', [album]), isEmpty);
    });
  });

  group('repeated lines', () {
    test('a paragraph written again in a later round is dropped, finished or not', () {
      const line = 'Let me pull up some hypnotic, genre-blurring grooves…';
      expect(SonarTools.dropRepeats('$line\n\n$line\n\nLet me pull up some hypnotic'), line);
      expect(SonarTools.dropRepeats('$line\n\n[[cards:0]]\n\nWhy they fit.\n\n[[cards:1]]'),
          '$line\n\n[[cards:0]]\n\nWhy they fit.\n\n[[cards:1]]');
      // Short words like "Yes" may come back on purpose.
      expect(SonarTools.dropRepeats('Yes.\n\nMore here.\n\nYes'), 'Yes.\n\nMore here.\n\nYes');
    });
  });

  group('songs the listener knows', () {
    test('known by id, or by title and first artist under another id', () {
      final liked = FlipTrack(id: 'a1', title: 'New Drop', artistName: 'Don Toliver');
      final known = SonarTools.knownKeys(liked).toSet();
      expect(SonarTools.isKnown(liked, known), isTrue);
      expect(SonarTools.isKnown(FlipTrack(id: 'b2', title: 'New Drop (Official Audio)', artistName: 'Don Toliver'), known),
          isTrue);
      expect(SonarTools.isKnown(FlipTrack(id: 'c3', title: 'New Drop', artistName: 'Someone Else'), known), isFalse);
      expect(SonarTools.isKnown(FlipTrack(id: 'd4', title: 'Flower in a Hurricane', artistName: 'Don Toliver'), known),
          isFalse);
    });

    test('a group that showed nothing does not end the answer', () {
      const c = SonarToolCall(id: '1', name: SonarTools.show, args: {});
      expect(SonarTools.endsAnswer([c], ['{"shown":0,"left_out_known":["New Drop — Don Toliver"]}']), isFalse);
      expect(SonarTools.endsAnswer([c], ['{"shown":2,"left_out_known":["New Drop — Don Toliver"]}']), isTrue);
    });

    test('the prompt keeps taste for open requests only', () {
      final p = SonarWire.systemPrompt(
        persona: SonarPersona.balanced,
        now: DateTime(2026, 12, 10),
        tools: true,
        taste: 'Most liked artists: Don Toliver (9)',
      );
      expect(p, contains('base every pick on that reference alone'));
      expect(p, contains('Use it only for open requests'));
      expect(p, contains('"known"'));
    });
  });

  group('web search', () {
    test('offered only with lookups on and a key, and labelled while it runs', () {
      List<String> names({bool lookups = true, bool web = true}) =>
          [for (final t in SonarTools.specs(library: false, lookups: lookups, webSearch: web)) t.name];
      expect(names(), contains(SonarTools.web));
      expect(names(web: false), isNot(contains(SonarTools.web)));
      expect(names(lookups: false), isNot(contains(SonarTools.web)));
      final label = SonarTools.label(const SonarToolCall(id: '1', name: SonarTools.web, args: {'query': 'x'}));
      expect(label?.$1, 'Searching the web for “x”');
    });

    test('the request asks for a few web results, with a period when given', () {
      final b = SonarTools.webBody('flower in a hurricane riff sounds like', within: 'month');
      expect(b['query'], 'flower in a hurricane riff sounds like');
      expect(b['limit'], SonarTools.webResults);
      expect(b['sources'], [
        {'type': 'web'},
      ]);
      expect(b['tbs'], 'qdr:m');
      expect(SonarTools.webBody('x').containsKey('tbs'), isFalse);
      expect(SonarTools.webUri.toString(), 'https://api.firecrawl.dev/v2/search');
    });

    test('reads the web results of a response', () {
      // The response shape from Firecrawl's documentation.
      final json = {
        'success': true,
        'data': {
          'web': [
            {
              'url': 'https://www.firecrawl.dev/',
              'title': 'Firecrawl - The context API for AI agents',
              'description': 'The web crawling, scraping, and search API for AI.',
              'position': 1,
            },
            {'title': 'No link', 'description': 'x', 'position': 2},
          ],
        },
      };
      final r = (jsonDecode(SonarTools.webSearchResults(json)) as Map)['results'] as List;
      expect(r, hasLength(1));
      expect(r.first['site'], 'firecrawl.dev');
      expect(r.first['snippet'], 'The web crawling, scraping, and search API for AI.');
      expect((jsonDecode(SonarTools.webSearchResults({'success': true, 'data': {}})) as Map)['note'], isNotNull);
    });

    test('errors are short reasons, never the service message', () {
      expect(SonarTools.webError(401), contains('not accepted'));
      expect(SonarTools.webError(402), contains('used up'));
      expect(SonarTools.webError(500), contains('500'));
    });

    test('the prompt says when to search the web and to admit what it could not confirm', () {
      final p = SonarWire.systemPrompt(
          persona: SonarPersona.balanced, now: DateTime(2026, 12, 10), tools: true, lookups: true, webSearch: true);
      expect(p, contains('search_web'));
      expect(p, contains('could not confirm it'));
      final off = SonarWire.systemPrompt(persona: SonarPersona.balanced, now: DateTime(2026, 12, 10), tools: true);
      expect(off, isNot(contains('search_web')));
      expect(off, contains('could not confirm it'));
    });
  });
}
