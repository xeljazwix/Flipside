# Contributing to Flipside

Thanks for helping out. This page covers setup, the branch and pull request
workflow, and the checks every change needs. The code rules and design
rules are in [AGENTS.md](AGENTS.md); how the app is organized is in
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Setup

You need:

- Flutter 3.50.1 (stable channel). Run `flutter --version` to check.
- Java 21 or newer for the Android build (see below).
- Android SDK with a recent platform, and an Android phone or emulator.
  Android 9 or newer is needed for the equalizer and effects.

Then:

```bash
git clone https://github.com/xeljazwix/Flipside.git
cd Flipside
flutter pub get
flutter build apk
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

No API keys are needed to build. YouTube Music works signed out. Spotify,
the Sonar assistant and Firecrawl web search are optional and are set up by
each user inside the app.

### Java and Gradle

Android Gradle Plugin 9 runs lint on the build JDK and fails on Java 17, so
Gradle needs Java 21 or newer. If your `JAVA_HOME` points at an older JDK,
do not edit `android/gradle.properties`. Put the setting in your user Gradle
file instead, `~/.gradle/gradle.properties` (on Windows
`%USERPROFILE%\.gradle\gradle.properties`):

```properties
org.gradle.java.home=/path/to/jdk-21-or-newer
```

On Windows, if the Flutter pub cache and the project are on different
drives, Kotlin's incremental build caches can fail with "Could not close
incremental caches". Add this line to the same user file:

```properties
kotlin.incremental=false
```

The first build after a Gradle, AGP or Kotlin change rebuilds every plugin
and can take several minutes.

### Local plugin

`packages/flipside_car` is a small plugin inside the repository. It tells
the app when Android Auto is connected, and it is a plugin (not code in
`MainActivity`) because Android Auto can start the app without its screen,
when only plugins are loaded. `flutter pub get` picks it up; nothing else is
needed. To test Android Auto, see *Testing Android Auto* in `AGENTS.md`.

## Release signing

Contributors don't need a key: without `android/key.properties`, release builds
are signed with the local debug key, which is fine for testing.

Official releases are signed by the maintainer with a private upload key. The
key and its passwords are never committed (`key.properties`, `*.jks` and
`*.keystore` are git-ignored). To sign your own build, copy
`android/key.properties.example` to `android/key.properties` and fill it in.
An APK signed with one key cannot be installed over an APK signed with
another; the old app has to be uninstalled first.

## Branches and pull requests

- `main` is the released branch. Do not push to it directly.
- Create a branch from `main` named after the change, for example
  `fix/lyrics-offset` or `feature/playback-speed`.
- Keep a pull request to one topic. Split unrelated changes.
- Describe what changed and why, and how you tested it. For UI changes, add
  screenshots in light and dark mode.
- Planned features are listed in [docs/ROADMAP.md](docs/ROADMAP.md). If you
  want to take one on, open an issue first so work is not duplicated.

## Commit messages

- One line summary in the imperative, under about 70 characters:
  `Add playback speed setting`, `Fix lyrics scrolling past the last line`.
- Add a short body when the reason is not obvious from the summary.
- Plain English, no emoji.

## Required checks

Run these before opening a pull request, and say in the description that
they pass:

1. `flutter analyze`: no errors, and no new warnings or infos compared with
   `main`. The existing infos are known (Material import deprecation and
   `AudioDeviceType`).
2. `flutter test`: all tests pass. If you change InnerTube parsing or the
   Apple artwork lookup, also run the matching live test (see
   [AGENTS.md](AGENTS.md#commands)).
3. `flutter build apk`: the release build succeeds.
4. Install the build on a phone and try your change, in light and dark mode.

New parsers and pure helpers need unit tests with realistic sample data.

## Design

Flipside has a strict visual language: neumorphic surfaces, glass only on
floating chrome, optional liquid glass, colors and text styles only from
`NeuTheme`, and components from the UI kit instead of stock Material
widgets. Read the [design rules](AGENTS.md#design-rules) before changing UI.
Pull requests that break them will be asked to change.

## Reporting issues

The easiest way is in the app: **Settings > About > Report a bug**. It opens
a prefilled issue with your device details and a recent log (sign-in data
and keys removed). Otherwise, open a GitHub issue with:

- what you did, what you expected and what happened;
- the app version (Settings) and your Android version and phone model;
- for crashes, the relevant `adb logcat` lines (`FATAL EXCEPTION` or
  `E/flutter`);
- for playback problems, the song or video id if you can share it.

Flipside talks to unofficial YouTube Music, Spotify and Shazam endpoints.
When one of them changes, features can break until the client is updated.
Issues about that are welcome; please check open issues first.

Do not post API keys, cookies or account details in issues.
