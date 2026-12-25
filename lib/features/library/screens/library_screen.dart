import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/youtube_music_service.dart';
import '../../../core/auth/auth_service.dart';
import '../../../core/auth/spotify_auth_notifier.dart';
import '../../../core/library/library_actions.dart';
import '../../../core/models/music_models.dart';
import '../../../core/networking/app_router.dart';
import '../../../core/player/player_provider.dart';
import '../../../core/recap/recap_provider.dart';
import '../../../core/support/platform.dart';
import '../../../core/sources/music_source_provider.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/artwork.dart';
import '../../../core/ui/kit/common.dart';
import '../../../core/ui/kit/media_card.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/skeleton.dart';
import '../../../core/ui/kit/source_badge.dart';
import '../../../core/ui/kit/source_switch.dart';
import '../../../core/ui/kit/track_tile.dart';
import '../../../core/ui/widgets/neu_button.dart';
import '../../../core/ui/widgets/neu_container.dart';
import '../../../core/ui/widgets/neu_icon_button.dart';
import '../../../core/ui/widgets/neu_text_field.dart';
import '../../auth/connect_flows.dart';
import '../../recognize/recognized_list.dart';
import '../../settings/providers/download_provider.dart';
import '../../spotify/spotify_providers.dart';
import '../providers/library_provider.dart';
import '../widgets/download_queue.dart';

enum _Tab { playlists, songs, albums, artists, history, downloads, recognized }

