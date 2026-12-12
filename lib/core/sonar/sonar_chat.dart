import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'sonar_client.dart';
import 'sonar_models.dart';
import 'sonar_settings.dart';
import 'sonar_store.dart';
import 'sonar_toolbox.dart';
import 'sonar_tools.dart';
import 'sonar_wire.dart';

enum SonarPhase {
  idle,

  waiting,

  thinking,

  writing,

  working,
}

class SonarState {
  final List<SonarChat> chats;

  final String? currentId;

  final SonarPhase phase;

  final String? activity;

  final bool loaded;

  const SonarState({
    this.chats = const [],
    this.currentId,
    this.phase = SonarPhase.idle,
    this.activity,
    this.loaded = false,
  });

  SonarChat? get current =>
      currentId == null ? null : chats.where((c) => c.id == currentId).firstOrNull;

  bool get busy => phase != SonarPhase.idle;

  SonarState copyWith({
    List<SonarChat>? chats,
    String? currentId,
    bool clearCurrent = false,
    SonarPhase? phase,
    String? activity,
    bool clearActivity = false,
    bool? loaded,
  }) =>
      SonarState(
        chats: chats ?? this.chats,
        currentId: clearCurrent ? null : (currentId ?? this.currentId),
        phase: phase ?? this.phase,
        activity: clearActivity ? null : (activity ?? this.activity),
        loaded: loaded ?? this.loaded,
      );
}

class SonarChatNotifier extends StateNotifier<SonarState> {
  final Ref _ref;
  final SonarStore _store;
  final SonarImageStore _images;

  SonarChatNotifier(this._ref, this._store, this._images) : super(const SonarState()) {
    reload();
  }

  static final _rand = Random();
  static String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_rand.nextInt(1 << 30).toRadixString(36)}';

  SonarCall? _call;
  StreamSubscription<SonarDelta>? _sub;
  Timer? _flushTimer;

  String? _chatId;
  String? _replyId;
  final _text = StringBuffer();
  final _thinking = StringBuffer();
  DateTime? _thinkStart;
  int? _thinkMs;
  String? _notice;
  final _steps = <String>[];
  final _cards = <SonarCardGroup>[];
  final _drafts = <SonarDraft>[];
  final _pictures = <SonarPictureGroup>[];
  final _questions = <SonarQuestion>[];
  SonarToolbox? _toolbox;
  SonarToolRequest? _pending;

  Future<void> reload() async {
    List<SonarChat> chats;
    try {
      chats = await _store.loadAll();
    } catch (_) {
      chats = const [];
    }
    if (!mounted) return;
    final keep = chats.any((c) => c.id == state.currentId);
    state = state.copyWith(chats: chats, loaded: true, clearCurrent: !keep);
  }

  SonarChat? _chat(String id) => state.chats.where((c) => c.id == id).firstOrNull;

  void _put(SonarChat chat) {
    state = state.copyWith(chats: [chat, ...state.chats.where((c) => c.id != chat.id)]);
  }

  void _replace(SonarChat chat) {
    state = state.copyWith(chats: [
      for (final c in state.chats) c.id == chat.id ? chat : c,
    ]);
  }

  Future<void> _save(SonarChat chat) async {
    try {
      await _store.save(chat);
    } catch (_) {}
  }

