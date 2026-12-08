#!/usr/bin/env python3
"""Swap the Windstock agent inside a built launcher APK, without gradle (Java crashes on
macOS 27, 2026-11-07).

    (cd work/mods/android-035 && npm run build)
    python3 tools/patch_agent_apk.py build/WindstockLauncher-2016.apk build/WindstockLauncher-agent.apk

Rewrites the nested game (assets/game/pokemongo.apk): lib/armeabi-v7a/libfrida-gadget.script.so
= work/mods/windstock-android.js, and a new assets/windstock-game.json stamp so the launcher
offers the game update. The game is re-signed with work/tools/pogo.keystore (so it installs
as an update), the launcher with tools/windstock-launcher.jks -- both v2 (2017/apk_sign_v2.py).
"""
import hashlib, json, os, shutil, subprocess, sys, tempfile, time, zipfile, glob

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(HERE)
AGENT = os.environ.get("AGENT", os.path.join(REPO, "work", "mods", "windstock-android.js"))
SCRIPT = "lib/armeabi-v7a/libfrida-gadget.script.so"


def keypair(tmp, store, password, tag):
    from cryptography.hazmat.primitives.serialization import pkcs12, Encoding, PrivateFormat, NoEncryption
    key, cert, _ = pkcs12.load_key_and_certificates(open(store, "rb").read(), password)
    k, c = os.path.join(tmp, tag + "-key.pem"), os.path.join(tmp, tag + "-cert.pem")
    open(k, "wb").write(key.private_bytes(Encoding.PEM, PrivateFormat.PKCS8, NoEncryption()))
    open(c, "wb").write(cert.public_bytes(Encoding.PEM))
    return k, c


def is_signature(name):
    """Only the v1 signature goes; META-INF/services etc. are code the app needs (2026-11-15)."""
    if not name.startswith("META-INF/") or name.count("/") != 1:
        return False
    return name == "META-INF/MANIFEST.MF" or name.rsplit(".", 1)[-1] in ("SF", "RSA", "DSA", "EC")


def zipalign():
    za = os.path.expanduser("~/android-toolchain/sdk/build-tools/35.0.0/zipalign")
    if os.path.exists(za):
        return za
    return (glob.glob(os.path.expanduser("~/Library/Android/sdk/build-tools/*/zipalign"))
            + glob.glob(os.path.expanduser("~/android-toolchain/**/zipalign"), recursive=True))[0]


def rewrite(src, out, replace, tmp, keys):
    """Copy `src` without its v1 signature, `replace` = {name: bytes}, align, v2-sign."""
    unsigned = os.path.join(tmp, "unsigned.apk")
    with zipfile.ZipFile(src) as zin, zipfile.ZipFile(unsigned, "w") as zout:
        for info in zin.infolist():
            if is_signature(info.filename):
                continue
            data = replace.get(info.filename)
            zout.writestr(info, data if data is not None else zin.read(info.filename))
    aligned = os.path.join(tmp, "aligned.apk")
    subprocess.check_call([zipalign(), "-f", "-p", "4", unsigned, aligned])
    os.remove(unsigned)
    subprocess.check_call([sys.executable, os.path.join(REPO, "2017", "apk_sign_v2.py"), aligned, out, *keys])
    os.remove(aligned)


def main_w64(src, out):
    """Windstock 64: the game runs in-app, the t64 agent sits in the launcher APK itself."""
    agent = open(os.environ.get("AGENT", os.path.join(REPO, "work", "mods", "windstock-t64.js")), "rb").read()
    name = "lib/arm64-v8a/libfrida-gadget.script.so"
    tmp = tempfile.mkdtemp(dir=os.path.dirname(os.path.abspath(out)))
    try:
        with zipfile.ZipFile(src) as z:
            if name not in z.namelist():
                sys.exit("no " + name + " in " + src)
        rewrite(src, out, {name: agent}, tmp,
                keypair(tmp, os.path.join(HERE, "tools", "windstock-launcher.jks"), b"windstock", "launcher"))
        print(f"{out}: t64 agent {hashlib.sha256(agent).hexdigest()[:16]}")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def main(src, out):
    agent = open(AGENT, "rb").read()
    tmp = tempfile.mkdtemp(dir=os.path.dirname(os.path.abspath(out)))
    try:
        with zipfile.ZipFile(src) as z:
            game_in = os.path.join(tmp, "game-in.apk")
            with open(game_in, "wb") as fh:
                fh.write(z.read("assets/game/pokemongo.apk"))
        with zipfile.ZipFile(game_in) as g:
            if SCRIPT not in g.namelist():
                sys.exit("no " + SCRIPT + " in the game APK")
            stamp = json.loads(g.read("assets/windstock-game.json"))
        old = stamp.get("agent")
        stamp["stamp"] = time.strftime("%Y%m%d.%H%M", time.gmtime())
        stamp["agent"] = hashlib.sha256(agent).hexdigest()[:16]
        stamp_bytes = (json.dumps(stamp) + "\n").encode()
        game_out = os.path.join(tmp, "game-out.apk")
        rewrite(game_in, game_out,
                {SCRIPT: agent, "assets/windstock-game.json": stamp_bytes}, tmp,
                keypair(tmp, os.path.join(REPO, "work", "tools", "pogo.keystore"), b"android", "game"))
        os.remove(game_in)
        rewrite(src, out,
                {"assets/game/pokemongo.apk": open(game_out, "rb").read(),
                 "assets/game/windstock-game.json": stamp_bytes}, tmp,
                keypair(tmp, os.path.join(HERE, "tools", "windstock-launcher.jks"), b"windstock", "launcher"))
        print(f"{out}: agent {old} -> {stamp['agent']}, game stamp {stamp['stamp']}")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    if sys.argv[1] == "--w64":          # patch_agent_apk.py --w64 build/Windstock64.apk out.apk
        main_w64(sys.argv[2], sys.argv[3])
    else:
        main(sys.argv[1], sys.argv[2])
