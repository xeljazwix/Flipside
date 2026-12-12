/// A small markdown reader for Sonar's answers (pure, no Flutter): the
/// blocks and inline styles chat models use. Unclosed markup (an answer
/// still streaming in) shows as plain text.
library;

enum MdBlockType { paragraph, heading, bullet, numbered, quote, code, rule }

class MdBlock {
  final MdBlockType type;

  final String text;

  /// Heading level (1 to 3) or list nesting (0 = top level).
  final int level;

  final String? number;

  const MdBlock(this.type, this.text, {this.level = 0, this.number});

  @override
  String toString() => '$type($level${number == null ? '' : ' $number'}): $text';
}

class MdSpan {
  final String text;
  final bool bold;
  final bool italic;
  final bool code;

  final String? link;

  const MdSpan(this.text, {this.bold = false, this.italic = false, this.code = false, this.link});

  @override
  String toString() =>
      '${bold ? 'B' : ''}${italic ? 'I' : ''}${code ? 'C' : ''}${link != null ? 'L' : ''}:$text';
}

class SonarMarkdown {
  SonarMarkdown._();

  static final _heading = RegExp(r'^(#{1,6})\s+(.*)$');
  static final _bullet = RegExp(r'^(\s*)[-*+•]\s+(.*)$');
  static final _numbered = RegExp(r'^(\s*)(\d{1,3})[.)]\s+(.*)$');
  static final _quote = RegExp(r'^\s*>\s?(.*)$');
  static final _rule = RegExp(r'^\s*([-*_])(\s*\1){2,}\s*$');
  static final _fence = RegExp(r'^\s*(```|~~~)');

  static List<MdBlock> parse(String source) {
    final lines = source.replaceAll('\r\n', '\n').split('\n');
    final blocks = <MdBlock>[];
    final para = <String>[];
    final quote = <String>[];

    void endPara() {
      if (para.isNotEmpty) blocks.add(MdBlock(MdBlockType.paragraph, para.join('\n').trim()));
      para.clear();
    }

    void endQuote() {
      if (quote.isNotEmpty) blocks.add(MdBlock(MdBlockType.quote, quote.join('\n').trim()));
      quote.clear();
    }

    int indent(String spaces) => (spaces.replaceAll('\t', '    ').length / 2).floor().clamp(0, 3);

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (_fence.hasMatch(line)) {
        endPara();
        endQuote();
        final fence = _fence.firstMatch(line)!.group(1)!;
        final code = <String>[];
        i++;
        while (i < lines.length && !lines[i].trimLeft().startsWith(fence)) {
          code.add(lines[i]);
          i++;
        }
        blocks.add(MdBlock(MdBlockType.code, code.join('\n')));
        continue;
      }
      if (line.trim().isEmpty) {
        endPara();
        endQuote();
        continue;
      }
      final q = _quote.firstMatch(line);
      if (q != null) {
        endPara();
        quote.add(q.group(1)!);
        continue;
      }
      endQuote();
      if (_rule.hasMatch(line)) {
        endPara();
        blocks.add(const MdBlock(MdBlockType.rule, ''));
        continue;
      }
      final h = _heading.firstMatch(line);
      if (h != null) {
        endPara();
        blocks.add(MdBlock(MdBlockType.heading, _stripClosingHashes(h.group(2)!),
            level: h.group(1)!.length.clamp(1, 3)));
        continue;
      }
      final b = _bullet.firstMatch(line);
      if (b != null) {
        endPara();
        blocks.add(MdBlock(MdBlockType.bullet, b.group(2)!.trim(), level: indent(b.group(1)!)));
        continue;
      }
      final n = _numbered.firstMatch(line);
      if (n != null) {
        endPara();
        blocks.add(MdBlock(MdBlockType.numbered, n.group(3)!.trim(),
            level: indent(n.group(1)!), number: n.group(2)));
        continue;
      }
      // A line right under a list item continues it.
      if (para.isEmpty &&
          blocks.isNotEmpty &&
          line.startsWith('  ') &&
          (blocks.last.type == MdBlockType.bullet || blocks.last.type == MdBlockType.numbered)) {
        final last = blocks.removeLast();
        blocks.add(MdBlock(last.type, '${last.text}\n${line.trim()}',
            level: last.level, number: last.number));
        continue;
      }
      para.add(line.trimRight());
    }
    endPara();
    endQuote();
    return blocks;
  }

  static String _stripClosingHashes(String s) => s.replaceFirst(RegExp(r'\s+#+\s*$'), '').trim();

  static final _inline = RegExp(
    r'(\*\*(.+?)\*\*)' // 1, 2: bold
    r'|(__(.+?)__)' // 3, 4: bold
    r'|(`([^`]+)`)' // 5, 6: code
    r'|(\[([^\]]+)\]\(([^)\s]+)\))' // 7, 8, 9: link
    r'|(\*([^*\s](?:[^*]*?[^*\s])?)\*)' // 10, 11: italic
    r'|((?<![A-Za-z0-9])_([^_\s](?:[^_]*?[^_\s])?)_(?![A-Za-z0-9]))', // 12, 13: italic
  );

  static List<MdSpan> inline(String text, {bool bold = false, bool italic = false}) {
    final out = <MdSpan>[];
    var at = 0;
    for (final m in _inline.allMatches(text)) {
      if (m.start > at) out.add(MdSpan(text.substring(at, m.start), bold: bold, italic: italic));
      if (m.group(2) != null || m.group(4) != null) {
        out.addAll(inline(m.group(2) ?? m.group(4)!, bold: true, italic: italic));
      } else if (m.group(6) != null) {
        out.add(MdSpan(m.group(6)!, bold: bold, italic: italic, code: true));
      } else if (m.group(8) != null) {
        for (final s in inline(m.group(8)!, bold: bold, italic: italic)) {
          out.add(MdSpan(s.text, bold: s.bold, italic: s.italic, code: s.code, link: m.group(9)));
        }
      } else {
        out.addAll(inline(m.group(11) ?? m.group(13)!, bold: bold, italic: true));
      }
      at = m.end;
    }
    if (at < text.length) out.add(MdSpan(text.substring(at), bold: bold, italic: italic));
    return out;
  }

  static String plain(String source) => [
        for (final b in parse(source))
          switch (b.type) {
            MdBlockType.code => b.text,
            MdBlockType.rule => '',
            MdBlockType.bullet => '${'  ' * b.level}• ${_plainInline(b.text)}',
            MdBlockType.numbered => '${'  ' * b.level}${b.number}. ${_plainInline(b.text)}',
            _ => _plainInline(b.text),
          },
      ].join('\n');

  static String _plainInline(String s) => inline(s).map((x) => x.text).join();
}
