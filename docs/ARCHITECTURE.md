# Architecture

This document explains how Flipside is put together: where the code lives,
how a song gets from YouTube Music to the speaker, and which parts talk to
which outside services. Read it before making a larger change.

Flipside has no backend. The app talks directly to YouTube Music's InnerTube
API and, when the user connects an account, to Spotify. Android is the main
target; the other platform folders are Flutter boilerplate.

## Project layout

```
lib/
  main.dart              App entry point and startup order
  core/                  Shared infrastructure, no screens
    api/                 YouTube Music, streams, Spotify, JioSaavn, lyrics, artwork
    auth/                YouTube and Spotify sessions
    backup/              Settings backup and restore
    debug/               In-app log used by bug reports (AppLog)
    files/               Opening and saving text files through the system picker
    library/             Optimistic likes, saves and subscriptions
    models/              Flip* data models shared by every screen
    networking/          go_router routes (AppRouter)
    player/              Playback engine, effects, lyrics state, sleep timer
    recognize/           Song recognition (Shazam signature and client)
    search/              Fuzzy matching for local search
    sonar/               The Sonar AI assistant: providers, tools, chat storage
    sources/             Home feed source switch (YouTube, Spotify or both)
    support/             App and device info, bug report links, contributors
    theme/               NeuTheme, appearance settings, app icon variants
    ui/                  The UI kit (neumorphic, glass and liquid glass widgets)
      kit/               Reusable building blocks for pages
      widgets/           App chrome: player overlay, mini player, nav, base controls
  features/              One folder per screen area
    about/               About page, bug report and feedback
    album/ artist/ playlist/ browse/   Collection pages
    home/                Home feed
    search/              Search screen and search history
    library/             Library tabs and the merged YouTube + Spotify lists
    player/              Full player content, lyrics widgets, sleep timer sheet
    sonar/               Sonar chat screen and its cards, sheets and messages
    recognize/           Recognition page and the Recognized list
    settings/            Settings, accounts, equalizer
    spotify/             Spotify library and collection pages
    auth/                WebView login flows for YouTube and Spotify
android/app/src/main/kotlin/com/flipside/flipside/
                         Native code reached through method channels
test/                    Pure Dart unit tests (plus opt-in live tests)
docs/                    This file and the roadmap
.github/ISSUE_TEMPLATE/  Bug report and feedback issue forms
.github/FUNDING.yml      GitHub Sponsors button
docs/branding/           README banners
docs/screenshots/        README screenshots
brand/                   Logo and icon sources
```

Rule of thumb: code that more than one screen needs goes in `core/`. A
screen and the providers only it uses go in `features/<area>/`.

## State and navigation

- State management is Riverpod 2 with `StateNotifier`, `StateNotifierProvider`
  and `FutureProvider`. The code generation API is not used.
- Navigation is `go_router`. Routes are defined in
  `core/networking/app_router.dart`: a `ShellRoute` for the four tabs (Home,
  Search, Library, Sonar) plus settings, accounts, equalizer and the
  collection pages (`/artist/:id`, `/album/:id`, `/playlist/:id`,
  `/browse/:id`, `/spotify/:kind/:id`). Every page lives inside the shell,
  so the nav bar and mini player stay visible.

## Startup

`main.dart` initializes, in order:

1. `Onboarding.check()`, before anything else writes settings (see below).
2. `LiquidGlassWidgets.initialize` (disk I/O only).
3. `YouTubeMusicService`.
4. `AudioService`, which creates the global audio handler used by the system
   media notification.

After the first frame the app reads the screen's corner radius through the
`com.flipside/display` channel (`ScreenShape.load()`), so full-width glass
can follow the device's rounded corners.

### Onboarding

A fresh install opens on `/welcome` (`features/onboarding/`), a route outside
the shell, so there is no nav or player yet. `core/onboarding/onboarding.dart`
decides this before anything writes settings: with no saved
`onboarding.state`, an install with no preferences and no log from an earlier
run is new; anything else is an update and never sees the onboarding. The
state is saved at once (`pending`, then `done` when finished), so leaving
halfway brings it back, and the key is not part of settings backups.

