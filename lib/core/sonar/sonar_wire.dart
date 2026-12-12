import 'dart:convert';

import 'sonar_models.dart';
import 'sonar_sse.dart';

class SonarImage {
  final String mime;
  final String data;
  const SonarImage(this.mime, this.data);
}

class SonarTurn {
  final SonarRole role;
  final String text;
  final List<SonarImage> images;
  const SonarTurn(this.role, this.text, {this.images = const []});
}

class SonarToolSpec {
  final String name;
  final String description;
  final Map<String, Object?> schema;
  const SonarToolSpec(this.name, this.description, this.schema);
}

class SonarRequest {
  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final Map<String, Object?>? body;

  const SonarRequest(this.method, this.uri, this.headers, [this.body]);
}

class SonarCaps {
  SonarCaps._();

  // Claude models that take adaptive thinking and an effort level.
  static final _claudeAdaptive =
      RegExp(r'claude-(fable|mythos)|claude-(opus|sonnet|haiku)-(5|4-[6-9])');

  // Older Claude models that take a fixed thinking budget.
  static final _claudeBudget =
      RegExp(r'claude-3-7-sonnet|claude-(opus|sonnet)-4(-[0-5])?($|-\d{8})|claude-haiku-4-5');

  // Claude models that support the server-side refusal fallback.
  static final _claudeFallback =
      RegExp(r'^claude-(fable-5-[12]|opus-5|opus-5-5|sonnet-5-5)$');

  static bool claudeAdaptive(String id) => _claudeAdaptive.hasMatch(id);
  static bool claudeBudget(String id) => !claudeAdaptive(id) && _claudeBudget.hasMatch(id);
  static bool claudeFallback(String id) => _claudeFallback.hasMatch(id);

  static double? geminiVersion(String id) {
    final m = RegExp(r'gemini-(\d+(?:\.\d+)?)').firstMatch(id);
    return m == null ? null : double.tryParse(m.group(1)!);
  }

  static bool _openAiReasoning(String id) {
    final s = id.split('/').last;
    return RegExp(r'^(o\d|gpt-5)').hasMatch(s) && !s.contains('chat');
  }

  static bool _groqReasoning(String id) =>
      RegExp(r'qwen3|qwq|deepseek-r1|gpt-oss|reason', caseSensitive: false).hasMatch(id);

  static bool thinking(SonarProvider p, String id) => switch (p) {
        SonarProvider.anthropic => claudeAdaptive(id) || claudeBudget(id),
        SonarProvider.gemini => (geminiVersion(id) ?? 0) >= 2.5,
        SonarProvider.openai => _openAiReasoning(id),
        SonarProvider.groq => _groqReasoning(id),
        SonarProvider.openrouter => _openAiReasoning(id) ||
            _groqReasoning(id) ||
            RegExp(r'claude-(3\.7|opus-4|sonnet-4|fable|opus-5|sonnet-5)|gemini-(2\.5|3)|thinking|:thinking')
                .hasMatch(id),
      };

  static bool vision(SonarProvider p, String id) {
    final s = id.toLowerCase();
    return switch (p) {
      SonarProvider.anthropic => true,
      SonarProvider.gemini => !s.contains('gemma'),
      SonarProvider.openai =>
        RegExp(r'^(gpt-4o|gpt-4\.1|gpt-5|o1(?!-mini)|o3|o4)').hasMatch(s),
      SonarProvider.groq => RegExp(r'vision|llama-4|maverick|scout').hasMatch(s),
      SonarProvider.openrouter =>
        RegExp(r'vision|claude|gemini|gpt-4o|gpt-4\.1|gpt-5|llama-4|pixtral|-vl').hasMatch(s),
    };
  }
}

/// Request formats and stream parsing for each provider (pure: no I/O).
///
/// - OpenAI, OpenRouter and Groq: `/chat/completions` with `stream: true`.
///   Reasoning arrives as `delta.reasoning` (OpenRouter, Groq) or
///   `delta.reasoning_content`; some models put it inline in
///   `<think>` tags instead.
/// - Claude: the Messages API. Current models take adaptive thinking with
///   an effort level and a summarized display; older ones a thinking budget.
/// - Gemini: `streamGenerateContent?alt=sse`, with thought summaries as
///   parts marked `thought: true`.
class SonarWire {
  SonarWire._();

  /// The most messages of a chat sent with a request.
  static const historyLimit = 16;

