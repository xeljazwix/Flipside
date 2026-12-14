# Changelog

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