The steps: welcome; new or restore (a backup is restored through
`features/settings/backup_flow.dart`, the same flow as Settings, then the
listener goes straight to signing in); look, with `LivePreview`, a
phone-sized Home mock built from the kit that follows every change; player
styles; listening defaults; sign-in to YouTube Music and Spotify; done. Each
choice is saved through the normal settings providers as it is made.

## The player overlay

The player is not a route. `GlobalPlayerOverlay`
(`core/ui/widgets/global_player_overlay.dart`) draws the nav bar, the mini
player and the full player above every screen. The full player's content is
`features/player/screens/player_screen.dart` with its layouts in
`player_layouts.dart`.

Because the overlay sits above the router, widgets inside it have no
`Navigator` or `GoRouter` ancestor. They open sheets and dialogs with
`AppRouter.navigatorContext` (or `showNeuSheet`), and navigate with
`AppRouter.router.push(...)` after collapsing the player.

`chromeClearance` holds the current height of the bottom chrome, so a page
with its own bottom bar (the Sonar message bar) can sit above it.

## YouTube Music

All YouTube code is in `core/api/`.

- `YTMHttpClient` (`ytmusic_http_client.dart`) sends InnerTube requests with
  Dio using the `WEB_REMIX` client identity. Client versions and the API key
  are hardcoded there and in `stream_extractor.dart`; they are the first
  thing to check when requests start failing. `post` returns `{}` on failure
  and keeps the reason in `lastError`; `postOrThrow` throws a
  `YTRequestException` with a `kind`.
- `ytmusic_parser.dart` turns renderer JSON into models (`parseTwoRow`,
  `parseListItem`, continuation helpers). Parsers are pure functions and are
  unit tested in `test/yt_session_test.dart`.
- `YouTubeMusicService` is the singleton the rest of the app calls. It
  returns the `Flip*` models from `core/models/music_models.dart`.
- Requests use `hl=en` so shelf titles stay stable for matching; `gl`
  follows the device region.
- `PlaybackReporter` pings YouTube's playback stats URLs so plays show up in
  the account's history.

The package `ytmusicapi_dart` is a dependency but app code does not import
it; all parsing is custom.

### From a track to audio

`StreamService.extractStream(videoId)` tries these sources in order and
returns the first that works:

1. A downloaded file, or a copy cached from an earlier play
   (`download_service.dart`, `music_cache.dart`).
2. JioSaavn at 320 kbps, only when the user picked the highest quality and
   turned this source on (`jiosaavn_service.dart`, `JioSaavnMatcher`,
   `des_ecb.dart` to decode its media URLs).
3. InnerTube player responses from the `VISIONOS` clients.
4. `youtube_explode_dart`.
5. The multi-client `StreamExtractor`, needed for tracks that require
   sign-in.

Every `StreamResult` carries HTTP headers that must be passed to the player
(`AudioSource.uri(url, headers: ...)`). Without them the stream URL returns
403.

## Spotify

Spotify is a read-only second source for metadata and library. Its audio is
DRM protected and is never streamed.

- Login uses the web player's session cookies (`sp_dc`), captured in a
  WebView (`features/auth/spotify_webview_login_screen.dart`), with a manual
  entry fallback. No developer Client ID is needed.
- `SpotifyService` exchanges the cookie for a token and reads data through
  the web player's GraphQL endpoint, with REST fallbacks. `SpotifyParser`
  holds the pure parsing code (`test/spotify_parser_test.dart`).
- A Spotify track plays through its YouTube Music match. `SpotifyMatcher`
  searches by ISRC first, then scores title, artist and duration, rejecting
  live, remix and cover versions. When only an official music video exists,
  that is accepted.
- Sessions are cleared only when Spotify rejects them, never on network
  errors.

These are unofficial endpoints and can stop working without notice.

