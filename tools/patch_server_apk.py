#!/usr/bin/env python3
"""Swap the Python server inside a built launcher APK for the freshly staged one,
without gradle (Java crashes on macOS 27, 2026-11-07).

    tools/stage_server.sh --no-models
    python3 tools/patch_server_apk.py build/WindstockLauncher.apk build/WindstockLauncher-patched.apk

Keeps the APK's Pokemon models (assets/PythonServer/assets/...), replaces every
other server file with Staging/assets/PythonServer, merges MANIFEST.txt, and
re-signs (APK Signature Scheme v2, 2017/apk_sign_v2.py) with the launcher key
from tools/windstock-launcher.jks (PKCS12, password windstock).
"""
import os, subprocess, sys, tempfile, zipfile

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(HERE)
STAGE = os.path.join(HERE, "Staging", "assets", "PythonServer")
ROOT = "assets/PythonServer/"


def is_signature(name):
    """Only the v1 signature goes; META-INF/services etc. are code the app needs (2026-11-15)."""
    if not name.startswith("META-INF/") or name.count("/") != 1:
        return False
    return name == "META-INF/MANIFEST.MF" or name.rsplit(".", 1)[-1] in ("SF", "RSA", "DSA", "EC")


def keypair(tmp):
    from cryptography.hazmat.primitives.serialization import pkcs12, Encoding, PrivateFormat, NoEncryption
    with open(os.path.join(HERE, "tools", "windstock-launcher.jks"), "rb") as fh:
        key, cert, _ = pkcs12.load_key_and_certificates(fh.read(), b"windstock")
    k, c = os.path.join(tmp, "key.pem"), os.path.join(tmp, "cert.pem")
    open(k, "wb").write(key.private_bytes(Encoding.PEM, PrivateFormat.PKCS8, NoEncryption()))
    open(c, "wb").write(cert.public_bytes(Encoding.PEM))
    return k, c


def main(src, out, donor=None):
    staged = {}
    for line in open(os.path.join(STAGE, "MANIFEST.txt"), encoding="utf-8"):
        parts = line.rstrip("\n").split(" ", 2)
        if len(parts) == 3:
            staged[parts[2]] = line.rstrip("\n")
    zin = zipfile.ZipFile(src)
    old = zin.read(ROOT + "MANIFEST.txt").decode()
    kept = [l for l in old.splitlines() if l.split(" ", 2)[-1].startswith("assets/")
            or (l.split(" ", 2)[-1].startswith("world/") and l.split(" ", 2)[-1] not in staged)]
    manifest = "\n".join(list(staged.values()) + kept) + "\n"
    tmp = tempfile.mkdtemp(dir=os.path.dirname(os.path.abspath(out)))
    unsigned = os.path.join(tmp, "unsigned.apk")
    with zipfile.ZipFile(unsigned, "w") as zout:
        for info in zin.infolist():
            n = info.filename
            if is_signature(n):
                continue
            if n.startswith(ROOT) and not n.startswith(ROOT + "assets/"):
                # replaced below -- except world/ data the stage doesn't carry (stage_server.sh
                # without --with-world): keep the APK's stops and gyms (2026-11-15)
                if not (n.startswith(ROOT + "world/") and n[len(ROOT):] not in staged):
                    continue
            zout.writestr(info, zin.read(n))
        if donor:      # put back META-INF code files an earlier patch dropped (services/...)
            have = set(zin.namelist())
            with zipfile.ZipFile(donor) as zd:
                for info in zd.infolist():
                    if info.filename.startswith("META-INF/") and not is_signature(info.filename) \
                            and info.filename not in have:
                        zout.writestr(info, zd.read(info.filename))
        for rel in staged:
            p = os.path.join(STAGE, rel)
            zi = zipfile.ZipInfo(ROOT + rel, date_time=(2026, 11, 14, 0, 0, 0))
            zi.compress_type = zipfile.ZIP_DEFLATED
            zout.writestr(zi, open(p, "rb").read())
        zi = zipfile.ZipInfo(ROOT + "MANIFEST.txt", date_time=(2026, 11, 14, 0, 0, 0))
        zi.compress_type = zipfile.ZIP_DEFLATED
        zout.writestr(zi, manifest)
    aligned = os.path.join(tmp, "aligned.apk")
    za = os.path.expanduser("~/android-toolchain/sdk/build-tools/35.0.0/zipalign")
    if not os.path.exists(za):
        import glob
        za = (glob.glob(os.path.expanduser("~/Library/Android/sdk/build-tools/*/zipalign"))
              + glob.glob(os.path.expanduser("~/android-toolchain/**/zipalign"), recursive=True))[0]
    subprocess.check_call([za, "-f", "-p", "4", unsigned, aligned])
    k, c = keypair(tmp)
    subprocess.check_call([sys.executable, os.path.join(REPO, "2017", "apk_sign_v2.py"), aligned, out, k, c])
    for f in os.listdir(tmp):
        os.remove(os.path.join(tmp, f))
    os.rmdir(tmp)
    print(f"{out}: {len(staged)} server files replaced, {len(kept)} model files kept")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)   # [donor.apk]
