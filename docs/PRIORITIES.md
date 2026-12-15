# Flipside priorities

This is the order work gets done in. Take work from the highest tier that
still needs it. A lower tier waits, unless something there is small and gets
in nobody's way. [ROADMAP.md](ROADMAP.md) has the full list of features.

## 1. Bug fixes, UI polish and UX

What already exists has to work well and feel finished before anything new
is added. Bugs reported from the app or on
[GitHub](https://github.com/xeljazwix/Flipside/issues) come first, crashes
before everything else. Playback has to keep working when YouTube changes its
clients, sign-ins must never be lost for no reason, and settings backups have
to restore completely.

Every screen should feel finished. That means kit components only, a loading
state that matches the page, a clear empty or error state, no overflow on
small phones or with large fonts, and a correct look in light, dark and
AMOLED. Using the app should be obvious: a welcoming first launch, a clear
offline state, labels for screen readers, feedback on every tap, and errors
written in plain words with one thing to do about them.

## 2. Design, app behaviour, motion and layout

Once the basics are solid, the app should feel considered. Motion ties it
together: things move from where they were to where they go instead of
jumping, and the same language runs through pages, lists, sheets and the
player. Behaviour should follow how people actually listen, with sensible
defaults and settings for the cases where people differ. Layouts should adapt
to the screen, from small phones to tablets and landscape, instead of
stretching a phone layout.

## 3. Features and new platforms

New features and platforms come last, when they won't pile onto unfinished
work. A feature is worth building when it fits a music player and stays
optional. Android Auto is in place. Other new platforms (Wear OS, Android
TV, desktop and iOS) each need their own layout and audio handling, so they should only start
once the Android app is stable.
