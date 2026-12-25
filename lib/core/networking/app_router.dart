import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/about/about_screen.dart';
import '../../features/about/credits_screen.dart';
import '../../features/about/privacy_screen.dart';
import '../../features/about/report_screen.dart';
import '../../features/about/updates_screen.dart';
import '../../features/album/screens/album_screen.dart';
import '../../features/artist/screens/artist_screen.dart';
import '../../features/browse/browse_screen.dart';
import '../../features/home/screens/home_screen.dart';
import '../../features/library/screens/library_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/playlist/screens/playlist_screen.dart';
import '../../features/search/screens/search_screen.dart';
import '../../features/recap/recap_screen.dart';
import '../../features/settings/screens/accounts_screen.dart';
import '../../features/settings/screens/equalizer_screen.dart';
import '../../features/settings/screens/player_editor_screen.dart';
import '../../features/spotify/spotify_collection_screen.dart';
import '../../features/spotify/spotify_library_list_screen.dart';
import '../../features/settings/screens/settings_screen.dart';
import '../../features/sonar/screens/sonar_screen.dart';
import '../onboarding/onboarding.dart';
import '../support/issue_report.dart';
import '../support/platform.dart';
import '../theme/neumorphic_theme.dart';
import '../ui/kit/page_motion.dart';
import '../ui/widgets/global_player_overlay.dart';

/// Space the floating nav bar and mini player take at the bottom of every
/// page. Scrollables add this as bottom padding.
const double kBottomChrome = 190;

class AppRouter {
  static const String home = '/home';
  static const String search = '/search';
  static const String library = '/library';

  /// Sonar, the assistant: a fourth tab, reached from the orb detached to
  /// the right of the nav.
  static const String sonar = '/sonar';
  static const String settings = '/settings';
  static const String equalizer = '/equalizer';
  static const String accounts = '/accounts';
  static const String about = '/settings/about';
  static const String report = '/settings/report';
  static const String updates = '/settings/updates';
  static const String credits = '/settings/credits';
  static const String privacy = '/settings/privacy';
  static const String playerEditor = '/settings/player-editor';

  /// Weekly, monthly and yearly listening recaps.
  static const String recap = '/recap';

  /// The first-launch onboarding, outside the shell (no nav or player).
  static const String welcome = '/welcome';

