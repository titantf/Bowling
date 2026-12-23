#!/bin/bash
# Fills a release: package.sh <tree> <extra>
#   <tree>   the tf/ tree with the plugin, the configs and the translations. The map and the sounds are added, so
#            bowling.zip is all a server needs.
#   <extra>  more files of the release: bowling-update.zip (the tree without the map and the sounds, for a server that
#            has them) and bowling-fastdl.zip (compressed map and sounds for a download host).
set -euo pipefail
tree=$(realpath "$1") extra=$(realpath "$2")
root=$(cd "$(dirname "$0")/.." && pwd)

pack() { # <folder> <zip>
	python3 - "$1" "$2" <<'PY'
import os, sys, zipfile
folder, target = sys.argv[1:]
with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as z:
    for base, dirs, names in os.walk(folder):
        dirs.sort()
        for name in sorted(names):
            path = os.path.join(base, name)
            z.write(path, os.path.relpath(path, folder).replace(os.sep, "/"))
PY
}

pack "$tree" "$extra/bowling-update.zip"
pack "$root/fastdl" "$extra/bowling-fastdl.zip"
mkdir -p "$tree/maps" "$tree/sound/bowling"
cp "$root/maps/bowl_alley_rc1.bsp" "$tree/maps/"
cp "$root"/sound/bowling/{hit,roll}.wav "$tree/sound/bowling/"
