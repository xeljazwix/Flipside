import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/youtube_music_service.dart';
import '../../../core/auth/auth_service.dart';
import '../../../core/auth/spotify_auth_notifier.dart';
import '../../../core/models/music_models.dart';
import '../../../core/networking/app_router.dart';
import '../../../core/recap/recap_provider.dart';
import '../../../core/sources/music_source_provider.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/artwork.dart';
import '../../../core/ui/kit/common.dart';
import '../../../core/ui/kit/media_card.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/navigation.dart';
import '../../../core/ui/kit/skeleton.dart';
import '../../../core/ui/kit/source_badge.dart';
import '../../../core/ui/kit/source_switch.dart';
import '../../../core/ui/kit/track_tile.dart';
import '../../../core/ui/widgets/neu_button.dart';
import '../../../core/ui/widgets/neu_container.dart';
import '../../../core/ui/widgets/neu_icon_button.dart';
import '../../auth/connect_flows.dart';
import '../../spotify/spotify_providers.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _scroll = ScrollController();

  List<FlipChip> _chips = [];
  List<FlipShelf> _shelves = [];
  String? _continuation;
  FlipChip? _selectedChip;

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _failed = false;

  /// Bumped on every full reload so late results of an older load/chip are
  /// dropped.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _loadData();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (pos.pixels > pos.maxScrollExtent - 900) _loadMore();
  }

  Future<void> _loadData() async {
    final gen = ++_generation;
    if (!YouTubeMusicService.instance.isInitialized) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }
    if (_shelves.isEmpty && _selectedChip == null) {
      // The last visit's Home at once; the fresh one replaces it.
      final saved = await YouTubeMusicService.instance.savedHomePage();
      if (!mounted || gen != _generation) return;
      if (saved != null) {
        setState(() {
          _chips = saved.chips;
          _shelves = saved.shelves;
          _isLoading = false;
          _failed = false;
        });
      }
    }
    try {
      final page = await YouTubeMusicService.instance
          .getHomePage(params: _selectedChip?.params);
      if (!mounted || gen != _generation) return;
      // Offline: what is on screen beats an error.
      if (page.shelves.isEmpty && _shelves.isNotEmpty && !_isLoading) return;
      setState(() {
        if (page.chips.isNotEmpty) _chips = page.chips;
        _shelves = page.shelves;
        _continuation = page.continuation;
        _isLoading = false;
        _failed = page.shelves.isEmpty;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _fillViewport());
    } catch (e) {
      debugPrint('[HomeScreen] Load Error: $e');
      if (mounted && gen == _generation) {
        setState(() {
          _failed = _isLoading || _shelves.isEmpty;
          _isLoading = false;
        });
      }
    }
  }

  void _fillViewport() {
    if (!mounted || !_scroll.hasClients) return;
    if (_scroll.position.maxScrollExtent < 600) _loadMore();
  }

  Future<void> _loadMore() async {
    final token = _continuation;
    if (token == null || _isLoadingMore || _isLoading) return;
    final gen = _generation;
    setState(() => _isLoadingMore = true);
    try {
      final page = await YouTubeMusicService.instance.getHomeContinuation(token);
      if (!mounted || gen != _generation) return;
      setState(() {
        _shelves = [..._shelves, ...page.shelves];
        _continuation = page.continuation;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _fillViewport());
    } catch (e) {
      debugPrint('[HomeScreen] Load more error: $e');
    } finally {
      if (mounted && gen == _generation) setState(() => _isLoadingMore = false);
    }
  }

  void _selectChip(int i) {
    final chip = _chips[i];
    setState(() {
      _selectedChip = _selectedChip?.title == chip.title ? null : chip;
      _isLoading = true;
      _continuation = null;
    });
    _loadData();
  }

  List<Widget> _spotifySlivers() {
    if (!ref.watch(spotifyConnectedProvider)) {
      return const [SliverToBoxAdapter(child: _SpotifyConnectCard())];
    }
    return ref.watch(spotifyHomeProvider).when(
          loading: () => const [
            SliverToBoxAdapter(child: SizedBox(height: 8)),
            SliverToBoxAdapter(child: SkeletonShelf()),
            SliverToBoxAdapter(child: SkeletonSectionHeader()),
            SliverToBoxAdapter(child: SkeletonTrackList(count: 4)),
          ],
          error: (e, _) => [
            SliverToBoxAdapter(
              child: MessageState.error(
                message: 'Spotify could not be loaded. Pull down or tap retry.',
                onAction: () => ref.invalidate(spotifyHomeProvider),
              ),
            ),
          ],
          data: (shelves) => shelves.isEmpty
              ? const [
                  SliverToBoxAdapter(
                    child: MessageState(
                      icon: Icons.queue_music_rounded,
                      title: 'Nothing here yet',
                      message: 'Play some music on Spotify and it shows up here.',
                    ),
                  ),
                ]
              : [
                  const SliverToBoxAdapter(child: SizedBox(height: 8)),
                  ..._shelfSlivers([...shelves, ..._spotifyTaste]),
                ],
        );
  }

  List<FlipShelf> get _spotifyTaste =>
      ref.watch(spotifyTasteProvider).valueOrNull ?? const [];

  /// The shelves with the ones made from the play log after the first. A mood
  /// chip asks for something else than the usual, so they stay out then.
  List<FlipShelf> _withTaste(List<FlipShelf> shelves) {
    final taste = _selectedChip != null
        ? const <FlipShelf>[]
        : ref.watch(tasteShelvesProvider).valueOrNull ?? const <FlipShelf>[];
    return [...shelves.take(1), ...taste, ...shelves.skip(1)];
  }

  static List<FlipShelf> _meshShelves(
    List<FlipShelf> yt,
    List<FlipShelf> sp,
  ) {
    final taggedSp = [
      for (final s in sp)
        FlipShelf(
          title: s.title,
          strapline: s.strapline ?? 'From Spotify',
          items: s.items,
          moreLink: s.moreLink,
        ),
    ];
    final out = <FlipShelf>[];
    final maxLen = yt.length > taggedSp.length ? yt.length : taggedSp.length;
    for (var i = 0; i < maxLen; i++) {
      if (i < yt.length) out.add(yt[i]);
      if (i < taggedSp.length) out.add(taggedSp[i]);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authProvider.select((s) => s.isSignedIn), (prev, next) {
      if (prev != next && mounted) {
        setState(() {
          _isLoading = true;
          _selectedChip = null;
          _chips = [];
          _shelves = [];
        });
        _loadData();
      }
    });

    final source = ref.watch(homeSourceProvider);
    final spotifyOnly = source == HomeSource.spotify;
    final meshed = source == HomeSource.meshed;
    final spConnected = ref.watch(spotifyConnectedProvider);
    final spHome = meshed && spConnected ? ref.watch(spotifyHomeProvider) : null;
    final spTaste = meshed && spConnected ? _spotifyTaste : const <FlipShelf>[];

    final slivers = <Widget>[
      SliverToBoxAdapter(child: _Header()),
      const SliverToBoxAdapter(child: _SourceSwitch()),
      if (spotifyOnly) ..._spotifySlivers(),
      if (!spotifyOnly && _chips.isNotEmpty)
        SliverToBoxAdapter(
          child: FadeSlideIn(
            child: NeuChips(
              labels: _chips.map((c) => c.title).toList(),
              selected: _selectedChip == null
                  ? null
                  : _chips.indexWhere((c) => c.title == _selectedChip!.title),
              onTap: _selectChip,
            ),
          ),
        ),
      const SliverToBoxAdapter(child: SizedBox(height: 18)),
    ];

    if (spotifyOnly) {
    } else if (meshed) {
      if (!spConnected) {
        slivers.add(const SliverToBoxAdapter(child: _SpotifyMixBanner()));
      }
      final spShelves = [...?spHome?.valueOrNull, ...spTaste];
      final ytReady = !_isLoading && !_failed;
      if (_isLoading && spShelves.isEmpty) {
        slivers.addAll(const [
          SliverToBoxAdapter(child: SkeletonShelf()),
          SliverToBoxAdapter(child: SkeletonSectionHeader()),
          SliverToBoxAdapter(child: SkeletonTrackList(count: 4)),
          SliverToBoxAdapter(child: SizedBox(height: 30)),
          SliverToBoxAdapter(child: SkeletonShelf(circle: true)),
        ]);
      } else if (_failed && spShelves.isEmpty && spHome?.isLoading != true) {
        slivers.add(SliverToBoxAdapter(
          child: MessageState.error(
            message: 'Home could not be loaded. Pull down or tap retry.',
            onAction: () {
              setState(() => _isLoading = true);
              _loadData();
              if (spConnected) ref.invalidate(spotifyHomeProvider);
            },
          ),
        ));
      } else {
        final combined = _meshShelves(
          ytReady ? _shelves : const [],
          spShelves,
        );
        slivers.addAll(_shelfSlivers(_withTaste(combined)));
        if (_isLoading || spHome?.isLoading == true || _isLoadingMore) {
          slivers.add(const SliverToBoxAdapter(child: SkeletonShelf()));
        }
      }
    } else if (_isLoading) {
      slivers.addAll(const [
        SliverToBoxAdapter(child: SkeletonShelf()),
        SliverToBoxAdapter(child: SkeletonSectionHeader()),
        SliverToBoxAdapter(child: SkeletonTrackList(count: 4)),
        SliverToBoxAdapter(child: SizedBox(height: 30)),
        SliverToBoxAdapter(child: SkeletonShelf(circle: true)),
      ]);
    } else if (_failed) {
      slivers.add(SliverToBoxAdapter(
        child: MessageState.error(
          message: 'Home could not be loaded. Pull down or tap retry.',
          onAction: () {
            setState(() => _isLoading = true);
            _loadData();
          },
        ),
      ));
    } else {
      slivers.addAll(_shelfSlivers(_withTaste(_shelves)));
      if (_isLoadingMore) {
        slivers.add(const SliverToBoxAdapter(child: SkeletonShelf()));
      }
    }
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: kBottomChrome)));

    return Scaffold(
      backgroundColor: NeuTheme.background(context),
      body: RefreshIndicator(
        color: NeuTheme.accentColor(context),
        edgeOffset: MediaQuery.paddingOf(context).top,
        onRefresh: spotifyOnly
            ? () async {
                ref.invalidate(spotifyHomeProvider);
                ref.invalidate(spotifyTasteProvider);
                await ref.read(spotifyHomeProvider.future).catchError((_) => <FlipShelf>[]);
              }
            : meshed && spConnected
                ? () async {
                    ref.invalidate(spotifyHomeProvider);
                    await Future.wait([
                      _loadData(),
                      ref.read(spotifyHomeProvider.future).catchError((_) => <FlipShelf>[]),
                    ]);
                  }
                : _loadData,
        child: CustomScrollView(
          controller: _scroll,
          physics:
              const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          slivers: slivers,
        ),
      ),
    );
  }
}