  /// How long a rate-limited (429) request asks to wait: the Retry-After
  /// header, Gemini's `retryDelay`, or the "try again in 7.5s" that Groq
  /// and OpenAI write in the message. Null when none is given.
  static Duration? retryAfter(Map<String, String> headers, String body) {
    final h = headers['retry-after'] ?? headers['Retry-After'];
    final secs = h == null ? null : double.tryParse(h.trim());
    if (secs != null && secs >= 0) return Duration(milliseconds: (secs * 1000).round());
    final g = RegExp(r'"retryDelay"\s*:\s*"(\d+(?:\.\d+)?)s"').firstMatch(body);
    if (g != null) return Duration(milliseconds: (double.parse(g.group(1)!) * 1000).round());
    final t = RegExp(r'try again in (?:(\d+)m)?(\d+(?:\.\d+)?)(ms|s)', caseSensitive: false)
        .firstMatch(body);
    if (t != null) {
      final n = double.parse(t.group(2)!);
      final ms = t.group(3) == 'ms' ? n : n * 1000;
      return Duration(milliseconds: (int.parse(t.group(1) ?? '0') * 60000 + ms).round());
    }
    return null;
  }

  static String systemPrompt({
    required SonarPersona persona,
    required DateTime now,
    bool tools = false,
    String? taste,
    bool lookups = false,
    bool webSearch = false,
  }) {
    final date = '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    final how = tools
        ? '\nHOW YOU WORK\n'
            '- Hold a real conversation: remember what was said earlier in '
            'this chat, build on it, and refer back to it. Talk like a friend '
            'who knows a lot about music: warm, direct, never stiff. Keep your '
            'words short and let cards and pictures carry the answer.\n'
            '- Before your first tool calls, write one short line telling the '
            'listener what you are doing ("Let me pull up Drake\'s latest and '
            'a few deep cuts…"), then make the calls in the same message. '
            'Write that line once per answer: everything you wrote earlier in '
            'this answer is already on screen, so never repeat it.\n'
            '- Work in at most two rounds. First round: every lookup at once, '
            'as several calls together (search_music, get_details'
            '${lookups ? ', search_wikipedia, search_news, latest_releases, find_images' : ''}'
            '${lookups && webSearch ? ', search_web' : ''}'
            '). Second round: everything you show at once '
            '(show_images, show_results, draft_playlist or ask_choice), with '
            'your words written before those calls. Each round is a request on '
            'the listener\'s limited plan; never search for the same thing '
            'twice. After two rounds of lookups, more lookups are refused: '
            'show what you have.\n'
            '\nASKING\n'
            '- Ask often to tailor your picks: when a request leaves room '
            '(mood, energy, era, language, familiar or new, what it is for), '
            'ask one quick question with ask_choice: 2 to 5 short choices; the '
            'listener can also type their own. Ask one question at a time and '
            'never twice in a row without giving them something.\n'
            '- When the request is specific (a named song, artist, album or '
            'fact), answer right away.\n'
            '- After an answer, you may offer next steps with ask_choice (for '
            'example "More like this", "Make it a playlist", "Something '
            'different").\n'
            '\nSHOWING MUSIC\n'
            '- Every song, album, artist or playlist you recommend must appear '
            'as cards through show_results. Never list music as plain text. '
            'Look it up first: only ids returned by a tool are real, so search '
            'for anything you want to show.\n'
            '- Group cards sensibly (songs together, albums together, artists '
            'together), give each group a short title, and say in a sentence '
            'or two why they fit. Do not repeat the list as text.\n'
            '- Lines like "[Flipside note: …]" in your earlier answers were '
            'added by Flipside to record what the listener saw. Never write '
            'them yourself: cards only appear through show_results.\n'
            '\nPICTURES\n'
            '- Make answers visual. When you talk about an artist, show their '
            'photo with show_images (artist:<id> from search_music with type '
            'artists${lookups ? ', or a picture id from search_wikipedia or find_images' : ''}). '
            'Show covers '
            'when you talk about albums. One to three pictures, where they add '
            'something; not on every message.\n'
            '\nFACTS\n'
            '- Never invent titles, ids, dates or facts. When no lookup '
            'confirms something (what a song samples, what it sounds like, '
            'who said what), say plainly that you could not confirm it, '
            'and say what you did find. Never present a guess as a fact, and '
            'never show a guess as a card.\n'
            '- When the listener says you are wrong, do not offer another '
            'guess: look again with different, more precise words'
            '${lookups && webSearch ? ' (search_web)' : ''}, or say you could '
            'not find it.\n'
            '${lookups && webSearch ? '- For questions the web answers better than Wikipedia (what people '
                'say a song sounds like, samples and interpolations, '
                'backstories, interviews, forum talk), use search_web with '
                'precise words: the song, the artist and what you want to '
                'know, plus site:reddit.com for listener talk. Name the sites '
                'you found it on. Web searches are limited each month: one or '
                'two per answer.\n' : ''}'
            '${lookups ? '- For facts you are not sure of (an artist\'s story, '
                'release dates, who made a song, what a genre is), use '
                'search_wikipedia in your first round. Skip it when you know.\n' : ''}'
            '${lookups ? '- For anything recent (tours, announcements, news), use '
                'search_news and name the source briefly. For "what is new from '
                'an artist", use latest_releases, then search_music for the '
                'releases to show.\n' : ''}'
            '- If a search finds nothing good, try different words once, then '
            'say what you could not find.\n'
            '\nLIBRARY AND PLAYLISTS\n'
            '- Recommend music the listener does not know yet. Songs marked '
            '"known" in search results are ones they liked or played lately: '
            'skip them unless they ask for their own music.\n'
            '- Their taste (the summary below, get_library) is only for '
            'open requests: "recommend me something", "what should I play", '
            '"based on my taste". When they name a song, artist, album or '
            'vibe to match, base every pick on that reference alone (its '
            'sound, mood, tempo, era, genre), never on their taste or '
            'library.\n'
            '- When the listener wants a playlist, find the songs, then call '
            'draft_playlist with their ids. To add songs to one of their own '
            'playlists, read it with get_library first and pass its id. The '
            'listener sees the draft and decides whether to save it: nothing '
            'changes before that, so never say a playlist was made or '
            'changed. You cannot change the library in any other way.\n'
        : '- Name songs as "Title — Artist" and albums as "Album — Artist", so '
            'they are easy to search for.\n'
            '- Use short markdown lists for recommendations, with a few words '
            'on why each one fits.\n'
            '- You cannot play music or change the library: when asked, say '
            'what to search for instead.\n';
    final about = taste == null || taste.trim().isEmpty
        ? ''
        : '\nAbout the listener, from their library. Use it only for open '
            'requests with no reference song or artist, and never recite it '
            'back:\n${taste.trim()}\n';
    return 'You are Sonar, the music assistant inside Flipside, a music player '
        'for YouTube Music and Spotify. You help the listener discover songs, '
        'artists, albums and playlists, and you shape picks around moods, '
        'activities and favorite songs.\n\n'
        '- Only recommend music you are confident exists. Never invent titles.\n'
        '- The listener may send images: album covers, screenshots of '
        'playlists or charts, posters. Say briefly what you see and work '
        'with the music in them.\n'
        '$how'
        '- ${persona.instruction}\n'
        '$about\n'
        "Today's date is $date.";
  }

  /// Drops empty turns and leading answers, and joins turns of the same
  /// role, so every provider accepts the history. A turn with only images
  /// is kept.
  static List<SonarTurn> normalize(List<SonarTurn> turns) {
    final out = <SonarTurn>[];
    for (final t in turns) {
      final text = t.text.trim();
      final images = t.role == SonarRole.user ? t.images : const <SonarImage>[];
      if (text.isEmpty && images.isEmpty) continue;
      if (out.isEmpty && t.role != SonarRole.user) continue;
      if (out.isNotEmpty && out.last.role == t.role) {
        final prev = out.last;
        out[out.length - 1] = SonarTurn(
          t.role,
          [prev.text, text].where((s) => s.isNotEmpty).join('\n\n'),
          images: [...prev.images, ...images],
        );
      } else {
        out.add(SonarTurn(t.role, text, images: images));
      }
    }
    return out;
  }

  static Object _openAiContent(SonarTurn t) => t.images.isEmpty
      ? t.text
      : [
          for (final i in t.images)
            {
              'type': 'image_url',
              'image_url': {'url': 'data:${i.mime};base64,${i.data}'},
            },
          if (t.text.isNotEmpty) {'type': 'text', 'text': t.text},
        ];

  static Object _claudeContent(SonarTurn t) => t.images.isEmpty
      ? t.text
      : [
          for (final i in t.images)
            {
              'type': 'image',
              'source': {'type': 'base64', 'media_type': i.mime, 'data': i.data},
            },
          if (t.text.isNotEmpty) {'type': 'text', 'text': t.text},
        ];

  static List<Map<String, Object?>> _geminiParts(SonarTurn t) => [
        for (final i in t.images)
          {
            'inlineData': {'mimeType': i.mime, 'data': i.data},
          },
        if (t.text.isNotEmpty || t.images.isEmpty) {'text': t.text},
      ];

  /// The streaming chat request. [extras] adds the optional parameters
  /// (reasoning settings, refusal fallback, a large output limit); a call
  /// that fails with 400 is retried once without them.
  ///
  /// [tools] are offered to the model; [extra] holds this answer's earlier
  /// rounds in the provider's own format (the model's tool calls and their
  /// results, see [SonarStreamParser.assistantMessage] and [toolResults]);
  /// [toolsOff] keeps the tools defined but asks for a plain answer (the
  /// last round).
  static SonarRequest chat({
    required SonarProvider provider,
    required String key,
    required String model,
    required String system,
    required List<SonarTurn> turns,
    required ThinkingLevel thinking,
    required bool canThink,
    bool extras = true,
    List<SonarToolSpec> tools = const [],
    List<Map<String, Object?>> extra = const [],
    bool toolsOff = false,
  }) {
    final history = normalize(turns);
    final think = extras && canThink;
    switch (provider) {
      case SonarProvider.openai:
      case SonarProvider.openrouter:
      case SonarProvider.groq:
        final body = <String, Object?>{
          'model': model,
          'stream': true,
          'messages': [
            {'role': 'system', 'content': system},
            for (final t in history)
              {'role': t.role == SonarRole.user ? 'user' : 'assistant', 'content': _openAiContent(t)},
            ...extra,
          ],
        };
        if (tools.isNotEmpty) {
          body['tools'] = [
            for (final t in tools)
              {
                'type': 'function',
                'function': {'name': t.name, 'description': t.description, 'parameters': t.schema},
              },
          ];
          if (toolsOff) body['tool_choice'] = 'none';
        }
        if (think) body.addAll(_openAiReasoning(provider, model, thinking));
        return SonarRequest(
          'POST',
          Uri.parse('${provider.baseUrl}/chat/completions'),
          {
            'Authorization': 'Bearer $key',
            'Content-Type': 'application/json',
            'Accept': 'text/event-stream',
          },
          body,
        );

      case SonarProvider.anthropic:
        final adaptive = SonarCaps.claudeAdaptive(model);
        final budget = switch (thinking) {
          ThinkingLevel.off => 0,
          ThinkingLevel.low => 2048,
          ThinkingLevel.medium => 8192,
          ThinkingLevel.high => 16000,
        };
        final old = RegExp(r'claude-3-(5|opus|sonnet|haiku)|claude-3-haiku').hasMatch(model);
        final body = <String, Object?>{
          'model': model,
          'max_tokens': !extras
              ? 8192
              : adaptive
                  ? 32000
                  : think && budget > 0
                      ? budget + 8000
                      : old
                          ? 8192
                          : 16000,
          'stream': true,
          'system': system,
          'messages': [
            for (final t in history)
              {'role': t.role == SonarRole.user ? 'user' : 'assistant', 'content': _claudeContent(t)},
            ...extra,
          ],
        };
        if (tools.isNotEmpty) {
          body['tools'] = [
            for (final t in tools) {'name': t.name, 'description': t.description, 'input_schema': t.schema},
          ];
          if (toolsOff) body['tool_choice'] = {'type': 'none'};
        }
        final headers = {
          'x-api-key': key,
          'anthropic-version': '2023-06-01',
          'Content-Type': 'application/json',
          'Accept': 'text/event-stream',
        };
        if (extras && adaptive) {
          // Thinking can't be switched off on every current model: "Off"
          // leaves it to the model at the lowest effort instead.
          if (thinking != ThinkingLevel.off) {
            body['thinking'] = {'type': 'adaptive', 'display': 'summarized'};
          }
          body['output_config'] = {
            'effort': thinking == ThinkingLevel.off ? 'low' : thinking.name,
          };
        } else if (think && budget > 0) {
          body['thinking'] = {'type': 'enabled', 'budget_tokens': budget};
        }
        if (extras && SonarCaps.claudeFallback(model)) {
          // A declined answer is retried on a fallback model by the API.
          headers['anthropic-beta'] = 'server-side-fallback-2026-07-01';
          body['fallbacks'] = 'default';
        }
        return SonarRequest('POST', Uri.parse('${provider.baseUrl}/messages'), headers, body);

      case SonarProvider.gemini:
        final id = model.startsWith('models/') ? model.substring(7) : model;
        final body = <String, Object?>{
          'systemInstruction': {
            'parts': [
              {'text': system},
            ],
          },
          'contents': [
            for (final t in history)
              {
                'role': t.role == SonarRole.user ? 'user' : 'model',
                'parts': _geminiParts(t),
              },
            ...extra,
          ],
        };
        if (tools.isNotEmpty) {
          body['tools'] = [
            {
              'functionDeclarations': [
                for (final t in tools) {'name': t.name, 'description': t.description, 'parameters': t.schema},
              ],
            },
          ];
          if (toolsOff) {
            body['toolConfig'] = {
              'functionCallingConfig': {'mode': 'NONE'},
            };
          }
        }
        if (think) {
          final config = _geminiThinking(id, thinking);
          if (config != null) body['generationConfig'] = {'thinkingConfig': config};
        }
        return SonarRequest(
          'POST',
          Uri.parse('${provider.baseUrl}/models/$id:streamGenerateContent?alt=sse'),
          {
            'x-goog-api-key': key,
            'Content-Type': 'application/json',
            'Accept': 'text/event-stream',
          },
          body,
        );
    }
  }

  static Map<String, Object?> _openAiReasoning(
      SonarProvider p, String model, ThinkingLevel level) {
    final on = level != ThinkingLevel.off;
    switch (p) {
      case SonarProvider.openai:
        // Reasoning models can't stop reasoning: "Off" (and Fast mode)
        // asks for the least.
        return {'reasoning_effort': on ? level.name : 'low'};
      case SonarProvider.openrouter:
        return on
            ? {
                'reasoning': {'effort': level.name},
              }
            : {
                'reasoning': {'exclude': true},
              };
      case SonarProvider.groq:
        final id = model.toLowerCase();
        if (id.contains('gpt-oss')) {
          return {'reasoning_effort': on ? level.name : 'low'};
        }
        if (id.contains('qwen3')) {
          return on ? {'reasoning_format': 'parsed'} : {'reasoning_effort': 'none'};
        }
        return {'reasoning_format': on ? 'parsed' : 'hidden'};
      case SonarProvider.anthropic:
      case SonarProvider.gemini:
        return const {};
    }
  }

  static Map<String, Object?>? _geminiThinking(String id, ThinkingLevel level) {
    final v = SonarCaps.geminiVersion(id) ?? 0;
    final on = level != ThinkingLevel.off;
    if (v >= 3) {
      return {
        'includeThoughts': on,
        'thinkingLevel': level == ThinkingLevel.high || level == ThinkingLevel.medium
            ? 'high'
            : 'low',
      };
    }
    if (v >= 2.5) {
      if (!on) {
        // Pro models can't stop thinking; the others can.
        return id.contains('pro') ? null : {'thinkingBudget': 0};
      }
      return {
        'includeThoughts': true,
        'thinkingBudget': switch (level) {
          ThinkingLevel.low => 1024,
          ThinkingLevel.medium => 8192,
          _ => 24576,
        },
      };
    }
    return null;
  }

  /// Ids Flipside makes up for tool calls that came without one. Gemini
  /// only gets an id back when it sent one.
  static const madeUpIdPrefix = 'sonar_';

  static List<Map<String, Object?>> toolResults(
      SonarProvider p, List<SonarToolCall> calls, List<String> results) {
    assert(calls.length == results.length);
    switch (p) {
      case SonarProvider.anthropic:
        return [
          {
            'role': 'user',
            'content': [
              for (var i = 0; i < calls.length; i++)
                {'type': 'tool_result', 'tool_use_id': calls[i].id, 'content': results[i]},
            ],
          },
        ];
      case SonarProvider.gemini:
        return [
          {
            'role': 'user',
            'parts': [
              for (var i = 0; i < calls.length; i++)
                {
                  'functionResponse': {
                    if (!calls[i].id.startsWith(madeUpIdPrefix)) 'id': calls[i].id,
                    'name': calls[i].name,
                    'response': {'result': _jsonOrText(results[i])},
                  },
                },
            ],
          },
        ];
      case SonarProvider.openai:
      case SonarProvider.openrouter:
      case SonarProvider.groq:
        return [
          for (var i = 0; i < calls.length; i++)
            {'role': 'tool', 'tool_call_id': calls[i].id, 'content': results[i]},
        ];
    }
  }

  static Object? _jsonOrText(String s) {
    try {
      return jsonDecode(s);
    } catch (_) {
      return s;
    }
  }

