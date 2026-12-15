# Changelog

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
