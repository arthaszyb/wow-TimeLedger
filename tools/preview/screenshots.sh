#!/bin/sh
# Regenerate the README gallery (docs/screenshots/*.jpg, enUS) from the addon's own code and the demo data.
# Needs lua5.1, node + playwright and ImageMagick (convert). JPEG because parchment does not compress well as PNG.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT="$HERE/../.."
DEST="$ROOT/docs/screenshots"
TOC="$ROOT/TimeLedger.toc"
[ -z "$NODE_PATH" ] && NODE_PATH=$(npm root -g 2>/dev/null) && export NODE_PATH
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$DEST"

# shot <name> <data-file> <scenario args...>
shot() {
  name=$1; data=$2; shift 2
  lua5.1 "$HERE/wowmock.lua" "$TOC" "$HERE/$data" enUS "$@" > "$TMP/$name.json"
  node "$HERE/render.js" "$TMP/$name.json" "$TMP/$name.png" --scale 2 > /dev/null
  convert "$TMP/$name.png" -resize 1212x -strip -interlace JPEG -quality 85 "$DEST/$name.jpg"
  echo "$DEST/$name.jpg"
}

shot overview-lv37 demo_data.lua tab=overview select=37
shot charts-hover  demo_data.lua tab=charts hover=33
shot insights      demo_data.lua tab=insights
shot zones         demo_data.lua tab=zones
shot habits        demo_data.lua tab=habits
shot alts          demo_data.lua tab=alts
shot rep           data_maxlevel.lua tab=rep
shot honor         data_maxlevel.lua tab=honor
shot prof          data_maxlevel.lua tab=prof
shot week          data_maxlevel.lua tab=week
shot instances     data_maxlevel.lua tab=inst
shot gold          data_maxlevel.lua tab=gold