## Player

`PlayerNotifier` (`core/player/player_provider.dart`) owns the queue,
`PlayerState` and two `just_audio` decks (ExoPlayer on Android) used for
crossfade.

- The notifier handles audio focus and interruptions itself
  (`_initAudioSession`); the decks are created with that handling turned off.
- Player volume is linear and capped at 1. It carries user volume, ducking
  and fades. Loudness normalization, effect headroom and audio boost go to
  the native effect chain's input gain instead.
- Equalizer, bass, stereo width and gain run natively in `AudioFx.kt`
  (channel `com.flipside/fx`), a `DynamicsProcessing` chain with a limiter on
  each deck's audio session (Android 9 and newer). `core/player/audio_fx.dart`
  turns the settings into band gains and is unit tested.
- `playTrack` without a queue starts a radio. A generation counter drops
  streams that resolve after the user has already skipped.
- State is pushed to `FlipsideAudioHandler` (`audio_handler.dart`) for the
  media notification.
- After ten minutes paused in the background the app saves the queue and
  shuts down to release its wake lock. The queue comes back on next launch.

### Audio output

The player's button row shows where music is playing (the phone, a
Bluetooth device by name, wired or USB audio, HDMI, or Android Auto).
`AudioOutput.kt` streams the output on `com.flipside/output` whenever a
device connects or disconnects and opens Android's output picker;
`core/player/audio_output.dart` parses it. Tapping the pill opens a sheet
with the current output, the other connected ones, and shortcuts to the
output picker, Bluetooth settings, the equalizer and audio settings.

### Android Auto

`core/car/`. Android Auto draws its own screens from a browse tree the app
returns, so the app shapes it rather than drawing it. `CarBrowser` builds
the tree (Home's shelves under their titles, following the Home source
setting; Library and Liked split into a YouTube Music and a Spotify tile,
each with its own liked songs, playlists, albums and artists; History), answers the car's search and voice
requests, and plays what was picked with its list as the queue. Media ids
and the Android Auto style keys are in `car_ids.dart`. The audio handler
forwards `getChildren`, `search`, `playFromMediaId` and `playFromSearch`
to it, and sends the queue (100 songs around the current one) for the
car's queue screen.

The car can start Flipside with no screen, so `main` creates one provider
container for the app and the car and attaches the player to the audio
handler right away. The car only loads pictures from content:// URIs:
`CarArtProvider` (Kotlin) downloads covers from the catalogues' image hosts
into a 60 MB cache and serves them, asking each host for its largest
size (up to 720 px) and falling back to the original address. Tab and folder icons are vector
drawables (`res/drawable/ic_auto_*`) made from the app's rounded icons, given to the car as
resource URIs so Android Auto draws them as vectors. While a car is
connected (the local plugin `packages/flipside_car` follows
androidx.car.app's `CarConnection`, and loads even when the app starts
without its screen), the player's side buttons are Like and Shuffle.
Lists are cached for five minutes and kept short.

To test without a car, use Google's Desktop Head Unit (SDK package
`extras;google;auto`) with Android Auto's developer settings: *Unknown
sources* on and *Start head unit server*, then `adb forward tcp:5277
tcp:5277` and run `desktop-head-unit.exe`.

### Lyrics

`core/api/lyrics_service.dart` and `core/player/lyrics_provider.dart`.
Every source is asked at once (`LyricsService.fetchAll`). In order of
quality (`LyricsSource`): Apple Music TTML through a third-party proxy
(`apple_lyrics.dart`), then the community services LyricsPlus, lrc.red,
Unison and LRCMux (`lyrics_sources.dart`), then LRCLib (its word-timed
`lyricsfile` when it has one). YouTube Music's plain text is used only when
none of them has the song. Results sort by timing first (word by word, then
synced lines, then plain text) and by source second, so LRCLib's synced
lines beat a better source's plain text. A word-timed result shows at once;
otherwise the best one found after a few seconds shows, and a better result
that arrives later replaces it. The pill over the lyrics names the source, and tapping it
lists every source that found the song so the listener can pick one
(`features/player/widgets/lyrics_source_sheet.dart`). `LyricTimeline` builds the rows, including the breaks
shown during long instrumental parts. `SyncedLyricLine`
(`features/player/widgets/`) paints each line and its word-by-word sweep. With
*Words thicken as sung* on, word-by-word lines are laid out at a middle
weight and each word is drawn at its own weight (Inter is a variable font):
light until sung, bold once sung, centred in its slot so the line never
reflows.