/// One sliver per shelf; the first collection shelf with three or more
/// items becomes the hero carousel.
List<Widget> _shelfSlivers(List<FlipShelf> shelves) {
  final out = <Widget>[];
  var heroUsed = false;
  for (var i = 0; i < shelves.length; i++) {
    final shelf = shelves[i];
    final kind = _kindOf(shelf);
    final useHero = !heroUsed && kind == _ShelfKind.collections && shelf.items.length >= 3;
    if (useHero) heroUsed = true;
    out.add(SliverToBoxAdapter(
      child: FadeSlideIn(
        index: i < 3 ? i : 0,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                title: shelf.title,
                strapline: shelf.strapline,
                onMore: shelf.moreLink == null
                    ? null
                    : () {
                        final l = shelf.moreLink!;
                        final q = Uri(queryParameters: {
                          if (l.params != null) 'params': l.params!,
                          'title': shelf.title,
                        }).query;
                        AppRouter.router.push('/browse/${l.browseId}?$q');
                      },
              ),
              switch (kind) {
                _ShelfKind.songs => _SongPages(items: shelf.items),
                _ShelfKind.artists => MediaCardRow(items: shelf.items, cardWidth: 124),
                _ShelfKind.videos => MediaCardRow(items: shelf.items, cardWidth: 150),
                _ShelfKind.collections => useHero
                    ? _HeroCarousel(items: shelf.items)
                    : MediaCardRow(items: shelf.items),
              },
            ],
          ),
        ),
      ),
    ));
  }
  return out;
}

