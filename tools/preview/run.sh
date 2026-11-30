#!/bin/sh
# Render the standard preview set into $1 (default ./out). Extra args (e.g. --debug) go to render.js.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ADDON="${ADDON:-$HERE/../../TimeLedger.lua}"
OUT="${1:-./out}"
[ $# -gt 0 ] && shift
mkdir -p "$OUT"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
render() { # name locale scenario-args...
  name=$1; loc=$2; shift 2
  lua5.1 "$HERE/wowmock.lua" "$ADDON" "$HERE/demo_data.lua" "$loc" "$@" > "$TMP/$name.json" 2> "$TMP/$name.log" || { cat "$TMP/$name.log" >&2; exit 1; }
  grep -v 'unimplemented method' "$TMP/$name.log" >&2 || true
  node "$HERE/render.js" "$TMP/$name.json" "$OUT/$name.png" $EXTRA
}
EXTRA="$*"
for loc in zhCN enUS; do
  render "$loc-overview"      "$loc" tab=overview select=0
  render "$loc-overview-lv37" "$loc" tab=overview select=37
  render "$loc-charts"        "$loc" tab=charts
  render "$loc-charts-hover"  "$loc" tab=charts hover=33
done
