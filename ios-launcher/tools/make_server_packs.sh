#!/bin/bash
# Build the downloadable server packs the full launcher installs from GitHub.
#
#   tools/make_server_packs.sh [out-dir]        (default: build/server-packs)
#
# Writes into out-dir:
#   windstock-server-035.zip   work/server              (Pokemon GO 0.35 server)
#   windstock-server-071.zip   the 0.71 fork on the external drive (0.67 client's server)
#   servers.json               the manifest the launcher reads (sizes, sha256, versions)
#
# Each zip is exactly what stage_server.sh puts in the app bundle's PythonServer/ for
# the lite launcher, so one server tree works either way.
#
# SERVER_071 overrides where the 0.71 fork lives.
# Publishing (gh release upload) is a separate, deliberate step: tools/publish_server_packs.sh.
set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
OUT="${1:-$HERE/build/server-packs}"
SERVER_071="${SERVER_071:-$ROOT/work/server071}"
VERSION="${PACK_VERSION:-$(date +%Y%m%d.%H%M)}"

mkdir -p "$OUT"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pack() {   # id src asset-dirs
    local id="$1" src="$2" assets="$3"
    [ -d "$src" ] || { echo "no server at $src" >&2; exit 1; }
    echo "==> pack $id from $src"
    SERVER_SRC="$src" OUT_DIR="$TMP/$id" ASSET_DIRS="$assets" "$HERE/tools/stage_server.sh" | sed 's/^/    /'
    (cd "$TMP/$id" && rm -f "$OUT/windstock-server-$id.zip" && zip -qr -X "$OUT/windstock-server-$id.zip" .)
    echo "    $(du -h "$OUT/windstock-server-$id.zip" | cut -f1)"
}

pack 035 "$ROOT/work/server" "assets_ios"
pack 071 "$SERVER_071" "assets_ios067"

python3 - "$OUT" "$VERSION" <<'PY'
import hashlib, json, os, sys
out, version = sys.argv[1:3]
meta = {
    "035": ("Pokémon GO 0.35", "The classic Windstock game: the 2016 client with everything we added."),
    "071": ("Pokémon GO 0.71", "The 0.71 server (new gym system, raids) with the 0.67 client."),
}
servers = []
for sid, (name, blurb) in meta.items():
    f = os.path.join(out, f"windstock-server-{sid}.zip")
    h = hashlib.sha256(open(f, "rb").read()).hexdigest()
    servers.append({"id": sid, "name": name, "blurb": blurb, "version": version,
                    "file": os.path.basename(f), "bytes": os.path.getsize(f), "sha256": h})
manifest = {
    "format": 1,
    "servers": servers,
    # What the launcher tells people when their app is older than this. The app
    # binary itself cannot be replaced from inside iOS; this points at the new one.
    # LAUNCHER_BUILD is set when a new launcher is released (tools/publish_server_packs.sh
    # passes the IPA's build); "0" = no banner. NOT the pack version: servers update more often.
    "launcher": {"build": os.environ.get("LAUNCHER_BUILD", "0"), "url": "https://windstock.org/downloads.html"},
}
json.dump(manifest, open(os.path.join(out, "servers.json"), "w"), indent=1, ensure_ascii=False)
print(json.dumps(manifest, indent=1, ensure_ascii=False))
PY
echo "done: $OUT"