  /// Key of the router's root navigator.
  ///
  /// The player overlay (`GlobalPlayerOverlay`) is built *above* the router
  /// by `MaterialApp.router(builder:)`, so widgets inside it have no
  /// Navigator or GoRouter ancestor. They must open sheets/dialogs with
  /// [navigatorContext] and navigate with [router] directly.
  static final GlobalKey<NavigatorState> rootNavigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'root');

  /// A context under the root navigator, for sheets opened from the overlay.
  static BuildContext? get navigatorContext => rootNavigatorKey.currentContext;

  /// Navigator of the shell (pushed pages: album, artist, settings...).
  /// The player overlay sits above it, so it reaches the shell through this
  /// key.
  static final GlobalKey<NavigatorState> shellNavigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'shell');

  static const _tabs = [home, search, library, sonar];

  /// The tab under whatever is open (a pushed page keeps its tab).
  static int currentTab = 0;

  /// Tabs visited before [currentTab], so back returns to where you came
  /// from instead of leaving the app.
  static final List<int> _tabHistory = [];

  static void selectTab(int i) {
    if (i != currentTab) {
      _tabHistory.add(currentTab);
      if (_tabHistory.length > 12) _tabHistory.removeAt(0);
    }
    router.go(_tabs[i]);
  }

  /// Back, one step at a time, undoing the most recent thing first:
  /// a page pushed over the tab, then the previous tab. False when there
  /// is nothing left (the app should leave).
  static bool back() {
    final shell = shellNavigatorKey.currentState;
    if (router.canPop()) {
      router.pop();
      return true;
    }
    // A route pushed straight onto the shell navigator (login screen...).
    if (shell != null && shell.canPop()) {
      shell.maybePop();
      return true;
    }
    if (_tabHistory.isNotEmpty) {
      router.go(_tabs[_tabHistory.removeLast()]);
      return true;
    }
    if (currentTab != 0) {
      router.go(home);
      return true;
    }
    return false;
  }

  static Page<void> _tab(GoRouterState s, Widget child) => PageMotion.tab(s, child);

  static Page<void> _detail(GoRouterState s, Widget child) => PageMotion.lift(s, child);

  static final GoRouter router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: Onboarding.pending ? welcome : home,
    routes: [
      GoRoute(path: welcome, pageBuilder: (c, s) => _detail(s, const OnboardingScreen())),
      ShellRoute(
        navigatorKey: shellNavigatorKey,
        builder: (context, state, child) => MainNavigation(child: child),
        routes: [
          GoRoute(path: home, pageBuilder: (c, s) => _tab(s, const HomeScreen())),
          GoRoute(path: search, pageBuilder: (c, s) => _tab(s, const SearchScreen())),
          GoRoute(path: library, pageBuilder: (c, s) => _tab(s, const LibraryScreen())),
          GoRoute(path: sonar, pageBuilder: (c, s) => _tab(s, const SonarScreen())),
          GoRoute(
            path: settings,
            pageBuilder: (c, s) => _detail(s, const SettingsScreen()),
          ),
          GoRoute(
            path: about,
            pageBuilder: (c, s) => _detail(s, const AboutScreen()),
          ),
          GoRoute(
            path: updates,
            pageBuilder: (c, s) => _detail(s, const UpdatesScreen()),
          ),
          GoRoute(
            path: credits,
            pageBuilder: (c, s) => _detail(s, const CreditsScreen()),
          ),
          GoRoute(
            path: privacy,
            pageBuilder: (c, s) => _detail(s, const PrivacyScreen()),
          ),
          GoRoute(
            path: playerEditor,
            pageBuilder: (c, s) => _detail(s, const PlayerEditorScreen()),
          ),
          GoRoute(
            path: report,
            pageBuilder: (c, s) => _detail(
              s,
              ReportScreen(
                kind: s.uri.queryParameters['kind'] == 'feedback'
                    ? ReportKind.feedback
                    : ReportKind.bug,
              ),
            ),
          ),
          GoRoute(
            path: '$settings/:section',
            pageBuilder: (c, s) =>
                _detail(s, SettingsScreen(section: s.pathParameters['section'])),
          ),
          GoRoute(
            path: equalizer,
            pageBuilder: (c, s) => _detail(s, const EqualizerScreen()),
          ),
          GoRoute(
            path: recap,
            pageBuilder: (c, s) => _detail(s, const RecapScreen()),
          ),
          GoRoute(
            path: accounts,
            pageBuilder: (c, s) => _detail(s, const AccountsScreen()),
          ),
          // Spotify library "Show all" pages (playlists, artists, albums).
          GoRoute(
            path: '/spotify/library/:section',
            pageBuilder: (c, s) => _detail(
              s,
              SpotifyLibraryListScreen(
                section: SpotifyLibrarySection.parse(s.pathParameters['section']),
              ),
            ),
          ),
          // Spotify playlists, albums and Liked Songs ('liked/me').
          GoRoute(
            path: '/spotify/:kind/:id',
            pageBuilder: (c, s) => _detail(
              s,
              SpotifyCollectionScreen(
                kind: SpotifyCollectionKind.parse(s.pathParameters['kind']),
                id: s.pathParameters['id'] ?? '',
              ),
            ),
          ),
          GoRoute(
            path: '/artist/:id',
            pageBuilder: (c, s) =>
                _detail(s, ArtistScreen(artistId: s.pathParameters['id'] ?? '')),
          ),
          GoRoute(
            path: '/album/:id',
            pageBuilder: (c, s) =>
                _detail(s, AlbumScreen(albumId: s.pathParameters['id'] ?? '')),
          ),
          GoRoute(
            path: '/playlist/:id',
            pageBuilder: (c, s) =>
                _detail(s, PlaylistScreen(playlistId: s.pathParameters['id'] ?? '')),
          ),
          GoRoute(
            path: '/browse/:id',
            pageBuilder: (c, s) => _detail(
              s,
              BrowseScreen(
                browseId: s.pathParameters['id'] ?? '',
                params: s.uri.queryParameters['params'],
                title: s.uri.queryParameters['title'] ?? 'Browse',
                artistName: s.uri.queryParameters['artist'],
                artistId: s.uri.queryParameters['artistId'],
              ),
            ),
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(child: Text('Page not found: ${state.uri}')),
    ),
  );
}

/// Goes back when a finger is dragged in from the left edge.
class _EdgeSwipeBack extends StatefulWidget {
  const _EdgeSwipeBack();

  @override
  State<_EdgeSwipeBack> createState() => _EdgeSwipeBackState();
}

class _EdgeSwipeBackState extends State<_EdgeSwipeBack> {
  double _dx = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => _dx = 0,
        onHorizontalDragUpdate: (d) => _dx += d.delta.dx,
        onHorizontalDragEnd: (d) {
          final flung = (d.primaryVelocity ?? 0) > 350 && _dx > 12;
          if (flung || _dx > MediaQuery.sizeOf(context).width * 0.3) AppRouter.back();
        },
      );
}