const _tabLabels = ['Playlists', 'Liked songs', 'Albums', 'Artists', 'History', 'Downloads', 'Recognized'];

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  HomeSource _source = HomeSource.meshed;
  _Tab _tab = _Tab.playlists;
  bool _az = false;

  Future<void> _refresh() async {
    ref.read(libraryActionsProvider.notifier).reset();
    ref.invalidate(libraryPlaylistsProvider);
    ref.invalidate(likedSongsProvider);
    ref.invalidate(libraryAlbumsProvider);
    ref.invalidate(libraryArtistsProvider);
    ref.invalidate(spotifyPlaylistsProvider);
    ref.invalidate(spotifySavedTracksProvider);
    ref.invalidate(spotifySavedAlbumsProvider);
    ref.invalidate(spotifyFollowedArtistsProvider);
    ref.invalidate(downloadedTracksProvider);
    ref.invalidate(listenHistoryProvider);
    await ref.read(unifiedPlaylistsProvider.future).catchError((_) => <FlipPlaylist>[]);
  }

  Future<void> _newPlaylist() async {
    final c = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NeuTheme.background(ctx),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Text('New playlist', style: NeuTheme.display(ctx, size: 17)),
        content: NeuTextField(
          controller: c,
          hintText: 'Playlist name',
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, c.text.trim()),
              child: const Text('Create')),
        ],
      ),
    );
    c.dispose();
    if (title == null || title.isEmpty || !mounted) return;
    final id = await YouTubeMusicService.instance.createPlaylist(title);
    if (!mounted) return;
    showToast(context, id != null ? 'Created "$title"' : "Couldn't create the playlist");
    if (id != null) {
      ref.invalidate(libraryPlaylistsProvider);
      AppRouter.router.push('/playlist/$id');
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final sp = ref.watch(spotifyAuthProvider);
    final anyConnected = auth.isSignedIn || sp.isAuthenticated;
    final top = MediaQuery.paddingOf(context).top;

    final showAz = anyConnected &&
        (_source == HomeSource.spotify ||
            !const {_Tab.songs, _Tab.history, _Tab.downloads, _Tab.recognized}.contains(_tab));

    final header = SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, top + 18, 20, 16),
        child: Row(
          children: [
            Expanded(child: Text('LIBRARY', style: NeuTheme.display(context, size: 28))),
            if (showAz) ...[
              NeuIconButton(
                icon: _az ? Icons.sort_by_alpha_rounded : Icons.schedule_rounded,
                size: 44,
                tooltip: _az ? 'A–Z' : 'Recent',
                onPressed: () => setState(() => _az = !_az),
              ),
              const SizedBox(width: 12),
            ],
            NeuContainer(
              width: 46,
              height: 46,
              borderRadius: 23,
              padding: const EdgeInsets.all(3),
              onTap: () => AppRouter.router.push(AppRouter.settings),
              child: (auth.accountPhotoUrl ?? sp.accountProfileUrl) != null
                  ? Artwork.square(auth.accountPhotoUrl ?? sp.accountProfileUrl,
                      size: 40, circle: true)
                  : Icon(Icons.settings_rounded,
                      color: NeuTheme.onSurfaceVariant(context)),
            ),
          ],
        ),
      ),
    );

    final slivers = <Widget>[
      header,
      SliverToBoxAdapter(
        child: HomeSourceSwitch(
          value: _source,
          onChanged: (s) => setState(() => _source = s),
        ),
      ),
    ];

    if (_source == HomeSource.spotify) {
      slivers.add(_SpotifyLibrarySliver(
        az: _az,
        connected: sp.isAuthenticated,
        loadingAuth: sp.isLoading,
        onConnect: () => connectSpotify(context, ref),
      ));
    } else if ((_source == HomeSource.youtube && !auth.isSignedIn) ||
        (_source == HomeSource.meshed && !anyConnected)) {
      slivers.add(SliverToBoxAdapter(
        child: _SignInCard(
          loading: auth.isLoading || sp.isLoading,
          youtubeOnly: _source == HomeSource.youtube,
          onConnectYouTube: () => connectYouTube(context, ref),
          onConnectSpotify: () => connectSpotify(context, ref),
        ),
      ));
      if (ref.watch(recentSongsProvider.select((l) => l.isNotEmpty))) {
        slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 30)));
        slivers.add(const _HistorySliver());
      }
      slivers.add(const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 30, 20, 8),
          child: _Label('DOWNLOADS'),
        ),
      ));
      slivers.add(const _DownloadsSliver());
      slivers.add(const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 30, 20, 8),
          child: _Label('RECOGNIZED'),
        ),
      ));
      slivers.add(const RecognizedSliver());
    } else {
      final ytOnly = _source == HomeSource.youtube;
      slivers.add(SliverToBoxAdapter(
        child: NeuChips(
          labels: _tabLabels,
          selected: _tab.index,
          onTap: (i) => setState(() => _tab = _Tab.values[i]),
        ),
      ));
      slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 14)));
      slivers.add(switch (_tab) {
        _Tab.playlists => _PlaylistsSliver(
            provider:
                ytOnly ? libraryPlaylistsProvider : unifiedPlaylistsProvider,
            az: _az,
            onNew: auth.isSignedIn ? _newPlaylist : null,
          ),
        _Tab.songs => SliverMainAxisGroup(slivers: [
            if (auth.isSignedIn) const _LikedSliver(),
            if (!ytOnly && sp.isAuthenticated)
              _SpotifyLikedSliver(withHeader: auth.isSignedIn),
          ]),
        _Tab.albums => _GridSliver<FlipAlbum>(
            provider: ytOnly ? libraryAlbumsProvider : unifiedAlbumsProvider,
            az: _az,
            title: (a) => a.title,
            empty: const MessageState(
              icon: Icons.album_rounded,
              title: 'No saved albums',
              message: 'Tap the save button on any album.',
            ),
          ),
        _Tab.artists => _GridSliver<FlipArtist>(
            provider: ytOnly ? libraryArtistsProvider : unifiedArtistsProvider,
            az: _az,
            title: (a) => a.name,
            maxExtent: 140,
            empty: const MessageState(
              icon: Icons.person_rounded,
              title: 'No artists yet',
              message: 'Subscribe to artists or save their songs.',
            ),
          ),
        _Tab.history => const _HistorySliver(),
        _Tab.downloads => const _DownloadsSliver(),
        _Tab.recognized => const RecognizedSliver(),
      });
    }
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: kBottomChrome)));

    return Scaffold(
      backgroundColor: NeuTheme.background(context),
      body: RefreshIndicator(
        color: NeuTheme.accentColor(context),
        edgeOffset: top,
        onRefresh: _refresh,
        child: CustomScrollView(
          physics:
              const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          slivers: slivers,
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) => Text(text, style: NeuTheme.label(context));
}

class _SignInCard extends StatelessWidget {
  final bool loading;
  final bool youtubeOnly;
  final VoidCallback onConnectYouTube;
  final VoidCallback onConnectSpotify;
  const _SignInCard({
    required this.loading,
    this.youtubeOnly = false,
    required this.onConnectYouTube,
    required this.onConnectSpotify,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: FadeSlideIn(
        child: NeuContainer(
          borderRadius: 30,
          padding: const EdgeInsets.fromLTRB(24, 30, 24, 26),
          distance: 8,
          child: Column(
            children: [
              NeuContainer(
                width: 76,
                height: 76,
                borderRadius: 38,
                isInset: true,
                child: Icon(Icons.library_music_rounded,
                    size: 34, color: NeuTheme.accentColor(context)),
              ),
              const SizedBox(height: 20),
              Text('YOUR MUSIC, EVERYWHERE',
                  textAlign: TextAlign.center,
                  style: NeuTheme.display(context, size: 15)),
              const SizedBox(height: 10),
              Text(
                'Connect YouTube Music, Spotify, or both, for your playlists, likes, '
                'saved albums and a Home made for you.',
                textAlign: TextAlign.center,
                style: NeuTheme.caption(context, size: 14).copyWith(height: 1.5),
              ),
              const SizedBox(height: 22),
              for (final (source, onTap) in [
                (FlipSource.youtube, onConnectYouTube),
                if (!youtubeOnly) (FlipSource.spotify, onConnectSpotify),
              ]) ...[
                NeuButton(
                  onPressed: loading ? null : onTap,
                  borderRadius: 26,
                  expanded: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ServiceLogo(source: source, size: 22),
                      const SizedBox(width: 12),
                      Text('Connect ${sourceName(source)}'),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaylistsSliver extends ConsumerWidget {
  final ProviderListenable<AsyncValue<List<FlipPlaylist>>> provider;
  final bool az;

  final VoidCallback? onNew;
  const _PlaylistsSliver({
    required this.provider,
    required this.az,
    required this.onNew,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(provider);
    final lead = onNew == null ? 0 : 1;
    return async.when(
      loading: () => const SliverSkeletonGrid(),
      error: (e, _) => SliverToBoxAdapter(
        child: MessageState.error(onAction: () {
          ref.invalidate(libraryPlaylistsProvider);
          ref.invalidate(spotifyPlaylistsProvider);
        }),
      ),
      data: (list) {
        final items = [...list];
        if (az) items.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 200,
              mainAxisSpacing: 22,
              crossAxisSpacing: 18,
              childAspectRatio: 0.7,
            ),
            itemCount: items.length + lead,
            itemBuilder: (c, i) {
              if (i < lead) return _NewPlaylistTile(onTap: onNew!);
              return FadeSlideIn(
                index: i,
                child: LayoutBuilder(
                  builder: (c, box) =>
                      MediaCard(item: items[i - lead], width: box.maxWidth, exactWidth: true),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _NewPlaylistTile extends StatelessWidget {
  final VoidCallback onTap;
  const _NewPlaylistTile({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NeuContainer(
            width: w,
            height: w,
            borderRadius: 20,
            isInset: true,
            onTap: onTap,
            child: Center(
              child: NeuContainer(
                width: 64,
                height: 64,
                borderRadius: 32,
                color: NeuTheme.accentColor(context),
                child: Icon(Icons.add_rounded,
                    size: 32, color: NeuTheme.onAccentColor(context)),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text('New playlist',
                style: NeuTheme.body(context, size: 13.5, weight: FontWeight.w600)),
          ),
        ],
      );
    });
  }
}

class _LikedSliver extends ConsumerWidget {
  const _LikedSliver();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(effectiveLikedSongsProvider);
    return async.when(
      loading: () => const SliverToBoxAdapter(child: SkeletonTrackList()),
      error: (e, _) => SliverToBoxAdapter(
        child: MessageState.error(onAction: () => ref.invalidate(likedSongsProvider)),
      ),
      data: (tracks) {
        if (tracks.isEmpty) {
          return const SliverToBoxAdapter(
            child: MessageState(
              icon: Icons.favorite_border_rounded,
              title: 'No liked songs yet',
              message: 'Tap the heart on any song.',
            ),
          );
        }
        final player = ref.read(playerProvider.notifier);
        return SliverMainAxisGroup(slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text('${tracks.length} songs',
                        style: NeuTheme.caption(context, size: 13)),
                  ),
                  NeuIconButton(
                    icon: Icons.shuffle_rounded,
                    size: 46,
                    iconColor: NeuTheme.accentColor(context),
                    onPressed: () => player.playCollection(tracks, shuffle: true),
                  ),
                  const SizedBox(width: 14),
                  NeuIconButton(
                    icon: Icons.play_arrow_rounded,
                    size: 54,
                    isAccent: true,
                    onPressed: () => player.playCollection(tracks),
                  ),
                ],
              ),
            ),
          ),
          SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (c, i) => FadeSlideIn(
              index: i,
              child: TrackTile(
                track: tracks[i],
                onTap: () => player.playCollection(tracks, startIndex: i),
              ),
            ),
          ),
        ]);
      },
    );
  }
}

class _SpotifyLikedSliver extends ConsumerWidget {
  final bool withHeader;
  const _SpotifyLikedSliver({required this.withHeader});

  static const _preview = 50;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(spotifySavedTracksProvider);
    return async.when(
      loading: () => const SliverToBoxAdapter(child: SkeletonTrackList(count: 4)),
      error: (e, _) => SliverToBoxAdapter(
        child: MessageState.error(onAction: () => ref.invalidate(spotifySavedTracksProvider)),
      ),
      data: (tracks) {
        if (tracks.isEmpty) {
          return SliverToBoxAdapter(
            child: withHeader
                ? const SizedBox.shrink()
                : const MessageState(
                    icon: Icons.favorite_border_rounded,
                    title: 'No liked songs on Spotify',
                    message: 'Songs you like on Spotify show up here.',
                  ),
          );
        }
        final player = ref.read(playerProvider.notifier);
        final shown = tracks.take(_preview).toList();
        return SliverMainAxisGroup(slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, withHeader ? 26 : 0, 20, 10),
              child: Row(
                children: [
                  const ServiceLogo(source: FlipSource.spotify, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('${tracks.length} liked on Spotify',
                        style: NeuTheme.caption(context, size: 13)),
                  ),
                  NeuIconButton(
                    icon: Icons.shuffle_rounded,
                    size: 46,
                    iconColor: NeuTheme.accentColor(context),
                    onPressed: () => player.playCollection(tracks, shuffle: true),
                  ),
                  const SizedBox(width: 14),
                  NeuIconButton(
                    icon: Icons.play_arrow_rounded,
                    size: 54,
                    isAccent: true,
                    onPressed: () => player.playCollection(tracks),
                  ),
                ],
              ),
            ),
          ),
          SliverList.builder(
            itemCount: shown.length,
            itemBuilder: (c, i) => FadeSlideIn(
              index: i < 12 ? i : 0,
              child: TrackTile(
                track: shown[i],
                onTap: () => player.playCollection(tracks, startIndex: i),
              ),
            ),
          ),
          if (tracks.length > shown.length)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: NeuButton(
                  expanded: true,
                  borderRadius: 22,
                  onPressed: () => AppRouter.router.push('/spotify/liked/me'),
                  child: Text('See all ${tracks.length}'),
                ),
              ),
            ),
        ]);
      },
    );
  }
}

class _GridSliver<T extends Object> extends ConsumerWidget {
  final ProviderListenable<AsyncValue<List<T>>> provider;
  final bool az;
  final String Function(T) title;
  final Widget empty;
  final double maxExtent;

  const _GridSliver({
    required this.provider,
    required this.az,
    required this.title,
    required this.empty,
    this.maxExtent = 200,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(provider);
    return async.when(
      loading: () => SliverSkeletonGrid(
        maxExtent: maxExtent,
        aspectRatio: maxExtent < 160 ? 0.64 : 0.68,
        circle: T == FlipArtist,
      ),
      error: (e, _) => SliverToBoxAdapter(child: MessageState.error(onAction: () {})),
      data: (list) {
        if (list.isEmpty) return SliverToBoxAdapter(child: empty);
        final items = [...list];
        if (az) items.sort((a, b) => title(a).toLowerCase().compareTo(title(b).toLowerCase()));
        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: maxExtent,
              mainAxisSpacing: 22,
              crossAxisSpacing: 18,
              childAspectRatio: maxExtent < 160 ? 0.64 : 0.68,
            ),
            itemCount: items.length,
            itemBuilder: (c, i) => FadeSlideIn(
              index: i,
              child: LayoutBuilder(
                builder: (c, box) =>
                    MediaCard(item: items[i], width: box.maxWidth, exactWidth: true),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SpotifyLibrarySliver extends ConsumerWidget {
  final bool az;
  final bool connected;
  final bool loadingAuth;
  final VoidCallback onConnect;

  const _SpotifyLibrarySliver({
    required this.az,
    required this.connected,
    required this.loadingAuth,
    required this.onConnect,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!connected) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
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
                    child: const Center(
                      child: ServiceLogo(source: FlipSource.spotify, size: 40),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text('CONNECT SPOTIFY',
                      textAlign: TextAlign.center,
                      style: NeuTheme.display(context, size: 15)),
                  const SizedBox(height: 10),
                  Text(
                    'Connect Spotify to see your saved playlists, followed artists, and liked music here.',
                    textAlign: TextAlign.center,
                    style: NeuTheme.caption(context, size: 14)
                        .copyWith(height: 1.5),
                  ),
                  const SizedBox(height: 20),
                  NeuButton.accent(
                    borderRadius: 26,
                    onPressed: loadingAuth ? null : onConnect,
                    child: const Text('Connect Spotify'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final playlistsAsync = ref.watch(spotifyPlaylistsProvider);
    final albumsAsync = ref.watch(spotifySavedAlbumsProvider);
    final artistsAsync = ref.watch(spotifyFollowedArtistsProvider);

    return SliverMainAxisGroup(
      slivers: [
        // Saved Spotify playlists
        SliverToBoxAdapter(
          child: playlistsAsync.when(
            loading: () => const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(title: 'Saved playlists', strapline: 'Spotify'),
                SkeletonCardRow(),
              ],
            ),
            error: (_, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(title: 'Saved playlists', strapline: 'Spotify'),
                MessageState.error(
                  message: "Couldn't load Spotify playlists.",
                  onAction: () => ref.invalidate(spotifyPlaylistsProvider),
                ),
              ],
            ),
            data: (list) {
              if (list.isEmpty) return const SizedBox.shrink();
              final items = [...list];
              if (az) {
                items.sort((a, b) =>
                    a.title.toLowerCase().compareTo(b.title.toLowerCase()));
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionHeader(
                      title: 'Saved playlists',
                      strapline: '${items.length} playlists',
                      onMore: () =>
                          AppRouter.router.push('/spotify/library/playlists'),
                    ),
                    MediaCardRow(items: items),
                  ],
                ),
              );
            },
          ),
        ),

        // Saved Spotify albums
        SliverToBoxAdapter(
          child: albumsAsync.when(
            loading: () => const SizedBox.shrink(),
            error: (_, _) => const SizedBox.shrink(),
            data: (list) {
              if (list.isEmpty) return const SizedBox.shrink();
              final items = [...list];
              if (az) {
                items.sort((a, b) =>
                    a.title.toLowerCase().compareTo(b.title.toLowerCase()));
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionHeader(
                      title: 'Saved albums',
                      strapline: '${items.length} albums',
                      onMore: () =>
                          AppRouter.router.push('/spotify/library/albums'),
                    ),
                    MediaCardRow(items: items),
                  ],
                ),
              );
            },
          ),
        ),

        // Saved and followed Spotify artists
        SliverToBoxAdapter(
          child: artistsAsync.when(
            loading: () => const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(title: 'Artists', strapline: 'Spotify'),
                SkeletonCardRow(circle: true, cardWidth: 124),
              ],
            ),
            error: (_, _) => const SizedBox.shrink(),
            data: (list) {
              if (list.isEmpty) return const SizedBox.shrink();
              final items = [...list];
              if (az) {
                items.sort((a, b) =>
                    a.name.toLowerCase().compareTo(b.name.toLowerCase()));
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionHeader(
                      title: 'Artists',
                      strapline: '${items.length} artists',
                      onMore: () =>
                          AppRouter.router.push('/spotify/library/artists'),
                    ),
                    MediaCardRow(items: items, cardWidth: 124),
                  ],
                ),
              );
            },
          ),
        ),

        // Liked music on Spotify
        SliverToBoxAdapter(
          child: SectionHeader(
            title: 'Liked music',
            strapline: 'Spotify',
            onMore: () => AppRouter.router.push('/spotify/liked/me'),
          ),
        ),
        const _SpotifyLikedSliver(withHeader: false),
      ],
    );
  }
}

