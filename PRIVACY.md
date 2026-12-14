# Privacy

Flipside is a music player that runs entirely on your phone. This note
explains what it stores and what it sends, and to whom.

## The short version

- Flipside has **no server of its own**. There are no Flipside accounts.
- There is **no analytics, advertising or crash tracking** of any kind.
- Everything the app sends goes **directly to the service it is meant for**
  (YouTube Music, Spotify, your AI provider, and so on).

## What stays on your phone

| Data | Where |
|---|---|
| YouTube Music and Spotify sign-ins | Android's encrypted storage (`flutter_secure_storage`) |
| Sonar API keys and the web search key | Android's encrypted storage |
| Settings, search history, recognized songs | App preferences |
| Sonar chats and the images you send | The app's own documents folder |
| Downloads, cached audio and motion artwork | The app's own storage |
| The app log | The app's support folder, at most 512 KB |

Uninstalling Flipside removes all of it.

## What is sent, and to whom

- **YouTube Music (Google):** browsing, search, playback and account actions,
  with your sign-in when you are signed in. Plays are reported to your
  account history, as the official app does.
- **Spotify:** only if you connect it. Library and home feed requests use your
  Spotify session.
- **JioSaavn:** only with the 320 kbps option on; song searches to find a
  matching stream.
- **Your AI provider (Sonar):** only when you use Sonar. Your messages, the
  images you attach and, if you allow it, a short summary of your library go
  to the provider you chose, under its own privacy terms, using your own key.
- **Firecrawl:** only if you add a web search key; Sonar's search queries.
- **Shazam:** only while the recognition screen is listening. A short audio
  fingerprint is sent, not the recording.
- **Lyrics, artwork and lookups:** song titles, artists, album names,
  lengths, ISRCs and YouTube video ids go to LRCLib, Apple's iTunes Search
  API, a third-party Apple lyrics proxy, the community lyrics services
  LyricsPlus, lrc.red, Unison and LRCMux, and (titles only) Wikipedia, Deezer
  and Google News. These requests carry no account information.
- **GitHub:** the update check and the contributors list read GitHub's public
  API. No account information is sent.

## Backups

Settings backups are files you save yourself. They include Sonar chats when
*Include chats in backups* is on. API keys are added only if you turn on
*Include API keys in backups*, which is off by default.

## Bug reports

Bug reports and feedback open in your browser as a GitHub issue that you
check and post yourself; nothing is sent by the app. If you attach the log,
sign-in tokens, cookies, API keys, stream links and email addresses are
removed from it first. You can read the log before attaching it. Posted
issues are public.

## Permissions

- **Microphone:** song recognition only, while its screen is open.
- **Foreground service and wake lock:** keep music playing with the screen off.
- **Internet and network state:** streaming, and the "mobile data" settings.

## Questions

Ask on the [Discord server](https://discord.gg/2Q3E3g8pAN) or open an issue
on [GitHub](https://github.com/xeljazwix/Flipside/issues).
