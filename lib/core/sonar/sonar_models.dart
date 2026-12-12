library;

import 'dart:async';

enum SonarProvider {
  gemini(
    label: 'Gemini',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
    keyUrl: 'https://aistudio.google.com/apikey',
    defaultModel: 'gemini-2.5-flash',
    note: 'Free tier with a Google account',
  ),
  openrouter(
    label: 'OpenRouter',
    baseUrl: 'https://openrouter.ai/api/v1',
    keyUrl: 'https://openrouter.ai/settings/keys',
    defaultModel: 'openrouter/auto',
    note: 'Hundreds of models in one place, some free',
  ),
  groq(
    label: 'Groq',
    baseUrl: 'https://api.groq.com/openai/v1',
    keyUrl: 'https://console.groq.com/keys',
    defaultModel: 'llama-3.3-70b-versatile',
    note: 'Very fast open models, free tier',
  ),
  anthropic(
    label: 'Claude',
    baseUrl: 'https://api.anthropic.com/v1',
    keyUrl: 'https://console.anthropic.com/settings/keys',
    defaultModel: 'claude-opus-5-5',
    note: "Anthropic's Claude models, paid",
  ),
  openai(
    label: 'OpenAI',
    baseUrl: 'https://api.openai.com/v1',
    keyUrl: 'https://platform.openai.com/api-keys',
    defaultModel: 'gpt-5-mini',
    note: 'GPT models, paid',
  );

  final String label;
  final String baseUrl;

  final String keyUrl;

  final String defaultModel;

  final String note;

  const SonarProvider({
    required this.label,
    required this.baseUrl,
    required this.keyUrl,
    required this.defaultModel,
    required this.note,
  });

  bool get openAiCompatible =>
      this == SonarProvider.openai ||
      this == SonarProvider.openrouter ||
      this == SonarProvider.groq;

  static SonarProvider? parse(String? name) =>
      SonarProvider.values.where((p) => p.name == name).firstOrNull;
}

enum ThinkingLevel {
  off('Off'),
  low('Low'),
  medium('Medium'),
  high('High');

  final String label;
  const ThinkingLevel(this.label);

  static ThinkingLevel parse(String? name) =>
      ThinkingLevel.values.where((l) => l.name == name).firstOrNull ?? ThinkingLevel.medium;
}

enum SonarMode {
  thinking('Thinking'),
  fast('Fast');

  final String label;
  const SonarMode(this.label);

  static SonarMode parse(String? name) =>
      SonarMode.values.where((m) => m.name == name).firstOrNull ?? SonarMode.thinking;
}

enum SonarPersona {
  balanced('Balanced', 'Warm and to the point.'),
  brief('Brief', 'Keep answers short: lists over paragraphs, no small talk.'),
  chatty(
    'Chatty',
    'Be an enthusiastic music nerd: share a little context and trivia '
        'about what you recommend.',
  );

  final String label;

  final String instruction;
  const SonarPersona(this.label, this.instruction);

  static SonarPersona parse(String? name) =>
      SonarPersona.values.where((p) => p.name == name).firstOrNull ?? SonarPersona.balanced;
}

class SonarModel {
  final String id;
  final String name;

  final bool vision;

  final bool thinking;

  final bool free;

  const SonarModel({
    required this.id,
    required this.name,
    this.vision = false,
    this.thinking = false,
    this.free = false,
  });

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'vision': vision,
        'thinking': thinking,
        'free': free,
      };

  static SonarModel? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    if (id is! String || id.isEmpty) return null;
    final name = j['name'];
    return SonarModel(
      id: id,
      name: name is String && name.isNotEmpty ? name : id,
      vision: j['vision'] == true,
      thinking: j['thinking'] == true,
      free: j['free'] == true,
    );
  }
}

sealed class SonarDelta {
  const SonarDelta();
}

class SonarText extends SonarDelta {
  final String text;
  const SonarText(this.text);
}

