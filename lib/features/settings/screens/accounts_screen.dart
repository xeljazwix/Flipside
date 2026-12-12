import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/auth_service.dart';
import '../../../core/auth/spotify_auth_notifier.dart';
import '../../../core/models/music_models.dart';
import '../../../core/networking/app_router.dart';
import '../../../core/theme/neumorphic_theme.dart';
import '../../../core/ui/kit/artwork.dart';
import '../../../core/ui/kit/detail_scaffold.dart';
import '../../../core/ui/kit/motion.dart';
import '../../../core/ui/kit/source_badge.dart';
import '../../../core/ui/kit/toast.dart';
import '../../../core/ui/widgets/neu_button.dart';
import '../../../core/ui/widgets/neu_container.dart';
import '../../auth/connect_flows.dart';

class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = MediaQuery.paddingOf(context).top;
    final yt = ref.watch(authProvider);
    final sp = ref.watch(spotifyAuthProvider);

    return DetailScaffold(
      title: 'Accounts',
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, top + 70, 20, 22),
            child: Text('ACCOUNTS', style: NeuTheme.display(context, size: 26)),
          ),
        ),
        SliverToBoxAdapter(
          child: FadeSlideIn(
            child: _AccountRow(
              source: FlipSource.youtube,
              connected: yt.isSignedIn,
              loading: yt.isLoading,
              name: yt.accountName,
              detail: yt.accountEmail ?? yt.accountHandle,
              photoUrl: yt.accountPhotoUrl,
              status: yt.isUnverified ? 'Offline — not verified yet' : null,
              blurb: 'Your playlists, likes, saved albums and a Home made for you.',
              onConnect: () => connectYouTube(context, ref),
              onDisconnect: () async {
                final ok = await _confirm(context, 'Disconnect YouTube Music?',
                    'Your YouTube library will be hidden until you connect again.');
                if (ok != true) return;
                await ref.read(authProvider.notifier).signOut();
                if (context.mounted) showToast(context, 'YouTube Music disconnected');
              },
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 18)),
        SliverToBoxAdapter(
          child: FadeSlideIn(
            index: 1,
            child: _AccountRow(
              source: FlipSource.spotify,
              connected: sp.isAuthenticated,
              loading: sp.isLoading,
              name: sp.accountName,
              detail: null,
              photoUrl: sp.accountProfileUrl,
              status: sp.isUnverified
                  ? 'Offline — not verified yet'
                  : (!sp.isAuthenticated ? sp.error : null),
              blurb: 'Your Spotify playlists, liked songs, and Home feed. '
                  'Songs play through their YouTube Music match.',
              onConnect: () => connectSpotify(context, ref),
              onDisconnect: () async {
                final ok = await _confirm(context, 'Disconnect Spotify?',
                    'Your Spotify library will be hidden until you connect again.');
                if (ok != true) return;
                await ref.read(spotifyAuthProvider.notifier).signOut();
                if (context.mounted) showToast(context, 'Spotify disconnected');
              },
              extra: !sp.isAuthenticated
                  ? _TextLink(
                      label: 'Enter sp_dc token manually',
                      onTap: () async {
                        final ok = await showSpotifyManualEntry(context, ref);
                        if (ok == true && context.mounted) {
                          showToast(context, 'Spotify connected',
                              icon: Icons.check_circle_rounded);
                        }
                      },
                    )
                  : null,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 26, 24, 0),
            child: Text(
              'With both connected, switch between them at the top of Home. '
              'Your library shows both, each item marked with where it comes from.',
              style: NeuTheme.caption(context, size: 12.5).copyWith(height: 1.45),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: kBottomChrome)),
      ],
    );
  }

  static Future<bool?> _confirm(BuildContext context, String title, String body) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NeuTheme.background(ctx),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Text(title, style: NeuTheme.display(ctx, size: 16)),
        content: Text(body, style: NeuTheme.body(ctx)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Disconnect', style: TextStyle(color: NeuTheme.error)),
          ),
        ],
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  final FlipSource source;
  final bool connected;
  final bool loading;
  final String? name;
  final String? detail;
  final String? photoUrl;
  final String? status;
  final String blurb;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;
  final Widget? extra;

  const _AccountRow({
    required this.source,
    required this.connected,
    required this.loading,
    required this.blurb,
    required this.onConnect,
    required this.onDisconnect,
    this.name,
    this.detail,
    this.photoUrl,
    this.status,
    this.extra,
  });

  @override
  Widget build(BuildContext context) {
    final avatar = connected && photoUrl != null
        ? Stack(
            clipBehavior: Clip.none,
            children: [
              Artwork.square(photoUrl, size: 54, circle: true, placeholderIcon: Icons.person_rounded),
              Positioned(
                right: -4,
                bottom: -4,
                child: SourceBadge(source: source, size: 18, always: true),
              ),
            ],
          )
        : ServiceLogo(source: source, size: 54, muted: !connected);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: NeuContainer(
        borderRadius: 28,
        distance: 7,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                NeuContainer(
                  borderRadius: 34,
                  padding: const EdgeInsets.all(4),
                  child: avatar,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(sourceName(source).toUpperCase(),
                          style: NeuTheme.label(context).copyWith(letterSpacing: 1.6)),
                      const SizedBox(height: 4),
                      Text(
                        connected ? (name ?? 'Connected') : 'Not connected',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NeuTheme.body(context, size: 16, weight: FontWeight.w800),
                      ),
                      if (connected && detail != null)
                        Text(detail!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NeuTheme.caption(context, size: 12.5)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (loading)
                  SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: NeuTheme.accentColor(context)),
                  )
                else if (connected)
                  NeuButton(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    borderRadius: 18,
                    textColor: NeuTheme.error,
                    onPressed: onDisconnect,
                    child: const Text('Disconnect', style: TextStyle(fontSize: 13)),
                  )
                else
                  NeuButton.accent(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    borderRadius: 18,
                    onPressed: onConnect,
                    child: const Text('Connect', style: TextStyle(fontSize: 13)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (status != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(status!,
                    style: NeuTheme.caption(context, size: 12.5)
                        .copyWith(color: connected ? null : NeuTheme.error)),
              ),
            Text(blurb, style: NeuTheme.caption(context, size: 12.5).copyWith(height: 1.4)),
            if (extra != null) ...[const SizedBox(height: 8), extra!],
          ],
        ),
      ),
    );
  }
}

class _TextLink extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _TextLink({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(label,
            style: NeuTheme.body(context,
                size: 12.5, weight: FontWeight.w700, color: NeuTheme.accentColor(context))),
      ),
    );
  }
}
