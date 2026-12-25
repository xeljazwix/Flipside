import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/spotify_service.dart';
import '../../../core/api/youtube_music_service.dart';
import '../../../core/library/library_actions.dart';
import '../../../core/models/music_models.dart';
import '../../../core/networking/app_router.dart';
import '../../../core/player/player_provider.dart';
import '../../../core/search/fuzzy.dart';
import '../../../core/sonar/sonar_settings.dart';
import '../../../core/sources/music_source_provider.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/artwork.dart';
import '../../../core/ui/kit/common.dart';
import '../../../core/ui/kit/media_card.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/navigation.dart';
import '../../../core/ui/kit/skeleton.dart';
import '../../../core/ui/kit/sonar_orb.dart';
import '../../../core/ui/kit/source_switch.dart';
import '../../../core/ui/kit/track_tile.dart';
import '../../../core/ui/widgets/neu_container.dart';
import '../../../core/ui/widgets/neu_icon_button.dart';
import '../../library/providers/library_provider.dart';
import '../../recognize/recognize_page.dart';
import '../../sonar/widgets/sonar_sheets.dart';
import '../../spotify/spotify_providers.dart';
import '../providers/search_history.dart';

final moodCategoriesProvider = FutureProvider((ref) =>
    YouTubeMusicService.instance.getMoodCategories());

enum _Filter { all, songs, videos, albums, artists, playlists }

