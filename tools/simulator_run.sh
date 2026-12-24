#!/bin/bash
# Installs the simulator build, opens it and keeps screenshots and the log.
set -euo pipefail
mkdir -p shots
id=$(xcrun simctl list devices available -j |
  python3 -c "import json,sys; d=json.load(sys.stdin)['devices']; print(next(x['udid'] for r in sorted(d, reverse=True) for x in d[r] if x['name'].startswith('iPhone') and 'Pro' in x['name'] and 'iOS' in r))")
xcrun simctl boot "$id"
xcrun simctl bootstatus "$id" -b
xcrun simctl install "$id" build/ios/iphonesimulator/Runner.app
bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' build/ios/iphonesimulator/Runner.app/Info.plist)
xcrun simctl launch --console-pty "$id" "$bundle" > shots/app.log 2>&1 &
for n in 1 2 3; do
  sleep 12
  xcrun simctl io "$id" screenshot "shots/$n.png"
done
# Still there after half a minute: it did not crash on start.
xcrun simctl spawn "$id" launchctl list | tee shots/running.txt | grep "$bundle"