static SonarRequest models(SonarProvider p, String key) => switch (p) {
        SonarProvider.anthropic => SonarRequest(
            'GET',
            Uri.parse('${p.baseUrl}/models?limit=100'),
            {'x-api-key': key, 'anthropic-version': '2023-06-01'},
          ),
        SonarProvider.gemini => SonarRequest(
            'GET',
            Uri.parse('${p.baseUrl}/models?pageSize=200'),
            {'x-goog-api-key': key},
          ),
        _ => SonarRequest(
            'GET',
            Uri.parse('${p.baseUrl}/models'),
            {'Authorization': 'Bearer $key'},
          ),
      };

  static final _notChat = RegExp(
    r'embed|whisper|tts|transcri|audio|realtime|image|dall-e|moderation|guard|'
    r'search|instruct|davinci|babbage|imagen|veo|aqa|computer-use|codex|sora|prompt-guard',
    caseSensitive: false,
  );

  static List<SonarModel> parseModels(SonarProvider p, Object? json) {
    final out = <SonarModel>[];
    final list = switch (json) {
      {'data': List l} => l,
      {'models': List l} => l,
      _ => const [],
    };
    for (final m in list) {
      if (m is! Map) continue;
      switch (p) {
        case SonarProvider.gemini:
          final name = m['name'];
          if (name is! String) continue;
          final id = name.startsWith('models/') ? name.substring(7) : name;
          final methods = m['supportedGenerationMethods'];
          if (methods is List && !methods.contains('generateContent')) continue;
          if (!id.startsWith('gemini') || _notChat.hasMatch(id)) continue;
          final thinks = m['thinking'];
          out.add(SonarModel(
            id: id,
            name: (m['displayName'] as String?) ?? id,
            vision: SonarCaps.vision(p, id),
            thinking: thinks is bool ? thinks : SonarCaps.thinking(p, id),
          ));
        case SonarProvider.anthropic:
          final id = m['id'];
          if (id is! String) continue;
          final caps = m['capabilities'];
          bool? cap(List<String> path) {
            Object? v = caps;
            for (final k in path) {
              v = v is Map ? v[k] : null;
            }
            return v is bool ? v : null;
          }

          out.add(SonarModel(
            id: id,
            name: (m['display_name'] as String?) ?? id,
            vision: cap(['image_input', 'supported']) ?? true,
            thinking: cap(['thinking', 'supported']) ?? SonarCaps.thinking(p, id),
          ));
        case SonarProvider.openrouter:
          final id = m['id'];
          if (id is! String) continue;
          final arch = m['architecture'];
          final inputs = arch is Map ? arch['input_modalities'] : null;
          final outputs = arch is Map ? arch['output_modalities'] : null;
          if (outputs is List && !outputs.contains('text')) continue;
          final params = m['supported_parameters'];
          final pricing = m['pricing'];
          final free = id.endsWith(':free') ||
              (pricing is Map && '${pricing['prompt']}' == '0' && '${pricing['completion']}' == '0');
          out.add(SonarModel(
            id: id,
            name: (m['name'] as String?) ?? id,
            vision: inputs is List ? inputs.contains('image') : SonarCaps.vision(p, id),
            thinking: params is List
                ? params.contains('reasoning') || params.contains('include_reasoning')
                : SonarCaps.thinking(p, id),
            free: free,
          ));
        case SonarProvider.groq:
        case SonarProvider.openai:
          final id = m['id'];
          if (id is! String || _notChat.hasMatch(id) || m['active'] == false) continue;
          if (p == SonarProvider.openai && !RegExp(r'^(gpt-|o\d|chatgpt)').hasMatch(id)) continue;
          out.add(SonarModel(
            id: id,
            name: _prettyName(id),
            vision: SonarCaps.vision(p, id),
            thinking: SonarCaps.thinking(p, id),
          ));
      }
    }
    // Newest-looking first for Claude and OpenAI (their lists come
    // unordered or oldest first); the others keep the provider's order.
    if (p == SonarProvider.openai) out.sort((a, b) => b.id.compareTo(a.id));
    return out;
  }

  static String _prettyName(String id) {
    final s = id.split('/').last;
    return s
        .split('-')
        .map((w) => w.isEmpty
            ? w
            : RegExp(r'^(gpt|oss)$').hasMatch(w)
                ? w.toUpperCase()
                : w[0].toUpperCase() + w.substring(1))
        .join(' ');
  }

