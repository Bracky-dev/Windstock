#!/bin/bash
# Upload the server packs and manifest as a GitHub release the full launcher reads from
# (Distribution.serverPackBases[0] = .../releases/latest/download/).
#
#   LAUNCHER_BUILD=<build of the newest launcher IPA> tools/make_server_packs.sh
#   tools/publish_server_packs.sh [out-dir]
#
# NOT run automatically: it publishes to GitHub. The repo must be PUBLIC (or the zips
# mirrored to https://windstock.org/servers/ -- the launcher's second source), because
# players' phones download without logging in.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$HERE/build/server-packs}"
REPO="${REPO:-Bracky-dev/Windstock}"
TAG="servers-$(python3 -c "import json;print(json.load(open('$OUT/servers.json'))['servers'][0]['version'])")"
gh release create "$TAG" --repo "$REPO" --latest --title "Servers $TAG" \
   --notes "Windstock server packs for the full launcher." \
   "$OUT/servers.json" "$OUT"/windstock-server-*.zip
echo "https://github.com/$REPO/releases/latest/download/servers.json"
