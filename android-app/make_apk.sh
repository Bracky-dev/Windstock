#!/bin/bash
# Build + sign the Windstock translator64 host app (com.windstock.translator64).
# Needs: source ~/android-toolchain/env.sh ; the translator built at
# ../build/app/libwst64.so ; the guest libs in ../../v035/x/lib/armeabi-v7a ;
# the il2cpp Data dir (pulled from the emulator if not already staged).
set -euo pipefail
cd "$(dirname "$0")"
HERE=$PWD
BT=$ANDROID_HOME/build-tools/35.0.0
PLATFORM=$ANDROID_HOME/platforms/android-35/android.jar
JKS=../../../android-launcher/tools/windstock-launcher.jks
GUESTLIBS=../../v035/x/lib/armeabi-v7a
SO=../build/app/libwst64.so
OUT=build
SERIAL=${ANDROID_SERIAL:-emulator-5554}

rm -rf "$OUT"; mkdir -p "$OUT/lib/arm64-v8a" "$OUT/dex" "$OUT/obj"

# --- stage assets (guest libs + il2cpp Data) ---
mkdir -p assets/guest/Data/Managed/Metadata
for l in libmain.so libil2cpp.so libunity.so; do
  [ -f "assets/guest/$l" ] || cp "$GUESTLIBS/$l" "assets/guest/$l"
done
# the game's own native plugins (loaded on demand by the translator; never frida)
for l in libNianticLabsPlugin.so; do
  [ -f "assets/guest/$l" ] || unzip -p ~/Desktop/project-windstock-site/assets/windstock-android-game.apk "lib/armeabi-v7a/$l" > "assets/guest/$l"
done
if [ ! -f assets/guest/Data/Managed/Metadata/global-metadata.dat ]; then
  echo "staging global-metadata.dat from device $SERIAL ..."
  adb -s "$SERIAL" pull /data/local/tmp/wst64/Data/Managed/Metadata/global-metadata.dat \
      assets/guest/Data/Managed/Metadata/global-metadata.dat
fi

# --- native lib ---
cp "$SO" "$OUT/lib/arm64-v8a/libwst64.so"

# --- the Windstock agent (Frida, 64-bit, in-process): gadget in script mode + the t64 bundle
#     (work/mods/android-035: npm run build:t64). WST_AGENT=0 builds without it.
GADGET=../../../android-launcher/tools/cache/frida-gadget-16.7.19-android-arm64.so
AGENT=../../mods/windstock-t64.js
AGENT_LIBS=""
if [ "${WST_AGENT:-1}" != 0 ] && [ -f "$GADGET" ] && [ -f "$AGENT" ]; then
  cp "$GADGET" "$OUT/lib/arm64-v8a/libfrida-gadget.so"
  cp "$AGENT" "$OUT/lib/arm64-v8a/libfrida-gadget.script.so"
  printf '{\n  "interaction": {\n    "type": "script",\n    "path": "libfrida-gadget.script.so"\n  }\n}\n' \
    > "$OUT/lib/arm64-v8a/libfrida-gadget.config.so"
  AGENT_LIBS="lib/arm64-v8a/libfrida-gadget.so lib/arm64-v8a/libfrida-gadget.script.so lib/arm64-v8a/libfrida-gadget.config.so"
  echo "agent: $(wc -c < "$AGENT") bytes + gadget 16.7.19 arm64"
fi

