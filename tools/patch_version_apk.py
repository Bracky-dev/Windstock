#!/usr/bin/env python3
"""Set versionName / versionCode in a built APK's binary AndroidManifest.xml without
gradle (Java crashes on macOS 27). Edits AXML in place, then re-signs like
patch_server_apk.py.

    python3 tools/patch_version_apk.py in.apk out.apk 2.1
"""
import os, struct, subprocess, sys, tempfile, time, zipfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import patch_server_apk as P

ANDROID_NS_VERSIONCODE = 0x0101021b
ANDROID_NS_VERSIONNAME = 0x0101021c


def patch_axml(data, new_name, new_code):
    b = bytearray(data)
    # string pool chunk right after the 8-byte XML header
    sp = 8
    typ, hsz, csz, count, scount, flags, sstart, _ = struct.unpack_from("<HHIIIIII", b, sp)
    utf8 = bool(flags & 0x100)
    offs = struct.unpack_from("<%dI" % count, b, sp + hsz)
    base = sp + sstart

    def read(i):
        o = base + offs[i]
        if utf8:
            n = b[o]; o += 1
            if n & 0x80: o += 1
            ln = b[o]; o += 1
            if ln & 0x80: ln = ((ln & 0x7f) << 8) | b[o]; o += 1
            return o, ln, bytes(b[o:o + ln]).decode()
        ln = struct.unpack_from("<H", b, o)[0]; o += 2
        return o, ln, bytes(b[o:o + 2 * ln]).decode("utf-16le")

    # resource id map -> attribute name index for versionName / versionCode
    rm = sp + csz
    rtyp, rhsz, rcsz = struct.unpack_from("<HHI", b, rm)
    ids = struct.unpack_from("<%dI" % ((rcsz - rhsz) // 4), b, rm + rhsz) if rtyp == 0x180 else ()
    name_idx = ids.index(ANDROID_NS_VERSIONNAME) if ANDROID_NS_VERSIONNAME in ids else None
    code_idx = ids.index(ANDROID_NS_VERSIONCODE) if ANDROID_NS_VERSIONCODE in ids else None
    # walk to the <manifest> start element and patch its attributes
    p = rm + rcsz
    while p < len(b):
        ctyp, chsz, ccsz = struct.unpack_from("<HHI", b, p)
        if ctyp == 0x102:                                   # START_ELEMENT
            ext = p + 16
            attr_start, attr_size, attr_count = struct.unpack_from("<HHH", b, ext + 8)
            a = ext + attr_start
            for _ in range(attr_count):
                ns, nm, raw, vsize, _r, dtype, dval = struct.unpack_from("<IIIHBBI", b, a)
                if nm == name_idx and raw != 0xFFFFFFFF:
                    o, ln, old = read(raw)
                    if len(new_name) != ln:
                        sys.exit(f"versionName {old!r}: new value must be {ln} chars, got {new_name!r}")
                    enc = new_name.encode() if utf8 else new_name.encode("utf-16le")
                    b[o:o + len(enc)] = enc
                    print(f"versionName {old!r} -> {new_name!r}")
                if nm == code_idx and new_code is not None:
                    struct.pack_into("<I", b, a + 16, new_code)
                    print(f"versionCode {dval} -> {new_code}")
                a += attr_size
            break
        p += ccsz
    return bytes(b)


def main(src, out, version):
    zin = zipfile.ZipInfo
    z = zipfile.ZipFile(src)
    stamp = time.strftime("%Y%m%d.%H%M", time.gmtime())
    code = int(time.time() // 60) - 29_446_560
    manifest = patch_axml(z.read("AndroidManifest.xml"), f"{version} ({stamp})", code)
    tmp = tempfile.mkdtemp(dir=os.path.dirname(os.path.abspath(out)))
    unsigned = os.path.join(tmp, "unsigned.apk")
    with zipfile.ZipFile(unsigned, "w") as zo:
        for info in z.infolist():
            if info.filename.startswith("META-INF/"):
                continue
            data = manifest if info.filename == "AndroidManifest.xml" else z.read(info.filename)
            zo.writestr(info, data)
    aligned = os.path.join(tmp, "aligned.apk")
    subprocess.check_call([os.path.expanduser("~/android-toolchain/sdk/build-tools/35.0.0/zipalign"),
                           "-f", "-p", "4", unsigned, aligned])
    k, c = P.keypair(tmp)
    subprocess.check_call([sys.executable, os.path.join(P.REPO, "2017", "apk_sign_v2.py"), aligned, out, k, c])
    for f in os.listdir(tmp):
        os.remove(os.path.join(tmp, f))
    os.rmdir(tmp)


if __name__ == "__main__":
    main(*sys.argv[1:4])
