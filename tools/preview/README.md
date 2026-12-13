# TimeLedger offline preview and test harness

Renders the addon's in-game window to PNG without WoW, and provides a scriptable fake WoW world for
automated tests.

* `../wowapi.lua` - reusable library: object model (frames, textures, fontstrings, lines, buttons), fonts,
  all mocked WoW globals, a controllable world (`WOW_STATE`), timers, events, login/logout/reset, JSON
  encoder and the UI tree dump. The header of that file documents every `WOW_STATE` field and `WOW.*` function.
* `wowmock.lua` - thin render CLI on top of the library.
* `render.js` - lays the dumped tree out and draws it with Playwright/Chromium.
* `demo_data.lua`, `data_empty.lua`, `data_maxlevel.lua` (+ `demo_lib.lua`, the shared deterministic generator) - data sets.
* `run.sh` - renders the standard set; `selftest.sh` - checks the harness itself with a throwaway fake addon. `screenshots.sh` - regenerates the README gallery (`docs/screenshots`, enUS JPEG).

This is an approximation: fonts and text metrics differ from the game (`GetStringWidth` inside the mock is
a heuristic), so use it to spot layout problems, not for pixel accuracy. `|cAARRGGBB..|r` escapes are
stripped from texts (a leading one colors the whole text).

Requirements: `lua5.1`, Node, and the `playwright` package (`export NODE_PATH=$(npm root -g)` if it is not found).

## Render

    ./run.sh [outdir] [--debug]
    lua5.1 wowmock.lua ../../TimeLedger.toc demo_data.lua zhCN tab=charts hover=33 > tree.json
    node render.js tree.json out.png [--scale 2] [--crop frame|screen] [--debug]

`run.sh` renders zhCN and enUS: overview (all, level 37), charts, charts with the "XP / hour" toggle
pressed (`每小时经验` in zhCN), charts hover, insights, zones, habits, alts (level bands, and the by-level
comparison in its three modes), plus empty-overview, empty-insights,
maxlevel-insights, maxlevel-alts, maxlevel-alts-compare, empty-alts-compare (files like `zhCN-insights.png`). It prints a summary and exits non-zero if
any render fails or, with `--debug`, any render reports issues. `ADDON=<path to .toc>` overrides the addon.

CLI: `lua5.1 wowmock.lua <addon.toc> <data.lua> <locale> [tab=..] [select=N] [hover=N] [scroll=N] [click=<text>]`

1. defines `WOW_STATE = {locale=...}`, loads the library and the data file (which sets `TimeLedgerDB`,
   `TimeLedgerAccountDB`, and `WOW_STATE` fields; nil DBs mean a brand-new install);
2. loads every file listed in the `.toc` (`chunk("TimeLedger", ns)`, one shared `ns`), then fires
   `ADDON_LOADED`, `PLAYER_LOGIN`, `PLAYER_ENTERING_WORLD`;
3. opens the tab with `SlashCmdList.TIMELEDGER(tab)` (default `overview`);
4. scenario, in this order: `scroll=n` (OnMouseWheel on `TimeLedgerFrame`), `select=N` (OnClick of the visible
   Button with `.key == N`), `click=<text>` (OnClick of the visible Button whose FontString child, or `.label`,
   text equals `<text>`; `click=<a>|<b>` clicks several in order), `hover=N` (OnEnter of the visible frame with `.key == N`);
5. prints the JSON tree on stdout. Any addon error (load, event, timer, script, slash, missing click target)
   is printed with a traceback on stderr and the exit code is 1.

`--debug` outlines and lists texts that are truncated, wrapped, overflowing, outside the main frame, outside
their parent frame's visible bounds (parent rect narrowed by `SetClipsChildren` ancestors), or overlapping
each other. Frames with `SetClipsChildren(true)` clip their children when drawn; `CreateLine` regions are drawn.

## Data sets

Same deterministic LCG every run. `demo_data.lua`: v3 `TimeLedgerDB` for a level 38 character (levels 12-25 look
recorded by an older version without xp/context fields, 26+ have everything, `lv[-1]` holds pre-install time,
`heat`, ~55 `sess` over 50 days ending at `WOW_STATE.epoch = 1764500000`) and an account DB with three characters
(a level 60 alt ~15% slower, a level 24 alt ~20% faster on the overlapping levels). `data_empty.lua`: both DBs
nil, level 1. `data_maxlevel.lua`: level 60, full history 1-59 (plus a short `lv[60]`), `mountLv = 40`, no
pre-install row, account DB with only itself.

## Tests (library API)

    WOW_STATE = { locale = "enUS" }
    dofile("tools/wowapi.lua")
    TimeLedgerDB = nil                     -- or a saved table
    WOW_STATE.level = 12
    WOW.login("TimeLedger.toc")            -- load + ADDON_LOADED/PLAYER_LOGIN/PLAYER_ENTERING_WORLD
    WOW.advance(60)                        -- timers, OnUpdate, pending TIME_PLAYED_MSG
    WOW.fire("PLAYER_LEVEL_UP", 13)
    WOW_STATE.secret = { UnitIsAFK = true }    -- API now returns WOW.SECRET
    assert(#WOW.errors == 0)
    WOW.logout(); WOW.reset(); WOW.login("TimeLedger.toc")   -- same saved data, fresh frames/timers/globals

Handler errors are recorded in `WOW.errors` (with traceback) instead of thrown, like in the game; set
`WOW.strict = true` to rethrow. `WOW.echo = true` mirrors chat/errors/warnings to stderr. `date()`/`time(table)`
use UTC plus `WOW_STATE.tzOffset` so results are deterministic.

`./selftest.sh` builds a tiny fake addon (two files sharing `ns`, frame, ticker, event handler, secret-guarded
read, slash window with a line and buttons) in a temp dir, runs it through login/advance/fire/logout/reset and the
render CLI, and prints PASS or FAIL.

## Quest-frame styling and fonts (approximations)

* `render.js` draws `Interface\\QuestFrame\\QuestBG` (or any atlas named `*Parchment*`/`*QuestBG*`) as a seeded procedural
  parchment, and a backdrop with `edgeFile` `UI-DialogBox-Border` as a bevelled grey-gold frame with corner plates
  (tinted by `SetBackdropBorderColor`; drawn last so it covers the inset parchment edge). Any other textured region
  draws nothing; `WHITE8X8`/`SetColorTexture` draw flat colour as before.
* Text shadow follows `SetShadowOffset`/`SetShadowColor` (none for offset 0,0 or alpha 0; `Quest*` fonts default to none).
* Fonts: Marcellus (OFL, `fonts/`, loaded as data-URL `@font-face`) stands in for Friz Quadrata; for zhCN the Latin glyphs
  also come from Marcellus and CJK from AR PL UKai (`apt-get install -y fonts-arphic-ukai`), a Kai face like the zhCN client's ARKai.
  Text is measured after the fonts are loaded.
* Simulator: `C_Texture.GetAtlasInfo` is nil unless `WOW_STATE.atlases[name]` is set; `Texture:SetTexture(path)` returns true
  unless `WOW_STATE.missingTextures[path]`; `SetAtlas`, `SetTexCoord` are recorded.
* `style_test.lua` is a fake addon built per this contract; `selftest.sh` renders it and checks the parchment pixels.