static String httpError(SonarProvider p, int status, String body) {
    final detail = _errorDetail(body);
    final base = switch (status) {
      400 => 'The ${p.label} request was rejected',
      401 || 403 => '${p.label} refused the API key. Check it in Settings → Assistant',
      402 => 'Your ${p.label} account is out of credit',
      404 => "This model isn't available with your ${p.label} key. Pick another one",
      408 || 504 => '${p.label} took too long to answer',
      413 => 'This chat is too long for the model. Start a new chat',
      429 => '${p.label} is rate limiting you. Wait a moment or pick another model',
      >= 500 => '${p.label} is having trouble right now. Try again in a bit',
      _ => '${p.label} answered with an error ($status)',
    };
    if (detail == null || status == 401 || status == 403) return '$base.';
    return '$base: $detail';
  }

  static String? _errorDetail(String body) {
    try {
      final j = jsonDecode(body);
      final e = j is Map ? (j['error'] ?? j) : (j is List && j.isNotEmpty ? j.first : null);
      final msg = e is Map ? (e['message'] ?? (e['error'] is Map ? e['error']['message'] : null)) : e;
      if (msg is String && msg.trim().isNotEmpty) {
        final s = msg.trim();
        return s.length > 220 ? '${s.substring(0, 220)}…' : s;
      }
    } catch (_) {}
    return null;
  }
}

