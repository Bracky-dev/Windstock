#!/bin/bash
# Windstock 64 host app on Chucny's Translator runtime (AGPL-3.0, see NOTICE).
# Needs: source ~/android-toolchain/env.sh ; UPSTREAM = clone of github.com/Chucny/translator
set -euo pipefail
cd "$(dirname "$0")"
HERE=$PWD
UP=${UPSTREAM:-$HOME/Desktop/chucny-translator-src/src}
BT=$ANDROID_HOME/build-tools/35.0.0
PLATFORM=$ANDROID_HOME/platforms/android-35/android.jar
REPO=$(cd ../../.. && pwd)
JKS=$REPO/android-launcher/tools/windstock-launcher.jks
OLD=../android-app            # shared Unity data cache + guest libs
GAMEAPK=$REPO/RELEASE/pokemon-go-0.35-windstock.apk
OUT=build
rm -rf "$OUT" assets; mkdir -p "$OUT/lib/arm64-v8a" "$OUT/dex" "$OUT/obj" assets/guest assets/zbrt

# runtime inputs
cp -R "$UP/translator/sysroot" assets/zbrt/sysroot
cp -R "$UP/runtime/guest" assets/zbrt/guest
mkdir -p assets/zbrt/host
# source-built runtime (cmake build-arm64, with our fixes) when present, else his prebuilt one
if [ -f "$UP/build-arm64/core/libzbridge.so" ]; then
  cp "$UP/build-arm64/core/libzbridge.so" "$OUT/lib/arm64-v8a/"; cp "$UP/build-arm64/core/libzbproxy.so" assets/zbrt/host/
else
  cp "$UP/runtime/host/libzbproxy.so" assets/zbrt/host/; cp "$UP/runtime/jniLibs/arm64-v8a/libzbridge.so" "$OUT/lib/arm64-v8a/"
fi
for l in libmain.so libil2cpp.so libunity.so libNianticLabsPlugin.so; do cp "$OLD/assets/guest/$l" assets/guest/; done
mkdir -p "$OUT/gamedex"; unzip -o -q "$GAMEAPK" classes.dex -d "$OUT/gamedex"
( cd "$OUT/gamedex" && zip -q -X "$HERE/assets/game-classes.zip" classes.dex )
mkdir -p assets/windstock
TWEAK=../../mods/ios-tweak-035
for f in "$TWEAK"/night/windstock_* "$TWEAK"/sounds/windstock_sfx_*.* "$TWEAK"/sounds/windstock_music_*.*; do
  [ -f "$f" ] && cp "$f" "assets/windstock/$(basename "$f" | sed 's/^windstock_//')"
done
cp ../NOTICE assets/NOTICE.txt

# the Windstock agent (Frida gadget, script mode + the t64 bundle: work/mods/android-035, npm run build:t64)
GADGET=$REPO/android-launcher/tools/cache/frida-gadget-16.7.19-android-arm64.so
AGENT=$REPO/work/mods/windstock-t64.js
AGENT_LIBS=""
if [ "${WST_AGENT:-1}" != 0 ] && [ -f "$GADGET" ] && [ -f "$AGENT" ]; then
  cp "$GADGET" "$OUT/lib/arm64-v8a/libfrida-gadget.so"
  cp "$AGENT" "$OUT/lib/arm64-v8a/libfrida-gadget.script.so"
  printf '{\n  "interaction": {\n    "type": "script",\n    "path": "libfrida-gadget.script.so"\n  }\n}\n' > "$OUT/lib/arm64-v8a/libfrida-gadget.config.so"
  AGENT_LIBS="lib/arm64-v8a/libfrida-gadget.so lib/arm64-v8a/libfrida-gadget.script.so lib/arm64-v8a/libfrida-gadget.config.so"
  echo "agent: $(wc -c < "$AGENT") bytes"
fi

find java -name '*.java' > "$OUT/sources.txt"
"$JAVA_HOME/bin/javac" -d "$OUT/obj" -classpath "$PLATFORM" -source 11 -target 11 @"$OUT/sources.txt"
"$BT/d8" --release --lib "$PLATFORM" --output "$OUT/dex" $(find "$OUT/obj" -name '*.class')

"$BT/aapt2" link -o "$OUT/base.apk" -I "$PLATFORM" --manifest AndroidManifest.xml -A assets \
  --min-sdk-version 26 --target-sdk-version 30
( cd "$OUT" && cp base.apk app.apk && cp dex/classes.dex classes.dex \
  && zip -q -X app.apk classes.dex lib/arm64-v8a/libzbridge.so $AGENT_LIBS )

# Unity data (stored) + game resources, as make_apk.sh
DATA_CACHE=$OLD/cache/unity-data
[ -f "$DATA_CACHE/.stamp" ] || { echo "run ../android-app/make_apk.sh once to build the Unity data cache" >&2; exit 1; }
( cd "$DATA_CACHE" && zip -0 -q -X -r "$HERE/$OUT/app.apk" assets )
rm -rf "$OUT/gameres"; mkdir -p "$OUT/gameres"
( cd "$OUT/gameres" && unzip -q "$GAMEAPK" resources.arsc "res/*" )
zip -q -d "$OUT/app.apk" resources.arsc || true
( cd "$OUT/gameres" && zip -0 -q -X "$HERE/$OUT/app.apk" resources.arsc && zip -q -X -r "$HERE/$OUT/app.apk" res )
"$BT/zipalign" -f -p 4 "$OUT/app.apk" "$OUT/app-aligned.apk" && mv "$OUT/app-aligned.apk" "$OUT/app.apk"
"$BT/apksigner" sign --ks "$JKS" --ks-pass pass:windstock --key-pass pass:windstock \
  --ks-key-alias windstock --min-sdk-version 26 --out "$OUT/translator64-zb.apk" "$OUT/app.apk"
"$BT/apksigner" verify "$OUT/translator64-zb.apk" && ls -la "$OUT/translator64-zb.apk"