class SonarThinking extends SonarDelta {
  final String text;
  const SonarThinking(this.text);
}

class SonarThinkingStarted extends SonarDelta {
  const SonarThinkingStarted();
}

class SonarNotice extends SonarDelta {
  final String text;
  const SonarNotice(this.text);
}

class SonarStreamError extends SonarDelta {
  final String message;
  const SonarStreamError(this.message);
}

class SonarToolCall {
  final String id;
  final String name;
  final Map<String, Object?> args;

  const SonarToolCall({required this.id, required this.name, this.args = const {}});
}

/// The model called a tool: the listener runs it and completes [result]
/// with what goes back to the model. Sent through the stream so it is
/// handled after the text that came before it.
class SonarToolRequest extends SonarDelta {
  final SonarToolCall call;
  final Completer<String> result;
  SonarToolRequest(this.call) : result = Completer<String>();
}

enum SonarCardType { song, album, artist, playlist }

class SonarCard {
  final SonarCardType type;

  final Map<String, Object?> data;

  const SonarCard(this.type, this.data);

  String get id => data['id'] as String? ?? '';
  String get title => (data['title'] ?? data['name']) as String? ?? '';

  String? get by => (data['artist'] ?? data['author']) as String?;

  Map<String, Object?> toJson() => {'type': type.name, ...data};

  static SonarCard? fromJson(Object? j) {
    if (j is! Map) return null;
    final type = SonarCardType.values.where((t) => t.name == j['type']).firstOrNull;
    final id = j['id'];
    if (type == null || id is! String || id.isEmpty) return null;
    return SonarCard(type, {
      for (final e in j.entries)
        if (e.key is String && e.key != 'type') e.key as String: e.value,
    });
  }
}

class SonarCardGroup {
  final String? title;
  final List<SonarCard> items;

  const SonarCardGroup({this.title, this.items = const []});

  Map<String, Object?> toJson() => {
        'title': ?title,
        'items': [for (final c in items) c.toJson()],
      };

  static SonarCardGroup? fromJson(Object? j) {
    if (j is! Map) return null;
    final raw = j['items'];
    final items = [
      if (raw is List)
        for (final c in raw) ?SonarCard.fromJson(c),
    ];
    if (items.isEmpty) return null;
    final title = j['title'];
    return SonarCardGroup(title: title is String && title.isNotEmpty ? title : null, items: items);
  }
}

enum SonarDraftStatus {
  pending,
  saved,
  dismissed,
}

/// A playlist Sonar proposed: a new playlist, or songs to add to one of the
/// listener's playlists. Nothing changes until the listener saves it.
class SonarDraft {
  final String title;
  final String? description;

  final String? playlistId;

  final List<SonarCard> songs;

  final SonarDraftStatus status;

  final String? savedId;

  const SonarDraft({
    required this.title,
    this.description,
    this.playlistId,
    this.songs = const [],
    this.status = SonarDraftStatus.pending,
    this.savedId,
  });

  bool get isNew => playlistId == null;

  SonarDraft copyWith({List<SonarCard>? songs, SonarDraftStatus? status, String? savedId}) =>
      SonarDraft(
        title: title,
        description: description,
        playlistId: playlistId,
        songs: songs ?? this.songs,
        status: status ?? this.status,
        savedId: savedId ?? this.savedId,
      );

  Map<String, Object?> toJson() => {
        'title': title,
        'description': ?description,
        'playlistId': ?playlistId,
        'songs': [for (final c in songs) c.toJson()],
        'status': status.name,
        'savedId': ?savedId,
      };

  static SonarDraft? fromJson(Object? j) {
    if (j is! Map) return null;
    final title = j['title'];
    if (title is! String || title.trim().isEmpty) return null;
    String? str(String k) => j[k] is String && (j[k] as String).isNotEmpty ? j[k] as String : null;
    return SonarDraft(
      title: title,
      description: str('description'),
      playlistId: str('playlistId'),
      songs: [
        if (j['songs'] case final List s)
          for (final c in s)
            if (SonarCard.fromJson(c) case final card? when card.type == SonarCardType.song) card,
      ],
      status: SonarDraftStatus.values.where((s) => s.name == j['status']).firstOrNull ??
          SonarDraftStatus.pending,
      savedId: str('savedId'),
    );
  }