class SonarStreamParser {
  final SonarProvider provider;

  /// Which round of the answer this is (tool calls without an id get one
  /// that is unique across rounds).
  final int round;

  final _think = ThinkTagSplitter();
  bool _done = false;
  bool _thinkingShown = false;

  // The model's message as the provider sent it, to send back with the
  // tool results: OpenAI-style content and tool calls, Claude's content
  // blocks, Gemini's parts.
  final _raw = StringBuffer();
  final _calls = <int, ({String? id, String name, StringBuffer args})>{};
  final _blocks = <int, Map<String, Object?>>{};
  final _json = <int, StringBuffer>{};
  final _parts = <Map<String, Object?>>[];

  SonarStreamParser(this.provider, {this.round = 0});

  bool get done => _done;

  String _madeUp(int i) => '${SonarWire.madeUpIdPrefix}${round}_$i';

  static Map<String, Object?> _args(Object? v) {
    if (v is Map) return {for (final e in v.entries) '${e.key}': e.value};
    if (v is String && v.trim().isNotEmpty) {
      try {
        return _args(jsonDecode(v));
      } catch (_) {}
    }
    return const {};
  }

  List<SonarToolCall> get toolCalls {
    switch (provider) {
      case SonarProvider.anthropic:
        final keys = _blocks.keys.toList()..sort();
        return [
          for (final k in keys)
            if (_blocks[k]!['type'] == 'tool_use')
              SonarToolCall(
                id: _blocks[k]!['id'] as String? ?? _madeUp(k),
                name: _blocks[k]!['name'] as String? ?? '',
                args: _args(_blocks[k]!['input']),
              ),
        ];
      case SonarProvider.gemini:
        var n = 0;
        return [
          for (final p in _parts)
            if (p['functionCall'] case final Map fc)
              SonarToolCall(
                id: fc['id'] is String ? fc['id'] as String : _madeUp(n++),
                name: fc['name'] as String? ?? '',
                args: _args(fc['args']),
              ),
        ];
      case SonarProvider.openai:
      case SonarProvider.openrouter:
      case SonarProvider.groq:
        final keys = _calls.keys.toList()..sort();
        return [
          for (final k in keys)
            SonarToolCall(
              id: _calls[k]!.id ?? _madeUp(k),
              name: _calls[k]!.name,
              args: _args(_calls[k]!.args.toString()),
            ),
        ];
    }
  }