Future<void> send(String text, {List<String> images = const []}) async {
    final msg = text.trim();
    if ((msg.isEmpty && images.isEmpty) || state.busy) return;
    final s = _ref.read(sonarSettingsProvider);
    final now = DateTime.now();
    var chat = state.current ??
        SonarChat(
          id: _newId(),
          title: msg.isEmpty ? 'Image' : SonarChat.titleFrom(msg),
          created: now,
          updated: now,
        );
    final user = SonarMessage(id: _newId(), role: SonarRole.user, text: msg, at: now, images: images);
    final reply = SonarMessage(
      id: _newId(),
      role: SonarRole.assistant,
      text: '',
      at: now,
      provider: s.provider.name,
      model: s.activeModel,
    );
    chat = chat.copyWith(messages: [...chat.messages, user, reply], updated: now);
    _put(chat);
    state = state.copyWith(currentId: chat.id, phase: SonarPhase.waiting);
    unawaited(_save(chat));
    await _answer(chat.id, reply.id);
  }

  Future<void> regenerate() async {
    final chat = state.current;
    if (chat == null || state.busy) return;
    final i = chat.messages.lastIndexWhere((m) => !m.isUser);
    if (i < 0 || i != chat.messages.length - 1) return;
    final s = _ref.read(sonarSettingsProvider);
    final reply = SonarMessage(
      id: _newId(),
      role: SonarRole.assistant,
      text: '',
      at: DateTime.now(),
      provider: s.provider.name,
      model: s.activeModel,
    );
    final updated = chat.copyWith(
      messages: [...chat.messages.take(i), reply],
      updated: DateTime.now(),
    );
    _put(updated);
    state = state.copyWith(phase: SonarPhase.waiting);
    await _answer(updated.id, reply.id);
  }

  Future<void> _answer(String chatId, String replyId) async {
    final chat = _chat(chatId);
    if (chat == null) return;
    final s = _ref.read(sonarSettingsProvider);
    final idx = chat.messages.indexWhere((m) => m.id == replyId);
    final history = chat.messages.take(idx).toList();

    _chatId = chatId;
    _replyId = replyId;
    _text.clear();
    _thinking.clear();
    _thinkStart = null;
    _thinkMs = null;
    _notice = null;
    _steps.clear();
    _cards.clear();
    _drafts.clear();
    _pictures.clear();
    _questions.clear();
    _pending = null;
    final webKey = s.useWikipedia && s.webKey ? await SonarKeys.readWeb() : null;
    if (!mounted || _replyId != replyId) return;
    _toolbox = SonarToolbox(_ref, library: s.useLibrary, webKey: webKey);

    final key = await SonarKeys.read(s.provider);
    if (!mounted || _replyId != replyId) return;
    if (key == null) {
      _finish(error: 'Add a ${s.provider.label} API key in Settings → Assistant.');
      return;
    }
    final cached = await SonarModelCache.read(s.provider);
    if (!mounted || _replyId != replyId) return;
    final model = s.activeModel;
    final meta = cached?.where((m) => m.id == model).firstOrNull;
    final turns = await _turns(history, vision: meta?.vision ?? SonarCaps.vision(s.provider, model));
    if (!mounted || _replyId != replyId) return;
    final taste = s.useLibrary ? await SonarToolbox.taste(_ref) : null;
    if (!mounted || _replyId != replyId) return;
    final now = DateTime.now();

    final call = SonarClient.chat(
      provider: s.provider,
      key: key,
      model: model,
      system: (tools) =>
          SonarWire.systemPrompt(
            persona: s.persona,
            now: now,
            tools: tools,
            taste: taste,
            lookups: s.useWikipedia,
            webSearch: webKey != null,
          ),
      turns: turns,
      thinking: s.activeThinking,
      canThink: meta?.thinking ?? SonarCaps.thinking(s.provider, model),
      tools: SonarTools.specs(
        library: s.useLibrary,
        lookups: s.useWikipedia,
        webSearch: webKey != null,
      ),
    );
    _call = call;
    _sub = call.stream.listen(
      _onDelta,
      onError: (Object e) => _finish(error: e is SonarException ? e.message : '$e'),
      onDone: () => _finish(),
      cancelOnError: true,
    );
  }

  Future<List<SonarTurn>> _turns(List<SonarMessage> history, {required bool vision}) async {
    final send = <String>{};
    if (vision) {
      for (final n in [for (final m in history) ...m.images].reversed) {
        if (send.length >= SonarImages.perRequest) break;
        send.add(n);
      }
    }
    String images(int n) => n == 1 ? 'an image' : '$n images';
    final turns = <SonarTurn>[];
    // Only the recent part of a long chat goes along: every request
    // carries the whole history, and free plans also cap tokens a minute.
    for (final m in history.skip(max(0, history.length - SonarWire.historyLimit))) {
      if (!m.isUser) {
        if (m.error == null && m.hasContent) {
          turns.add(SonarTurn(m.role, SonarCardMarker.forHistory(m)));
        }
        continue;
      }
      final sent = <SonarImage>[];
      for (final n in m.images) {
        if (!send.contains(n)) continue;
        final img = await _images.read(n);
        if (img != null) sent.add(img);
      }
      final left = m.images.length - sent.length;
      final note = left == 0
          ? ''
          : vision
              ? '(Also shared ${images(left)}, not included here.)'
              : "(Shared ${images(left)}, but this model can't see images.)";
      turns.add(SonarTurn(
        m.role,
        [m.text, note].where((x) => x.isNotEmpty).join('\n\n'),
        images: sent,
      ));
    }
    return turns;
  }

  void _onDelta(SonarDelta d) {
    if (!mounted) return;
    switch (d) {
      case SonarText(:final text):
        if (_thinkStart != null && _thinkMs == null) {
          _thinkMs = DateTime.now().difference(_thinkStart!).inMilliseconds;
        }
        _text.write(text);
        if (state.phase != SonarPhase.writing) state = state.copyWith(phase: SonarPhase.writing);
      case SonarThinking(:final text):
        _thinkStart ??= DateTime.now();
        _thinking.write(text);
        if (state.phase == SonarPhase.waiting) state = state.copyWith(phase: SonarPhase.thinking);
      case SonarThinkingStarted():
        _thinkStart ??= DateTime.now();
        if (state.phase == SonarPhase.waiting) state = state.copyWith(phase: SonarPhase.thinking);
      case SonarNotice(:final text):
        _notice = text;
      case SonarStreamError(:final message):
        _finish(error: message);
        return;
      case SonarToolRequest():
        _runTool(d);
        return;
    }
    // Several deltas arrive per frame: the chat redraws at most ~20 times
    // a second while streaming.
    _flushTimer ??= Timer(const Duration(milliseconds: 50), _flush);
  }

  Future<void> _runTool(SonarToolRequest r) async {
    final replyId = _replyId;
    final box = _toolbox;
    if (box == null || replyId == null) {
      r.result.complete('{"error": "The answer was stopped."}');
      return;
    }
    _pending = r;
    if (_thinkStart != null && _thinkMs == null) {
      _thinkMs = DateTime.now().difference(_thinkStart!).inMilliseconds;
    }
    // Text of the next round starts on a new paragraph.
    final soFar = _text.toString();
    if (soFar.isNotEmpty && !soFar.endsWith('\n')) _text.write('\n\n');
    final label = SonarTools.label(r.call);
    state = state.copyWith(phase: SonarPhase.working, activity: label?.$1, clearActivity: label == null);
    _flushNow();
    final result = await box.run(
      r.call,
      onShow: (g) {
        if (_replyId != replyId) return;
        _cards.add(g);
        _text.write(SonarCardMarker.of(_cards.length - 1).trimLeft());
      },
      onDraft: (d) {
        if (_replyId != replyId) return;
        _drafts.add(d);
        _text.write(SonarCardMarker.ofDraft(_drafts.length - 1).trimLeft());
      },
      onPictures: (g) {
        if (_replyId != replyId) return;
        _pictures.add(g);
        _text.write(SonarCardMarker.ofPictures(_pictures.length - 1).trimLeft());
      },
      onQuestion: (q) {
        if (_replyId != replyId) return;
        _questions.add(q);
        _text.write(SonarCardMarker.ofQuestion(_questions.length - 1).trimLeft());
      },
    );
    if (!r.result.isCompleted) r.result.complete(result);
    if (_pending == r) _pending = null;
    if (!mounted || _replyId != replyId) return;
    if (label != null) _steps.add(label.$2);
    state = state.copyWith(phase: SonarPhase.waiting, clearActivity: true);
    _flushNow();
  }

  void _flushNow() {
    _flushTimer?.cancel();
    _flush();
  }

  void _flush() {
    _flushTimer = null;
    final chat = _chatId == null ? null : _chat(_chatId!);
    if (chat == null || !mounted) return;
    _replace(chat.copyWith(messages: [
      for (final m in chat.messages)
        m.id == _replyId
            ? m.copyWith(
                text: SonarTools.dropRepeats(_text.toString()),
                thinking: _thinking.toString(),
                thinkingMs: _thinkMs,
                steps: List.of(_steps),
                cards: List.of(_cards),
                drafts: List.of(_drafts),
                pictures: List.of(_pictures),
                questions: List.of(_questions),
              )
            : m,
    ]));
  }

  void _finish({String? error, bool stopped = false}) {
    if (_replyId == null) return;
    _flushTimer?.cancel();
    _flushTimer = null;
    _sub?.cancel();
    _sub = null;
    _call = null;
    final chat = _chatId == null ? null : _chat(_chatId!);
    final replyId = _replyId;
    _chatId = null;
    _replyId = null;
    final pending = _pending;
    _pending = null;
    if (pending != null && !pending.result.isCompleted) {
      pending.result.complete('{"error": "The answer was stopped."}');
    }
    if (!mounted) return;
    if (chat == null) {
      state = state.copyWith(phase: SonarPhase.idle, clearActivity: true);
      return;
    }
    var text = SonarTools.dropRepeats(_text.toString()).trimRight();
    // A model that wrote a card note itself (copying its history) instead
    // of calling show_results still gets its cards.
    final box = _toolbox;
    if (box != null) {
      text = SonarTools.recoverCards(text, box.seen, (g) {
        _cards.add(g);
        return SonarCardMarker.of(_cards.length - 1);
      }).replaceAll(RegExp(r'\n{3,}'), '\n\n').trimRight();
      // Music named in the text but never shown still becomes cards, placed
      // before a closing question.
      if (_cards.isEmpty && _drafts.isEmpty && error == null) {
        final named = SonarTools.namedIn(text, box.seen);
        if (named.isNotEmpty) {
          _cards.add(SonarCardGroup(items: named));
          final marker = SonarCardMarker.of(_cards.length - 1);
          final ask = RegExp(r'\[\[ask:\d+\]\]\s*$').firstMatch(text);
          text = ask == null
              ? '$text$marker'.trimRight()
              : '${text.substring(0, ask.start).trimRight()}$marker${text.substring(ask.start)}';
        }
      }
    }
    if (_thinkStart != null && _thinkMs == null) {
      _thinkMs = DateTime.now().difference(_thinkStart!).inMilliseconds;
    }
    final err = error ??
        (text.trim().isEmpty &&
                _cards.isEmpty &&
                _drafts.isEmpty &&
                _pictures.isEmpty &&
                _questions.isEmpty &&
                !stopped &&
                _notice == null
            ? 'No answer came back. Try again.'
            : null);
    final done = chat.copyWith(
      updated: DateTime.now(),
      messages: [
        for (final m in chat.messages)
          m.id == replyId
              ? m.copyWith(
                  text: text,
                  thinking: _thinking.toString(),
                  thinkingMs: _thinkMs,
                  error: err,
                  notice: _notice,
                  stopped: stopped,
                  steps: List.of(_steps),
                  cards: List.of(_cards),
                  drafts: List.of(_drafts),
                  pictures: List.of(_pictures),
                  questions: List.of(_questions),
                )
              : m,
      ],
    );
    _put(done);
    _toolbox = null;
    state = state.copyWith(phase: SonarPhase.idle, clearActivity: true);
    unawaited(_save(done));
  }

  void stop() {
    if (_replyId == null) return;
    _call?.cancel();
    _finish(stopped: true);
  }

