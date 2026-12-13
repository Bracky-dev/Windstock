#!/bin/bash
# The game APK's classes.dex with the JNIBridge default-method fix (patch_jnibridge.py), for
# builds that take the game's dex as is (make_w64_apk.sh, make_w64_071_apk.sh).
#
#   tools/patch_game_dex.sh <game.apk> <out classes.dex>
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
APKTOOL="$HERE/../work/tools/apktool.jar"
W="$(mktemp -d "${TMPDIR:-/tmp}/ws-dex.XXXXXX")"
trap 'rm -rf "$W"' EXIT
# A minimal APK (dex + manifest) so apktool only has the code to decode and rebuild.
GAME="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
( cd "$W" && unzip -q "$GAME" classes.dex AndroidManifest.xml && zip -q -X mini.apk classes.dex AndroidManifest.xml )
java -jar "$APKTOOL" d -r -f -o "$W/src" "$W/mini.apk" >/dev/null
python3 "$HERE/tools/patch_jnibridge.py" "$W/src"
java -jar "$APKTOOL" b -o "$W/out.apk" "$W/src" >/dev/null
unzip -p "$W/out.apk" classes.dex > "$2"
