/// Small fuzzy matcher for local search (history, library).
///
/// Scores 0..1. Exact substring wins; otherwise every query word must
/// match some text word by prefix or by edit distance (typos), or the
/// query must be a subsequence of the text ("tswft" matches "Taylor Swift").
library;

String normalizeForSearch(String s) {
  const from = 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyy';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b
      .toString()
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

int _lev(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0);
    cur[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost]
          .reduce((x, y) => x < y ? x : y);
    }
    prev = cur;
  }
  return prev[b.length];
}

bool _isSubsequence(String q, String t) {
  var i = 0;
  for (var j = 0; j < t.length && i < q.length; j++) {
    if (q[i] == t[j]) i++;
  }
  return i == q.length;
}

double fuzzyScore(String query, String text) {
  final q = normalizeForSearch(query);
  final t = normalizeForSearch(text);
  if (q.isEmpty || t.isEmpty) return 0;
  final idx = t.indexOf(q);
  if (idx == 0) return 1.0;
  if (idx > 0) return 0.92 - (idx / t.length) * 0.1;

  final qWords = q.split(' ');
  final tWords = t.split(' ');
  var total = 0.0;
  for (final qw in qWords) {
    var best = 0.0;
    for (final tw in tWords) {
      double s;
      if (tw.startsWith(qw)) {
        s = 0.95;
      } else {
        final cut = tw.length > qw.length ? tw.substring(0, qw.length) : tw;
        final d = _lev(qw, cut);
        final allowed = qw.length <= 3 ? 0 : (qw.length <= 6 ? 1 : 2);
        s = d <= allowed ? 0.85 - d * 0.1 : 0;
      }
      if (s > best) best = s;
    }
    if (best == 0) {
      total = -1;
      break;
    }
    total += best;
  }
  if (total > 0) return (total / qWords.length) * 0.88;

  final compact = t.replaceAll(' ', '');
  if (q.length >= 3 && _isSubsequence(q.replaceAll(' ', ''), compact)) return 0.5;
  return 0;
}

List<T> fuzzyFilter<T>(
  String query,
  Iterable<T> items,
  String Function(T) text, {
  double threshold = 0.55,
  int limit = 6,
}) {
  final scored = <(double, T)>[];
  for (final it in items) {
    final s = fuzzyScore(query, text(it));
    if (s >= threshold) scored.add((s, it));
  }
  scored.sort((a, b) => b.$1.compareTo(a.$1));
  return scored.take(limit).map((e) => e.$2).toList();
}
