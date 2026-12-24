import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/youtube_music_service.dart';
import '../../../core/library/library_actions.dart';
import '../../../core/models/music_models.dart';
import '../../../core/networking/app_router.dart';
import '../../../core/player/player_provider.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/common.dart';
import '../../../core/ui/kit/detail_scaffold.dart';
import '../../../core/ui/kit/media_card.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/skeleton.dart';
import '../../../core/ui/kit/track_tile.dart';
import '../../../core/ui/widgets/neu_button.dart';
import '../../../core/ui/widgets/neu_container.dart';
import '../../../core/ui/widgets/neu_icon_button.dart';

class ArtistScreen extends ConsumerStatefulWidget {
  final String artistId;
  const ArtistScreen({super.key, required this.artistId});

  @override
  ConsumerState<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends ConsumerState<ArtistScreen> {
  FlipArtist? _a;
  bool _loading = true;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final a = await YouTubeMusicService.instance.getArtist(widget.artistId);
    if (!mounted) return;
    setState(() {
      _a = a;
      _loading = false;
    });
  }

  Future<void> _shuffle() async {
    final a = _a;
    if (a == null || _starting) return;
    setState(() => _starting = true);
    var tracks = a.topTracks;
    if (a.topSongsPlaylistId != null) {
      final p = await YouTubeMusicService.instance.getPlaylist(
        a.topSongsPlaylistId!,
      );
      if (p != null && p.tracks.isNotEmpty) tracks = p.tracks;
    }
    if (mounted) setState(() => _starting = false);
    ref.read(playerProvider.notifier).playCollection(tracks, shuffle: true);
  }

  Future<void> _radio() async {
    final a = _a;
    if (a == null || a.topTracks.isEmpty || _starting) return;
    setState(() => _starting = true);
    final q = await YouTubeMusicService.instance.getRadio(
      a.topTracks.first.id,
      playlistId: a.radioPlaylistId,
    );
    if (mounted) setState(() => _starting = false);
    final tracks = q.tracks.isNotEmpty ? q.tracks : a.topTracks;
    ref.read(playerProvider.notifier).playCollection(tracks);
  }