### Motion artwork

`core/api/animated_artwork.dart`, shown by `core/ui/kit/animated_cover.dart`.
Sources are Apple Music album motion art and Spotify Canvas
(`motion_source.dart`); the user picks their order. Apple art only comes from
the song's own album, never a compilation. The chosen HLS variant is
downloaded once and looped from disk, because streamed HLS stalls at every
loop.

## Sonar (assistant)

Sonar is a chat with an AI model the user picks and pays for with their own
API key (Gemini, OpenRouter, Groq, Claude or OpenAI). Requests go straight to
the provider. Code is in `core/sonar/` with the screen in `features/sonar/`.

- `sonar_wire.dart` builds each provider's request and parses its streamed
  response. It is pure and unit tested.
- `sonar_client.dart` runs a request and the tool loop; `sonar_sse.dart`
  splits server-sent events.
- `sonar_chat.dart` (`SonarChatNotifier`) sends, streams, stops and saves.
- `sonar_tools.dart` defines the tools and their pure helpers;
  `sonar_toolbox.dart` runs them (music search, details, library, Wikipedia,
  news, Deezer releases, pictures, optional Firecrawl web search).
- The model can show results as cards, pictures, multiple-choice questions
  and playlist drafts. Nothing changes in the user's library until they tap
  the draft's button.
- `sonar_store.dart` keeps one JSON file per chat; images the user sends are
  stored separately. API keys live in `flutter_secure_storage`, never in
  shared preferences, and are only included in backups when the user turns
  that on.

## Song recognition

`core/recognize/`. `ShazamSignature` is a pure Dart port of the
MIT-licensed shazamio-core fingerprinting. It turns 16 kHz mono audio into a
signature that `ShazamClient` sends to Shazam's (undocumented) endpoint.
`RecognizeNotifier` records from the microphone, tries a match at about 4, 7
and 11 seconds, and looks the result up on YouTube Music. Matches are saved
in `RecognizeHistory` and listed in Library under *Recognized*.

## Accounts and library

- YouTube sign-in loads Google's login page in a WebView
  (`features/auth/webview_login_screen.dart`) and reads the cookies natively
  through `com.flipside/auth`, so HttpOnly cookies are included. The session
  is validated before it is saved to secure storage. Credentials are cleared
  only on a real rejection, never on network errors.
- Likes, saves and subscriptions go through `core/library/library_actions.dart`,
  which updates the UI at once and rolls back on failure. Do not call the
  service directly for these.
- Library lists merge YouTube and Spotify (`features/library/providers/`).

## Bug reports, feedback and About

- `AppLog` (`core/debug/app_log.dart`) records everything that goes through
  `debugPrint` plus uncaught Flutter and platform errors, in memory and in
  `logs/app.log` in the app support folder. The previous run is kept as
  `app.prev.log`, so a crash survives a restart. Every line is scrubbed of
  tokens, cookies, API keys, stream URLs and email addresses
  (`AppLog.scrub`, unit tested).
- Settings > About > *Report a bug* or *Send feedback* opens
  `features/about/report_screen.dart`. The user writes a title and comment
  (and steps for bugs) and chooses whether to attach device info and the
  log. `IssueReport.build` (`core/support/issue_report.dart`) turns that
  into a `github.com/.../issues/new` link that fills the issue form fields
  in `.github/ISSUE_TEMPLATE/` by id. Links are capped at about 7,000
  characters, so the log is cut from its oldest lines and the full log is
  copied to the clipboard. Nothing is sent from the app itself.
