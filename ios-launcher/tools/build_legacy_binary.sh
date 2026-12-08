#!/bin/bash
# Compile the launcher's main executable for old iOS (default 13.0) without Xcode's
# build system.
#
#   tools/build_legacy_binary.sh <out-binary> [min-ios]
#
# Xcode 27 refuses IPHONEOS_DEPLOYMENT_TARGET below 15.0 and puts its own -target after
# OTHER_SWIFT_FLAGS, so the only way to an iOS 13 binary with this toolchain is to call
# clang/swiftc ourselves. The compilers and the 27 SDK still accept ios13.0 targets; APIs
# newer than 13 are weak-linked and guarded by #available in the sources (App/LegacyCompat.swift).
# Everything else in the bundle (resources, Python, guest, staged payload) comes from the
# normal build -- see make_legacy_ipa.sh.
set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$1"
MIN="${2:-13.0}"
SRC="$HERE/WindstockLauncher"
SDK="$(xcrun -sdk iphoneos --show-sdk-path)"
TRIPLE="arm64-apple-ios$MIN"
PYFW="$HERE/Vendor/Python.xcframework/ios-arm64"
OBJ="$(mktemp -d)"
trap 'rm -rf "$OBJ"' EXIT

INC=(); SINC=()
for d in Container Server Support; do INC+=(-I "$SRC/$d"); SINC+=(-Xcc -I -Xcc "$SRC/$d"); done

echo "==> clang ($TRIPLE)"
for f in "$SRC"/Container/*.m "$SRC"/Container/*.c "$SRC"/Server/*.m "$SRC"/Support/main.m; do
    flags=(-target "$TRIPLE" -isysroot "$SDK" -Os -fmodules -F "$PYFW" "${INC[@]}" -c)
    case "$f" in *.m) flags+=(-fobjc-arc);; esac
    xcrun clang "${flags[@]}" "$f" -o "$OBJ/$(basename "$f").o"
done

echo "==> swiftc ($TRIPLE)"
SWIFTS=()
while IFS= read -r f; do SWIFTS+=("$f"); done < <(find "$SRC" -name '*.swift' | sort)
xcrun swiftc -target "$TRIPLE" -sdk "$SDK" -O -wmo -swift-version 5 \
    -module-name WindstockLauncher \
    -import-objc-header "$SRC/Support/WindstockLauncher-Bridging-Header.h" \
    "${SINC[@]}" -F "$PYFW" \
    -Xcc -fmodules \
    "${SWIFTS[@]}" \
    "$OBJ"/*.o \
    -F "$PYFW" -framework Python \
    -Xlinker -rpath -Xlinker /usr/lib/swift \
    -Xlinker -rpath -Xlinker @executable_path/Frameworks \
    -Xlinker -dead_strip \
    -o "$OUT"

echo "$OUT"