  void _seeAll(String title, FlipBrowseLink? link) {
    final a = _a;
    if (a == null || link == null) return;
    final q = Uri(
      queryParameters: {
        if (link.params != null) 'params': link.params!,
        'title': title,
        'artist': a.name,
        'artistId': a.id,
      },
    ).query;
    AppRouter.router.push('/browse/${link.browseId}?$q');
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    if (_loading) {
      return const DetailScaffold(
        title: '',
        slivers: [
          SliverToBoxAdapter(child: SkeletonArtistHeader()),
          SliverToBoxAdapter(child: SkeletonTrackList(count: 5)),
        ],
      );
    }
    if (a == null) {
      return DetailScaffold(
        title: '',
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: MessageState.error(
              onAction: () {
                setState(() => _loading = true);
                _load();
              },
            ),
          ),
        ],
      );
    }

    Widget shelf(String title, List<Object> items, {FlipBrowseLink? more}) =>
        SliverToBoxAdapter(
          child: items.isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionHeader(
                        title: title,
                        onMore: more == null
                            ? null
                            : () => _seeAll(title, more),
                      ),
                      MediaCardRow(items: items),
                    ],
                  ),
                ),
        );

    return DetailScaffold(
      title: a.name,
      onRefresh: _load,
      actions: [
        NeuIconButton(
          icon: Icons.link_rounded,
          size: 42,
          tooltip: 'Copy link',
          onPressed: () {
            Clipboard.setData(ClipboardData(text: 'https://music.youtube.com/channel/${a.id}'));
            showToast(context, 'Link copied', icon: Icons.link_rounded);
          },
        ),
      ],
      slivers: [
        // Header and action buttons share one sliver: the viewport paints
        // earlier slivers on top of later ones, so a separate sliver would
        // cut the buttons' highlight glow off under the photo.
        SliverToBoxAdapter(
          child: Column(
            children: [
              _ArtistHero(artist: a),
              FadeSlideIn(
                index: 3,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: Row(
                    children: [
                      Expanded(child: _SubscribeButton(artist: a)),
                      const SizedBox(width: 14),
                      NeuIconButton(
                        icon: Icons.shuffle_rounded,
                        size: 54,
                        iconColor: NeuTheme.accentColor(context),
                        tooltip: 'Shuffle',
                        onPressed: _starting ? null : _shuffle,
                      ),
                      const SizedBox(width: 14),
                      NeuIconButton(
                        icon: Icons.sensors_rounded,
                        size: 54,
                        isAccent: true,
                        tooltip: 'Radio',
                        onPressed: _starting ? null : _radio,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (a.topTracks.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 20),
              child: SectionHeader(
                title: 'Top songs',
                onMore: a.topSongsPlaylistId == null
                    ? null
                    : () => AppRouter.router.push(
                        '/playlist/${a.topSongsPlaylistId}',
                      ),
              ),
            ),
          ),
          SliverList.builder(
            itemCount: a.topTracks.length,
            itemBuilder: (c, i) => FadeSlideIn(
              index: i,
              child: TrackTile(
                track: a.topTracks[i],
                onTap: () => ref
                    .read(playerProvider.notifier)
                    .playCollection(a.topTracks, startIndex: i),
              ),
            ),
          ),
        ],
        shelf('Albums', a.albums, more: a.albumsLink),
        shelf('Singles & EPs', a.singles, more: a.singlesLink),
        shelf('Videos', a.videos),
        shelf('Playlists', a.playlists),
        shelf('Featured on', a.featuredOn),
        shelf('Fans might also like', a.related),
        if ((a.description ?? '').isNotEmpty || a.viewsText != null)
          SliverToBoxAdapter(child: _About(artist: a)),
      ],
    );
  }
}

class _ArtistHero extends StatelessWidget {
  final FlipArtist artist;
  const _ArtistHero({required this.artist});

  @override
  Widget build(BuildContext context) {
    final bg = NeuTheme.background(context);
    final img = upscaleThumbnail(artist.thumbnailUrl, 1080);
    final audience = [
      if (artist.monthlyAudience != null) artist.monthlyAudience!,
      if (artist.subscribers != null) artist.subscribers!,
    ].join(' • ');

    return SizedBox(
      height: 400,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (img != null)
            CachedNetworkImage(
              imageUrl: img,
              fit: BoxFit.cover,
              alignment: const Alignment(0, -0.3),
              fadeInDuration: const Duration(milliseconds: 400),
            )
          else
            Container(color: NeuTheme.surfaceVariant(context)),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  bg.withAlpha(60),
                  bg.withAlpha(0),
                  bg.withAlpha(215),
                  bg,
                  bg,
                ],
                stops: const [0, 0.32, 0.7, 0.9, 1],
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FadeSlideIn(
                  index: 1,
                  child: Text(
                    artist.name.toUpperCase(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NeuTheme.display(
                      context,
                      size: 30,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                if (audience.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  FadeSlideIn(
                    index: 2,
                    child: Text(
                      audience,
                      style: NeuTheme.body(
                        context,
                        size: 13.5,
                        weight: FontWeight.w600,
                        color: NeuTheme.accentColor(context),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SubscribeButton extends ConsumerWidget {
  final FlipArtist artist;
  const _SubscribeButton({required this.artist});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(
      isSubscribedProvider((id: artist.id, fromPage: artist.isSubscribed)),
    );
    final child = AnimatedSwitcher(
      duration: NeuTheme.animDuration,
      transitionBuilder: (c, a) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: a, child: c),
      ),
      child: Row(
        key: ValueKey(sub),
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(sub ? Icons.check_rounded : Icons.add_rounded),
          const SizedBox(width: 8),
          Text(sub ? 'Subscribed' : 'Subscribe'),
        ],
      ),
    );
    Future<void> toggle() async {
      if (!YouTubeMusicService.instance.isAuthenticated) {
        showToast(context, 'Sign in from Library to subscribe');
        return;
      }
      final r = await ref
          .read(libraryActionsProvider.notifier)
          .toggleSubscribed(artist, currentlySubscribed: sub);
      if (!context.mounted) return;
      showToast(
        context,
        r == null
            ? "Couldn't update subscription"
            : r
            ? 'Subscribed to ${artist.name}'
            : 'Unsubscribed',
        icon: r == true ? Icons.notifications_active_rounded : null,
      );
    }

    // One button that sinks in while subscribed, so the change animates
    // like a toggle being pressed.
    return NeuButton.accent(
      onPressed: toggle,
      isHeld: sub,
      borderRadius: 27,
      height: 54,
      child: child,
    );
  }
}

class _About extends StatelessWidget {
  final FlipArtist artist;
  const _About({required this.artist});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 32, 20, 0),
      child: NeuContainer(
        borderRadius: 24,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ABOUT', style: NeuTheme.label(context)),
            const SizedBox(height: 12),
            if (artist.viewsText != null)
              Text(
                artist.viewsText!,
                style: NeuTheme.body(
                  context,
                  size: 15,
                  weight: FontWeight.w700,
                ),
              ),
            if (artist.description != null) ...[
              const SizedBox(height: 10),
              _LeftExpandable(artist.description!),
            ],
          ],
        ),
      ),
    );
  }
}

class _LeftExpandable extends StatefulWidget {
  final String text;
  const _LeftExpandable(this.text);

  @override
  State<_LeftExpandable> createState() => _LeftExpandableState();
}

class _LeftExpandableState extends State<_LeftExpandable> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => setState(() => _open = !_open),
      child: AnimatedSize(
        duration: NeuTheme.animDuration,
        alignment: Alignment.topCenter,
        child: Text(
          widget.text,
          maxLines: _open ? null : 5,
          overflow: _open ? TextOverflow.visible : TextOverflow.ellipsis,
          style: NeuTheme.caption(context, size: 13.5).copyWith(height: 1.55),
        ),
      ),
    );
  }
}