- The About page (`features/about/about_screen.dart`) shows the app version
  (`AppInfo`, read natively), the developer, community links and the
  contributors. `Contributors` (`core/support/contributors.dart`) reads
  GitHub's contributors API, leaves out bots and the owner, and caches the
  answer for 12 hours; a 404 (private repository) shows an invitation to
  contribute instead. Links live in `core/support/links.dart`.
- Updates: `Updates` (`core/support/updates.dart`, pure parsing plus the fetch)
  reads GitHub's releases API, leaves out drafts and pre-releases and compares
  version numbers. A few seconds after launch `checkForUpdateOnStart` offers a
  newer release in a sheet with its notes (at most about once a day, never a
  skipped version, off with *Check when Flipside starts*). Settings > About >
  *Updates and changelog* (`updates_screen.dart`) checks by hand and shows the
  last releases' notes. Attach the APK to each release so *Download* gets it.
- Credits (`credits_screen.dart`) lists included code, packages and services,
  with Flutter's license page for the rest. Privacy (`privacy_screen.dart`)
  summarizes `PRIVACY.md`.
- Brand marks for Discord, X and GitHub are drawn from Simple Icons paths
  by `SocialLogo` (`core/ui/kit/social_logo.dart`).

## Page motion

`core/ui/kit/page_motion.dart` animates every page change. Pages pushed in
the router lift in (`PageMotion.lift`): the new page rises from slightly below
as a card with the screen's corner radius, grows to full size and settles flat,
while the page under it sinks back and dims; closing reverses it, faster. Shell
tabs fade through (`PageMotion.tab`). `SoftLiftTransitionsBuilder` gives
plain `MaterialPageRoute`s the same motion through the theme. Timings and
curves are `NeuTheme` tokens, and the system's reduced motion setting turns
all of it into a plain fade.

## Settings and persistence

- Look settings live in `core/theme/appearance_provider.dart` under the
  `appearance.` key prefix. Playback, general and Sonar settings have their
  own providers and prefixes. Settings backups (`core/backup/`) include
  everything under these prefixes.
- When a default has to change for existing users, a new key is used rather
  than silently overwriting the saved value.

## Native code (Android)

Kotlin files in `android/app/src/main/kotlin/com/flipside/flipside/`, reached
through method channels:

| Channel | File | Purpose |
|---|---|---|
| `com.flipside/fx` | `AudioFx.kt` | Equalizer and effect chain per audio session |
| `com.flipside/audio` | `AudioTools.kt` | Network type, track start and end detection |
| `com.flipside/volume` | `VolumeWatcher.kt` | System volume changes |
| `com.flipside/files` | `FileTools.kt` | System file picker for backups and EQ profiles |
| `com.flipside/icon` | `AppIcons.kt` | Launcher icon variants |
| `com.flipside/auth` | `MainActivity.kt` | WebView cookies for sign-in |
| `com.flipside/display` | `MainActivity.kt` | Screen corner radius |
| `com.flipside/app` | `MainActivity.kt` | App version and phone details |

## UI kit and design

The app has one visual language: neumorphic surfaces by default, frosted
glass only on floating chrome (nav, mini player, top bars, sheets, toasts),
and optional liquid glass through `core/ui/kit/liquid.dart`. Build screens
from `core/ui/neu_widgets.dart` and `core/ui/kit/`, take colors, text styles,
radii and durations from `NeuTheme`, and avoid stock Material widgets. The
full rules are in [AGENTS.md](../AGENTS.md#design-rules).

## Tests

Tests in `test/` are pure Dart unit tests with realistic sample data, one
file per area (InnerTube parsing, JioSaavn, Spotify, lyrics, HLS, Sonar,
Shazam, audio effects, and so on). Tests that hit the network are skipped
unless run with `--dart-define=LIVE=true`. There is no widget test of the
whole app, because pumping it needs the audio player and platform plugins.