  Map<String, Object?> assistantMessage() {
    switch (provider) {
      case SonarProvider.anthropic:
        final keys = _blocks.keys.toList()..sort();
        return {
          'role': 'assistant',
          'content': [
            for (final k in keys)
              if (switch (_blocks[k]!['type']) {
                'text' => (_blocks[k]!['text'] as String? ?? '').isNotEmpty,
                'thinking' || 'redacted_thinking' || 'tool_use' => true,
                _ => false,
              })
                _blocks[k]!['type'] == 'tool_use'
                    ? {..._blocks[k]!, 'input': _args(_blocks[k]!['input'])}
                    : _blocks[k]!,
          ],
        };
      case SonarProvider.gemini:
        return {'role': 'model', 'parts': _parts};
      case SonarProvider.openai:
      case SonarProvider.openrouter:
      case SonarProvider.groq:
        final calls = toolCalls;
        return {
          'role': 'assistant',
          'content': _raw.isEmpty ? null : _raw.toString(),
          if (calls.isNotEmpty)
            'tool_calls': [
              for (final c in calls)
                {
                  'id': c.id,
                  'type': 'function',
                  'function': {'name': c.name, 'arguments': jsonEncode(c.args)},
                },
            ],
        };
    }
  }

  List<SonarDelta> add(SseEvent e) {
    if (e.data.trim() == '[DONE]') {
      _done = true;
      return close();
    }
    final Object? j;
    try {
      j = jsonDecode(e.data);
    } catch (_) {
      return const [];
    }
    if (j is! Map) return const [];
    return switch (provider) {
      SonarProvider.anthropic => _anthropic(j),
      SonarProvider.gemini => _gemini(j),
      _ => _openAi(j),
    };
  }

