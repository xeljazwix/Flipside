# Flipside roadmap

What Flipside does today, and what is planned next. The order work is done in
lives in [PRIORITIES.md](PRIORITIES.md). Ideas and votes are
welcome on the [Discord server](https://discord.gg/2Q3E3g8pAN) or through
Settings > About > Send feedback.

## In 1.0

**Listening**
- YouTube Music home, search, library, albums, artists and playlists, with
  sign-in for likes, subscriptions and playlist editing.
- Spotify as a second library: playlists, liked songs, albums and home feed,
  played through their YouTube Music match.
- Audio up to 320 kbps (optional JioSaavn source), offline downloads,
  crossfade and gapless playback.
- Equalizer with presets, bass boost, stereo width, normalization and audio
  boost, on a native effect chain.
- Sleep timer with fade-out and "end of song", rewind and forward steps,
  pause when muted, stop when swiped away.
- Radio from any song, a queue you can reorder, and a song-aware options
  sheet.

**Lyrics and artwork**
- Word-by-word synced lyrics (Apple Music), with line-synced LRCLib and
  YouTube lyrics as fallbacks; background vocals, breaks between verses and
  a wave as lines advance.
- Motion album artwork from Apple Music and Spotify Canvas, cached and looped
  from disk, in a full-screen minimal player style.

**Sonar, the assistant**
- A chat on your own API key (Gemini, OpenRouter, Groq, Claude, OpenAI) with
  Thinking and Fast modes.
- Tools for YouTube Music search, details and your library, free lookups
  (Wikipedia, news, new releases, pictures) and optional web search.
- Result cards, pictures, questions with choices, and playlist drafts you
  confirm. Images for models that see them.

**Song recognition**
- Identify what is playing around you, from Search, Sonar or the nav orb,
  with a history in the library.

**Look and feel**
- Neumorphic design with glass floating chrome and optional liquid glass.
- Light, dark, AMOLED and background tints; accent from the artwork or fixed;
  several player and mini player styles; launcher icon variants.

**The app itself**
- Settings backups (with optional Sonar chats and keys).
- In-app bug reports and feedback as prefilled GitHub issues, update checks
  with the changelog, an About page with credits and a privacy note.

## Next: small settings

| Item | What it is | Notes |
|---|---|---|
| Playback speed | 0.5× to 2× with saved presets, and a "varispeed" mode where pitch follows speed | ExoPlayer has both: `setSpeed` keeps pitch, `setPitch` with the same factor gives varispeed |
| Saved equalizer profiles | Name and keep your own EQ settings next to the built-in presets | Store as JSON under `playback.eqProfiles` |
| Keep paused on song change | Skipping while paused stays paused | Small change in `playTrack` |
| Ask before resuming | "Continue where you left off?" instead of restoring the session silently | Session restore already exists |
| Keep screen on | Never, in the player, in lyrics, or both | A one-line native call |
| Default tab at launch | Home, Search, Library, or the last one used | `AppRouter.router` initial location |
| Navigation tabs | Hide tabs, slimmer bar | `NavItems` already lays out any number of tabs |
| Haptics on/off | One switch for all haptic feedback | Wrap `HapticFeedback` calls in one helper |
| Interface density | Compact through large | A scale applied to paddings and text through `NeuTheme` |
| Lyrics timing offset | Global ±ms for lyrics that run early or late | Applied in the `LyricsNotifier` line lookup |
| Active lyric line position | Where the current line sits on screen | Lyrics scroll alignment |
| Neutral lyric color | Lyrics in plain text color instead of the accent | Appearance setting |
| Hide short songs | Skip tracks under a minimum length (intros, skits) | Filter like `hideExplicit` |
| Hide non-music videos | Keep podcasts and talk out of radios | `videoType` checks in queue filters |
| Block artists and songs | Never play these | Needs a place in settings and the queue filters |
| Hide recent searches | Don't show search history | Search screen setting |
| Library layout | Grid or list, column count, sort per section, manual order | Library screen |
| Mini player buttons | Choose what the mini player shows | Per style in `mini_player.dart` |

## Next: bigger features

1. **Listening stats.** Top songs, artists and time listened, from a local
   play history. Needs a small local database.
2. **Playlist import.** Copy a Spotify playlist into YouTube Music, matching
   each track the same way Spotify songs are played today.
3. **Lyrics translation and romanization** through Sonar's provider, so one
   key covers both.
4. **Lyrics share card.** A styled image of a lyric line to share.
5. **Last.fm and ListenBrainz scrobbling.**
6. **Android Auto.** Possible through `audio_service`; needs a browsable media
   tree (home shelves, library, playlists).
7. **Diagnostics page.** Which stream source works, how fast, how often it
   fails. Useful because stream extraction breaks when YouTube changes.
8. **Sonar phase 4.** Orb polish and voice input; Spotify search as a tool.
9. **Library backup.** Downloads and local data next to the settings backup,
   with optional automatic backups.

## Later, or not planned

- **Casting** (Google Cast, DLNA, Sonos): a large piece of work.
- **Listen Together:** needs a server.
- **Music video playback:** the player is audio-only.
- **Discord Rich Presence:** needs the user's Discord login token, a gray area.
- **App translations:** a large, ongoing effort; help is welcome.
- **Desktop and iOS apps:** out of scope for now.
