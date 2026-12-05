-- Sync between computers (Sync.lua, UI_Sync.lua): codec, merge rules, and two simulated computers
-- exchanging a character's records through the real addon. Run: lua5.1 tests/test_sync.lua
local ROOT = arg and arg[1] or "."
package.path = ROOT .. "/tests/?.lua;" .. package.path
local T = require("testlib")
dofile(ROOT .. "/tools/wowapi.lua")
local TOC = ROOT .. "/TimeLedger.toc"
local S = WOW_STATE
local SEC, MIN, HOUR = 1000, 60000, 3600000

local BASE_STATE = {}
for k, v in pairs(S) do BASE_STATE[k] = v end

local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end

local function Fresh(state, db, adb)
    if WOW.ns then WOW.reset() end
    for k in pairs(S) do S[k] = nil end
    for k, v in pairs(BASE_STATE) do S[k] = v end
    for k, v in pairs(state or {}) do S[k] = v end
    S.secret = (state and state.secret) or {}
    TimeLedgerDB, TimeLedgerAccountDB = db, adb
    WOW.clearOutput()
    return WOW.login(TOC)
end

local function NoErrors()
    T.eq(#WOW.errors, 0, "Lua errors: " .. table.concat(WOW.errors, "\n"))
    for _, line in ipairs(WOW.chat) do
        T.ok(not line:find(WOW.ns.L.err, 1, true), "addon reported: " .. line)
    end
end

local function sum(t)
    local s = 0
    for _, v in pairs(t or {}) do s = s + v end
    return s
end

local function CheckLevels(lv)
    for l, rec in pairs(lv) do
        if l > 0 then
            T.eq(sum(rec.s), rec.t, "Lv " .. l .. " states sum to t")
            T.eq(sum(rec.m), rec.t, "Lv " .. l .. " maps sum to t")
        end
    end
end

local function Total(lv)
    local t = 0
    for _, r in pairs(lv) do t = t + r.t + (r.p or 0) end
    return t
end

---------------------------------------------------------------------------
-- codec
---------------------------------------------------------------------------
T.test("codec: round trip, ASCII only, damage and truncation are detected", function()
    local ns = Fresh({ level = 10 })
    local Sy = ns.S
    local samples = { "", "a", ("x"):rep(5000), "{lv={[42]={t=1,s={combat=1}}},maps={[-109]=\"阿塔哈卡神庙\"}}" }
    local seed = 11
    local rnd = {}
    for i = 1, 200000 do seed = (seed * 1103515245 + 12345) % 2147483648; rnd[i] = string.char(seed % 256) end
    samples[#samples + 1] = table.concat(rnd)        -- fills the dictionary
    for _, s in ipairs(samples) do
        local enc = Sy.Compress(s)
        T.ok(not enc:find("[^%w%+/]"), "base64 alphabet only")
        T.eq(Sy.Decompress(enc), s, "round trip of " .. #s .. " bytes")
    end
    local text = ns.U.Pack({ a = 1, b = { "x", "y" } })
    local enc = Sy.Encode(text)
    T.ok(enc:match("^TL1:%d+:%d+:"), "header")
    T.eq(ns.U.Pack(Sy.Decode(enc)), text)
    -- line breaks and spaces from copying are ignored
    T.eq(ns.U.Pack(Sy.Decode("  " .. enc:sub(1, 20) .. "\n" .. enc:sub(21) .. "\n")), text)
    T.eq(select(2, Sy.Decode(enc:sub(1, #enc - 3))), "broken", "truncated")
    local bad = enc:sub(1, -6) .. (enc:sub(-5, -5) == "A" and "B" or "A") .. enc:sub(-4)
    T.eq(select(2, Sy.Decode(bad)), "broken", "one character changed")
    T.eq(select(2, Sy.Decode("hello")), "notours")
    T.eq(select(2, Sy.Decode("TL9:1:1:AA")), "newer", "a later format")
    NoErrors()
end)

---------------------------------------------------------------------------
-- merge rules on hand-built records
---------------------------------------------------------------------------
-- Computer A installed at Lv 42 (Lv 1-41 before install), recorded 42-47 and 52-53.
-- Computer B installed at Lv 47: its pre-install total includes what A recorded for 42-46.
local function TwoCopies()
    local A = {
        ver = 5, preLv = 42, baselined = true, maps = { [10] = "Stranglethorn", [1657] = false },
        lv = {
            [-1] = { t = 0, p = 81 * HOUR, s = {}, m = {} },
            [42] = { t = 3 * HOUR, p = 1 * HOUR, s = { combat = 2 * HOUR, idle = 1 * HOUR }, m = { [10] = 3 * HOUR }, xp = 100, xmax = 120 },
            [47] = { t = 45 * MIN, p = 0, s = { combat = 45 * MIN }, m = { [10] = 45 * MIN } },
            [53] = { t = 2 * HOUR, p = 0, s = { combat = 2 * HOUR }, m = { [10] = 2 * HOUR }, d = 2 },
        },
        sess = { { s = 1000, e = 1000 + 3600, t = HOUR }, { s = 900000, e = 900000 + 7200, t = 2 * HOUR } },
        heat = { [5] = { t = HOUR, xp = 10 } },
        day = { [20261201] = { t = HOUR, a = { world = HOUR }, m = 500, gi = { loot = 100 } } },
        runs = { { i = 109, n = "Temple", k = "party", lv = 53, s = 900100, t = 90 * MIN } },
        rep = { [69] = { n = "Darnassus", v = 9500, r = 6, lo = 9000, hi = 21000, g = 500, m = { [10] = 500 }, a = { world = 500 }, at = 900000 } },
        prof = { [164] = { n = "Blacksmithing", r = 160, mx = 225, h = { { 140, 5 * HOUR, 1500 }, { 160, 9 * HOUR, 900500 } },
            c = { r = 140, at = 1500, tr = 1000 } } },
        pvp = { hon = 50, gh = 50, ah = { world = 50 } },
        gold = { m = 5000, i = { loot = 300 }, lm = { [10] = 300 } },
        act = { world = 3 * HOUR }, tp = 6 * HOUR,
    }
    local B = {
        ver = 5, preLv = 47, baselined = true, maps = { [16] = "Azshara", [1657] = "Darnassus" },
        lv = {
            [-1] = { t = 0, p = 100 * HOUR, s = {}, m = {} },               -- 1-46 as /played saw it on B
            [47] = { t = 30 * MIN, p = 50 * MIN, s = { combat = 30 * MIN }, m = { [16] = 30 * MIN } },  -- 50m = A's 45m + 5m unrecorded
            [48] = { t = 4 * HOUR, p = 0, s = { combat = 4 * HOUR }, m = { [16] = 4 * HOUR }, xmax = 130 },
            [53] = { t = HOUR, p = 0, s = { idle = HOUR }, m = { [1657] = HOUR }, d = 1 },
        },
        sess = { { s = 500000, e = 500000 + 4 * 3600, t = 4 * HOUR } },
        heat = { [5] = { t = HOUR, xp = 5 }, [6] = { t = HOUR } },
        day = { [20261201] = { t = 2 * HOUR, a = { city = 2 * HOUR }, m = 200, gi = { quest = 50 } } },
        runs = { { i = 43, n = "Wailing Caverns", k = "party", lv = 48, s = 500100, t = 60 * MIN } },
        rep = { [69] = { n = "Darnassus", v = 9000, r = 6, lo = 9000, hi = 21000, g = 300, m = { [16] = 300 }, a = { world = 300 }, at = 500000 },
                [529] = { n = "Argent Dawn", v = 100, r = 4, g = 100, at = 500000 } },
        prof = { [164] = { n = "Blacksmithing", r = 150, mx = 225, h = { { 150, 1 * HOUR, 503600 } }, c = { r = 145, at = 500000, rc = 2000 } } },
        pvp = { hon = 10, gh = 10, ah = { world = 10 } },
        gold = { m = 4000, i = { loot = 200 }, lm = { [16] = 200 } },
        act = { world = HOUR, city = 2 * HOUR }, tp = 5 * HOUR,
    }
    return A, B
end

T.test("merge: recorded time adds up, pre-install time is not counted twice", function()
    local ns = Fresh({ level = 54 })
    local A, B = TwoCopies()
    local v = ns.S.Merge({ { d = A, live = true }, { d = B, at = 2000 } })
    T.eq(v.preLv, 42, "the copy installed first defines the levels before install")
    T.eq(v.lv[-1].p, 81 * HOUR, "Lv 1-41 from A, not B's larger total that includes A's records")
    T.eq(v.lv[42].t, 3 * HOUR); T.eq(v.lv[42].p, HOUR)
    -- Lv 47: A recorded 45m, B recorded 30m and knew 50m from before its install (A's 45m + 5m)
    T.eq(v.lv[47].t, 75 * MIN); T.eq(v.lv[47].p, 5 * MIN, "only the unrecorded 5 minutes")
    T.eq(v.lv[48].t, 4 * HOUR, "a level only B recorded")
    T.eq(v.lv[53].t, 3 * HOUR); T.eq(v.lv[53].s.combat, 2 * HOUR); T.eq(v.lv[53].s.idle, HOUR); T.eq(v.lv[53].d, 3)
    T.eq(v.lv[42].xmax, 120, "XP needed is a value, not an amount")
    CheckLevels(v.lv)
    T.eq(Total(v.lv), (81 + 1 + 3) * HOUR + 75 * MIN + 5 * MIN + 4 * HOUR + 3 * HOUR)
    -- names, heat, sessions, runs in time order
    T.eq(v.maps[16], "Azshara"); T.eq(v.maps[1657], "Darnassus", "a name beats a missing name")
    T.eq(v.heat[5].t, 2 * HOUR); T.eq(v.heat[5].xp, 15); T.eq(v.heat[6].t, HOUR)
    T.eq(#v.sess, 3); T.eq(v.sess[2].s, 500000, "sessions sorted by start")
    T.eq(#v.runs, 2); T.eq(v.runs[1].n, "Wailing Caverns")
    -- a day played on both computers
    local day = v.day[20261201]
    T.eq(day.t, 3 * HOUR); T.eq(day.a.world, HOUR); T.eq(day.a.city, 2 * HOUR); T.eq(day.gi.loot, 100); T.eq(day.gi.quest, 50)
    T.eq(day.m, 500, "the balance is the live copy's, not a sum")
    -- current values from the live copy, gains added
    T.eq(v.rep[69].v, 9500); T.eq(v.rep[69].g, 800); T.eq(v.rep[69].m[16], 300); T.eq(v.rep[69].at, 900000)
    T.eq(v.rep[529].v, 100, "a faction only the other copy knows")
    T.eq(v.gold.m, 5000); T.eq(v.gold.i.loot, 500)
    T.eq(v.pvp.hon, 50); T.eq(v.pvp.gh, 60)
    T.eq(v.act.city, 2 * HOUR); T.eq(v.tp, 11 * HOUR)
    -- profession: current rank from the live copy, history in time order on a shared played-time clock
    local p = v.prof[164]
    T.eq(p.r, 160); T.eq(#p.h, 3)
    T.eq(p.h[1][1], 140); T.eq(p.h[2][1], 150); T.eq(p.h[3][1], 160)
    T.eq(p.h[2][2], HOUR + HOUR, "A's first hour, then all of B's session by 503600")
    T.ok(p.h[3][2] > p.h[2][2], "the clock only moves forward")
    T.eq(p.c.r, 140); T.eq(p.c.tr, 1000); T.eq(p.c.rc, 2000)
    -- the analysis runs on the merged view
    local ctx = { db = v, cur = 54, maxLevel = 60, now = 900000 + 7200, today = 20261201 }
    T.ok(ns.A.Levels(ctx)[1], "levels"); T.eq(ns.AD.Instances(ctx, "level").n, 2)
    T.ok(ns.AD.Professions(ctx).list[1], "professions")
    NoErrors()
end)

T.test("merge: nothing imported means the records themselves, no copy", function()
    local ns = Fresh({ level = 20 })
    local db = TimeLedgerDB
    T.ok(ns.S.View(db) == db)
    db.ext = {}
    T.ok(ns.S.View(db) == db)
    NoErrors()
end)

---------------------------------------------------------------------------
-- two computers, the real addon
---------------------------------------------------------------------------
local function Play(minutes, opts)
    opts = opts or {}
    for _ = 1, minutes do
        WOW.fire("PLAYER_REGEN_DISABLED"); S.combat = true
        WOW.advance(30)
        WOW.fire("PLAYER_REGEN_ENABLED"); S.combat = false
        S.moving = true; WOW.advance(30); S.moving = false
        if opts.xp then
            S.xp = math.min(S.xpMax - 1, S.xp + opts.xp)
            WOW.fire("PLAYER_XP_UPDATE", "player")
        end
    end
end

local function LevelUp()
    S.level, S.xp, S.xpMax = S.level + 1, 0, S.xpMax + 1000
    WOW.fire("PLAYER_LEVEL_UP", S.level)
    WOW.fire("PLAYER_XP_UPDATE", "player")
    WOW.advance(2)
end

-- computer A plays Lv 42-43, computer B (installed later) Lv 44; returns both saved files and B's export
local function Scenario()
    -- A: installed at Lv 42 with 80 h played
    Fresh({ level = 42, xp = 0, xpMax = 100000, played = 80 * 3600, playedLevel = 0, mapID = 10, mapNames = { [10] = "Stranglethorn" } })
    WOW.advance(5)
    Play(60, { xp = 1500 }); LevelUp(); Play(40, { xp = 2000 })
    WOW.logout()
    local fileA = Copy(TimeLedgerDB)
    local playedA = 80 * 3600 + 100 * 60
    -- B: a fresh install on another computer, the next day, Lv 43 with A's time in /played
    S.epoch = S.epoch + 86400
    Fresh({ level = 43, xp = 50000, xpMax = 101000, played = playedA + 600, playedLevel = 40 * 60 + 600,
        mapID = 16, mapNames = { [16] = "Azshara" }, epoch = S.epoch })
    WOW.advance(5)
    Play(30, { xp = 1500 }); LevelUp(); Play(50, { xp = 1500 })
    local fileB = TimeLedgerDB
    -- /played when the character is next logged in anywhere: Lv 44 so far was all on B
    local after = { played = playedA + 600 + 80 * 60, playedLevel = 50 * 60 }
    return fileA, fileB, after
end

T.test("two computers: export on one, import on the other, records merge once", function()
    local fileA, fileB, after = Scenario()
    local ns = WOW.ns
    T.ok(fileA.dev ~= fileB.dev, "each copy has its own device ID")
    local exportB = ns.S.Export(fileB, ns.T.CharKey())
    WOW.logout()
    -- back on A, with /played as the server reports it
    S.epoch = S.epoch + 3600
    Fresh({ level = 44, xp = 20000, xpMax = 102000, mapID = 10, mapNames = { [10] = "Stranglethorn" }, epoch = S.epoch,
        played = after.played, playedLevel = after.playedLevel }, fileA)
    WOW.advance(5)
    local db = TimeLedgerDB
    local before = Total(ns.S.View(db).lv)
    local res = WOW.ns.S.Import(db, exportB, WOW.ns.T.CharKey())
    T.ok(res, "imported")
    T.eq(res.added, 1); T.eq(res.updated, 0)
    local v = WOW.ns.S.View(db)
    T.ok(v ~= db, "a merged view")
    CheckLevels(v.lv)
    T.eq(v.preLv, 42)
    T.ok(v.lv[43].t > db.lv[43].t, "Lv 43 has both computers' time")
    T.near(v.lv[43].p, 10 * MIN, 10 * SEC, "the 10 minutes /played knew of that neither computer recorded")
    T.ok(v.lv[44].t >= db.ext[fileB.dev].d.lv[44].t and db.ext[fileB.dev].d.lv[44].t > 45 * MIN, "Lv 44 recorded on B is there")
    T.near(v.lv[44].p, 0, 10 * SEC, "A's pre-install time at Lv 44 is B's recorded time")
    T.eq(v.maps[16], "Azshara")
    -- A reads /played only on its first login, so alone it misses everything played elsewhere since:
    -- B's 30 minutes at Lv 43, the 10 unrecorded ones and B's 50 at Lv 44. Merged, the total is /played.
    local played = (after.played + 5) * SEC
    T.near(before, played - 90 * MIN, 70 * SEC, "A's own records")
    T.near(Total(v.lv), played, 70 * SEC, "merged total matches /played: nothing counted twice")
    -- the merged view is reused while the window refreshes, and rebuilt after a while, on events and imports
    T.ok(WOW.ns.S.View(db) == v, "reused right away")
    WOW.advance(3)
    T.ok(WOW.ns.S.View(db) == v, "reused within a few seconds")
    WOW.advance(WOW.ns.S.VIEW_TTL)
    local v2 = WOW.ns.S.View(db)
    T.ok(v2 ~= v, "rebuilt after VIEW_TTL")
    WOW.ns.S.Invalidate()
    T.ok(WOW.ns.S.View(db) ~= v2, "rebuilt on demand")
    v2 = WOW.ns.S.View(db)
    WOW.fire("PLAYER_LEVEL_UP", 45)
    T.ok(WOW.ns.S.View(db) ~= v2, "a level-up shows fresh records")
    v = WOW.ns.S.View(db)
    -- importing the same text again changes nothing
    local res2 = WOW.ns.S.Import(db, exportB, WOW.ns.T.CharKey())
    T.eq(res2.added, 0); T.eq(res2.updated, 0); T.eq(res2.same, 1)
    T.near(Total(WOW.ns.S.View(db).lv), Total(v.lv), 2 * SEC, "idempotent")
    -- sessions of both computers count towards the play time per day
    T.eq(#v.sess, #db.sess + #fileB.sess)
    -- alts summary and /played check use the merged records
    WOW.ns.T.UpdateAccount()
    local me = TimeLedgerAccountDB.chars[WOW.ns.T.CharKey()]
    T.ok(me.lv[44] ~= nil, "the alt comparison sees Lv 44 from B")
    NoErrors()
end)

T.test("two computers: the export carries imported records on, never back over the live ones", function()
    local fileA, fileB = Scenario()
    local ns = WOW.ns
    local exportB = ns.S.Export(fileB, ns.T.CharKey())
    WOW.logout()
    Fresh({ level = 44, xp = 0, xpMax = 102000 }, fileA)
    local key = WOW.ns.T.CharKey()
    T.ok(WOW.ns.S.Import(TimeLedgerDB, exportB, key))
    WOW.advance(120)
    local exportA = WOW.ns.S.Export(TimeLedgerDB, key)       -- A's records + B's snapshot
    fileA = TimeLedgerDB
    WOW.logout()
    -- on B: A is new, B's own snapshot in A's export is skipped
    local liveB = Copy(fileB.lv)
    Fresh({ level = 44, xp = 0, xpMax = 102000 }, fileB)
    local res = WOW.ns.S.Import(TimeLedgerDB, exportA, key)
    T.eq(res.added, 1); T.eq(res.same, 0)
    T.eq(TimeLedgerDB.ext[fileB.dev], nil, "never a snapshot of itself")
    for lv, r in pairs(liveB) do T.ok(TimeLedgerDB.lv[lv].t >= r.t, "B's live records untouched at Lv " .. lv) end
    -- a third computer gets both from A's export
    Fresh({ level = 44, xp = 0, xpMax = 102000 }, nil, nil)
    res = WOW.ns.S.Import(TimeLedgerDB, exportA, key)
    T.eq(res.added, 2, "A and B")
    -- a newer export of A replaces A's snapshot, an older one does not
    S.epoch = S.epoch + 600
    Fresh({ level = 44, xp = 0, xpMax = 102000 }, fileA)
    WOW.advance(300)
    local exportA2 = WOW.ns.S.Export(TimeLedgerDB, key)
    WOW.logout()
    local fileC = TimeLedgerDB
    Fresh({ level = 44, xp = 0, xpMax = 102000 }, nil, nil)
    WOW.ns.S.Import(TimeLedgerDB, exportA2, key)
    res = WOW.ns.S.Import(TimeLedgerDB, exportA, key)
    T.eq(res.updated, 0, "the older export of A is ignored")
    T.ok(fileC ~= TimeLedgerDB)
    NoErrors()
end)

T.test("import refuses another character, its own records and damaged text", function()
    local fileA, fileB = Scenario()
    local ns = WOW.ns
    local key = ns.T.CharKey()
    local exportB = ns.S.Export(fileB, key)
    local res, err = ns.S.Import(fileB, exportB, key)
    T.eq(res, nil); T.eq(err, "self")
    local _, err2, who = ns.S.Import(fileA, exportB, "Someone-Else")
    T.eq(err2, "char"); T.eq(who, key)
    T.eq(select(2, ns.S.Import(fileA, exportB:sub(1, -10), key)), "broken")
    T.eq(select(2, ns.S.Import(fileA, "not an export", key)), "notours")
    T.eq(fileA.ext, nil, "nothing stored after a refusal")
    NoErrors()
end)

T.test("records exported by an older data version are upgraded on import", function()
    local ns = Fresh({ level = 54 })
    local key = ns.T.CharKey()
    local old = { ver = 4, preLv = 50, lv = { [53] = { t = 100 * MIN, p = 0, s = { dungeon = 40 * MIN, idle = 60 * MIN }, m = { [51] = 100 * MIN },
        mx = { [51] = { dungeon = 40 * MIN, idle = 60 * MIN } } } },
        runs = { { i = 109, n = "Temple", k = "party", lv = 53, s = 10, t = 90 * MIN, st = { dungeon = 40 * MIN, idle = 50 * MIN } } } }
    local text = ns.S.Encode(ns.U.Pack({ f = 1, k = key, v = 4, at = 5, dev = "other", parts = { other = { at = 5, d = old } } }))
    T.ok(ns.S.Import(TimeLedgerDB, text, key))
    local snap = TimeLedgerDB.ext.other.d
    T.eq(snap.ver, ns.T.DB_VERSION)
    T.eq(snap.lv[53].s.dungeon, 90 * MIN, "the run's idle time is dungeon time")
    T.eq(type(snap.runs[1]), "string", "finished runs are stored packed")
    -- a newer data version is refused
    local newer = ns.S.Encode(ns.U.Pack({ f = 1, k = key, v = ns.T.DB_VERSION + 1, at = 5, dev = "x", parts = {} }))
    T.eq(select(2, ns.S.Import(TimeLedgerDB, newer, key)), "newer")
    NoErrors()
end)

---------------------------------------------------------------------------
-- the dialog and the commands
---------------------------------------------------------------------------
local function Chat(text)
    for _, line in ipairs(WOW.chat) do if line:find(text, 1, true) then return true end end
    return false
end

for _, locale in ipairs({ "enUS", "zhCN" }) do
    T.test("sync dialog: export, paste, import, clear (" .. locale .. ")", function()
        BASE_STATE.locale = locale
        local fileA, fileB = Scenario()
        local ns = WOW.ns
        local L = ns.L
        local exportB = ns.S.Export(fileB, ns.T.CharKey())
        WOW.logout()
        Fresh({ level = 44, xp = 0, xpMax = 102000, locale = locale }, fileA)
        L = WOW.ns.L
        -- export through the command: the text is in the box, selected and focused
        SlashCmdList.TIMELEDGER("export")
        local f, V = WOW.ns.UI.SyncFrame()
        T.ok(f:IsVisible(), "dialog open")
        local text = V.edit:GetText()
        T.ok(text:match("^TL1:"), "export text in the box")
        T.ok(V.edit._hlAll and WOW.focus == V.edit, "selected and focused for Ctrl+C")
        -- typing over the export puts it back
        WOW.typeText(V.edit, "oops")
        T.eq(V.edit:GetText(), text)
        -- import: paste, click the button
        WOW.runScript(WOW.findButton(L.syncImport), "OnClick")
        T.eq(V.edit:GetText(), "")
        local confirm = WOW.findButton(L.syncConfirm)
        T.ok(confirm, "confirm button shown in import mode")
        WOW.typeText(V.edit, "\n" .. exportB .. "  \n")
        WOW.runScript(confirm, "OnClick")
        T.ok(Chat(string.format(L.syncDone, 1, 0, 0)), "success message")
        T.ok(TimeLedgerDB.ext[fileB.dev], "stored")
        T.ok(V.status:GetText():find(string.format(L.syncOther, 1, "", "", ""):sub(1, 6), 1, true), "status lists the other computer")
        -- wrong text: message in the dialog, nothing changes
        WOW.typeText(V.edit, "garbage")
        WOW.runScript(confirm, "OnClick")
        T.eq(V.result:GetText(), L.syncErr_notours)
        -- every page renders the merged records
        for _, tab in ipairs({ "overview", "charts", "insights", "zones", "habits", "alts", "dungeons", "rep", "honor", "prof", "week", "inst", "gold" }) do
            SlashCmdList.TIMELEDGER(tab)
            for _, fr in ipairs(WOW.frames) do
                if fr:IsVisible() and fr:GetScript("OnEnter") then WOW.runScript(fr, "OnEnter"); WOW.runScript(fr, "OnLeave") end
            end
        end
        -- the button on the main window opens the dialog
        f:Hide()
        WOW.runScript(WOW.findButton(L.syncButton), "OnClick")
        T.ok(f:IsVisible())
        -- clear asks first
        SlashCmdList.TIMELEDGER("import clear")
        T.ok(TimeLedgerDB.ext ~= nil, "not yet")
        SlashCmdList.TIMELEDGER("import clear confirm")
        T.eq(TimeLedgerDB.ext, nil, "cleared")
        T.ok(Chat(string.format(L.syncCleared, 1)))
        NoErrors()
        BASE_STATE.locale = nil
    end)
end

T.test("reset also removes imported records", function()
    local fileA, fileB = Scenario()
    local ns = WOW.ns
    local exportB = ns.S.Export(fileB, ns.T.CharKey())
    WOW.logout()
    Fresh({ level = 44, xp = 0, xpMax = 102000 }, fileA)
    T.ok(WOW.ns.S.Import(TimeLedgerDB, exportB, WOW.ns.T.CharKey()))
    SlashCmdList.TIMELEDGER("reset confirm")
    T.eq(TimeLedgerDB.ext, nil)
    T.ok(TimeLedgerDB.dev, "the device ID stays")
    NoErrors()
end)

T.done("sync tests:")