  List<SonarDelta> close() {
    final rest = _think.close();
    return [
      if (rest.thinking.isNotEmpty) SonarThinking(rest.thinking),
      if (rest.text.isNotEmpty) SonarText(rest.text),
    ];
  }

  String? _message(Object? error) {
    if (error is String) return error;
    if (error is Map && error['message'] is String) return error['message'] as String;
    return null;
  }

  List<SonarDelta> _openAi(Map j) {
    final err = j['error'];
    if (err != null) return [SonarStreamError(_message(err) ?? 'The answer failed')];
    final choices = j['choices'];
    if (choices is! List || choices.isEmpty || choices.first is! Map) return const [];
    final c = choices.first as Map;
    final d = c['delta'];
    final out = <SonarDelta>[];
    if (d is Map) {
      final reasoning = d['reasoning'] ?? d['reasoning_content'];
      if (reasoning is String && reasoning.isNotEmpty) out.add(SonarThinking(reasoning));
      final calls = d['tool_calls'];
      if (calls is List) {
        for (final (pos, c) in calls.indexed) {
          if (c is! Map) continue;
          // Some services send whole calls without an index.
          final i = c['index'] is int ? c['index'] as int : _calls.length + pos;
          final f = c['function'];
          final prev = _calls[i];
          final id = c['id'] is String && (c['id'] as String).isNotEmpty ? c['id'] as String : prev?.id;
          final name = f is Map && f['name'] is String ? f['name'] as String : prev?.name ?? '';
          final args = prev?.args ?? StringBuffer();
          if (f is Map && f['arguments'] is String) args.write(f['arguments']);
          if (f is Map && f['arguments'] is Map) args.write(jsonEncode(f['arguments']));
          _calls[i] = (id: id, name: prev != null && prev.name.isNotEmpty ? prev.name : name, args: args);
        }
      }
      final content = d['content'];
      if (content is String && content.isNotEmpty) {
        _raw.write(content);
        final split = _think.add(content);
        if (split.thinking.isNotEmpty) out.add(SonarThinking(split.thinking));
        if (split.text.isNotEmpty) out.add(SonarText(split.text));
      }
    }
    switch (c['finish_reason']) {
      case 'length':
        out.add(const SonarNotice('The answer was cut short.'));
      case 'content_filter':
        out.add(const SonarNotice('The service filtered part of this answer.'));
    }
    return out;
  }