void newChat() {
    stop();
    state = state.copyWith(clearCurrent: true);
  }

  void open(String id) {
    if (id == state.currentId) return;
    stop();
    state = state.copyWith(currentId: id);
  }

  Future<void> deleteMessage(String id) async {
    final chat = state.current;
    if (chat == null || (state.busy && id == _replyId)) return;
    final gone = chat.messages.where((m) => m.id == id).firstOrNull;
    final updated = chat.copyWith(messages: chat.messages.where((m) => m.id != id).toList());
    _replace(updated);
    await _save(updated);
    if (gone != null) await _images.delete(gone.images);
  }

Future<void> answerQuestion(String messageId, int index, String answer) async {
    final chat = state.current;
    final a = answer.trim();
    if (chat == null || a.isEmpty || state.busy) return;
    final updated = chat.copyWith(messages: [
      for (final m in chat.messages)
        m.id == messageId && index < m.questions.length
            ? m.copyWith(questions: [...m.questions]..[index] = m.questions[index].answered(a))
            : m,
    ]);
    _replace(updated);
    await send(a);
  }

Future<void> _setDraft(String chatId, String messageId, int index, SonarDraft draft) async {
    final chat = _chat(chatId);
    if (chat == null || messageId == _replyId) return;
    final updated = chat.copyWith(messages: [
      for (final m in chat.messages)
        m.id == messageId && index < m.drafts.length
            ? m.copyWith(drafts: [...m.drafts]..[index] = draft)
            : m,
    ]);
    _replace(updated);
    await _save(updated);
  }

  Future<void> updateDraft(String messageId, int index, SonarDraft draft) async {
    final chat = state.current;
    if (chat == null) return;
    await _setDraft(chat.id, messageId, index, draft);
  }

  Future<void> saveDraft(String messageId, int index) async {
    final chat = state.current;
    final m = chat?.messages.where((x) => x.id == messageId).firstOrNull;
    if (chat == null || m == null || index >= m.drafts.length || messageId == _replyId) return;
    final d = m.drafts[index];
    if (d.status != SonarDraftStatus.pending || d.songs.isEmpty) return;
    final id = await SonarToolbox.saveDraft(_ref, d);
    if (!mounted) return;
    await _setDraft(chat.id, messageId, index, d.copyWith(status: SonarDraftStatus.saved, savedId: id));
  }

  Future<void> rename(String id, String title) async {
    final chat = _chat(id);
    final t = title.trim();
    if (chat == null || t.isEmpty) return;
    final updated = chat.copyWith(title: t);
    _replace(updated);
    await _save(updated);
  }

  Future<void> togglePin(String id) async {
    final chat = _chat(id);
    if (chat == null) return;
    final updated = chat.copyWith(pinned: !chat.pinned);
    _replace(updated);
    await _save(updated);
  }

  Future<void> deleteChat(String id) async {
    if (id == _chatId) stop();
    final images = [for (final m in _chat(id)?.messages ?? const <SonarMessage>[]) ...m.images];
    state = state.copyWith(
      chats: state.chats.where((c) => c.id != id).toList(),
      clearCurrent: state.currentId == id,
    );
    try {
      await _store.delete(id);
    } catch (_) {}
    await _images.delete(images);
  }

  Future<void> deleteAll() async {
    stop();
    state = state.copyWith(chats: const [], clearCurrent: true);
    try {
      await _store.deleteAll();
      await _images.deleteAll();
    } catch (_) {}
  }

  @override
  void dispose() {
    _flushTimer?.cancel();
    _call?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}

final sonarChatProvider = StateNotifierProvider<SonarChatNotifier, SonarState>(
  (ref) => SonarChatNotifier(ref, SonarStore.instance, SonarImageStore.instance),
);