  String get note {
    final names = [for (final c in songs) c.by == null ? c.title : '${c.title} — ${c.by}'];
    final count = songs.length == 1 ? '1 song' : '${songs.length} songs';
    final what = isNew
        ? 'Drafted a new playlist “$title” with $count'
        : 'Drafted adding $count to the playlist “$title”';
    final state = switch (status) {
      SonarDraftStatus.pending => 'The listener has not saved it yet.',
      SonarDraftStatus.saved => 'The listener saved it.',
      SonarDraftStatus.dismissed => 'The listener dismissed it.',
    };
    return '[Flipside note: $what: ${names.join('; ')}. $state]';
  }
}

/// One picture Sonar showed: an image a tool found (an artist photo, a
/// cover, a Wikipedia or web picture), never an address the model wrote.
class SonarPicture {
  final String url;
  final String? caption;

  final String? source;

  final bool round;

  const SonarPicture(this.url, {this.caption, this.source, this.round = false});

  Map<String, Object?> toJson() => {
        'url': url,
        'caption': ?caption,
        'source': ?source,
        if (round) 'round': true,
      };

  static SonarPicture? fromJson(Object? j) {
    if (j is! Map) return null;
    final url = j['url'];
    if (url is! String || !url.startsWith('https://')) return null;
    String? str(String k) => j[k] is String && (j[k] as String).isNotEmpty ? j[k] as String : null;
    return SonarPicture(url, caption: str('caption'), source: str('source'), round: j['round'] == true);
  }
}

class SonarPictureGroup {
  final List<SonarPicture> items;
  const SonarPictureGroup([this.items = const []]);

  Map<String, Object?> toJson() => {
        'items': [for (final p in items) p.toJson()],
      };

  static SonarPictureGroup fromJson(Object? j) => SonarPictureGroup([
        if (j is Map && j['items'] is List)
          for (final p in j['items'] as List) ?SonarPicture.fromJson(p),
      ]);
}

class SonarQuestion {
  final String question;
  final List<String> options;
  final bool allowOther;

  final bool multiple;

  final String? answer;

  const SonarQuestion({
    required this.question,
    this.options = const [],
    this.allowOther = true,
    this.multiple = false,
    this.answer,
  });

  SonarQuestion answered(String a) => SonarQuestion(
      question: question, options: options, allowOther: allowOther, multiple: multiple, answer: a);

  Map<String, Object?> toJson() => {
        'question': question,
        'options': options,
        if (!allowOther) 'allowOther': false,
        if (multiple) 'multiple': true,
        'answer': ?answer,
      };

  static SonarQuestion fromJson(Object? j) {
    if (j is! Map || j['question'] is! String) return const SonarQuestion(question: '');
    return SonarQuestion(
      question: j['question'] as String,
      options: [
        if (j['options'] case final List o)
          for (final x in o)
            if (x is String && x.trim().isNotEmpty) x,
      ],
      allowOther: j['allowOther'] != false,
      multiple: j['multiple'] == true,
      answer: j['answer'] is String ? j['answer'] as String : null,
    );
  }

  String get note => '[Flipside note: asked “$question” with the choices '
      '${options.join(' / ')}${allowOther ? ' / Other' : ''}. '
      '${answer == null ? 'The listener has not answered.' : 'The listener answered: $answer'}]';
}

/// Where card groups, playlist drafts, pictures and questions sit in an
/// answer's text: a line `[[cards:N]]`, `[[draft:N]]`, `[[pics:N]]` or
/// `[[ask:N]]`, N being the index in the message's list of that kind.
class SonarCardMarker {
  SonarCardMarker._();

