#!/bin/sh
# Render the standard preview set into $1 (default ./out). Extra args (e.g. --debug) go to render.js.
# Exits non-zero if any render fails or, with --debug, any render reports layout issues.
HERE=$(cd "$(dirname "$0")" && pwd)
TOC="${ADDON:-$HERE/../../TimeLedger.toc}"
OUT="${1:-./out}"
[ $# -gt 0 ] && shift
EXTRA="$*"
DEBUG=0
for a in "$@"; do [ "$a" = "--debug" ] && DEBUG=1; done
[ -z "$NODE_PATH" ] && NODE_PATH=$(npm root -g 2>/dev/null) && export NODE_PATH
mkdir -p "$OUT"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
TOTAL=0; FAILED=0; ISSUES=0; FAILED_NAMES=""; ISSUE_NAMES=""

# render <name> <data-file> <locale> <scenario args...>
render() {
  name=$1; data=$2; loc=$3; shift 3
  TOTAL=$((TOTAL + 1))
  if ! lua5.1 "$HERE/wowmock.lua" "$TOC" "$HERE/$data" "$loc" "$@" > "$TMP/$name.json" 2> "$TMP/$name.log"; then
    echo "FAIL $name (lua)" >&2; cat "$TMP/$name.log" >&2
    FAILED=$((FAILED + 1)); FAILED_NAMES="$FAILED_NAMES $name"; return
  fi
  grep -v 'unimplemented method' "$TMP/$name.log" >&2 || true
  # shellcheck disable=SC2086
  if ! node "$HERE/render.js" "$TMP/$name.json" "$OUT/$name.png" $EXTRA > "$TMP/$name.out" 2> "$TMP/$name.err"; then
    echo "FAIL $name (render.js)" >&2; cat "$TMP/$name.err" >&2
    FAILED=$((FAILED + 1)); FAILED_NAMES="$FAILED_NAMES $name"; return
  fi
  cat "$TMP/$name.out"; cat "$TMP/$name.err" >&2
  if [ "$DEBUG" = 1 ]; then
    n=$(sed -n 's/^== .* -> \([0-9][0-9]*\) issue.*/\1/p' "$TMP/$name.out" | head -n 1)
    if [ -n "$n" ] && [ "$n" -gt 0 ]; then ISSUES=$((ISSUES + n)); ISSUE_NAMES="$ISSUE_NAMES $name($n)"; fi
  fi
}

for loc in zhCN enUS; do
  if [ "$loc" = zhCN ]; then XPH="每小时经验"; CMP="逐级对比"; CUM="到达该级用时"; EFF="每级有效时间"
  else XPH="XP / hour"; CMP="By level"; CUM="Time to reach level"; EFF="Effective per level"; fi
  render "$loc-overview"      demo_data.lua "$loc" tab=overview select=0
  render "$loc-overview-lv37" demo_data.lua "$loc" tab=overview select=37
  render "$loc-charts"        demo_data.lua "$loc" tab=charts
  render "$loc-charts-xph"    demo_data.lua "$loc" tab=charts "click=$XPH"
  render "$loc-charts-hover"  demo_data.lua "$loc" tab=charts hover=33
  render "$loc-insights"      demo_data.lua "$loc" tab=insights
  render "$loc-zones"         demo_data.lua "$loc" tab=zones
  render "$loc-habits"        demo_data.lua "$loc" tab=habits
  render "$loc-alts"          demo_data.lua "$loc" tab=alts
  render "$loc-alts-compare"  demo_data.lua "$loc" tab=alts "click=$CMP" hover=35
  render "$loc-alts-eff"      demo_data.lua "$loc" tab=alts "click=$CMP|$EFF"
  render "$loc-alts-cum"      demo_data.lua "$loc" tab=alts "click=$CMP|$CUM" hover=36
  render "$loc-empty-overview"    data_empty.lua    "$loc" tab=overview
  render "$loc-empty-insights"    data_empty.lua    "$loc" tab=insights
  render "$loc-maxlevel-insights" data_maxlevel.lua "$loc" tab=insights
  render "$loc-maxlevel-alts"     data_maxlevel.lua "$loc" tab=alts
  render "$loc-maxlevel-alts-compare" data_maxlevel.lua "$loc" tab=alts "click=$CMP"
  render "$loc-empty-alts-compare"    data_empty.lua    "$loc" tab=alts "click=$CMP"
  # domain topics: endgame character, leveling character and a fresh install
  for t in rep honor prof week inst gold; do
    render "$loc-maxlevel-$t" data_maxlevel.lua "$loc" tab=$t
  done
  for t in rep honor prof week inst gold; do
    render "$loc-$t" demo_data.lua "$loc" tab=$t
  done
  for t in rep honor prof week inst gold; do
    render "$loc-empty-$t" data_empty.lua "$loc" tab=$t
  done
done

echo "== summary: $TOTAL render(s), $FAILED failed, $ISSUES layout issue(s) (output: $OUT)"
[ -n "$FAILED_NAMES" ] && echo "   failed:$FAILED_NAMES"
[ -n "$ISSUE_NAMES" ] && echo "   with issues:$ISSUE_NAMES"
[ "$FAILED" -eq 0 ] && [ "$ISSUES" -eq 0 ]