/// Shell: the page, the floating navigation pill and the player overlay in
/// one stack. Everything here sits below the root navigator's popup layer,
/// so sheets/dialogs opened from the player draw on top of it.
class MainNavigation extends ConsumerWidget {
  final Widget child;

  const MainNavigation({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Rebuilt on every route change, pushes included.
    return ListenableBuilder(
      listenable: AppRouter.router.routerDelegate,
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final location = GoRouterState.of(context).uri.toString();
    // The page on top. Pages opened with `push` (Settings from the profile
    // picture, an album from a list) do not change the shell's own
    // location, so it is read from the router.
    final matches = AppRouter.router.routerDelegate.currentConfiguration;
    final top = matches.isNotEmpty ? matches.last.matchedLocation : location;
    final index = location.startsWith(AppRouter.search)
        ? 1
        : location.startsWith(AppRouter.library)
            ? 2
            : location.startsWith(AppRouter.home)
                ? 0
                : location.startsWith(AppRouter.sonar)
                    ? 3
                    : -1;
    if (index >= 0) AppRouter.currentTab = index;
    void onTap(int i) {
      final target = AppRouter._tabs[i];
      if (location != target) AppRouter.selectTab(i);
    }

    return Scaffold(
      backgroundColor: NeuTheme.background(context),
      resizeToAvoidBottomInset: false,
      // Glass in the shell (the player chrome, page top bars) shares one
      // backdrop capture.
      body: BackdropGroup(
        child: Stack(
          children: [
            Positioned.fill(
              // Not drawn (and its animations paused) while the open
              // player covers it; it stays mounted, so nothing reloads.
              child: ValueListenableBuilder<bool>(
                valueListenable: playerCovers,
                builder: (context, covers, page) => Offstage(
                  offstage: covers,
                  child: TickerMode(enabled: !covers, child: page!),
                ),
                child: NotificationListener<ScrollNotification>(
                  onNotification: onPageScroll,
                  child: child,
                ),
              ),
            ),
            // iPhones have no back button: a swipe from the left edge.
            if (onIPhone && (index < 0 || top != AppRouter._tabs[index]))
              const Positioned(left: 0, top: 0, bottom: 0, width: 22, child: _EdgeSwipeBack()),
            Positioned.fill(
              child: GlobalPlayerOverlay(
                navIndex: index,
                onNavTap: onTap,
                location: top,
                // Settings and the pages opened from it have no nav.
                hideNav: top.startsWith(AppRouter.settings) ||
                    top.startsWith(AppRouter.accounts) ||
                    top.startsWith(AppRouter.equalizer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