/// What was played lately: on this device, and in the YouTube Music account.
class _HistorySliver extends ConsumerWidget {
  const _HistorySliver();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(authProvider.select((s) => s.isSignedIn));
    final here = ref.watch(recentSongsProvider);
    final account = signedIn ? ref.watch(listenHistoryProvider) : null;
    final player = ref.read(playerProvider.notifier);

    Widget title(String text) => SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
            child: _Label(text),
          ),
        );
    Widget songs(List<FlipTrack> tracks) => SliverList.builder(
          itemCount: tracks.length,
          itemBuilder: (c, i) => TrackTile(
            track: tracks[i],
            onTap: () => player.playCollection(tracks, startIndex: i),
          ),
        );

    if (here.isEmpty && (account == null || (account.valueOrNull?.isEmpty ?? false))) {
      return const SliverToBoxAdapter(
        child: MessageState(
          icon: Icons.history_rounded,
          title: 'Nothing played yet',
          message: 'Songs you play show up here.',
        ),
      );
    }
    return SliverMainAxisGroup(slivers: [
      if (here.isNotEmpty) ...[
        title('ON THIS ${deviceNoun.toUpperCase()}'),
        songs(account == null ? here : here.take(10).toList()),
      ],
      if (account != null) ...[
        if (here.isNotEmpty) const SliverToBoxAdapter(child: SizedBox(height: 22)),
        title('YOUTUBE MUSIC'),
        account.when(
          loading: () => const SliverToBoxAdapter(child: SkeletonTrackList()),
          error: (e, _) => SliverToBoxAdapter(
            child: MessageState.error(onAction: () => ref.invalidate(listenHistoryProvider)),
          ),
          data: songs,
        ),
      ],
    ]);
  }
}

