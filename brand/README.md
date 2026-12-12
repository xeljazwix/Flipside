# Flipside brand

**The mark:** "Side A", a molded cassette caught mid-play. The left reel is wound full and the right one has barely started, so the tape is on its way to the other side. The window is the app's Island pill. In motion the cassette turns over and lands on side B.

Full guide: `guidelines/Flipside-Brand-Guidelines.pdf`

## What's here

| Folder | Contents |
|---|---|
| `logo/svg` | Masters. Mark in ink / white / black / periwinkle / full colour; `-large` (toothed hubs, 96 px+) and `-small` (24 px and under) cuts; `-side-b` (motion end state); wordmark; horizontal + stacked lockups (`-color`, `-color-on-dark`, `-white`) |
| `logo/png` | PNG exports of the main marks (1024) and lockups (2000 wide) |
| `icon` | Launcher icon, neumorphic (`.svg` with filters, 1024 PNG) and flat; `play-store-icon-512.png` |
| `android/res` | Drop-in Android resources (see below) |
| `android/layers` | Adaptive layers as separate files: foreground, background, composite, monochrome, notification glyph |
| `mockups` | Player + Home phones, Play Store feature graphic (1024 × 500), sticker sheet |
| `motion` | `flipside-flip.gif`, the 4 s logo loop |
| `concepts` | Round 1 (five directions) and round 2 (cassette) sheets + SVGs |

## Which mark to use

- **16–24 px** (status bar, favicons): `flipside-mark-small`
- **32–96 px**: `flipside-mark` / `flipside-mark-color`
- **96 px and up** (splash, print, stickers): `flipside-mark-large` / `flipside-mark-color-large`
- **On artwork or photos**: full-colour or white mark, never the neumorphic rendering

## Colour

| Token | Hex | Use |
|---|---|---|
| Periwinkle | `#8C8EFF` | Brand accent, the cassette shell |
| Periwinkle text (light) | `#3033CF` | Accent as text on Mist (6.6:1) |
| Periwinkle (dark) | `#999AF2` | Accent on Night (5.9:1) |
| Ink | `#232733` | Text, tape, wordmark on light |
| Paper | `#EDEEF1` | Text and wordmark on dark |
| Mist / Shade | `#E0E5EC` / `#CBD2DC` | Light surfaces |
| Night / Deep | `#24272E` / `#1A1C21` | Dark surfaces |
| Black | `#000000` | AMOLED |
| Slate / Fog | `#5E6573` / `#A2A7B2` | Secondary text, light / dark |

**Living colour:** in the app, the cassette shell takes the song's accent (after `NeuTheme.tuneAccent`). The window is always the shell colour tinted 68 % toward white. The tape and the wordmark stay Ink (Paper on dark) and are never accent-coloured.

## Type

AkiraExpanded for display (uppercase, tracked out), Inter for everything else. The repo ships *Akira Expanded Demo*: buy the commercial licence before release. The wordmark is drawn as outlines and doesn't need the font.

## Android setup

1. Copy everything in `android/res/` into `android/app/src/main/res/`. This replaces `mipmap-*/ic_launcher.png` and `drawable(-v21)/launch_background.xml`, and adds the adaptive icon, themed icon, notification glyph, splash icons, `values-v31` splash styles and `flipside_colors.xml`.
2. In `AndroidManifest.xml`, on `<application>`, add `android:roundIcon="@mipmap/ic_launcher_round"`.
3. In `lib/main.dart`, in `AudioServiceConfig`, add `androidNotificationIcon: 'drawable/ic_stat_flipside',` so the media notification uses the cassette glyph.
4. Verify with `flutter build apk`.

Specs: the adaptive foreground fits a 30.5 dp radius (safe zone is 33 dp). The splash icon fits the 192 dp circle on a 288 dp canvas. The notification glyph is 22 × 14 dp on a 24 dp canvas, white, `evenOdd` fill.

## Motion

- Press: shadows flip from raised to inset in 160 ms, scale 0.97.
- Arrivals: `Cubic(0.34, 1.56, 0.64, 1)`. Settling: `Cubic(0.23, 1, 0.32, 1)`. 160 / 300 / 520 ms.
- The Flip (4 s loop): 0–2.6 s side A plays (tape winds left → right, the emptier reel spins faster); 2.6–3.0 s the cassette turns (scaleX → 0, ease-in, shell darkens); 3.0–3.6 s it lands on side B with a spring; hold.