  static final pattern = RegExp(r'\[\[cards:(\d+)\]\]');

  static final any = RegExp(r'\[\[(cards|draft|pics|ask):(\d+)\]\]');

  static String of(int index) => '\n\n[[cards:$index]]\n\n';
  static String ofDraft(int index) => '\n\n[[draft:$index]]\n\n';
  static String ofPictures(int index) => '\n\n[[pics:$index]]\n\n';
  static String ofQuestion(int index) => '\n\n[[ask:$index]]\n\n';

  static String strip(String text) =>
      text.replaceAll(any, '').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();

  static String _line(SonarCard c) => c.by == null ? c.title : '${c.title} — ${c.by}';

  static String forCopy(SonarMessage m) => m.text
      .replaceAllMapped(any, (x) {
        final i = int.parse(x.group(2)!);
        if (x.group(1) == 'pics') return '';
        if (x.group(1) == 'ask') {
          if (i >= m.questions.length) return '';
          final q = m.questions[i];
          return ['**${q.question}**', for (final o in q.options) '- $o'].join('\n');
        }
        if (x.group(1) == 'draft') {
          if (i >= m.drafts.length) return '';
          final d = m.drafts[i];
          return [
            d.isNew ? '**New playlist: ${d.title}**' : '**Add to ${d.title}**',
            for (final c in d.songs) '- ${_line(c)}',
          ].join('\n');
        }
        if (i >= m.cards.length) return '';
        final g = m.cards[i];
        return [
          if (g.title != null) '**${g.title}**',
          for (final c in g.items) '- ${_line(c)}',
        ].join('\n');
      })
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();

  static String forHistory(SonarMessage m) => m.text.replaceAllMapped(any, (x) {
        final i = int.parse(x.group(2)!);
        if (x.group(1) == 'pics') {
          if (i >= m.pictures.length || m.pictures[i].items.isEmpty) return '';
          final names = [for (final p in m.pictures[i].items) p.caption ?? 'a picture'];
          return '[Flipside note: showed pictures: ${names.join('; ')}]';
        }
        if (x.group(1) == 'ask') {
          return i < m.questions.length && m.questions[i].question.isNotEmpty
              ? m.questions[i].note
              : '';
        }
        if (x.group(1) == 'draft') {
          return i < m.drafts.length && m.drafts[i].title.isNotEmpty ? m.drafts[i].note : '';
        }
        if (i >= m.cards.length || m.cards[i].items.isEmpty) return '';
        return '[Flipside note: shown as cards: ${m.cards[i].items.map(_line).join('; ')}]';
      });
}

class SonarImages {
  SonarImages._();

  static const perMessage = 3;

  /// Most images sent with one request (the most recent ones); earlier ones
  /// become a short note.
  static const perRequest = 4;

