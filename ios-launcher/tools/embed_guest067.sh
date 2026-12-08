#!/bin/bash
# Put the 0.67 client (the game the 0.71 server speaks to) inside the FULL launcher.
#
#   tools/embed_guest067.sh <pogo-0.67.2-http.ipa> [WSTrust.dylib]
#
# Same split as embed_guest.sh, under other names so both games sit in one app:
#   Staging067/Frameworks/pokemongo067.framework/pokemongo   the Mach-O as a dylib
#   Staging067/Guest/game067/                                everything else
#   Staging067/Frameworks/WSTrust.dylib                      accept-our-certificate tweak
# (the binary stays named "pokemongo": the tweaks find the game by a path ending in it).
# tools/make_full_ipa.sh copies Staging067 into the app.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
IPA="${1:-}"
TRUST="${2:-$ROOT/work/mods/ios-trust/WSTrust.dylib}"
S="$HERE/Staging067"
[ -f "$IPA" ] || { echo "usage: $0 <0.67 http-patched ipa> [WSTrust.dylib]" >&2; exit 1; }
[ -f "$TRUST" ] || { echo "no $TRUST -- run work/mods/ios-trust/build.sh" >&2; exit 1; }

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
echo "==> unpacking $(basename "$IPA")"
unzip -q "$IPA" -d "$WORK"
APP="$(find "$WORK/Payload" -maxdepth 1 -name "*.app" | head -1)"
EXEC="$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$APP/Info.plist")"
BIN="$APP/$EXEC"
VER="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Info.plist")"
echo "    $(basename "$APP") / $EXEC $VER ($(lipo -archs "$BIN"))"
if [ "$(lipo -archs "$BIN" | wc -w)" -gt 1 ]; then
    lipo -thin arm64 "$BIN" -output "$WORK/thin" && mv "$WORK/thin" "$BIN"
fi

rm -rf "$S"; mkdir -p "$S/Frameworks/pokemongo067.framework" "$S/Guest"
FW="$S/Frameworks/pokemongo067.framework"
python3 "$HERE/tools/patch_macho.py" "$BIN" "$FW/pokemongo" \
    --install-name "@rpath/pokemongo067.framework/pokemongo"
chmod +x "$FW/pokemongo"
cat > "$FW/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key><string>pokemongo</string>
	<key>CFBundleIdentifier</key><string>com.windstock.guest.pokemongo067</string>
	<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
	<key>CFBundleName</key><string>pokemongo067</string>
	<key>CFBundlePackageType</key><string>FMWK</string>
	<key>CFBundleShortVersionString</key><string>$VER</string>
	<key>CFBundleVersion</key><string>1</string>
	<key>MinimumOSVersion</key><string>13.0</string>
</dict>
</plist>
PLIST

GUEST="$S/Guest/game067"; mkdir -p "$GUEST"
(cd "$APP" && tar cf - .) | (cd "$GUEST" && tar xf -)
rm -f "$GUEST/$EXEC"
rm -rf "$GUEST/_CodeSignature" "$GUEST/embedded.mobileprovision" "$GUEST/archived-expanded-entitlements.xcent"

# Premium Raid Pass (1402) shown as the Remote Raid Pass: picture + name (server mirrors remote passes as 1402)
"$ROOT/work/server071/.venv/bin/python" "$ROOT/work/tools/patch_remote_pass067.py" "$GUEST/Data"

# Premium Raid Pass (item 1402) shown as the Remote Raid Pass: picture + name (raid071.sync_bag
# puts the trainer's Remote Raid Passes in the bag as 1402). Needs UnityPy/Pillow/pycryptodome.
PY="$ROOT/work/server071/.venv/bin/python"; [ -x "$PY" ] || PY=python3
"$PY" "$ROOT/work/tools/patch_remote_pass067.py" "$GUEST/Data"

# Windstock look on the 0.67 data: Lure-module icon outline on the PokeStop screen, blue "Windstock"
# login button, Windstock loading-screen art, Windstock launch images (patch_branding067.py)
"$PY" "$ROOT/work/tools/patch_branding067.py" "$GUEST"

# Research / Friends sounds (WSResearch071.mm plays them from the guest bundle, like 0.35's)
SFX="$(cd "$(dirname "$0")/../.." && pwd)/work/mods/ios-tweak-035/sounds"
cp "$SFX"/windstock_sfx_*.* "$GUEST/" 2>/dev/null || echo "warning: no Research/Friends sounds in $SFX"

cp "$TRUST" "$S/Frameworks/WSTrust.dylib"
echo "staged $(du -sh "$S" | cut -f1) in $S"
