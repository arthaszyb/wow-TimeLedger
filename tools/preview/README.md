# TimeLedger offline preview

Renders the addon's in-game window to PNG without WoW. `wowmock.lua` mocks the WoW UI API, loads
`TimeLedger.lua` plus `demo_data.lua`, and dumps the frame/texture/fontstring tree as JSON;
`render.js` lays it out and draws it with Playwright/Chromium.

This is an approximation: fonts and exact text metrics differ from the game (and `GetStringWidth`
inside the mock is a heuristic), so use it to spot layout problems, not for pixel accuracy.

Run (needs `lua5.1`, Node, and the `playwright` package resolvable by Node):

    ./run.sh [outdir] [--debug]          # standard set, zhCN + enUS
    lua5.1 wowmock.lua ../../TimeLedger.lua demo_data.lua zhCN tab=charts hover=33 > tree.json
    node render.js tree.json out.png [--scale 2] [--crop frame|screen] [--debug]

Scenario args: `tab=overview|charts`, `select=<level, 0=all>`, `hover=<level>`, `scroll=<n>`.
`--debug` outlines truncated / wrapped / overflowing / overlapping texts in red and lists them on stdout.
