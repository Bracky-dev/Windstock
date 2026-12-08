#!/bin/bash
# Installs the newest Debug-iphoneos WindstockLauncher build onto the iPhone.
# Runs whenever Xcode writes a new build (see LaunchAgent). Skips builds already installed.
set -uo pipefail

UDID="00008150-0008386C22DB401C"   # "I wanna peanut" (iPhone 17e)
STATE="$HOME/Library/Caches/windstock-autosideload"
LOG="$STATE/log.txt"
mkdir -p "$STATE"

APP=$(ls -td "$HOME"/Library/Developer/Xcode/DerivedData/WindstockLauncher-*/Build/Products/Debug-iphoneos/WindstockLauncher.app 2>/dev/null | head -1)
[ -n "$APP" ] || { echo "$(date) no build found" >> "$LOG"; exit 0; }

# Fingerprint the build by its executable's mtime + size.
FP=$(stat -f '%m-%z' "$APP/WindstockLauncher")
if [ "$(cat "$STATE/last" 2>/dev/null)" = "$FP" ]; then exit 0; fi

sleep 5  # let Xcode finish writing the bundle

# The build's bundled Python modules are unsigned, which iOS rejects. Work on a
# staging copy: sign nested code inside-out, then re-sign the app with its entitlements.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
STAGE="$STATE/stage/WindstockLauncher.app"
rm -rf "$STATE/stage"; mkdir -p "$STATE/stage"
cp -R "$APP" "$STAGE"
xattr -cr "$STAGE"  # strip Finder/resource-fork metadata that breaks codesign
find "$STAGE" -mindepth 2 \( -name '*.framework' -o -name '*.dylib' -o -name '*.bundle' -o -name '*.appex' \) -print \
  | awk '{print length, $0}' | sort -rn | cut -d' ' -f2- \
  | while IFS= read -r f; do codesign --force --sign "$ID" --timestamp=none "$f" >> "$LOG" 2>&1 || true; done
codesign -d --entitlements :- "$APP" > "$STATE/ent.plist" 2>/dev/null
codesign --force --sign "$ID" --entitlements "$STATE/ent.plist" --timestamp=none "$STAGE" >> "$LOG" 2>&1 || { echo "$(date) app signing FAILED" >> "$LOG"; exit 1; }

echo "$(date) installing $APP" >> "$LOG"
if xcrun devicectl device install app --device "$UDID" "$STAGE" >> "$LOG" 2>&1; then
  echo "$FP" > "$STATE/last"
  echo "$(date) installed OK" >> "$LOG"
  osascript -e 'display notification "New WindstockLauncher build installed" with title "Sideload"' 2>/dev/null
else
  echo "$(date) install FAILED (see above)" >> "$LOG"
  osascript -e 'display notification "Install failed, see log" with title "Sideload"' 2>/dev/null
fi
