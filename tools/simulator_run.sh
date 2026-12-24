#!/bin/bash
# Checks the equalizer's sound, then drives the app in the iPhone simulator.
# Results land in shots/.
set -euo pipefail
mkdir -p shots sounds
python3 tools/make_tones.py sounds
afconvert sounds/song.wav sounds/song.m4a -f m4af -d aac -b 128000
afconvert sounds/song.wav sounds/song.flac -f flac -d flac

src=packages/just_audio/darwin/just_audio/Sources/just_audio
clang -fobjc-arc -fmodules -Wall -I"$src/include/just_audio" -I"$src" \
  -framework Foundation -framework AVFoundation -framework MediaToolbox -framework CoreMedia \
  tools/fx_check.m "$src/FlipsideFx.m" -o sounds/fx_check
sounds/fx_check sounds/quiet.wav sounds/loud.wav 2>&1 | tee shots/fx.txt

id=$(xcrun simctl list devices available -j |
  python3 -c "import json,sys; d=json.load(sys.stdin)['devices']; print(next(x['udid'] for r in sorted(d, reverse=True) for x in d[r] if x['name'].startswith('iPhone') and 'Pro' in x['name'] and 'iOS' in r))")
xcrun simctl boot "$id"
xcrun simctl bootstatus "$id" -b
# The test prints everything at the end, so pictures are taken by the clock.
( n=100; while true; do xcrun simctl io "$id" screenshot "shots/$n.png" >/dev/null 2>&1 || true; n=$((n + 1)); sleep 3; done ) &
camera=$!
trap 'kill $camera 2>/dev/null || true' EXIT
flutter test integration_test/app_test.dart -d "$id" --dart-define=SOUNDS="$PWD/sounds" 2>&1 | tee shots/test.log
