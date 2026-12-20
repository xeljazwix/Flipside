# Changelog

## 1.0.3

### Audio
- *Lossless* quality tier (Settings, Audio): stream, cache and download FLAC audio with real bit depth and sample rate read from the file header, and a lossless badge in the player, album headers and settings.
- Custom HTTP audio add-ons (Settings, Audio): add any lossless manifest URL, pick a quality offered by that manifest, and drag sources in *Audio source priority* to set which service Flipside tries first.
- *Audio signal pipeline* and session source switcher: tap the quality badge in the player or open it from Audio settings to see every stage from source and codec through DSP, the Android mixer and the active output device, or switch to another available source for the current song without changing default settings.
- *USB DAC & Hi-Res output* (Settings, Audio): inspect a connected USB-C DAC's sample rates and formats, turn on *USB bit-perfect mode* on Android 14+ to bypass Android resampling, choose *Match track* or *Highest DAC* sample rate, bypass DSP on USB audio, or keep fixed 100% app volume for hardware DAC volume control.
- *Dolby & Spatial Audio* (Settings, Audio): detects hardware Dolby decoders, device passthrough, OEM Dolby Audio and Android Spatial Audio / head tracking on the active output device. When supported, *Dolby Atmos & Spatial Audio* bypasses the 2-channel EQ chain so multichannel and spatial streams play intact, with a Dolby badge on Dolby streams and a shortcut to system Sound settings.

### Player
- *Custom* player style and *Player editor* (Settings, Appearance): enable or hide player blocks, drag to reorder them, and pick artwork, controls, seek bar, volume bar and inline lyrics styles.
- Live media *Volume bar* across all player styles, synced with the phone's hardware volume buttons with selectable styles (Settings, Appearance).
- *Inline lyrics* across player styles (Settings, Lyrics): left-aligned synced and word-by-word lyrics in one-line or two-line mode, shown only when a song has timed lyrics.

### Appearance
- *Force 120 Hz* (Settings, Appearance) keeps the screen at its fastest refresh rate instead of letting Android lower it. Off by default; uses more battery.
- The background tint can follow the artwork: pick the album swatch under *Background tint* and the background takes a soft shade of the playing song's colors.

### Updates and Community
- Post-update *What's new* sheet shows the changelog from GitHub for the version you just installed.
- Startup community sheet every 3 days to star Flipside on GitHub or join the Discord server; waits until any update popup is closed and steps aside while downloading an update.
- *Join our Discord* tile under Account in Settings, visible in both grouped and one-page layouts.

### Fixes
- Fixed YouTube Music playback failing with stale or signed-in visitor IDs and 403 fallback streams: Flipside now uses a fresh signed-out visitor ID and checks stream reachability before handing URLs to the player.
- Audio source fallback now walks every enabled source in priority order during both loading and playback errors, reporting an error only after all sources fail.
- Fixed the startup update popup not checking on launch.
- Fixed the launch animation freezing or crashing when tapping repeatedly or pressing Back during boot.
- Hardened player state updates, native audio effects, silence analysis and animated artwork teardown to prevent crashes during music playback.
- Smoother playback with motion artwork on 120 Hz screens: while the player is fully open, the page and the navigation under it are no longer drawn.
- With liquid glass player buttons, swiping the player down slowly no longer slides the glass away from its icons.

## 1.0.2

### Player
- Word-by-word lyrics: words start light and turn bold as they are sung (Settings, *Words thicken as sung*).
- The player shows where music is playing: this phone, a Bluetooth device by name, wired or USB audio, or Android Auto. Tap it to switch outputs, open Bluetooth settings, the equalizer or audio settings.

### Android Auto
- Flipside works in Android Auto: Home, Library, Liked and History tabs, with covers and the app's own icons.
- YouTube Music and Spotify stay apart in the car: Library and Liked have a tile for each service, and Home follows your Home source setting.
- Search and voice ("play ... on Flipside"), the car's queue screen, and the like button on the car's player.
- The car's player always has Like and Shuffle as its side buttons, whatever the notification is set to.
- Because Flipside is not on the Play Store, turn on *Unknown sources* in Android Auto's developer settings to see it in the car.

### Fixes
- After the app was closed from the car, Android Auto's menus could show nobody signed in. The car now waits for saved sign-ins to load.

## 1.0.1

### Lyrics
- Lyrics now come from six sources at once: Apple Music, LyricsPlus, lrc.red, Unison, LRCMux and LRCLib.
- Word-by-word lyrics are preferred from any source; synced lines come next, and plain text is used only when nothing else has the song.
- LRCLib now provides word-by-word timing when it has it.
- A pill over the lyrics shows where they come from. Tap it to see every source that found the song and pick another one.

### Fixes
- Home, search and everything else from YouTube Music failed with "Couldn't load this" in countries where YouTube Music is not offered (such as Myanmar). Flipside now retries those requests as the US.

## 1.0.0

First public release.
