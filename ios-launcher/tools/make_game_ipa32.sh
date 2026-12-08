#!/bin/bash
# 32-bit (armv7) game-only IPA for iPhone 4s/5/5c, iPad 2/3/4, iPod 5 -- phones that
# cannot run arm64 code at all (an arm64 dylib there = "IncorrectArchitecture").
#
#   tools/make_game_ipa32.sh [output.ipa]
#
# Pokémon GO 0.35 for iOS only ever shipped as arm64, so the only armv7 client we have
# is 0.29 (APK&IPA/pokemongo-windstock.ipa, fat armv7+arm64). This takes its armv7
# slice and adds ONLY WSLink (armv7) -- the connection to the public server. The
# windstock tweak is 64-bit + 0.35-specific, so it is not in this build.
# Unsigned: the sideload signer re-signs it.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
OUT="${1:-$HERE/build/Windstock-Game-32bit.ipa}"
GAME_IPA="${GAME_IPA:-$ROOT/APK&IPA/pokemongo-windstock.ipa}"
MIN_IOS="${MIN_IOS:-8.0}"
BUNDLE_ID="${BUNDLE_ID:-com.windstock.game32}"
BUILD="${BUILD:-$(date +%Y%m%d.%H%M)}"
[ -f "$GAME_IPA" ] || { echo "no game IPA at $GAME_IPA" >&2; exit 1; }
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

echo "==> WSLink armv7 (iOS $MIN_IOS)"
ARCH=armv7 MIN_IOS=9.0 "$ROOT/work/mods/ios-link/build.sh" | sed 's/^/    /'

echo "==> unpacking $(basename "$GAME_IPA")"
unzip -q "$GAME_IPA" -d "$WORK/x"
APP="$(find "$WORK/x/Payload" -maxdepth 1 -name "*.app" | head -1)"
EXEC="$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$APP/Info.plist")"
BIN="$APP/$EXEC"
lipo -thin armv7 "$BIN" -output "$BIN.thin" && mv "$BIN.thin" "$BIN"
rm -rf "$APP/_CodeSignature" "$APP/embedded.mobileprovision" "$APP/archived-expanded-entitlements.xcent"

mkdir -p "$APP/Frameworks"
cp "$ROOT/work/mods/ios-link/WSLink-armv7.dylib" "$APP/Frameworks/WSLink.dylib"
python3 "$HERE/tools/insert_dylib.py" "$BIN" "@executable_path/Frameworks/WSLink.dylib"
chmod 755 "$BIN" "$APP"/Frameworks/*.dylib

python3 - "$APP/Info.plist" "$MIN_IOS" "$BUNDLE_ID" "$BUILD" <<'PY'
import plistlib, sys
path, min_ios, bundle_id, build = sys.argv[1:5]
p = plistlib.load(open(path, "rb"))
p["UIRequiredDeviceCapabilities"] = ["armv7"]     # NOT arm64: 32-bit phones only list armv7
p.pop("UISupportedDevices", None)
p["MinimumOSVersion"] = min_ios
p["CFBundleIdentifier"] = bundle_id
p["CFBundleVersion"] = build
p["CFBundleDisplayName"] = p["CFBundleName"] = "Windstock 32"
p["NSAppTransportSecurity"] = {"NSAllowsArbitraryLoads": True}
for k, v in {"NSLocationWhenInUseUsageDescription": "In order to play the game.",
             "NSLocationAlwaysUsageDescription": "In order to play the game.",
             "NSMotionUsageDescription": "To tell which way you are facing.",
             "NSCameraUsageDescription": "To see Pokémon in the world around you.",
             "NSPhotoLibraryUsageDescription": "To save your snapshots.",
             "NSMicrophoneUsageDescription": "Used by the game's camera mode."}.items():
    p.setdefault(k, v)
p["UIFileSharingEnabled"] = True
plistlib.dump(p, open(path, "wb"), fmt=plistlib.FMT_BINARY)
PY

mkdir -p "$(dirname "$OUT")"; rm -f "$OUT"
(cd "$WORK/x" && zip -qry "$OUT" Payload)
echo "$OUT ($(du -h "$OUT" | cut -f1))"
