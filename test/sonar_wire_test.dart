import 'dart:convert';

import 'package:flipside/core/sonar/sonar_models.dart';
import 'package:flipside/core/sonar/sonar_settings.dart';
import 'package:flipside/core/sonar/sonar_sse.dart';
import 'package:flipside/core/sonar/sonar_wire.dart';
import 'package:flutter_test/flutter_test.dart';

List<SseEvent> _events(String raw) {
  final p = SseParser();
  final out = <SseEvent>[];
  for (final line in const LineSplitter().convert(raw)) {
    final e = p.addLine(line);
    if (e != null) out.add(e);
  }
  final last = p.close();
  if (last != null) out.add(last);
  return out;
}

/// Runs a raw event stream through the parser: (text, thinking, others).
(String, String, List<SonarDelta>) _run(SonarProvider p, String raw) {
  final parser = SonarStreamParser(p);
  final answer = StringBuffer();
  final thinking = StringBuffer();
  final other = <SonarDelta>[];
  void take(SonarDelta d) {
    switch (d) {
      case SonarText(:final text):
        answer.write(text);
      case SonarThinking(:final text):
        thinking.write(text);
      default:
        other.add(d);
    }
  }

  for (final e in _events(raw)) {
    parser.add(e).forEach(take);
  }
  parser.close().forEach(take);
  return (answer.toString(), thinking.toString(), other);
}

const _turns = [
  SonarTurn(SonarRole.user, 'Songs like Teardrop'),
  SonarTurn(SonarRole.assistant, 'Try Glory Box — Portishead.'),
  SonarTurn(SonarRole.user, 'More please'),
];

