#!/bin/bash
# "Windstock 0.71 (64)" (com.windstock.w071): Pokemon GO 0.71 (the 0.67.2 Android client) for
# 64-bit-only phones / the arm64 emulator. The game's armeabi-v7a libraries run through
# Chucny's Translator (AGPL-3.0, used with his permission; credits: Chucny, ZailoxTT, Android
# Open Source Project, Dynarmic -- assets/NOTICE.txt), hosted by the zb-app Java (ZbActivity,
# GameLoader) with work/translator64/zb-app-071 on top. The 0.71 Frida agent
# (work/mods/android-071/agent, entry index-t64.js) runs as an arm64 gadget and reaches the game
# through the 0.35 t64 shims (work/mods/android-035/t64).
#
#   tools/make_w64_071_apk.sh [server-ip]   -> build/Windstock071-64.apk
#   server-ip = where server071 runs as seen from the phone (default 10.0.2.2 = emulator host)
#
# Needs: $UPSTREAM/build-arm64/core/libzbridge.so + libzbproxy.so (see make_w64_apk.sh),
#        build/windstock071-test.apk (work/mods/android-071/patch_apk.sh: patched Unity data,
#        assets/windstock, guest libs), 2017/pogo-0.71-http.signed.apk (the game's own dex + res).
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
source "$HOME/android-toolchain/env.sh" >/dev/null
BT=$ANDROID_HOME/build-tools/35.0.0
PLATFORM=$ANDROID_HOME/platforms/android-35/android.jar
UP="${UPSTREAM:-$HOME/Desktop/chucny-translator-src/src}"
SERVER="${1:-10.0.2.2}"
GAME071="${GAME071:-$HERE/build/windstock071-test.apk}"          # patched data + guest libs
ORIG071="$REPO/2017/pogo-0.71-http.signed.apk"                    # unmodified classes.dex + res
ZB="$REPO/work/translator64/zb-app"
Z71="$REPO/work/translator64/zb-app-071"
AGENT_DIR="$REPO/work/mods/android-071/agent"
CA="$REPO/work/server071/certs/ca.crt"
GADGET="$HERE/tools/cache/frida-gadget-16.7.19-android-arm64.so"
JKS="$HERE/tools/windstock-launcher.jks"
OUTAPK="$HERE/build/Windstock071-64.apk"
W="$HERE/build/w64-071"
for f in "$UP/build-arm64/core/libzbridge.so" "$UP/build-arm64/core/libzbproxy.so" "$GAME071" "$ORIG071" "$GADGET" "$CA"; do
    [ -f "$f" ] || { echo "missing: $f" >&2; exit 1; }
done
rm -rf "$W"; mkdir -p "$W"/{assets,obj,dex,lib/arm64-v8a,data}

echo "==> agent (server $SERVER)"
python3 - "$AGENT_DIR" "$SERVER" "$CA" <<'PY'
import json, sys
d, server, ca = sys.argv[1:]
s = open(d + "/index.js").read()
s = s.replace('"@SERVER@"', json.dumps(server)).replace('"@CA_PEM@"', json.dumps(open(ca).read()))
open(d + "/.index.built.js", "w").write(s)
t = open(d + "/index-t64.js").read().replace('"./index.js"', '"./.index.built.js"')
open(d + "/.index-t64.built.js", "w").write(t)
PY
(cd "$AGENT_DIR" && node_modules/.bin/frida-compile .index-t64.built.js -o "$W/agent.js" -c)
rm -f "$AGENT_DIR/.index.built.js" "$AGENT_DIR/.index-t64.built.js"
cp "$UP/build-arm64/core/libzbridge.so" "$W/lib/arm64-v8a/"
cp "$GADGET" "$W/lib/arm64-v8a/libfrida-gadget.so"
cp "$W/agent.js" "$W/lib/arm64-v8a/libfrida-gadget.script.so"
printf '{\n  "interaction": {\n    "type": "script",\n    "path": "libfrida-gadget.script.so",\n    "on_change": "ignore"\n  }\n}\n' \
    > "$W/lib/arm64-v8a/libfrida-gadget.config.so"

echo "==> translator runtime + guest libs"
A="$W/assets"
mkdir -p "$A/zbrt/host" "$A/guest"
cp -R "$UP/translator/sysroot" "$A/zbrt/sysroot"
cp -R "$UP/runtime/guest" "$A/zbrt/guest"
cp "$UP/build-arm64/core/libzbproxy.so" "$A/zbrt/host/"
cp "$REPO/work/translator64/NOTICE" "$A/NOTICE.txt"
cp "$ZB/LICENSE-AGPL-3.0" "$A/LICENSE-AGPL-3.0.txt"
(cd "$W/data" && unzip -q "$GAME071" 'lib/armeabi-v7a/*' 'assets/*')
for l in "$W"/data/lib/armeabi-v7a/*.so; do
    case "$(basename "$l")" in libfrida-gadget*) ;; *) cp "$l" "$A/guest/";; esac
done
rm -rf "$W/data/lib"
mkdir -p "$W/gamedex"; "$HERE/tools/patch_game_dex.sh" "$ORIG071" "$W/gamedex/classes.dex"   # Android 17 JNIBridge fix
(cd "$W/gamedex" && zip -q -X "$A/game-classes.zip" classes.dex)

echo "==> host java"
find "$ZB/java" "$Z71/java" -name '*.java' | sed 's/.*/"&"/' > "$W/sources.txt"
"$JAVA_HOME/bin/javac" -nowarn -d "$W/obj" -classpath "$PLATFORM" -source 11 -target 11 @"$W/sources.txt" 
(cd "$W/obj" && "$BT/d8" --release --lib "$PLATFORM" --output "$W/dex" $(find . -name '*.class'))

echo "==> apk"
"$BT/aapt2" link -o "$W/base.apk" -I "$PLATFORM" --manifest "$Z71/AndroidManifest.xml" -A "$A" \
    --min-sdk-version 29 --target-sdk-version 30
cp "$W/base.apk" "$W/app.apk"
cp "$W/dex/classes.dex" "$W/classes.dex"
(cd "$W" && zip -q -X app.apk classes.dex lib/arm64-v8a/*)
# the game's Unity data + Windstock assets, stored (Unity reads them straight out of the APK)
(cd "$W/data" && zip -0 -q -X -r "$W/app.apk" assets)
# the game's own resources (its R ids), replacing the empty table
mkdir -p "$W/gameres"
(cd "$W/gameres" && unzip -q "$ORIG071" resources.arsc 'res/*')
zip -q -d "$W/app.apk" resources.arsc || true
(cd "$W/gameres" && zip -0 -q -X "$W/app.apk" resources.arsc && zip -q -X -r "$W/app.apk" res)
"$BT/zipalign" -f -p 4 "$W/app.apk" "$W/aligned.apk"
"$BT/apksigner" sign --ks "$JKS" --ks-pass pass:windstock --key-pass pass:windstock \
    --ks-key-alias windstock --min-sdk-version 29 --out "$OUTAPK" "$W/aligned.apk"
"$BT/apksigner" verify "$OUTAPK"
rm -rf "$W" "$OUTAPK.idsig"
echo "done: $OUTAPK ($(du -h "$OUTAPK" | cut -f1)) -> server $SERVER"
