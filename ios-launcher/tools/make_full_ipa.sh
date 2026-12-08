#!/bin/bash
# The FULL launcher: the lite IPA plus the 0.67 client, minus the Python servers.
#
#   tools/make_full_ipa.sh [lite.ipa] [out.ipa]
#
# With no lite.ipa it compiles one itself (make_ipa.sh into a temp file) and deletes it
# afterwards: the full IPA is the only build that gets made and kept.
#
# Builds on a lite IPA (tools/make_ipa.sh) so there is exactly one way to compile the app:
#   + Info.plist  WSEdition = full      (WSPaths.isFullEdition)
#   + Guest/game067, Frameworks/pokemongo067.framework, Frameworks/WSTrust.dylib
#                                       (tools/embed_guest067.sh -> Staging067)
#   + PythonCore/                       (tools/stage_core.sh: ws_boot + the Online tunnel)
#   = PythonServer/                     (0.35 server, kept from the lite IPA -- built in)
# Same bundle id as the lite launcher, so it installs over it and keeps its data.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
LITE="${1:-}"
OUT="${2:-$HERE/build/WindstockLauncher-Full.ipa}"
TMP_LITE=""
if [ -z "$LITE" ]; then
    TMP_LITE="$(mktemp -d)/lite.ipa"
    echo "==> compiling (tools/make_ipa.sh)"
    "$HERE/tools/make_ipa.sh" "$TMP_LITE" > "$HERE/build/make_ipa.log" 2>&1 \
        || { echo "make_ipa.sh failed -- see build/make_ipa.log" >&2; exit 1; }
    LITE="$TMP_LITE"
fi
[ -f "$LITE" ] || { echo "no lite IPA at $LITE" >&2; exit 1; }
[ -d "$HERE/Staging067/Guest/game067" ] || { echo "no Staging067 -- run tools/embed_guest067.sh <0.67 ipa>" >&2; exit 1; }
"$HERE/tools/stage_core.sh" >/dev/null

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"; [ -n "$TMP_LITE" ] && rm -rf "$(dirname "$TMP_LITE")"' EXIT
unzip -q "$LITE" -d "$WORK"
APP="$WORK/Payload/WindstockLauncher.app"
[ -d "$APP" ] || { echo "no app in $LITE" >&2; exit 1; }

PL="$APP/Info.plist"
/usr/libexec/PlistBuddy -c "Set :WSEdition full" "$PL" 2>/dev/null || /usr/libexec/PlistBuddy -c "Add :WSEdition string full" "$PL"

# 0.35's server stays in the bundle (PythonServer/): built in, never downloaded.
cp -R "$HERE/Staging/PythonCore" "$APP/PythonCore"
cp -R "$HERE/Staging067/Guest/game067" "$APP/Guest/game067"
cp -R "$HERE/Staging067/Frameworks/pokemongo067.framework" "$APP/Frameworks/"
cp "$HERE/Staging067/Frameworks/WSTrust.dylib" "$APP/Frameworks/"

rm -f "$OUT"
(cd "$WORK" && zip -qry "$OUT" Payload)
echo "$OUT"
echo "$(du -h "$OUT" | cut -f1)"