  /// The image's type from its first bytes: JPEG, PNG, WebP or GIF, the
  /// formats all five providers read. Null for anything else.
  static String? mimeOf(List<int> b) {
    bool at(int i, List<int> sig) {
      if (b.length < i + sig.length) return false;
      for (var k = 0; k < sig.length; k++) {
        if (b[i + k] != sig[k]) return false;
      }
      return true;
    }

    if (at(0, const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
    if (at(0, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return 'image/png';
    if (at(0, const [0x52, 0x49, 0x46, 0x46]) && at(8, const [0x57, 0x45, 0x42, 0x50])) {
      return 'image/webp';
    }
    if (at(0, const [0x47, 0x49, 0x46, 0x38])) return 'image/gif';
    return null;
  }

  static String extOf(String mime) => switch (mime) {
        'image/png' => 'png',
        'image/webp' => 'webp',
        'image/gif' => 'gif',
        _ => 'jpg',
      };

  static String mimeOfName(String name) => switch (name.split('.').last.toLowerCase()) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        'gif' => 'image/gif',
        _ => 'image/jpeg',
      };
}

enum SonarRole { user, assistant }

class SonarMessage {
  final String id;
  final SonarRole role;
  final String text;

  final String thinking;

  final int? thinkingMs;

  final DateTime at;

  final String? error;

  final String? notice;

  final String? provider;
  final String? model;

  final bool stopped;

  final List<String> steps;

  final List<SonarCardGroup> cards;

  final List<SonarDraft> drafts;

  final List<SonarPictureGroup> pictures;
  final List<SonarQuestion> questions;

  /// Images the user attached: file names in the images folder (see
  /// `SonarImageStore`). They stay on the device and are not backed up.
  final List<String> images;

  const SonarMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.at,
    this.thinking = '',
    this.thinkingMs,
    this.error,
    this.notice,
    this.provider,
    this.model,
    this.stopped = false,
    this.steps = const [],
    this.cards = const [],
    this.drafts = const [],
    this.pictures = const [],
    this.questions = const [],
    this.images = const [],
  });

  bool get isUser => role == SonarRole.user;

  bool get hasContent =>
      text.trim().isNotEmpty ||
      cards.isNotEmpty ||
      drafts.isNotEmpty ||
      pictures.isNotEmpty ||
      questions.isNotEmpty ||
      images.isNotEmpty;

  SonarMessage copyWith({
    String? text,
    String? thinking,
    int? thinkingMs,
    String? error,
    bool clearError = false,
    String? notice,
    bool? stopped,
    List<String>? steps,
    List<SonarCardGroup>? cards,
    List<SonarDraft>? drafts,
    List<SonarPictureGroup>? pictures,
    List<SonarQuestion>? questions,
  }) =>
      SonarMessage(
        id: id,
        role: role,
        text: text ?? this.text,
        at: at,
        thinking: thinking ?? this.thinking,
        thinkingMs: thinkingMs ?? this.thinkingMs,
        error: clearError ? null : (error ?? this.error),
        notice: notice ?? this.notice,
        provider: provider,
        model: model,
        stopped: stopped ?? this.stopped,
        steps: steps ?? this.steps,
        cards: cards ?? this.cards,
        drafts: drafts ?? this.drafts,
        pictures: pictures ?? this.pictures,
        questions: questions ?? this.questions,
        images: images,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'role': role.name,
        'text': text,
        if (thinking.isNotEmpty) 'thinking': thinking,
        'thinkingMs': ?thinkingMs,
        'at': at.toIso8601String(),
        'error': ?error,
        'notice': ?notice,
        'provider': ?provider,
        'model': ?model,
        if (stopped) 'stopped': true,
        if (steps.isNotEmpty) 'steps': steps,
        if (cards.isNotEmpty) 'cards': [for (final g in cards) g.toJson()],
        if (drafts.isNotEmpty) 'drafts': [for (final d in drafts) d.toJson()],
        if (pictures.isNotEmpty) 'pictures': [for (final p in pictures) p.toJson()],
        if (questions.isNotEmpty) 'questions': [for (final q in questions) q.toJson()],
        if (images.isNotEmpty) 'images': images,
      };

  static SonarMessage? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    final text = j['text'];
    final role = SonarRole.values.where((r) => r.name == j['role']).firstOrNull;
    if (id is! String || text is! String || role == null) return null;
    String? str(String k) => j[k] is String ? j[k] as String : null;
    return SonarMessage(
      id: id,
      role: role,
      text: text,
      at: DateTime.tryParse(str('at') ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
      thinking: str('thinking') ?? '',
      thinkingMs: j['thinkingMs'] is int ? j['thinkingMs'] as int : null,
      error: str('error'),
      notice: str('notice'),
      provider: str('provider'),
      model: str('model'),
      stopped: j['stopped'] == true,
      steps: [
        if (j['steps'] case final List s)
          for (final x in s)
            if (x is String) x,
      ],
      // Groups that fail to read become empty ones, so markers keep their
      // places.
      cards: [
        if (j['cards'] case final List c)
          for (final g in c) SonarCardGroup.fromJson(g) ?? const SonarCardGroup(),
      ],
      // Same for drafts: an unreadable one is kept as an empty title, which
      // is not drawn.
      drafts: [
        if (j['drafts'] case final List d)
          for (final x in d) SonarDraft.fromJson(x) ?? const SonarDraft(title: ''),
      ],
      pictures: [
        if (j['pictures'] case final List p)
          for (final x in p) SonarPictureGroup.fromJson(x),
      ],
      questions: [
        if (j['questions'] case final List q)
          for (final x in q) SonarQuestion.fromJson(x),
      ],
      // Only plain file names, never a path.
      images: [
        if (j['images'] case final List s)
          for (final x in s)
            if (x is String && RegExp(r'^[\w-]+\.(jpg|png|webp|gif)$').hasMatch(x)) x,
      ],
    );
  }
}

List<(String, List<SonarChat>)> groupChats(List<SonarChat> chats, DateTime now,
    {String query = ''}) {
  final q = query.trim().toLowerCase();
  final shown = q.isEmpty
      ? chats
      : chats
          .where((c) =>
              c.title.toLowerCase().contains(q) ||
              c.messages.any((m) => m.text.toLowerCase().contains(q)))
          .toList();
  final sorted = [...shown]..sort((a, b) => b.updated.compareTo(a.updated));
  final today = DateTime(now.year, now.month, now.day);
  String bucket(SonarChat c) {
    if (c.pinned) return 'Pinned';
    final d = c.updated;
    final day = DateTime(d.year, d.month, d.day);
    final days = today.difference(day).inDays;
    if (days <= 0) return 'Today';
    if (days == 1) return 'Yesterday';
    if (days < 7) return 'This week';
    if (days < 31) return 'This month';
    return 'Older';
  }

  final groups = <String, List<SonarChat>>{};
  for (final c in sorted) {
    groups.putIfAbsent(bucket(c), () => []).add(c);
  }
  const order = ['Pinned', 'Today', 'Yesterday', 'This week', 'This month', 'Older'];
  return [
    for (final label in order)
      if (groups[label] case final list?) (label, list),
  ];
}

class SonarChat {
  final String id;
  final String title;
  final DateTime created;
  final DateTime updated;
  final bool pinned;
  final List<SonarMessage> messages;

