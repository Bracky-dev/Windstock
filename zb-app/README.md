# zb-app — game host on Chucny's Translator

Runs Pokémon GO 0.35's 32-bit libraries on 64-bit-only phones through **Chucny's Translator**
(github.com/Chucny/translator, AGPL-3.0, used with the author's permission; credits: Chucny,
ZailoxTT, Android Open Source Project, Dynarmic). This app = our Java host (ZbActivity, GameLoader,
WsNet, WsHooks) + his runtime with Windstock additions.

- Upstream commit: `UPSTREAM_COMMIT`; our changes to his source: `chucny-translator-windstock.patch`
  (apply to a clone: `git apply`). AGPL: this patch + his tree is the corresponding source.
- Build his runtime: clone to ~/Desktop/chucny-translator-src/src, `git apply` the patch, then
  `cmake -S translator -B build-arm64 -G Ninja -DCMAKE_TOOLCHAIN_FILE=$NDK/build/cmake/android.toolchain.cmake
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-29 -DCMAKE_BUILD_TYPE=Release -DZB_BUILD_TESTS=OFF
  -DBOOST_ROOT=work/translator64/third_party/boost` and build targets `zbridge zbproxy`.
- Standalone test app: `make_zb_apk.sh`. Windstock 64: `android-launcher/tools/make_w64_apk.sh`.
- Our additions (android/windstock_hooks.cpp, windstock_guest.cpp): server routing (NiaNet.request ->
  WsNet.route, WWW urls, nativeSetupConnection pinning, port-80 connect -> relay :18080) and the
  guest hook layer the Frida agent uses (wst_g* exports). Fixes: EGL handle table keyed by (ptr,kind)
  (emulator numbers display/config with colliding ints), getrandom via syscall.
- The old in-house core (work/translator64/src, android-app) is kept for reference, no longer used by w64.