const _filterLabels = ['All', 'Songs', 'Videos', 'Albums', 'Artists', 'Playlists'];

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;

  String _typed = '';
  List<String> _suggestions = [];

  String? _query;
  _Filter _filter = _Filter.all;

  /// Service searched; starts from Home's selection (defaulting to YouTube Music
  /// when Home is meshed).
  late FlipSource _pickedSource = switch (ref.read(homeSourceProvider)) {
    HomeSource.spotify => FlipSource.spotify,
    _ => FlipSource.youtube,
  };

  final Map<String, Object?> _results = {};
  bool _loading = false;
  int _searchGen = 0;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  FlipSource get _source =>
      _pickedSource == FlipSource.spotify && ref.read(spotifyConnectedProvider)
          ? FlipSource.spotify
          : FlipSource.youtube;

  String _key(_Filter f) => '${_source.name}:${f.name}';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _showSuggestions =>
      _focus.hasFocus && _typed.trim().isNotEmpty && _typed != _query;

  void _onChanged(String v) {
    setState(() => _typed = v);
    _debounce?.cancel();
    if (v.trim().isEmpty) {
      setState(() => _suggestions = []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 220), () async {
      final s = await YouTubeMusicService.instance.getSearchSuggestions(v);
      if (mounted && _typed == v) setState(() => _suggestions = s);
    });
  }

  Future<void> _submit(String q, {_Filter? filter}) async {
    final query = q.trim();
    if (query.isEmpty) return;
    _debounce?.cancel();
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    _focus.unfocus();
    ref.read(searchHistoryProvider.notifier).add(query);
    setState(() {
      _typed = query;
      _query = query;
      _filter = filter ?? _Filter.all;
      _results.clear();
      _videos = const [];
    });
    if (_source == FlipSource.youtube) unawaited(_loadVideos(query));
    await _loadFilter(_filter);
  }

  Future<void> _loadFilter(_Filter f) async {
    final q = _query;
    final key = _key(f);
    if (q == null || _results.containsKey(key)) return;
    final gen = ++_searchGen;
    setState(() => _loading = true);
    Object? r;
    try {
      r = _source == FlipSource.spotify ? await _searchSpotify(q, f) : await _searchYouTube(q, f);
    } catch (_) {
      r = null;
    }
    if (!mounted || gen != _searchGen) return;
    setState(() {
      _results[key] = r;
      _loading = false;
    });
  }

  Future<Object?> _searchYouTube(String q, _Filter f) async {
    final yt = YouTubeMusicService.instance;
    return switch (f) {
      _Filter.all => await yt.search(q),
      _Filter.songs => await yt.searchSongs(q, limit: 40),
      _Filter.videos => await yt.searchVideos(q, limit: 40),
      _Filter.albums => await yt.searchAlbums(q, limit: 40),
      _Filter.artists => await yt.searchArtists(q, limit: 40),
      _Filter.playlists => await yt.searchPlaylists(q, limit: 40),
    };
  }

  /// The videos shelf of the mixed results. It comes on its own, so it never
  /// holds the rest up.
  Future<void> _loadVideos(String q) async {
    try {
      final found = await YouTubeMusicService.instance.searchVideos(q, limit: 12);
      if (mounted && _query == q) setState(() => _videos = found);
    } catch (_) {
      // The other results stand without it.
    }
  }

  List<FlipTrack> _videos = const [];

  Future<Object?> _searchSpotify(String q, _Filter f) async {
    final sp = SpotifyService.instance;
    return switch (f) {
      _Filter.all => await sp.search(q),
      _Filter.songs => (await sp.searchType(q, 'track')).tracks,
      _Filter.videos => const <FlipTrack>[],
      _Filter.albums => (await sp.searchType(q, 'album')).albums,
      _Filter.artists => (await sp.searchType(q, 'artist')).artists,
      _Filter.playlists => (await sp.searchType(q, 'playlist')).playlists,
    };
  }

  void _setFilter(_Filter f) {
    setState(() => _filter = f);
    _loadFilter(f);
  }

  void _setSource(FlipSource s) {
    setState(() {
      _pickedSource = s;
      // Spotify has no music videos.
      if (s == FlipSource.spotify && _filter == _Filter.videos) _filter = _Filter.all;
    });
    final q = _query;
    if (s == FlipSource.youtube && q != null && _videos.isEmpty) unawaited(_loadVideos(q));
    _loadFilter(_filter);
  }

  void _ask() {
    HapticFeedback.selectionClick();
    _focus.unfocus();
    showAskSonar(_controller.text);
  }

  void _clear() {
    _controller.clear();
    setState(() {
      _typed = '';
      _query = null;
      _suggestions = [];
      _results.clear();
    });
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final onAsk = ref.watch(sonarSettingsProvider.select((s) => s.showTab)) ? _ask : null;
    final Widget body;
    if (_showSuggestions) {
      body = _SuggestionsView(
        query: _typed,
        suggestions: _suggestions,
        onPick: _submit,
        onFill: (s) {
          _controller.text = '$s ';
          _controller.selection = TextSelection.collapsed(offset: s.length + 1);
          _onChanged('$s ');
        },
      );
    } else if (_query != null) {
      final spotifyOn = ref.watch(spotifyConnectedProvider);
      body = _ResultsView(
        query: _query!,
        filter: _filter,
        source: _source,
        showSourceSwitch: spotifyOn,
        result: _results[_key(_filter)],
        videos: _source == FlipSource.youtube ? _videos : const [],
        loading: _loading && !_results.containsKey(_key(_filter)),
        onFilter: _setFilter,
        onSource: _setSource,
        onSearchInstead: (q) => _submit(q),
        onAsk: onAsk,
        onRetry: () {
          _results.remove(_key(_filter));
          _loadFilter(_filter);
        },
      );
    } else {
      body = _IdleView(onPick: _submit);
    }

    return Scaffold(
      backgroundColor: NeuTheme.background(context),
      body: Column(
        children: [
          SizedBox(height: top + 18),
          AnimatedSize(
            duration: NeuTheme.animDuration,
            curve: NeuTheme.animCurve,
            child: _focus.hasFocus || _query != null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text('SEARCH', style: NeuTheme.display(context, size: 28)),
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _SearchBar(
              controller: _controller,
              focus: _focus,
              onChanged: _onChanged,
              onSubmitted: _submit,
              onClear: _clear,
              onAsk: onAsk,
              showBack: _query != null || _focus.hasFocus,
              onBack: () {
                final wasFocused = _focus.hasFocus;
                _focus.unfocus();
                if (!wasFocused && _query != null) {
                  _controller.clear();
                  setState(() {
                    _typed = '';
                    _query = null;
                    _results.clear();
                  });
                }
              },
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: AnimatedSwitcher(
              duration: NeuTheme.animFast,
              child: KeyedSubtree(
                key: ValueKey(_showSuggestions
                    ? 's'
                    : _query != null
                        ? 'r'
                        : 'i'),
                child: body,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;
  final bool showBack;
  final VoidCallback onBack;

  final VoidCallback? onAsk;

  const _SearchBar({
    required this.controller,
    required this.focus,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
    required this.showBack,
    required this.onBack,
    this.onAsk,
  });

  @override
  Widget build(BuildContext context) {
    final base = NeuTheme.surface(context);
    final focused = focus.hasFocus;
    return AnimatedContainer(
      duration: NeuTheme.animDuration,
      height: 56,
      decoration: NeuTheme.insetDecoration(base, radius: 28).copyWith(
        border: Border.all(
          color: focused
              ? NeuTheme.accentColor(context).withAlpha(140)
              : Colors.transparent,
          width: 1.4,
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 6),
          AnimatedSwitcher(
            duration: NeuTheme.animFast,
            child: showBack
                ? IconButton(
                    key: const ValueKey('back'),
                    icon: Icon(Icons.arrow_back_rounded, color: NeuTheme.onSurface(context)),
                    onPressed: onBack,
                  )
                : Padding(
                    key: const ValueKey('s'),
                    padding: const EdgeInsets.all(12),
                    child: Icon(Icons.search_rounded,
                        color: NeuTheme.onSurfaceVariant(context)),
                  ),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focus,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              textInputAction: TextInputAction.search,
              cursorColor: NeuTheme.accentColor(context),
              style: NeuTheme.body(context, size: 16, weight: FontWeight.w500),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: 'Songs, artists, albums, lyrics…',
                hintStyle: NeuTheme.caption(context, size: 15),
              ),
            ),
          ),
          ValueListenableBuilder(
            valueListenable: controller,
            builder: (context, v, _) => AnimatedScale(
              scale: v.text.isEmpty ? 0 : 1,
              duration: NeuTheme.animFast,
              child: IconButton(
                icon: Icon(Icons.close_rounded, color: NeuTheme.onSurfaceVariant(context)),
                onPressed: onClear,
              ),
            ),
          ),
          Semantics(
            button: true,
            label: 'Recognize a song',
            child: Builder(
              builder: (anchor) => Pressable(
                onTap: () {
                  HapticFeedback.selectionClick();
                  FocusScope.of(context).unfocus();
                  showRecognize(from: anchor);
                },
                child: Padding(
                  padding: EdgeInsets.fromLTRB(6, 8, onAsk == null ? 12 : 4, 8),
                  child: Icon(Icons.mic_none_rounded, color: NeuTheme.onSurfaceVariant(context)),
                ),
              ),
            ),
          ),
          if (onAsk != null)
            Semantics(
              button: true,
              label: 'Ask Sonar',
              child: Pressable(
                onTap: onAsk!,
                child: const Padding(
                  padding: EdgeInsets.fromLTRB(2, 8, 10, 8),
                  child: SonarOrb(size: 32, animate: false),
                ),
              ),
            )
        ],
      ),
    );
  }
}

// Idle: history, moods and genres

class _IdleView extends ConsumerWidget {
  final ValueChanged<String> onPick;
  const _IdleView({required this.onPick});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(searchHistoryProvider);
    final moods = ref.watch(moodCategoriesProvider);

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        if (history.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 6),
              child: Row(
                children: [
                  Expanded(child: Text('RECENT', style: NeuTheme.label(context))),
                  TextButton(
                    onPressed: () => ref.read(searchHistoryProvider.notifier).clear(),
                    child: Text('Clear',
                        style: NeuTheme.caption(context, size: 13)),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 52,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                itemCount: history.length.clamp(0, 12),
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (c, i) => NeuContainer(
                  onTap: () => onPick(history[i]),
                  onLongPress: () =>
                      ref.read(searchHistoryProvider.notifier).remove(history[i]),
                  borderRadius: 20,
                  distance: 3,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      Icon(Icons.history_rounded,
                          size: 16, color: NeuTheme.onSurfaceVariant(context)),
                      const SizedBox(width: 6),
                      Text(history[i],
                          style: NeuTheme.body(context, size: 13, weight: FontWeight.w500)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
        ...moods.when(
          loading: () => [
            const SliverToBoxAdapter(child: SizedBox(height: 20)),
            SliverToBoxAdapter(
              child: Shimmer(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: List.generate(
                        8, (_) => const SkeletonBox(width: 160, height: 64, radius: 18)),
                  ),
                ),
              ),
            ),
          ],
          error: (_, _) => [const SliverToBoxAdapter(child: SizedBox.shrink())],
          data: (list) {
            final groups = <String, List<dynamic>>{};
            for (final m in list) {
              groups.putIfAbsent(m.group, () => []).add(m);
            }
            return [
              for (final g in groups.entries) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 26, 20, 14),
                    child: Text(g.key.toUpperCase(), style: NeuTheme.label(context)),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverGrid.builder(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      mainAxisExtent: 64,
                    ),
                    itemCount: g.value.length,
                    itemBuilder: (c, i) {
                      final m = g.value[i];
                      return FadeSlideIn(
                        index: i,
                        child: _MoodTile(
                          title: m.title as String,
                          color: Color(m.color as int),
                          onTap: () {
                            final link = m.link as FlipBrowseLink;
                            final q = Uri(queryParameters: {
                              if (link.params != null) 'params': link.params!,
                              'title': m.title as String,
                            }).query;
                            AppRouter.router.push('/browse/${link.browseId}?$q');
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ];
          },
        ),
        const SliverToBoxAdapter(child: SizedBox(height: kBottomChrome)),
      ],
    );
  }
}

class _MoodTile extends StatelessWidget {
  final String title;
  final Color color;
  final VoidCallback onTap;
  const _MoodTile({required this.title, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return NeuContainer(
      onTap: onTap,
      borderRadius: 18,
      clip: true,
      child: Row(
        children: [
          Container(
            width: 7,
            decoration: BoxDecoration(
              color: color,
              boxShadow: [BoxShadow(color: color.withAlpha(140), blurRadius: 12)],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: NeuTheme.body(context, size: 14, weight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

// Suggestions: library (fuzzy), server and history

class _SuggestionsView extends ConsumerWidget {
  final String query;
  final List<String> suggestions;
  final ValueChanged<String> onPick;
  final ValueChanged<String> onFill;

  const _SuggestionsView({
    required this.query,
    required this.suggestions,
    required this.onPick,
    required this.onFill,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(searchHistoryProvider);
    final liked = ref.watch(effectiveLikedSongsProvider).valueOrNull ?? const [];
    final playlists = ref.watch(unifiedPlaylistsProvider).valueOrNull ?? const [];
    final albums = ref.watch(unifiedAlbumsProvider).valueOrNull ?? const [];
    final artists = ref.watch(unifiedArtistsProvider).valueOrNull ?? const [];

    final library = fuzzyFilter<Object>(
      query,
      [...artists, ...playlists, ...albums, ...liked],
      (o) => switch (o) {
        FlipTrack t => '${t.title} ${t.artistName}',
        FlipAlbum a => '${a.title} ${a.artistName}',
        FlipPlaylist p => p.title,
        FlipArtist r => r.name,
        _ => '',
      },
      limit: 5,
    );
    final pastSearches = fuzzyFilter<String>(query, history, (s) => s, limit: 3);
    final server = suggestions.where((s) => !pastSearches.contains(s)).take(8).toList();

    return ListView(
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(top: 6, bottom: kBottomChrome),
      children: [
        if (library.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
            child: Text('IN YOUR LIBRARY', style: NeuTheme.label(context)),
          ),
          for (var i = 0; i < library.length; i++)
            FadeSlideIn(
              index: i,
              child: _LibraryHit(item: library[i], siblings: library),
            ),
          const SizedBox(height: 8),
        ],
        for (final s in pastSearches)
          _SuggestionRow(
            text: s,
            query: query,
            icon: Icons.history_rounded,
            onTap: () => onPick(s),
            onFill: () => onFill(s),
          ),
        for (final s in server)
          _SuggestionRow(
            text: s,
            query: query,
            icon: Icons.search_rounded,
            onTap: () => onPick(s),
            onFill: () => onFill(s),
          ),
      ],
    );
  }
}

class _LibraryHit extends ConsumerWidget {
  final Object item;
  final List<Object> siblings;
  const _LibraryHit({required this.item, required this.siblings});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = switch (item) {
      FlipTrack _ => 'Song',
      FlipAlbum _ => 'Album',
      FlipPlaylist _ => 'Playlist',
      FlipArtist _ => 'Artist',
      _ => '',
    };
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
      leading: Artwork.square(itemThumb(item),
          size: 46, radius: 10, circle: item is FlipArtist),
      title: Text(itemTitle(item),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NeuTheme.body(context, size: 15, weight: FontWeight.w600)),
      subtitle: Text('$kind • ${itemSubtitle(item)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NeuTheme.caption(context)),
      onTap: () {
        FocusScope.of(context).unfocus();
        openItem(ref, item);
      },
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  final String text;
  final String query;
  final IconData icon;
  final VoidCallback onTap;
  final VoidCallback onFill;

  const _SuggestionRow({
    required this.text,
    required this.query,
    required this.icon,
    required this.onTap,
    required this.onFill,
  });

  @override
  Widget build(BuildContext context) {
    // Bold the part the user has not typed yet, like YouTube Music.
    final lower = text.toLowerCase();
    final q = query.trim().toLowerCase();
    final start = lower.indexOf(q);
    final base = NeuTheme.body(context, size: 15, color: NeuTheme.onSurfaceVariant(context));
    final strong = NeuTheme.body(context, size: 15, weight: FontWeight.w700);
    final spans = start < 0
        ? [TextSpan(text: text, style: strong)]
        : [
            TextSpan(text: text.substring(0, start), style: strong),
            TextSpan(text: text.substring(start, start + q.length), style: base),
            TextSpan(text: text.substring(start + q.length), style: strong),
          ];
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 4, 8, 4),
        child: Row(
          children: [
            Icon(icon, size: 20, color: NeuTheme.onSurfaceVariant(context)),
            const SizedBox(width: 16),
            Expanded(
              child: RichText(
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                text: TextSpan(children: spans),
              ),
            ),
            IconButton(
              icon: Icon(Icons.north_west_rounded,
                  size: 18, color: NeuTheme.onSurfaceVariant(context)),
              onPressed: onFill,
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultsView extends ConsumerWidget {
  final String query;
  final _Filter filter;
  final FlipSource source;
  final bool showSourceSwitch;
  final Object? result;
  final List<FlipTrack> videos;
  final bool loading;
  final ValueChanged<_Filter> onFilter;
  final ValueChanged<FlipSource> onSource;
  final ValueChanged<String> onSearchInstead;
  final VoidCallback onRetry;

  final VoidCallback? onAsk;

  const _ResultsView({
    this.onAsk,
    required this.query,
    required this.filter,
    required this.source,
    required this.showSourceSwitch,
    required this.result,
    required this.videos,
    required this.loading,
    required this.onFilter,
    required this.onSource,
    required this.onSearchInstead,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filters = [
      for (final f in _Filter.values)
        if (f != _Filter.videos || source == FlipSource.youtube) f,
    ];
    final List<Widget> slivers;
    if (loading) {
      slivers = [
        if (filter == _Filter.all)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 10, 20, 16),
              child: Shimmer(child: SkeletonBox(height: 120, radius: 24)),
            ),
          ),
        const SliverToBoxAdapter(child: SkeletonTrackList(count: 6)),
      ];
    } else if (result == null) {
      slivers = [SliverToBoxAdapter(child: MessageState.error(onAction: onRetry))];
    } else if (result is FlipSearchResults) {
      slivers = _allSlivers(context, ref, result as FlipSearchResults);
    } else {
      final list = (result as List).cast<Object>();
      if (list.isEmpty) {
        slivers = [
          SliverToBoxAdapter(
            child: MessageState(
              icon: Icons.search_off_rounded,
              title: 'No ${_filterLabels[filter.index].toLowerCase()} found',
              message: onAsk == null
                  ? 'Try a different spelling or another filter.'
                  : 'Try a different spelling, or describe it to Sonar.',
              actionLabel: onAsk == null ? null : 'Ask Sonar',
              onAction: onAsk,
            ),
          ),
        ];
      } else if (list.first is FlipTrack) {
        slivers = [
          SliverList.builder(
            itemCount: list.length,
            itemBuilder: (c, i) => FadeSlideIn(
              index: i,
              child: TrackTile(
                track: list[i] as FlipTrack,
                onTap: () => openItem(ref, list[i], siblings: list),
              ),
            ),
          ),
        ];
      } else {
        slivers = [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 190,
                mainAxisSpacing: 22,
                crossAxisSpacing: 18,
                childAspectRatio: 0.66,
              ),
              itemCount: list.length,
              itemBuilder: (c, i) => FadeSlideIn(
                index: i,
                child: LayoutBuilder(
                  builder: (c, box) =>
                      MediaCard(item: list[i], width: box.maxWidth, exactWidth: true),
                ),
              ),
            ),
          ),
        ];
      }
    }

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (showSourceSwitch)
          SliverToBoxAdapter(
            child: SourceSwitch(
              value: source,
              onChanged: onSource,
              height: 44,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
            ),
          ),
        SliverToBoxAdapter(
          child: NeuChips(
            labels: [for (final f in filters) _filterLabels[f.index]],
            selected: filters.indexOf(filter),
            onTap: (i) => onFilter(filters[i]),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 8)),
        ...slivers,
        const SliverToBoxAdapter(child: SizedBox(height: kBottomChrome)),
      ],
    );
  }

  List<Widget> _allSlivers(BuildContext context, WidgetRef ref, FlipSearchResults r) {
    if (r.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: MessageState(
            icon: Icons.search_off_rounded,
            title: 'No results',
            message: onAsk == null
                ? 'Check the spelling or try fewer words.'
                : 'Check the spelling, or describe what you are looking for to Sonar.',
            actionLabel: onAsk == null ? null : 'Ask Sonar',
            onAction: onAsk,
          ),
        ),
      ];
    }
    Widget header(String title, _Filter f) => SectionHeader(
          title: title,
          onMore: () => onFilter(f),
          padding: const EdgeInsets.fromLTRB(20, 24, 12, 12),
        );
    final songs = r.tracks.take(5).toList();

    return [
      if (r.correctedQuery != null && r.correctedQuery!.toLowerCase() != query.toLowerCase())
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Showing results for ', style: NeuTheme.caption(context, size: 13)),
                Text(r.correctedQuery!,
                    style: NeuTheme.body(context,
                        size: 13, weight: FontWeight.w700, color: NeuTheme.accentColor(context))),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => onSearchInstead(query),
                  child: Text('Search "$query" instead',
                      style: NeuTheme.caption(context, size: 13)
                          .copyWith(decoration: TextDecoration.underline)),
                ),
              ],
            ),
          ),
        ),
      if (r.topResult != null)
        SliverToBoxAdapter(
          child: FadeSlideIn(child: _TopResultCard(item: r.topResult!)),
        ),
      if (songs.isNotEmpty) ...[
        SliverToBoxAdapter(child: header('Songs', _Filter.songs)),
        SliverList.builder(
          itemCount: songs.length,
          itemBuilder: (c, i) => FadeSlideIn(
            index: i,
            child: TrackTile(
              track: songs[i],
              onTap: () => openItem(ref, songs[i], siblings: r.tracks),
            ),
          ),
        ),
      ],
      if (videos.isNotEmpty) ...[
        SliverToBoxAdapter(child: header('Videos', _Filter.videos)),
        SliverToBoxAdapter(child: MediaCardRow(items: videos, cardWidth: 130)),
      ],
      if (r.artists.isNotEmpty) ...[
        SliverToBoxAdapter(child: header('Artists', _Filter.artists)),
        SliverToBoxAdapter(child: MediaCardRow(items: r.artists, cardWidth: 120)),
      ],
      if (r.albums.isNotEmpty) ...[
        SliverToBoxAdapter(child: header('Albums', _Filter.albums)),
        SliverToBoxAdapter(child: MediaCardRow(items: r.albums)),
      ],
      if (r.playlists.isNotEmpty) ...[
        SliverToBoxAdapter(child: header('Playlists', _Filter.playlists)),
        SliverToBoxAdapter(child: MediaCardRow(items: r.playlists)),
      ],
    ];
  }
}

class _TopResultCard extends ConsumerWidget {
  final Object item;
  const _TopResultCard({required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = switch (item) {
      FlipTrack _ => 'Song',
      FlipAlbum a => a.type ?? 'Album',
      FlipPlaylist _ => 'Playlist',
      FlipArtist _ => 'Artist',
      _ => '',
    };
    final isTrack = item is FlipTrack;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      child: NeuContainer(
        onTap: () => openItem(ref, item),
        borderRadius: 26,
        padding: const EdgeInsets.all(14),
        distance: 7,
        child: Row(
          children: [
            NeuContainer(
              padding: const EdgeInsets.all(4),
              borderRadius: item is FlipArtist ? 60 : 18,
              child: Artwork.square(itemThumb(item),
                  size: 96, radius: 14, circle: item is FlipArtist),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('TOP RESULT · ${kind.toUpperCase()}',
                      style: NeuTheme.label(context).copyWith(fontSize: 9.5)),
                  const SizedBox(height: 8),
                  Text(itemTitle(item),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.body(context, size: 18, weight: FontWeight.w800, height: 1.2)),
                  const SizedBox(height: 4),
                  Text(itemSubtitle(item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.caption(context, size: 13)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (isTrack)
              NeuIconButton(
                icon: Icons.play_arrow_rounded,
                isAccent: true,
                size: 50,
                onPressed: () =>
                    ref.read(playerProvider.notifier).playTrack(item as FlipTrack),
              )
            else
              Icon(Icons.chevron_right_rounded,
                  color: NeuTheme.onSurfaceVariant(context)),
          ],
        ),
      ),
    );
  }
}
