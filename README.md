> **iPhone build.** This private copy also runs on iPhone. See [docs/IPHONE.md](docs/IPHONE.md).
<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/branding/banner-dark.png">
  <img alt="Flipside, YouTube Music, softly." src="docs/branding/banner-light.png" width="100%">
</picture>

<br>

**A YouTube Music client for Android with a soft neumorphic look, frosted glass
controls, word-by-word lyrics, motion artwork and a built-in AI music assistant.**

<br>

[![Version](https://img.shields.io/badge/version-1.0.0-D9809B?style=for-the-badge)](https://github.com/xeljazwix/Flipside/releases)
[![Platform](https://img.shields.io/badge/platform-Android-3DDC84?style=for-the-badge&logo=android&logoColor=white)](#install)
[![Flutter](https://img.shields.io/badge/Flutter-3.50-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev)
[![License](https://img.shields.io/badge/license-MIT-232733?style=for-the-badge)](LICENSE)

[![Discord](https://img.shields.io/badge/Discord-join%20the%20server-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/2Q3E3g8pAN)
[![X](https://img.shields.io/badge/@xEljazwi-000000?style=for-the-badge&logo=x&logoColor=white)](https://x.com/xEljazwi)
[![Sponsor](https://img.shields.io/badge/Sponsor-GitHub-EA4AAA?style=for-the-badge&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/xeljazwix)

<a href="https://rookieenough.github.io/Orion-Data/app/?id=flipside"><img src="https://raw.githubusercontent.com/RookieEnough/Orion-Store/main/assets/orion-badge.png" alt="Get it on Orion Store" height="50"></a>

[**Download**](https://github.com/xeljazwix/Flipside/releases/latest) ·
[Features](#features) ·
[Screenshots](#screenshots) ·
[Build](#build-from-source) ·
[Roadmap](docs/ROADMAP.md) ·
[Report a bug](https://github.com/xeljazwix/Flipside/issues/new/choose)

</div>

---

## Why Flipside

Flipside is a music player made to feel calm. Every surface is shaped by soft
light and shadow instead of flat cards, floating controls are frosted glass,
and the whole app takes its accent color from the song that is playing.

It plays YouTube Music, can read your Spotify library next to it, and talks to
these services straight from your phone. **No Flipside account, no server, no
ads, no tracking.**

## Screenshots

<div align="center">

| Home | Word-by-word lyrics | Motion artwork |
|:---:|:---:|:---:|
| <img src="docs/screenshots/home.png" width="240" alt="Home feed"> | <img src="docs/screenshots/lyrics.png" width="240" alt="Synced lyrics"> | <img src="docs/screenshots/motion-artwork.png" width="240" alt="Player with motion artwork"> |
| YouTube Music and Spotify in one feed | Apple Music lyrics, lit word by word | Animated covers, accent from the art |

| Sonar | Library | Search |
|:---:|:---:|:---:|
| <img src="docs/screenshots/sonar.png" width="240" alt="Sonar assistant"> | <img src="docs/screenshots/library.png" width="240" alt="Library"> | <img src="docs/screenshots/search.png" width="240" alt="Search"> |
| Ask for a vibe, get playable cards | Both libraries, side by side | Moods, genres and song recognition |

| Player | Settings | About |
|:---:|:---:|:---:|
| <img src="docs/screenshots/player.png" width="240" alt="Full player"> | <img src="docs/screenshots/settings.png" width="240" alt="Settings"> | <img src="docs/screenshots/about.png" width="240" alt="About page"> |
| Full-bleed artwork, glass controls | Every look and sound option | Developer, credits, sponsors |

</div>

### Make it yours

Light, dark or AMOLED black, seven background tints, an accent that follows the
artwork, and five player styles.

<div align="center">

| Light | Light lyrics | Light library |
|:---:|:---:|:---:|
| <img src="docs/screenshots/light-home.png" width="240" alt="Home in light mode"> | <img src="docs/screenshots/light-lyrics.png" width="240" alt="Lyrics in light mode"> | <img src="docs/screenshots/light-library.png" width="240" alt="Library in light mode"> |

| Lilac tint | Vinyl player | Tints and themes |
|:---:|:---:|:---:|
| <img src="docs/screenshots/lilac-library.png" width="240" alt="Library with the lilac tint"> | <img src="docs/screenshots/vinyl-player.png" width="240" alt="Vinyl player style"> | <img src="docs/screenshots/lilac-appearance.png" width="240" alt="Appearance settings with the lilac tint"> |

</div>

### Inside the settings

<div align="center">

| Appearance | Player styles | Equalizer |
|:---:|:---:|:---:|
| <img src="docs/screenshots/appearance.png" width="240" alt="Appearance settings"> | <img src="docs/screenshots/player-styles.png" width="240" alt="Player and mini player styles"> | <img src="docs/screenshots/equalizer.png" width="240" alt="Ten-band equalizer"> |
| Theme, AMOLED, tints, app icons | Mini player, player, background, seek bar | Ten bands, presets and your own profiles |

| Audio | Sonar | Settings in light |
|:---:|:---:|:---:|
| <img src="docs/screenshots/audio.png" width="240" alt="Audio settings"> | <img src="docs/screenshots/sonar-settings.png" width="240" alt="Sonar assistant settings"> | <img src="docs/screenshots/light-settings.png" width="240" alt="Settings in light mode"> |
| Normalization, boost, quality per network | Provider, model, thinking, personality | Accounts and every group at a glance |

</div>

## Features

<table>
<tr>
<td width="50%" valign="top">

### 🎧 Listening
- YouTube Music home, search, artists, albums, playlists and radio
- Sign in for your likes, subscriptions, history and playlist editing
- Works signed out too
- Optional **Spotify library**: playlists, liked songs, albums and home
  feed, played through their YouTube Music match
- Audio up to **320 kbps**, or **lossless FLAC** with its real bit depth and sample rate, offline downloads and a play cache
- Add your own lossless audio sources and set which one is tried first
- Crossfade, gapless playback and a reorderable queue
- See where music is playing (phone, Bluetooth device, Android Auto) and
  switch outputs from the player
- **Android Auto**: Home, Library, Liked and History in the car, with
  search, voice, the queue and a like button

</td>
<td width="50%" valign="top">

### 🎚️ Sound
- Equalizer with presets and your own profiles
- Bass boost, stereo width and audio boost
- Loudness normalization
- All on a native effect chain with a limiter (Android 9+)
- **USB DAC and Hi-Res output**: see your DAC's sample rates and formats, and play **bit-perfect** on Android 14+, at the track's sample rate or the DAC's highest
- **Dolby Atmos and Spatial Audio**: detected on your output, and multichannel and spatial streams play untouched, with a Dolby badge
- An **audio signal pipeline** view, from the source and codec through effects to the output device
- Sleep timer with fade-out or "end of song"
- Pause when muted, stop when swiped away

</td>
</tr>
<tr>
<td valign="top">

### 🎤 Lyrics
- **Word-by-word** synced lyrics where available, with background vocals
- Six lyrics sources asked at once; the best one shows, and a tap on the source lists the others to pick from
- Line-synced lyrics as a fallback
- Breaks between verses with a progress note
- Lines that rise, swell on held notes and flow like a wave
- Words start light and turn bold as they are sung

</td>
<td valign="top">

### 🖼️ Motion artwork
- Animated album covers from Apple Music and Spotify Canvas
- Downloaded once and looped from disk, light on data
- A full-screen **minimal player** style built around them

</td>
</tr>
<tr>
<td valign="top">

### 💬 Sonar, the AI assistant
- Chat on **your own key**: Gemini, OpenAI, Claude, OpenRouter or Groq
- Thinking and Fast modes
- Searches YouTube Music, reads your library (if you allow it) and looks
  things up on Wikipedia, news and new releases
- Shows results as playable cards, asks quick questions, drafts
  playlists you confirm, and understands photos

</td>
<td valign="top">

### 🔎 Song recognition
- Identify a song playing around you
- Start it from Search, Sonar or by holding the Sonar orb
- A listening orb that ripples with the music
- Every match saved under Library > Recognized

</td>
</tr>
<tr>
<td valign="top">

### 🎨 Look and feel
- Neumorphic surfaces with frosted glass floating controls
- Optional Apple-style **liquid glass**
- Light, dark, AMOLED and background tints
- Accent from the artwork, or your own color
- Several player and mini player styles, launcher icon variants
- A **custom player style**: show, hide and reorder its parts and pick the look of each
- A volume bar in the player that follows your phone's volume buttons, and inline lyrics under the artwork
- Background tint that can follow the artwork, and an optional forced 120 Hz

</td>
<td valign="top">

### 🛠️ The app itself
- **A first-launch setup**: pick your look with a live preview, your
  player and defaults, restore a backup, and sign in
- Settings backups, with optional Sonar chats
- **Update checks** with the changelog, right in the app
- **Bug reports and feedback** as prefilled GitHub issues, with a
  log that has sign-in data and keys removed
- About page with credits and a plain privacy note

</td>
</tr>
</table>

## Install

1. Download the latest `.apk` from
   [Releases](https://github.com/xeljazwix/Flipside/releases/latest).
2. Open it on your phone and allow installing from your browser or file
   manager when Android asks.
3. Flipside checks for new versions on its own (Settings > About > Updates).
4. For Android Auto: Flipside is not on the Play Store, so Android Auto only
   lists it after you turn on its developer settings (tap *Version* in
   Android Auto's settings ten times) and enable *Unknown sources* there.

Android 9 or newer is recommended; the sound effects need it.

## Build from source

You need **Flutter 3.50.1** and **Java 21 or newer**.

```bash
git clone https://github.com/xeljazwix/Flipside.git
cd Flipside
flutter pub get
flutter build apk
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Before opening a pull request, run `flutter analyze` and `flutter test`. See
[COLLABORATORS.md](COLLABORATORS.md) for the full setup and the
[design rules](AGENTS.md#design-rules) every screen follows.

## How it works

```mermaid
flowchart LR
    UI[Screens<br>lib/features] --> Core[Core services<br>lib/core]
    Core --> YT[YouTube Music<br>InnerTube API]
    Core --> SP[Spotify<br>library only]
    Core --> AI[Your AI provider<br>Sonar]
    Core --> SH[Shazam<br>recognition]
    Core --> LY[Lyrics and artwork<br>LRCLib, Apple]
    Core --> Player[Two-deck player<br>ExoPlayer + native effects]
```

Flutter with Riverpod and go_router. The player overlay (nav pill, mini
player and full player) sits above every screen. Read
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the folder map and how each
part fits together.

## Documentation

| Document | What's in it |
|---|---|
| [ARCHITECTURE.md](docs/ARCHITECTURE.md) | How the code is organized |
| [AGENTS.md](AGENTS.md) | Developer guide, code rules and design rules |
| [COLLABORATORS.md](COLLABORATORS.md) | Setup, pull requests and checks |
| [ROADMAP.md](docs/ROADMAP.md) | What's in 1.0 and what comes next |
| [PRIORITIES.md](docs/PRIORITIES.md) | The order work is done in |
| [PRIVACY.md](PRIVACY.md) | What is stored and what is sent |

## Community and support

- 💬 **Discord:** [join the server](https://discord.gg/2Q3E3g8pAN) for help,
  ideas and news
- 🐞 **Bugs and ideas:** Settings > About > *Report a bug* or *Send
  feedback*, or [open an issue](https://github.com/xeljazwix/Flipside/issues/new/choose)
- 💖 **Support the project:** [GitHub Sponsors](https://github.com/sponsors/xeljazwix)
- 𝕏 **Follow:** [@xEljazwi](https://x.com/xEljazwi)

## Contributors

Made by **[xEljazwi](https://github.com/xeljazwix)**, with help from
[everyone who contributes](https://github.com/xeljazwix/Flipside/graphs/contributors).
The app's About page credits them all.

## Privacy

Flipside has no server, no analytics and no ads. Sign-ins and API keys stay in
Android's encrypted storage. Read [PRIVACY.md](PRIVACY.md) for exactly what
goes where.

## Disclaimer

Flipside is an independent project. It is not affiliated with, endorsed by or
connected to YouTube, Google, Spotify, Apple, Shazam or JioSaavn. It uses
unofficial interfaces of these services, which can change or stop working at
any time. Use it with your own accounts, at your own risk, and respect the
terms of the services you use. Spotify audio is never downloaded or streamed;
only library information is read.

## License

Flipside is released under the [MIT License](LICENSE). Song recognition
includes a port of [shazamio-core](https://github.com/shazamio/shazamio-core)
(MIT). Full credits are in the app under Settings > About > Credits.

<div align="center">
<br>
<sub>Made with care by <a href="https://github.com/xeljazwix">xEljazwi</a></sub>
</div>
