import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SearchHistory extends StateNotifier<List<String>> {
  SearchHistory() : super(const []) {
    _load();
  }

  static const _key = 'search.history';

  Future<void> reload() => _load();

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    if (mounted) state = p.getStringList(_key) ?? const [];
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_key, state);
  }

  void add(String q) {
    final v = q.trim();
    if (v.isEmpty) return;
    state = [v, ...state.where((e) => e.toLowerCase() != v.toLowerCase())].take(25).toList();
    _save();
  }

  void remove(String q) {
    state = state.where((e) => e != q).toList();
    _save();
  }

  void clear() {
    state = const [];
    _save();
  }
}

final searchHistoryProvider =
    StateNotifierProvider<SearchHistory, List<String>>((ref) => SearchHistory());
