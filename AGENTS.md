# Flipside developer guide

Rules and commands for working on Flipside. For how the code is organized,
read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) first. For setup and the
pull request workflow, see [COLLABORATORS.md](COLLABORATORS.md).

## Toolchain

- Flutter 3.50.1 stable, Dart 3.14 (`pubspec.yaml` allows `^3.10.3`).
- Android build: Gradle 9.5.0, Android Gradle Plugin 9.3.1, Kotlin 2.4.20,
  the versions used by Flutter 3.50's app template.
- Gradle needs Java 21 or newer (AGP 9 lint fails on Java 17). See
  [COLLABORATORS.md](COLLABORATORS.md#java-and-gradle) for how to point
  Gradle at a newer JDK without changing the project file.
- The first build after a Gradle, AGP or Kotlin change rebuilds every plugin
  and takes several minutes.
- Flutter 3.47 moved Material into the separate `material_ui` package. Every
  `import 'package:flutter/material.dart'` reports a `deprecated_member_use`
  info. It still works. Migrate all files in one dedicated change, not file
  by file.
- Flutter 3.50 added its own `RepeatMode`. Files that use the player's
  `RepeatMode` import Material with `hide RepeatMode`.

## Commands

```bash
flutter pub get
flutter analyze
flutter test
flutter test test/yt_session_test.dart --plain-name "<test name>"
flutter build apk
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Live tests hit real services and are skipped unless `LIVE` is set:

```bash
flutter test test/live_api_test.dart --dart-define=LIVE=true       # InnerTube parsing
flutter test test/live_artwork_test.dart --dart-define=LIVE=true   # Apple motion artwork
flutter test test/live_lyrics_test.dart --dart-define=LIVE=true    # every lyrics source
flutter test test/live_sonar_test.dart --dart-define=LIVE=true     # Sonar lookups (news, Deezer, Wikipedia)
flutter test test/live_shazam_test.dart --dart-define=LIVE=true --dart-define=CLIP=<clip.raw> --dart-define=TITLE=<title>
```

The Shazam test takes a 16 kHz mono s16le clip, for example made with ffmpeg.

Release builds drop `debugPrint`, so `adb logcat` only shows crashes
(`FATAL EXCEPTION`, `E/flutter`).

### Testing Android Auto

Android Auto draws its own screens from the browse tree the app returns
(`lib/core/car/`), so it cannot be checked with a widget test. Use Google's
Desktop Head Unit (Android SDK package `extras;google;auto`):

1. On the phone, open Android Auto's settings, tap *Version* ten times to
   unlock developer settings, and turn on *Unknown sources* (sideloaded
   apps only show in the car with it).
2. From Android Auto's menu, choose *Start head unit server*.
3. `adb forward tcp:5277 tcp:5277`, then run `desktop-head-unit.exe` from
   the SDK's `extras/google/auto` folder.

Android Auto caches menus and the player's button icons. After installing
a new build, restart Android Auto on the phone
(`adb shell am force-stop com.google.android.projection.gearhead`), start
the head unit server again and reconnect, or you may see the old build's
menus and icons.

## Checks before a pull request

1. `flutter analyze`: no errors, and no new warnings or infos. The repo is
   not at zero issues; the known items are the Material deprecation infos
   and `experimental_member_use` for `AudioDeviceType`. Fix lints in code you
   write instead of adding `// ignore:`.
2. `flutter test`: everything passes. Run the matching live test when you
   change InnerTube parsing or the Apple artwork lookup.
3. `flutter build apk`: succeeds.
4. Try the change on a real Android phone, in light and dark mode.

## Writing tests

- Tests are pure Dart unit tests in `test/`. There is no widget test of the
  whole app, because pumping it needs the audio player and platform plugins.
- Every parser or pure helper gets tests with realistic sample data, in the
  test file for its area (for example `yt_session_test.dart` for InnerTube,
  `spotify_parser_test.dart` for Spotify, `sonar_wire_test.dart` for Sonar
  provider requests and streams).
- Network tests go behind the `LIVE` flag (`skip: !_live`) and print what
  they found.
- Check expected values independently (for example with Python's `hashlib`
  or a real response). Do not copy them from memory.
- To check a widget visually without the app, render it to a PNG in a
  temporary test (`RepaintBoundary.toImage` inside `tester.runAsync`), look
  at it, then delete the temporary test.

## Code rules

- State is Riverpod 2 (`StateNotifier`, `StateNotifierProvider`,
  `FutureProvider`), not the code generation API. Navigation is `go_router`.
- In notifiers, check `mounted` before touching state after an `await`. Read
  providers through `ref`; never change providers from outside the widget
  tree.
- Keep parsing pure and testable: no I/O inside parsers.
- The player is an overlay, not a route. Never push `/player`. Code inside
  the overlay opens sheets with `AppRouter.navigatorContext` or
  `showNeuSheet`.
- Toggle likes, saves and subscriptions through `library_actions.dart`, not
  the service directly.
- Pass a `StreamResult`'s headers to the player; without them the stream
  returns 403.
- Clear credentials only when a service really rejects them, never on
  network errors.
- Sonar API keys stay in `flutter_secure_storage`. Error messages about
  rejected keys never repeat the provider's response.
- Import packages whose names clash with app names with a prefix
  (`liquid_glass_widgets` as `lg`).
- Comments explain why, not what. Write them in plain English.

## Design rules

Flipside has one visual language. Any UI change follows these rules.

### Materials

1. **Neumorphic** is the base, used everywhere by default. Elements share the
   background color and are shaped only by light and dark shadows: raised
   (`NeuTheme.raisedOn`, `buttonOn`, `convexOn`), inset
   (`insetDecoration`, `pressedDecoration`) and accent (`accentConvex`,
   `accentShadows`, `accentInset`). Shadow strength follows `NeuTheme.depth`;
   never hardcode shadow offsets or colors.
2. **Glass** (frosted blur, tint and a hairline border, through `Glass` in
   `core/ui/kit/glass.dart`) is only for surfaces that float over content:
   nav bar, mini player, page top bars, sheets, toasts, buttons over
   artwork. Never on cards, list rows, grids or settings groups. Controls on
   glass check `GlassScope.of(context)` and draw a glass face.
3. **Liquid glass** is optional and off by default. Use it only through
   `core/ui/kit/liquid.dart` (`LiquidPanel`, `LiquidLens`, `LiquidDisc`,
   `LiquidThumb`, `LiquidScope`), never the package's widgets directly. Each
   surface is a `LiquidTarget` the user can switch. Always use
   `GlassQuality.premium`. Keep the glass mostly clear. Full-width glass at a
   screen edge follows the device's corner radius on the screen side only.

### Components

- Build from `core/ui/neu_widgets.dart` and `core/ui/kit/`: `DetailScaffold`,
  `CollectionHero`, `SectionHeader`, `MediaCard`, `TrackTile`, `Artwork`,
  `NeuChips`, `NeuTabs`, `SourceSwitch`, `MessageState`, the `Skeleton*`
  widgets, `showToast`, `showNeuSheet`, `showTrackOptions`, `FadeSlideIn`,
  `Pressable`.
- Do not add new uses of `ElevatedButton`, `TextButton`, `Card`, `AppBar`,
  `ListTile`, `Switch`, `Chip`, `SnackBar`, a default
  `CircularProgressIndicator` or Material dialogs. `Scaffold` is fine as a
  page frame with `NeuTheme.background(context)`.

### Color

- Colors come from `NeuTheme` (`background`, `surface`, `onSurface`,
  `onSurfaceVariant`, `divider`, `glassTint`, `error`, `success`, ...). The
  accent is `NeuTheme.accentColor(context)` and follows the current track's
  artwork unless the user fixes it.
- No hardcoded colors in UI code, except brand logos and pure white or black
  used for alpha scrims.
- Every screen must look right in light, dark, AMOLED and every background
  tint.

### Typography

- Use only the `NeuTheme` text styles: `display` (AkiraExpanded, uppercase
  page and hero titles), `label` (small uppercase section labels), `body`
  and `caption` (Inter).
- Long text gets `maxLines` and `TextOverflow.ellipsis`.

### Shape, spacing and layout

- Radii and spacing come from the `NeuTheme` tokens. Page side gutter is 20.
- Every scrollable page ends with `kBottomChrome` of bottom padding so the
  nav and mini player never cover content (`DetailScaffold` adds it).
- Pages must work at about 360 dp wide with no horizontal overflow.
- Centering is exact: a logo and its label are one centered group.

### Motion

- Durations and curves come from `NeuTheme.animFast`, `animDuration`,
  `animSlow`, `animCurve` and `springCurve`. Elastic curves are only for
  liquid glass parts.
- Every tap gives feedback (press-in, and `HapticFeedback.selectionClick()`
  on toggles).
- Surfaces that change material or size morph or fade; they never jump.
- Page changes animate through `core/ui/kit/page_motion.dart` (soft lift for
  pages, fade-through for tabs). New routes use the router's `_detail` or
  `_tab` helpers; don't add per-screen route transitions.
- Anything new has motion. A new page, sheet, list, card or control enters,
  leaves and changes state with an animation (`FadeSlideIn`, `Pressable`,
  `AnimatedSwitcher`, the page motion), never by appearing or vanishing in
  one frame.
- Respect the user's motion settings.

### Loading skeletons

- Every new page or section that loads data has a skeleton, shown while it
  loads, built from `core/ui/kit/skeleton.dart`.
- The skeleton matches the real layout: same sizes, spacing, alignment and
  shapes (`SkeletonTrackList` for `TrackTile` rows, `SkeletonCardRow` for
  `MediaCardRow`, `SliverSkeletonGrid` for card grids, `SkeletonDetailHeader`
  for `CollectionHero`, `SkeletonArtistHeader` for the artist page), so
  nothing jumps when the content arrives. A new layout gets a new skeleton
  in `skeleton.dart`.
- When a component's size changes, its skeleton changes in the same commit.

### Icons and imagery

- Material `*_rounded` or `*_outlined` icons, colored `onSurfaceVariant`
  when idle and accent when active.
- Never use the sparkle icon (`Icons.auto_awesome*`) or a sparkle emoji,
  anywhere in the app or the docs. Pick an icon that says what the thing
  does instead.
- Brand logos use `ServiceLogo`, drawn from the official icon paths.
- Artwork goes through `Artwork`; blurred backdrops use `BlurredArtwork`.

### Settings

- Every new look or behavior option goes into `appearanceProvider` or the
  matching settings provider, saved under its key prefix so backups include
  it, and shown as a row with a short plain subtitle.
- A dependent option is greyed out while its parent is off, and its subtitle
  says what to turn on.
- New experimental styles default to off.
- Never change a user's saved preference silently. When a default must
  change, use a new key.