class _SourceSwitch extends ConsumerWidget {
  const _SourceSwitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) => HomeSourceSwitch(
        value: ref.watch(homeSourceProvider),
        onChanged: (s) => ref.read(homeSourceProvider.notifier).set(s),
      );
}

class _SpotifyMixBanner extends ConsumerWidget {
  const _SpotifyMixBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loading = ref.watch(spotifyAuthProvider.select((s) => s.isLoading));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
      child: NeuContainer(
        borderRadius: 24,
        distance: 6,
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            const ServiceLogo(source: FlipSource.spotify, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Mix Spotify into Home',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.body(context,
                          size: 14, weight: FontWeight.w700)),
                  Text('Connect to blend playlists & feeds',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.caption(context, size: 12)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            NeuButton.accent(
              borderRadius: 18,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              onPressed: loading ? null : () => connectSpotify(context, ref),
              child: const Text('Connect', style: TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpotifyConnectCard extends ConsumerWidget {
  const _SpotifyConnectCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loading = ref.watch(spotifyAuthProvider.select((s) => s.isLoading));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: FadeSlideIn(
        child: NeuContainer(
          borderRadius: 30,
          distance: 8,
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
          child: Column(
            children: [
              NeuContainer(
                width: 76,
                height: 76,
                borderRadius: 38,
                isInset: true,
                child: const Center(child: ServiceLogo(source: FlipSource.spotify, size: 40)),
              ),
              const SizedBox(height: 18),
              Text('BRING YOUR SPOTIFY',
                  textAlign: TextAlign.center, style: NeuTheme.display(context, size: 15)),
              const SizedBox(height: 10),
              Text(
                'Connect Spotify for your playlists, liked songs, top tracks and '
                'artists. Songs play through their YouTube Music match.',
                textAlign: TextAlign.center,
                style: NeuTheme.caption(context, size: 14).copyWith(height: 1.5),
              ),
              const SizedBox(height: 20),
              NeuButton.accent(
                borderRadius: 26,
                onPressed: loading ? null : () => connectSpotify(context, ref),
                child: const Text('Connect Spotify'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _ShelfKind { songs, artists, videos, collections }

_ShelfKind _kindOf(FlipShelf s) {
  final n = s.items.length;
  final songs = s.items.whereType<FlipTrack>().where((t) => !t.isMusicVideo).length;
  final videos = s.items.whereType<FlipTrack>().where((t) => t.isMusicVideo).length;
  final artists = s.items.whereType<FlipArtist>().length;
  if (songs * 2 >= n) return _ShelfKind.songs;
  if (videos * 2 >= n) return _ShelfKind.videos;
  if (artists * 2 >= n) return _ShelfKind.artists;
  return _ShelfKind.collections;
}

class _Header extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final sp = ref.watch(spotifyAuthProvider);
    final source = ref.watch(homeSourceProvider);
    final spotifyOnly = source == HomeSource.spotify;
    final meshed = source == HomeSource.meshed;
    final name = spotifyOnly && sp.isAuthenticated
        ? sp.accountName
        : (meshed ? (auth.accountName ?? sp.accountName) : auth.accountName);
    final photo = spotifyOnly && sp.isAuthenticated
        ? sp.accountProfileUrl
        : (meshed
            ? (auth.accountPhotoUrl ?? sp.accountProfileUrl)
            : auth.accountPhotoUrl);
    final h = DateTime.now().hour;
    final greet = h < 5
        ? 'Late night'
        : h < 12
            ? 'Good morning'
            : h < 18
                ? 'Good afternoon'
                : 'Good evening';
    final first = name?.split(' ').first;
    final top = MediaQuery.paddingOf(context).top;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, top + 18, 20, 14),
      child: Row(
        children: [
          Expanded(
            child: FadeSlideIn(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(greet.toUpperCase(),
                      style: NeuTheme.label(context).copyWith(letterSpacing: 2.4)),
                  const SizedBox(height: 6),
                  Text(first ?? 'Flipside',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NeuTheme.display(context, size: 26)),
                ],
              ),
            ),
          ),
          NeuIconButton(
            icon: Icons.insights_rounded,
            size: 50,
            tooltip: 'Recap',
            onPressed: () => AppRouter.router.push(AppRouter.recap),
          ),
          const SizedBox(width: 12),
          NeuContainer(
            width: 50,
            height: 50,
            borderRadius: 25,
            padding: const EdgeInsets.all(4),
            onTap: () => AppRouter.router.push(AppRouter.settings),
            child: photo != null
                ? Artwork.square(photo, size: 42, circle: true)
                : Icon(Icons.settings_rounded,
                    color: NeuTheme.onSurfaceVariant(context)),
          ),
        ],
      ),
    );
  }
}

class _SongPages extends ConsumerWidget {
  final List<Object> items;
  const _SongPages({required this.items});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = items.whereType<FlipTrack>().toList();
    final pages = (tracks.length / 4).ceil();
    final rows = tracks.length.clamp(1, 4);
    return SizedBox(
      height: rows * 70.0,
      child: PageView.builder(
        controller: PageController(viewportFraction: pages > 1 ? 0.9 : 1),
        padEnds: false,
        itemCount: pages,
        itemBuilder: (c, p) => Column(
          children: [
            for (var r = 0; r < 4; r++)
              if (p * 4 + r < tracks.length)
                SizedBox(
                  height: 70,
                  child: TrackTile(
                    track: tracks[p * 4 + r],
                    onTap: () =>
                        openItem(ref, tracks[p * 4 + r], siblings: tracks),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _HeroCarousel extends ConsumerStatefulWidget {
  final List<Object> items;
  const _HeroCarousel({required this.items});

  @override
  ConsumerState<_HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends ConsumerState<_HeroCarousel> {
  late final PageController _pc = PageController(viewportFraction: 0.66);

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width * 0.66 - 24;
    final bg = NeuTheme.background(context);
    return SizedBox(
      height: w + 92,
      child: PageView.builder(
        controller: _pc,
        itemCount: widget.items.length,
        itemBuilder: (context, i) {
          final item = widget.items[i];
          return AnimatedBuilder(
            animation: _pc,
            builder: (context, child) {
              double d;
              if (_pc.hasClients && _pc.position.haveDimensions) {
                d = ((_pc.page ?? 0) - i).abs().clamp(0.0, 1.0);
              } else {
                d = i == 0 ? 0 : 1;
              }
              // Fade toward the page color with a scrim painted over the
              // card instead of Opacity: an opacity layer re-renders the
              // whole card offscreen on every scroll frame.
              return Transform.scale(
                scale: 1 - d * 0.14,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    color: bg.withValues(alpha: d * 0.45),
                  ),
                  child: child,
                ),
              );
            },
            child: RepaintBoundary(
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: MediaCard(item: item, width: w, siblings: widget.items),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