  List<SonarDelta> _anthropic(Map j) {
    final index = j['index'] is int ? j['index'] as int : -1;
    final block = _blocks[index];
    switch (j['type']) {
      case 'content_block_start':
        final b = j['content_block'];
        final type = b is Map ? b['type'] : null;
        if (b is Map && index >= 0) {
          _blocks[index] = {for (final e in b.entries) '${e.key}': e.value};
        }
        if ((type == 'thinking' || type == 'redacted_thinking') && !_thinkingShown) {
          _thinkingShown = true;
          return const [SonarThinkingStarted()];
        }
      case 'content_block_delta':
        final d = j['delta'];
        if (d is! Map) return const [];
        if (d['type'] == 'text_delta' && d['text'] is String) {
          if (block != null) block['text'] = '${block['text'] ?? ''}${d['text']}';
          return [SonarText(d['text'] as String)];
        }
        if (d['type'] == 'thinking_delta' && d['thinking'] is String) {
          final t = d['thinking'] as String;
          if (block != null) block['thinking'] = '${block['thinking'] ?? ''}$t';
          return t.isEmpty ? const [] : [SonarThinking(t)];
        }
        if (d['type'] == 'signature_delta' && d['signature'] is String && block != null) {
          block['signature'] = d['signature'];
        }
        if (d['type'] == 'input_json_delta' && d['partial_json'] is String && index >= 0) {
          (_json[index] ??= StringBuffer()).write(d['partial_json']);
        }
      case 'content_block_stop':
        final buf = _json.remove(index);
        if (block != null && block['type'] == 'tool_use' && buf != null) {
          block['input'] = _args(buf.toString());
        }
      case 'message_delta':
        final d = j['delta'];
        final stop = d is Map ? d['stop_reason'] : null;
        if (stop == 'refusal') return const [SonarNotice('Claude declined to answer this.')];
        if (stop == 'max_tokens') return const [SonarNotice('The answer was cut short.')];
      case 'message_stop':
        _done = true;
      case 'error':
        return [SonarStreamError(_message(j['error']) ?? 'Claude stopped with an error')];
    }
    return const [];
  }

  List<SonarDelta> _gemini(Map j) {
    final err = j['error'];
    if (err != null) return [SonarStreamError(_message(err) ?? 'Gemini stopped with an error')];
    final out = <SonarDelta>[];
    final feedback = j['promptFeedback'];
    if (feedback is Map && feedback['blockReason'] is String) {
      out.add(const SonarNotice('Gemini blocked this request.'));
    }
    final candidates = j['candidates'];
    if (candidates is! List || candidates.isEmpty || candidates.first is! Map) return out;
    final c = candidates.first as Map;
    final content = c['content'];
    final parts = content is Map ? content['parts'] : null;
    if (parts is List) {
      for (final part in parts) {
        if (part is! Map) continue;
        _keepGeminiPart(part);
        if (part['text'] is! String) continue;
        final text = part['text'] as String;
        if (text.isEmpty) continue;
        out.add(part['thought'] == true ? SonarThinking(text) : SonarText(text));
      }
    }
    switch (c['finishReason']) {
      case 'MAX_TOKENS':
        out.add(const SonarNotice('The answer was cut short.'));
      case 'SAFETY' || 'RECITATION' || 'BLOCKLIST' || 'PROHIBITED_CONTENT' || 'SPII':
        out.add(const SonarNotice('Gemini stopped this answer.'));
    }
    return out;
  }

  /// Keeps Gemini's parts for the next round: calls and signed parts as
  /// they came (a signature must go back in the part it came in), answer
  /// text joined up, unsigned thought summaries left out.
  void _keepGeminiPart(Map part) {
    final p = {for (final e in part.entries) '${e.key}': e.value};
    if (p['functionCall'] != null || p['thoughtSignature'] != null) {
      _parts.add(p);
      return;
    }
    if (p['thought'] == true) return;
    final text = p['text'];
    if (text is! String || text.isEmpty) return;
    final last = _parts.lastOrNull;
    if (last != null && last.length == 1 && last['text'] is String) {
      last['text'] = '${last['text']}$text';
    } else {
      _parts.add({'text': text});
    }
  }
}
