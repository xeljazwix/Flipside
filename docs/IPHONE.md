# Flipside on iPhone

A private iPhone build of the Flutter app, based on upstream 1.0.3
(`ad40fc9`), with the features Flipside for Windows had and Android did not.
It is sideloaded, never published.

## Building

iPhone apps only compile on macOS. Codemagic builds them (`codemagic.yaml`):
start *iPhone .ipa* on the app's page there and download `Flipside.ipa` from
its artifacts. *Simulator screenshots* runs the app in the simulator instead.
Builds only start by hand. The free plan has 250 Mac minutes a month.

*Actions > iPhone build* does the same on GitHub, but a macOS minute there
counts as ten against the account's monthly allowance.

On a Mac: `flutter build ios --release --no-codesign`, then zip
`build/ios/iphoneos/Runner.app` inside a folder named `Payload`.

## Installing

Sideloadly or AltStore signs the `.ipa` with a free Apple ID and installs it.
The signature lasts 7 days. Installing again over the old app with the same
Apple ID keeps settings, sign-ins, downloads and the listening history;
deleting the app removes them.

## What is different on iOS

| Part | How it works here |
| --- | --- |
| Native code | `packages/flipside_ios` answers the same `com.flipside/...` channels as the Kotlin files. |
| Playback | AVPlayer through `packages/just_audio`, a copy of just_audio 0.10.6. It has no Opus, so YouTube plays as AAC (`StreamService.canPlay`). |
| Equalizer, bass, 3D, boost, normalization | `FlipsideFx.m` in that copy: an `MTAudioProcessingTap` with peaking filters and a limiter. The filters come from `FxCurve.peaks`. |
| Trim silence | iOS only decodes files ahead of playback, so it works on songs that are cached or downloaded. |
| Double length | AVPlayer reads some YouTube AAC files as twice as long; `PlayerNotifier.isDoubled` spots them and they are cut. |
| Outputs | The system's AirPlay and Bluetooth picker. A USB DAC gets the song's sample rate, but iOS always mixes, so not bit-perfect. |
| Not possible | The floating overlay (the lock screen and Control Center take its place), Android Auto (CarPlay needs Apple's approval), choosing the lock screen's side buttons. |

`onIPhone` (`core/support/platform.dart`) marks every branch.

## From Flipside for Windows

Recap (`core/recap`, `features/recap`), lyric cards (`features/player/lyric_share.dart`),
Spotify likes and adding to Spotify playlists, Home shelves from the listening
history and the Spotify library, a History tab, the download queue, video
search, Home from the last visit while the new one loads, and the Animations
setting. The play log uses the Windows app's file format.
