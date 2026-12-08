#!/bin/bash
# The few Python files the FULL launcher carries in its bundle (PythonCore/): ws_boot,
# the Windstock Online tunnel and what it imports, plus the certificate the tunnel
# presents to the game. That is enough for Server > Windstock to work before any server
# pack has been downloaded; everything else comes from the packs (make_server_packs.sh).
#
#   tools/stage_core.sh [out-dir]       (default: Staging/PythonCore)
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
SERVER="$(cd "$HERE/.." && pwd)/work/server"
OUT="${1:-$HERE/Staging/PythonCore}"
rm -rf "$OUT"; mkdir -p "$OUT/certs"
# gmm = the map-tile recolouring the tunnel does (without it: no roads); online_pins = pins.
for f in tunnel.py netbase.py datadir.py gmm.py gmm_crypt.py online_pins.py; do cp "$SERVER/$f" "$OUT/"; done
cp "$HERE/WindstockLauncher/Server/ws_boot.py" "$OUT/"
cp "$SERVER"/certs/server.crt "$SERVER"/certs/server.key "$SERVER"/certs/ca.crt "$OUT/certs/"
echo "core: $(du -sh "$OUT" | cut -f1) in $OUT"