class _DownloadsSliver extends ConsumerWidget {
  const _DownloadsSliver();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(downloadedTracksProvider);
    final active = ref.watch(downloadProvider.select((m) => m.values.any((s) => s.listed)));
    final list = async.when(
      loading: () => const SliverToBoxAdapter(child: SkeletonTrackList(count: 3)),
      error: (e, _) => const SliverToBoxAdapter(child: SizedBox.shrink()),
      data: (tracks) {
        if (tracks.isEmpty && active) {
          return const SliverToBoxAdapter(child: SizedBox.shrink());
        }
        if (tracks.isEmpty) {
          return const SliverToBoxAdapter(
            child: MessageState(
              icon: Icons.download_rounded,
              title: 'No downloads',
              message: 'Download songs, albums or playlists to listen offline.',
            ),
          );
        }
        final player = ref.read(playerProvider.notifier);
        return SliverMainAxisGroup(slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Row(
                children: [
                  Icon(Icons.offline_pin_rounded,
                      size: 18, color: NeuTheme.accentColor(context)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('${tracks.length} songs available offline',
                        style: NeuTheme.caption(context, size: 13)),
                  ),
                  NeuIconButton(
                    icon: Icons.shuffle_rounded,
                    size: 46,
                    iconColor: NeuTheme.accentColor(context),
                    tooltip: 'Shuffle',
                    onPressed: () => player.playCollection(tracks, shuffle: true),
                  ),
                  const SizedBox(width: 14),
                  NeuIconButton(
                    icon: Icons.play_arrow_rounded,
                    size: 50,
                    isAccent: true,
                    onPressed: () => player.playCollection(tracks),
                  ),
                ],
              ),
            ),
          ),
          SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (c, i) => Dismissible(
              key: ValueKey('dl-${tracks[i].id}'),
              direction: DismissDirection.endToStart,
              onDismissed: (_) {
                ref.read(downloadProvider.notifier).toggleDownload(tracks[i]);
                showToast(context, 'Download removed', icon: Icons.download_rounded);
              },
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 28),
                child: Icon(Icons.delete_outline_rounded, color: NeuTheme.error),
              ),
              child: TrackTile(
                track: tracks[i],
                onTap: () => player.playCollection(tracks, startIndex: i),
              ),
            ),
          ),
        ]);
      },
    );
    return SliverMainAxisGroup(slivers: [
      if (active) const DownloadQueueSliver(),
      list,
    ]);
  }
}