# --- dummy arm64 libmain.so so UnityPlayer's System.loadLibrary("main") succeeds ---
CLANG=$(ls $ANDROID_HOME/ndk/27.2.12479018/toolchains/llvm/prebuilt/*/bin/aarch64-linux-android26-clang 2>/dev/null | head -1)
"$CLANG" -shared -o "$OUT/lib/arm64-v8a/libmain.so" libmain_shim.c

# --- compile java -> dex ---
find java -name '*.java' > "$OUT/sources.txt"
"$JAVA_HOME/bin/javac" -d "$OUT/obj" -classpath "$PLATFORM" -source 11 -target 11 @"$OUT/sources.txt"
"$BT/d8" --release --lib "$PLATFORM" --output "$OUT/dex" \
  $(find "$OUT/obj" -name '*.class')

# --- the agent's own sounds + look (as android-launcher/tools/build_game_apk.sh adds them):
#     night/Halloween music + night sky (night/windstock_*), Research sfx (sounds/windstock_sfx_*),
#     trade-room music (sounds/windstock_music_*) -> assets/windstock/<name without windstock_>
TWEAK=../../mods/ios-tweak-035
mkdir -p "$OUT/extra-assets/windstock"
for f in "$TWEAK"/night/windstock_* "$TWEAK"/sounds/windstock_sfx_*.* "$TWEAK"/sounds/windstock_music_*.*; do
  [ -f "$f" ] && cp "$f" "$OUT/extra-assets/windstock/$(basename "$f" | sed 's/^windstock_//')"
done
echo "windstock assets: $(ls "$OUT/extra-assets/windstock" | wc -l | tr -d ' ') files"

# --- package resources + manifest + assets ---
"$BT/aapt2" link -o "$OUT/base.apk" -I "$PLATFORM" \
  --manifest AndroidManifest.xml -A assets -A "$OUT/extra-assets" --min-sdk-version 26 --target-sdk-version 30

# --- game Java classes (com.unity3d.player.*) as classes2.dex ---
GAMEAPK=~/Desktop/project-windstock-site/assets/windstock-android-game.apk
unzip -o -q "$GAMEAPK" classes.dex -d "$OUT/gamedex"
cp "$OUT/gamedex/classes.dex" "$OUT/classes2.dex"

# --- add dex + native lib into the apk ---
( cd "$OUT" && cp base.apk app.apk \
  && cp dex/classes.dex classes.dex \
  && zip -q -X app.apk classes.dex classes2.dex \
  && zip -q -X app.apk lib/arm64-v8a/libwst64.so lib/arm64-v8a/libmain.so $AGENT_LIBS )

# --- Unity engine data: assets/bin/Data/** STORED (Unity mmaps it), from the patch_badges base
#     (Research/Hub buttons, medals, store art, loading screen) + the Poke Ball wobble fix --
#     the same base android-launcher/tools/make_apk.sh builds and caches (shared cache file,
#     rebuilt when RELEASE or the patcher/its art is newer). The plain site game APK has none
#     of it ("research: no Unity buttons on Nearby -- game data not patched").
REPO=$(cd ../../.. && pwd)
RELEASE_APK="$REPO/RELEASE/pokemon-go-0.35-windstock.apk"
BADGES_BASE="$REPO/android-launcher/tools/cache/base-badges.apk"
STALE=""
for f in "$REPO"/work/tools/{patch_badges,badge_art,research_buttons,profile_friends,loading_screen}.py \
         "$REPO"/work/mods/loading-screen/*; do
  [ -f "$f" ] && [ "$f" -nt "$BADGES_BASE" ] && STALE=1
done
if [ ! -f "$BADGES_BASE" ] || [ "$RELEASE_APK" -nt "$BADGES_BASE" ] || [ -n "$STALE" ]; then
  echo "patching Unity data (patch_badges.py) -> $BADGES_BASE ..."
  mkdir -p "$(dirname "$BADGES_BASE")"
  python3 "$REPO/work/tools/patch_badges.py" "$RELEASE_APK" -o "$BADGES_BASE" | tail -1
fi
# il2cpp metadata must stay matched to the guest libil2cpp.so (global-metadata.dat goes in twice:
# assets/guest/Data for the translator and assets/bin/Data for Unity)
want=$(shasum < assets/guest/Data/Managed/Metadata/global-metadata.dat | cut -c1-40)
got=$(unzip -p "$BADGES_BASE" assets/bin/Data/Managed/Metadata/global-metadata.dat | shasum | cut -c1-40)
[ "$want" = "$got" ] || { echo "global-metadata.dat in $BADGES_BASE does not match assets/guest -- stop" >&2; exit 1; }
DATA_CACHE=cache/unity-data   # extracted + wobble-patched once per base
if [ ! -f "$DATA_CACHE/.stamp" ] || [ "$BADGES_BASE" -nt "$DATA_CACHE/.stamp" ] \
   || [ "$REPO/work/tools/patch_badges.py" -nt "$DATA_CACHE/.stamp" ]; then
  echo "extracting patched assets/bin/Data/** ..."
  rm -rf "$DATA_CACHE"; mkdir -p "$DATA_CACHE"
  ( cd "$DATA_CACHE" && unzip -q "$BADGES_BASE" "assets/bin/*" )
  python3 "$REPO/work/tools/patch_badges.py" --shakes-only "$DATA_CACHE/assets/bin/Data" | tail -1
  touch "$DATA_CACHE/.stamp"
fi
echo "bundling Unity assets/bin/Data/** (stored, patched) ..."
( cd "$DATA_CACHE" && zip -0 -q -X -r "$HERE/$OUT/app.apk" assets )

# --- the game's Android resources (its Java code uses them by id): swap in its
#     resources.arsc (stored, as targetSdk 30 requires) + res/** ---
rm -rf "$OUT/gameres"; mkdir -p "$OUT/gameres"
( cd "$OUT/gameres" && unzip -q "$GAMEAPK" resources.arsc "res/*" )
zip -q -d "$OUT/app.apk" resources.arsc || true
( cd "$OUT/gameres" && zip -0 -q -X "$HERE/$OUT/app.apk" resources.arsc && zip -q -X -r "$HERE/$OUT/app.apk" res )
"$BT/zipalign" -f -p 4 "$OUT/app.apk" "$OUT/app-aligned.apk" && mv "$OUT/app-aligned.apk" "$OUT/app.apk"

# --- sign ---
"$BT/apksigner" sign --ks "$JKS" --ks-pass pass:windstock --key-pass pass:windstock \
  --ks-key-alias windstock --min-sdk-version 26 \
  --out "$OUT/translator64.apk" "$OUT/app.apk"
"$BT/apksigner" verify "$OUT/translator64.apk" && echo "OK: $OUT/translator64.apk"
ls -la "$OUT/translator64.apk"
