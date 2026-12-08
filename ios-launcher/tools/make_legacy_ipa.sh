#!/bin/bash
# The LEGACY launcher for iOS 13-15: the full IPA with its main executable rebuilt for an
# older minimum iOS.
#
#   tools/make_legacy_ipa.sh [full.ipa] [out.ipa]
#
# Xcode 27 will not build below iOS 15, so tools/build_legacy_binary.sh compiles the same
# sources with clang/swiftc at arm64-apple-ios13.0 and this swaps that binary into the full
# IPA (tools/make_full_ipa.sh). Everything else -- Python, the 0.35 and 0.67 clients, the
# tweak, resources -- is the full IPA's, byte for byte. The newer-API stand-ins live in
# App/LegacyCompat.swift; on iOS 16+ they call the real APIs, so this IPA also runs there.
#
# MIN_IOS overrides the floor (default 13.0: SwiftUI and the embedded CPython both need 13).
set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
FULL="${1:-$HERE/build/WindstockLauncher-Full.ipa}"
OUT="${2:-$HERE/build/WindstockLauncher-Legacy.ipa}"
MIN="${MIN_IOS:-13.0}"

[ -f "$FULL" ] || { echo "no full IPA at $FULL -- run tools/make_full_ipa.sh first" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
echo "==> unpacking $(basename "$FULL")"
(cd "$WORK" && unzip -q "$FULL")
APP="$(echo "$WORK"/Payload/*.app)"
EXE="$APP/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Info.plist")"

"$HERE/tools/build_legacy_binary.sh" "$EXE" "$MIN"

# The tweaks in the full IPA are built for iOS 14-15. Rebuild them at $MIN from the same
# sources: the 0.35 tweak and GPS with Theos and its 16.5 SDK (the iOS 27 SDK's libc++
# refuses low targets), WSTrust with its own build.sh. Theos refuses paths with spaces,
# hence the copies in $WORK.
ROOT="$(cd "$HERE/.." && pwd)"
THEOS="${THEOS:-$HOME/theos}"
FW="$APP/Frameworks"
theos_build() {  # <name> <dir> <files...>
    local name="$1" dir="$2"; shift 2
    mkdir -p "$WORK/$name"
    cp "$@" "$WORK/$name/"
    (cd "$WORK/$name" && THEOS="$THEOS" make -s FINALPACKAGE=1 \
        TARGET="iphone:clang:16.5:$MIN" ADDITIONAL_CFLAGS="-Wunguarded-availability" \
        TARGET_CODESIGN=codesign TARGET_CODESIGN_FLAGS="-f -s -" >/dev/null)
    local out="$WORK/$name/.theos/obj/$name.dylib"
    [ -f "$out" ] || { echo "$name build failed" >&2; exit 1; }
    cp "$out" "$FW/$name.dylib"
    echo "==> Frameworks/$name.dylib rebuilt for iOS $MIN"
}
if [ -f "$FW/windstock.dylib" ]; then
    T="$ROOT/work/mods/ios-tweak-035"
    theos_build windstock "$T" "$T"/Makefile "$T"/control "$T"/windstock.plist "$T"/*.mm "$T"/*.h \
        "$ROOT/work/port071/tweak"/*.mm
fi
if [ -f "$FW/windstockgps.dylib" ]; then
    G="$ROOT/work/mods/ios-gps"
    theos_build windstockgps "$G" "$G"/Makefile "$G"/control "$G"/windstockgps.plist "$G"/Tweak.mm
fi
if [ -f "$FW/WSTrust.dylib" ]; then
    MIN_IOS="$MIN" OUT="$FW/WSTrust.dylib" "$ROOT/work/mods/ios-trust/build.sh"
fi

# Swift concurrency is in the OS only from iOS 15; below that the app carries Apple's
# back-deployment copy. The binary looks in /usr/lib/swift first, so 15+ uses the system one.
CONC="$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift-5.5/iphoneos/libswift_Concurrency.dylib"
[ -f "$CONC" ] || { echo "missing $CONC" >&2; exit 1; }
mkdir -p "$APP/Frameworks"
cp "$CONC" "$APP/Frameworks/"

PL="$APP/Info.plist"
/usr/libexec/PlistBuddy -c "Set :MinimumOSVersion $MIN" "$PL" 2>/dev/null ||
    /usr/libexec/PlistBuddy -c "Add :MinimumOSVersion string $MIN" "$PL"
/usr/libexec/PlistBuddy -c "Delete :WSLegacy" "$PL" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :WSLegacy bool true" "$PL"

echo "==> checking every Mach-O's minimum iOS (must be <= $MIN)"
python3 - "$APP" "$MIN" <<'PY'
import os, struct, sys
app, floor = sys.argv[1], tuple(int(x) for x in sys.argv[2].split("."))
def minos(path):
    with open(path, "rb") as f:
        head = f.read(4096 * 8)
    magic = struct.unpack("<I", head[:4])[0]
    if magic in (0xbebafeca,):  # fat: check every slice
        n = struct.unpack(">I", head[4:8])[0]
        out = []
        with open(path, "rb") as f:
            for i in range(n):
                f.seek(8 + 20 * i)
                _, _, off, size, _ = struct.unpack(">iiIII", f.read(20))
                f.seek(off)
                out += thin(f.read(min(size, 65536)))
        return out
    return thin(head)
def thin(b):
    magic = struct.unpack("<I", b[:4])[0]
    if magic not in (0xfeedfacf, 0xfeedface):
        return []
    ncmds = struct.unpack("<I", b[16:20])[0]
    off = 32 if magic == 0xfeedfacf else 28
    out = []
    for _ in range(ncmds):
        cmd, size = struct.unpack("<II", b[off:off + 8])
        if cmd == 0x32:  # LC_BUILD_VERSION
            platform, mino = struct.unpack("<II", b[off + 8:off + 16])
            out.append((platform, (mino >> 16, (mino >> 8) & 0xff)))
        elif cmd == 0x25:  # LC_VERSION_MIN_IPHONEOS
            mino = struct.unpack("<I", b[off + 8:off + 12])[0]
            out.append((2, (mino >> 16, (mino >> 8) & 0xff)))
        off += size
    return out
bad = 0
count = 0
for root, _, files in os.walk(app):
    for fn in files:
        p = os.path.join(root, fn)
        if os.path.islink(p) or os.path.getsize(p) < 4096:
            continue
        for platform, v in minos(p):
            count += 1
            if platform == 2 and v > floor:
                bad += 1
                print(f"  TOO NEW  {v[0]}.{v[1]}  {os.path.relpath(p, app)}")
print(f"  {count} Mach-O slices checked, {bad} above the floor")
sys.exit(1 if bad else 0)
PY

find "$WORK/Payload" -name "_CodeSignature" -type d -exec rm -rf {} + 2>/dev/null || true
rm -f "$OUT"
(cd "$WORK" && zip -qry "$OUT" Payload)
echo
echo "$OUT"
echo "$(du -h "$OUT" | cut -f1)  (iOS $MIN and newer)"