  const SonarChat({
    required this.id,
    required this.title,
    required this.created,
    required this.updated,
    this.pinned = false,
    this.messages = const [],
  });

  SonarChat copyWith({
    String? title,
    DateTime? updated,
    bool? pinned,
    List<SonarMessage>? messages,
  }) =>
      SonarChat(
        id: id,
        title: title ?? this.title,
        created: created,
        updated: updated ?? this.updated,
        pinned: pinned ?? this.pinned,
        messages: messages ?? this.messages,
      );

  static String titleFrom(String text) {
    final line = text.trim().split('\n').first.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (line.isEmpty) return 'New chat';
    if (line.length <= 48) return line;
    final cut = line.substring(0, 48);
    final space = cut.lastIndexOf(' ');
    return '${(space > 24 ? cut.substring(0, space) : cut).trimRight()}…';
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'created': created.toIso8601String(),
        'updated': updated.toIso8601String(),
        if (pinned) 'pinned': true,
        'messages': [for (final m in messages) m.toJson()],
      };

  static SonarChat? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    if (id is! String || id.isEmpty || id.contains(RegExp(r'[/\\.]'))) return null;
    final raw = j['messages'];
    final messages = [
      if (raw is List)
        for (final m in raw) ?SonarMessage.fromJson(m),
    ];
    final created = DateTime.tryParse(j['created'] as String? ?? '') ?? DateTime.now();
    final title = j['title'];
    return SonarChat(
      id: id,
      title: title is String && title.isNotEmpty ? title : 'Chat',
      created: created,
      updated: DateTime.tryParse(j['updated'] as String? ?? '') ?? created,
      pinned: j['pinned'] == true,
      messages: messages,
    );
  }
}
