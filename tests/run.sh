#!/bin/sh
# Full test run: static checks, unit tests, simulation tests, simulator self-test and
# layout checks of every tab in both languages. Pass --no-render to skip the browser part.
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
echo "== luacheck"
luacheck . --formatter plain
echo "luacheck: clean"
echo "== unit tests"
lua5.1 tests/test_analysis.lua "$ROOT"
echo "== simulation tests"
lua5.1 tests/test_tracker.lua "$ROOT"
echo "== sync tests"
lua5.1 tests/test_sync.lua "$ROOT"
if [ "$1" != "--no-render" ]; then
    [ -z "$NODE_PATH" ] && NODE_PATH=$(npm root -g 2>/dev/null) && export NODE_PATH
    echo "== simulator self-test"
    sh tools/preview/selftest.sh
    echo "== layout checks (all tabs, zhCN + enUS)"
    OUT=$(mktemp -d)
    sh tools/preview/run.sh "$OUT" --debug | tail -1
    rm -rf "$OUT"
fi
echo "ALL TESTS PASSED"