void main() {
  group('SseParser', () {
    test('joins data lines, skips comments, reads the event name', () {
      final e = _events(': keep-alive\n'
          'event: content_block_delta\n'
          'data: {"a":1}\n'
          'data: {"b":2}\n'
          '\n'
          'data:no-space\n'
          '\n');
      expect(e, hasLength(2));
      expect(e[0].event, 'content_block_delta');
      expect(e[0].data, '{"a":1}\n{"b":2}');
      expect(e[1].event, isNull);
      expect(e[1].data, 'no-space');
    });

    test('a last event without a closing blank line still arrives', () {
      expect(_events('data: tail').single.data, 'tail');
    });
  });

  group('ThinkTagSplitter', () {
    test('splits reasoning out, even with tags cut between chunks', () {
      final s = ThinkTagSplitter();
      final parts = ['<thi', 'nk>Hmm, moody', ' trip-hop</th', 'ink>\n\nHere', ' you go'];
      final text = StringBuffer();
      final thinking = StringBuffer();
      for (final c in parts) {
        final r = s.add(c);
        text.write(r.text);
        thinking.write(r.thinking);
      }
      final r = s.close();
      text.write(r.text);
      thinking.write(r.thinking);
      expect(thinking.toString(), 'Hmm, moody trip-hop');
      expect(text.toString(), 'Here you go');
    });

    test('plain text passes through, a lone "<" included', () {
      final s = ThinkTagSplitter();
      expect(s.add('a < b and <').text, 'a < b and ');
      expect(s.close().text, '<');
    });
  });

  group('normalize', () {
    test('drops empty turns and leading answers, joins same-role turns', () {
      final n = SonarWire.normalize(const [
        SonarTurn(SonarRole.assistant, 'Hello!'),
        SonarTurn(SonarRole.user, 'One'),
        SonarTurn(SonarRole.user, '  '),
        SonarTurn(SonarRole.user, 'Two'),
        SonarTurn(SonarRole.assistant, 'Ok'),
      ]);
      expect([for (final t in n) (t.role, t.text)], [
        (SonarRole.user, 'One\n\nTwo'),
        (SonarRole.assistant, 'Ok'),
      ]);
    });
  });

  group('chat requests', () {
    SonarRequest build(SonarProvider p, String model,
            {ThinkingLevel level = ThinkingLevel.medium, bool? canThink, bool extras = true}) =>
        SonarWire.chat(
          provider: p,
          key: 'k',
          model: model,
          system: 'sys',
          turns: _turns,
          thinking: level,
          canThink: canThink ?? SonarCaps.thinking(p, model),
          extras: extras,
        );

    test('OpenAI compatible: system first, bearer key, streaming', () {
      final r = build(SonarProvider.groq, 'llama-3.3-70b-versatile');
      expect(r.uri.toString(), 'https://api.groq.com/openai/v1/chat/completions');
      expect(r.headers['Authorization'], 'Bearer k');
      final msgs = r.body!['messages'] as List;
      expect((msgs.first as Map)['role'], 'system');
      expect(msgs, hasLength(4));
      expect(r.body!['stream'], true);
      expect(r.body!.containsKey('reasoning_format'), isFalse);
    });

    test('reasoning settings per provider, only for thinking models', () {
      expect(build(SonarProvider.openai, 'o4-mini').body!['reasoning_effort'], 'medium');
      expect(build(SonarProvider.openai, 'gpt-4o').body!.containsKey('reasoning_effort'), isFalse);
      expect(build(SonarProvider.openrouter, 'deepseek/deepseek-r1').body!['reasoning'],
          {'effort': 'medium'});
      expect(build(SonarProvider.groq, 'qwen/qwen3-32b').body!['reasoning_format'], 'parsed');
      expect(
          build(SonarProvider.groq, 'qwen/qwen3-32b', level: ThinkingLevel.off)
              .body!['reasoning_effort'],
          'none');
      expect(build(SonarProvider.groq, 'openai/gpt-oss-120b', level: ThinkingLevel.high)
          .body!['reasoning_effort'], 'high');
    });

    test('thinking off asks OpenAI reasoning models for the least effort', () {
      expect(build(SonarProvider.openai, 'o4-mini', level: ThinkingLevel.off).body!['reasoning_effort'],
          'low');
      expect(build(SonarProvider.openai, 'gpt-4o', level: ThinkingLevel.off)
          .body!
          .containsKey('reasoning_effort'), isFalse);
    });

    test('Claude, current models: adaptive thinking, effort, fallback', () {
      final r = build(SonarProvider.anthropic, 'claude-opus-5-5', level: ThinkingLevel.high);
      expect(r.uri.toString(), 'https://api.anthropic.com/v1/messages');
      expect(r.headers['x-api-key'], 'k');
      expect(r.headers['anthropic-version'], '2023-06-01');
      expect(r.headers['anthropic-beta'], 'server-side-fallback-2026-07-01');
      expect(r.body!['system'], 'sys');
      expect(r.body!['thinking'], {'type': 'adaptive', 'display': 'summarized'});
      expect(r.body!['output_config'], {'effort': 'high'});
      expect(r.body!['fallbacks'], 'default');
      expect(r.body!.containsKey('temperature'), isFalse);
      expect((r.body!['messages'] as List).first, {'role': 'user', 'content': 'Songs like Teardrop'});
    });

    test('Claude: "Off" means the lowest effort, without a thinking setting', () {
      final r = build(SonarProvider.anthropic, 'claude-sonnet-5-5', level: ThinkingLevel.off);
      expect(r.body!.containsKey('thinking'), isFalse);
      expect(r.body!['output_config'], {'effort': 'low'});
    });

    test('Claude, older models: a thinking budget under max_tokens', () {
      final r = build(SonarProvider.anthropic, 'claude-haiku-4-5');
      expect(r.body!['thinking'], {'type': 'enabled', 'budget_tokens': 8192});
      expect(r.body!['max_tokens'] as int, greaterThan(8192));
      expect(r.headers.containsKey('anthropic-beta'), isFalse);
      expect(r.body!.containsKey('output_config'), isFalse);
    });

    test('without extras the request is plain', () {
      final r = build(SonarProvider.anthropic, 'claude-opus-5-5', extras: false);
      expect(r.body!.keys.toSet(), {'model', 'max_tokens', 'stream', 'system', 'messages'});
      expect(r.headers.containsKey('anthropic-beta'), isFalse);
    });

    test('Gemini: model in the path, roles user and model, thought summaries', () {
      final r = build(SonarProvider.gemini, 'gemini-2.5-flash');
      expect(r.uri.toString(),
          'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:streamGenerateContent?alt=sse');
      expect(r.headers['x-goog-api-key'], 'k');
      final contents = r.body!['contents'] as List;
      expect([for (final c in contents) (c as Map)['role']], ['user', 'model', 'user']);
      expect(r.body!['generationConfig'], {
        'thinkingConfig': {'includeThoughts': true, 'thinkingBudget': 8192},
      });
      expect(
          build(SonarProvider.gemini, 'gemini-2.5-flash', level: ThinkingLevel.off)
              .body!['generationConfig'],
          {
            'thinkingConfig': {'thinkingBudget': 0},
          });
      expect(
          build(SonarProvider.gemini, 'gemini-2.5-pro', level: ThinkingLevel.off)
              .body!
              .containsKey('generationConfig'),
          isFalse);
      expect(build(SonarProvider.gemini, 'gemini-2.0-flash').body!.containsKey('generationConfig'),
          isFalse);
    });
  });

  group('stream parsing', () {
    test('OpenAI compatible: content, reasoning and [DONE]', () {
      final (text, thinking, other) = _run(
        SonarProvider.openrouter,
        'data: {"choices":[{"delta":{"role":"assistant","content":""}}]}\n\n'
        ': OPENROUTER PROCESSING\n\n'
        'data: {"choices":[{"delta":{"reasoning":"Thinking of "}}]}\n\n'
        'data: {"choices":[{"delta":{"reasoning":"trip-hop"}}]}\n\n'
        'data: {"choices":[{"delta":{"content":"Try **Angel**"}}]}\n\n'
        'data: {"choices":[{"delta":{"content":" — Massive Attack"},"finish_reason":"stop"}]}\n\n'
        'data: [DONE]\n\n',
      );
      expect(thinking, 'Thinking of trip-hop');
      expect(text, 'Try **Angel** — Massive Attack');
      expect(other, isEmpty);
    });

    test('OpenAI compatible: an error object mid-stream', () {
      final (_, _, other) = _run(
        SonarProvider.openrouter,
        'data: {"error":{"code":502,"message":"Provider returned error"}}\n\n',
      );
      expect((other.single as SonarStreamError).message, 'Provider returned error');
    });

    test('Claude: thinking block, text deltas, refusal note', () {
      final (text, thinking, other) = _run(
        SonarProvider.anthropic,
        'event: message_start\ndata: {"type":"message_start","message":{"id":"m"}}\n\n'
        'event: content_block_start\n'
        'data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}\n\n'
        'event: content_block_delta\n'
        'data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"Calm songs."}}\n\n'
        'event: content_block_delta\n'
        'data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"x"}}\n\n'
        'event: content_block_start\n'
        'data: {"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}\n\n'
        'event: content_block_delta\n'
        'data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"Hello"}}\n\n'
        'event: message_delta\n'
        'data: {"type":"message_delta","delta":{"stop_reason":"refusal"}}\n\n'
        'event: message_stop\ndata: {"type":"message_stop"}\n\n',
      );
      expect(thinking, 'Calm songs.');
      expect(text, 'Hello');
      expect(other.first, isA<SonarThinkingStarted>());
      expect((other.last as SonarNotice).text, contains('declined'));
    });

    test('Claude: error event', () {
      final (_, _, other) = _run(
        SonarProvider.anthropic,
        'event: error\n'
        'data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}\n\n',
      );
      expect((other.single as SonarStreamError).message, 'Overloaded');
    });

    test('Gemini: thought parts and text parts', () {
      final (text, thinking, other) = _run(
        SonarProvider.gemini,
        'data: {"candidates":[{"content":{"parts":[{"text":"**Mood** first","thought":true}],"role":"model"}}]}\r\n\r\n'
        'data: {"candidates":[{"content":{"parts":[{"text":"Here are"}],"role":"model"}}]}\r\n\r\n'
        'data: {"candidates":[{"content":{"parts":[{"text":" three."}],"role":"model"},"finishReason":"MAX_TOKENS"}]}\r\n\r\n',
      );
      expect(thinking, '**Mood** first');
      expect(text, 'Here are three.');
      expect((other.single as SonarNotice).text, contains('cut short'));
    });
  });

  group('model lists', () {
    test('OpenRouter: modalities, reasoning support and free models', () {
      final models = SonarWire.parseModels(SonarProvider.openrouter, {
        'data': [
          {
            'id': 'google/gemini-2.5-flash',
            'name': 'Google: Gemini 2.5 Flash',
            'architecture': {
              'input_modalities': ['text', 'image'],
              'output_modalities': ['text'],
            },
            'supported_parameters': ['reasoning', 'tools'],
            'pricing': {'prompt': '0.0000003', 'completion': '0.0000025'},
          },
          {
            'id': 'meta-llama/llama-3.3-70b-instruct:free',
            'name': 'Meta: Llama 3.3 70B (free)',
            'architecture': {
              'input_modalities': ['text'],
              'output_modalities': ['text'],
            },
            'supported_parameters': ['tools'],
            'pricing': {'prompt': '0', 'completion': '0'},
          },
          {
            'id': 'black-forest-labs/flux',
            'architecture': {
              'input_modalities': ['text'],
              'output_modalities': ['image'],
            },
          },
        ],
      });
      expect(models.map((m) => m.id), ['google/gemini-2.5-flash', 'meta-llama/llama-3.3-70b-instruct:free']);
      expect(models[0].vision && models[0].thinking && !models[0].free, isTrue);
      expect(!models[1].vision && !models[1].thinking && models[1].free, isTrue);
    });

    test('Gemini: only generateContent chat models, without the "models/" prefix', () {
      final models = SonarWire.parseModels(SonarProvider.gemini, {
        'models': [
          {
            'name': 'models/gemini-2.5-flash',
            'displayName': 'Gemini 2.5 Flash',
            'supportedGenerationMethods': ['generateContent', 'countTokens'],
            'thinking': true,
          },
          {
            'name': 'models/text-embedding-004',
            'supportedGenerationMethods': ['embedContent'],
          },
          {
            'name': 'models/gemini-embedding-001',
            'supportedGenerationMethods': ['embedContent'],
          },
        ],
      });
      expect(models.single.id, 'gemini-2.5-flash');
      expect(models.single.name, 'Gemini 2.5 Flash');
      expect(models.single.thinking, isTrue);
    });

    test('Claude: capabilities from the Models API', () {
      final models = SonarWire.parseModels(SonarProvider.anthropic, {
        'data': [
          {
            'id': 'claude-opus-5-5',
            'display_name': 'Claude Opus 5.5',
            'capabilities': {
              'image_input': {'supported': true},
              'thinking': {
                'supported': true,
                'types': {
                  'enabled': {'supported': false},
                  'adaptive': {'supported': true},
                },
              },
            },
          },
        ],
      });
      expect(models.single.name, 'Claude Opus 5.5');
      expect(models.single.vision && models.single.thinking, isTrue);
    });

    test('OpenAI and Groq: chat models only', () {
      final openai = SonarWire.parseModels(SonarProvider.openai, {
        'data': [
          {'id': 'gpt-4o'},
          {'id': 'text-embedding-3-small'},
          {'id': 'whisper-1'},
          {'id': 'o4-mini'},
          {'id': 'gpt-4o-realtime-preview'},
        ],
      });
      expect(openai.map((m) => m.id), ['o4-mini', 'gpt-4o']);
      expect(openai.first.thinking, isTrue);
      final groq = SonarWire.parseModels(SonarProvider.groq, {
        'data': [
          {'id': 'llama-3.3-70b-versatile', 'active': true},
          {'id': 'whisper-large-v3', 'active': true},
          {'id': 'meta-llama/llama-guard-4-12b', 'active': true},
          {'id': 'old-model', 'active': false},
        ],
      });
      expect(groq.map((m) => m.id), ['llama-3.3-70b-versatile']);
    });
  });

  test('capabilities guessed from ids', () {
    expect(SonarCaps.claudeAdaptive('claude-opus-4-8'), isTrue);
    expect(SonarCaps.claudeAdaptive('claude-haiku-4-5'), isFalse);
    expect(SonarCaps.claudeBudget('claude-sonnet-4-20250514'), isTrue);
    expect(SonarCaps.claudeBudget('claude-3-5-haiku-latest'), isFalse);
    expect(SonarCaps.claudeFallback('claude-opus-5-5'), isTrue);
    expect(SonarCaps.claudeFallback('claude-opus-4-8'), isFalse);
    expect(SonarCaps.geminiVersion('gemini-2.5-flash-lite'), 2.5);
    expect(SonarCaps.vision(SonarProvider.openai, 'o1-mini'), isFalse);
    expect(SonarCaps.vision(SonarProvider.groq, 'meta-llama/llama-4-scout-17b-16e-instruct'), isTrue);
  });

  test('HTTP errors read the provider message, never echo key problems', () {
    expect(
      SonarWire.httpError(SonarProvider.openai, 429,
          '{"error":{"message":"Rate limit reached for gpt-4o"}}'),
      'OpenAI is rate limiting you. Wait a moment or pick another model: Rate limit reached for gpt-4o',
    );
    expect(
      SonarWire.httpError(SonarProvider.gemini, 400, '[{"error":{"code":400,"message":"API key not valid."}}]'),
      'The Gemini request was rejected: API key not valid.',
    );
    expect(SonarWire.httpError(SonarProvider.anthropic, 401, '{"error":{"message":"invalid x-api-key"}}'),
        'Claude refused the API key. Check it in Settings → Assistant.');
  });

  group('modes', () {
    const base = SonarSettings(
      provider: SonarProvider.gemini,
      models: {SonarProvider.gemini: 'gemini-3-pro', SonarProvider.anthropic: 'claude-opus-5-5'},
      thinking: ThinkingLevel.high,
    );

    test('Thinking mode uses the chosen model at the Thinking level', () {
      expect(base.mode, SonarMode.thinking);
      expect(base.activeModel, 'gemini-3-pro');
      expect(base.activeThinking, ThinkingLevel.high);
    });

    test('Fast mode turns thinking off and keeps the chosen model by default', () {
      final s = base.copyWith(mode: SonarMode.fast);
      expect(s.activeModel, 'gemini-3-pro');
      expect(s.fastModelOf(SonarProvider.gemini), isNull);
      expect(s.activeThinking, ThinkingLevel.off);
    });

    test('Fast mode uses its own model per provider', () {
      final s = base.copyWith(
        mode: SonarMode.fast,
        fastModels: {SonarProvider.gemini: 'gemini-3-flash-lite'},
      );
      expect(s.activeModel, 'gemini-3-flash-lite');
      expect(s.modelFor(SonarMode.thinking), 'gemini-3-pro');
      // Another provider without a Fast model falls back to its chosen one.
      final claude = s.copyWith(provider: SonarProvider.anthropic);
      expect(claude.activeModel, 'claude-opus-5-5');
    });

    test('parse falls back to Thinking', () {
      expect(SonarMode.parse('fast'), SonarMode.fast);
      expect(SonarMode.parse('thinking'), SonarMode.thinking);
      expect(SonarMode.parse(null), SonarMode.thinking);
      expect(SonarMode.parse('turbo'), SonarMode.thinking);
    });
  });
}
