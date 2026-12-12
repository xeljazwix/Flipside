import 'dart:convert';

class SseEvent {
  final String? event;
  final String data;

  const SseEvent(this.data, {this.event});

  @override
  String toString() => 'SseEvent(${event ?? 'message'}: $data)';
}

/// Assembles server-sent events from lines (pure, no I/O).
///
/// Follows the event stream format: `data:` lines are joined with newlines,
/// a blank line ends the event, lines starting with `:` are comments, one
/// space after the colon is dropped.
class SseParser {
  final _data = <String>[];
  String? _event;

  SseEvent? addLine(String line) {
    if (line.isEmpty) return _dispatch();
    if (line.startsWith(':')) return null;
    final colon = line.indexOf(':');
    final field = colon < 0 ? line : line.substring(0, colon);
    var value = colon < 0 ? '' : line.substring(colon + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    switch (field) {
      case 'data':
        _data.add(value);
      case 'event':
        _event = value;
    }
    return null;
  }

  SseEvent? close() => _dispatch();

  SseEvent? _dispatch() {
    if (_data.isEmpty) {
      _event = null;
      return null;
    }
    final e = SseEvent(_data.join('\n'), event: _event);
    _data.clear();
    _event = null;
    return e;
  }
}

Stream<SseEvent> decodeSse(Stream<List<int>> bytes) async* {
  final parser = SseParser();
  await for (final line in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
    final e = parser.addLine(line);
    if (e != null) yield e;
  }
  final last = parser.close();
  if (last != null) yield last;
}

/// Splits `<think>…</think>` reasoning out of streamed text, for models that
/// put their reasoning inline (DeepSeek R1, QwQ and others on OpenRouter or
/// Groq). Tags may be cut anywhere between chunks.
class ThinkTagSplitter {
  static const _open = '<think>';
  static const _close = '</think>';

  bool _inside = false;
  bool _started = false;
  String _held = '';

  ({String text, String thinking}) add(String chunk) {
    var s = _held + chunk;
    _held = '';
    final text = StringBuffer();
    final thinking = StringBuffer();
    while (s.isNotEmpty) {
      final tag = _inside ? _close : _open;
      final i = s.indexOf(tag);
      if (i >= 0) {
        (_inside ? thinking : text).write(s.substring(0, i));
        s = s.substring(i + tag.length);
        _inside = !_inside;
        _started = true;
        continue;
      }
      // Hold back a possible start of the tag at the end.
      final keep = _partialTagAtEnd(s, tag);
      (_inside ? thinking : text).write(s.substring(0, s.length - keep));
      _held = s.substring(s.length - keep);
      break;
    }
    var t = text.toString();
    // The answer usually starts with blank lines after the reasoning.
    if (_started && !_inside) {
      t = t.replaceFirst(RegExp(r'^\s+'), '');
      if (t.isNotEmpty) _started = false;
    }
    return (text: t, thinking: thinking.toString());
  }

  ({String text, String thinking}) close() {
    final s = _held;
    _held = '';
    return _inside ? (text: '', thinking: s) : (text: s, thinking: '');
  }

  static int _partialTagAtEnd(String s, String tag) {
    for (var n = tag.length - 1; n > 0; n--) {
      if (s.length >= n && s.endsWith(tag.substring(0, n))) return n;
    }
    return 0;
  }
}
