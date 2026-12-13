-- Simulation tests: drive the real addon through tools/wowapi.lua (events, timers, game state)
-- and check what it records. Run from the repository root: lua5.1 tests/test_tracker.lua
local ROOT = arg and arg[1] or "."
package.path = ROOT .. "/tests/?.lua;" .. package.path
local T = require("testlib")
dofile(ROOT .. "/tools/wowapi.lua")
local TOC = ROOT .. "/TimeLedger.toc"
local S = WOW_STATE
local SEC = 1000

---------------------------------------------------------------------------
-- helpers
---------------------------------------------------------------------------
local BASE_STATE = {}
for k, v in pairs(S) do BASE_STATE[k] = v end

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

local function sum(t)
    local s = 0
    for _, v in pairs(t or {}) do s = s + v end
    return s
end

-- every recorded level must be internally consistent
local function CheckInvariants(db)
    for lv, rec in pairs(db.lv) do
        if lv > 0 then
            T.eq(sum(rec.s), rec.t, "Lv " .. lv .. " states sum to t")
            T.eq(sum(rec.m), rec.t, "Lv " .. lv .. " maps sum to t")
            if rec.cx then T.eq(sum(rec.cx), rec.t, "Lv " .. lv .. " contexts sum to t") end
            if rec.mx then
                local s = 0
                for _, m in pairs(rec.mx) do s = s + sum(m) end
                T.eq(s, rec.t, "Lv " .. lv .. " map x state sums to t")
            end
            if rec.mxp then T.eq(sum(rec.mxp), rec.xp or 0, "Lv " .. lv .. " XP per map sums to xp") end
            if rec.cxp then T.eq(sum(rec.cxp), rec.xp or 0, "Lv " .. lv .. " XP per context sums to xp") end
            if rec.dm then T.eq(sum(rec.dm), rec.d or 0, "Lv " .. lv .. " deaths per map sum to d") end
            T.ok((rec.tm or 0) <= (rec.s.travel or 0), "Lv " .. lv .. " mounted travel <= travel")
        end
    end
end

local function NoErrors()
    T.eq(#WOW.errors, 0, "Lua errors: " .. table.concat(WOW.errors, "\n"))
    for _, line in ipairs(WOW.chat) do
        T.ok(not line:find(WOW.ns.L.err, 1, true), "addon reported: " .. line)
    end
end

local function Rec(lv) return TimeLedgerDB.lv[lv] end

---------------------------------------------------------------------------
-- time
---------------------------------------------------------------------------
T.test("fresh install: pre-install time from /played, then states are recorded", function()
    Fresh({ level = 5, xp = 100, xpMax = 1000, played = 7200, playedLevel = 600 })
    WOW.advance(5)                       -- calibration request + reply
    local db = TimeLedgerDB
    T.ok(db.baselined, "baselined")
    T.eq(db.preLv, 5)
    T.near(db.lv[-1].p, (7200 - 600) * SEC, 6 * SEC, "older levels merged")
    T.near(Rec(5).p, 600 * SEC, 6 * SEC, "current level's pre-install part")
    S.moving = true
    WOW.advance(120)
    S.moving = false
    WOW.advance(60)
    T.near(Rec(5).s.travel, 120 * SEC, 61 * SEC, "travel")
    CheckInvariants(db)
    NoErrors()
end)

T.test("combat is timed exactly from the combat events", function()
    Fresh({ level = 10 })
    WOW.advance(30)
    WOW.fire("PLAYER_REGEN_DISABLED"); S.combat = true
    WOW.advance(37)
    WOW.fire("PLAYER_REGEN_ENABLED"); S.combat = false
    WOW.advance(60)
    T.near(Rec(10).s.combat, 37 * SEC, 1.5 * SEC)
    CheckInvariants(TimeLedgerDB)
    NoErrors()
end)

T.test("all time inside an instance is filed as dungeon (but AFK and dead), open-world combat as combat", function()
    Fresh({ level = 20, mapID = 40, mapNames = { [40] = "Westfall" } })
    WOW.advance(30)                         -- samples come every 60 s from login
    WOW.fire("PLAYER_REGEN_DISABLED"); S.combat = true
    WOW.advance(25)
    WOW.fire("PLAYER_REGEN_ENABLED"); S.combat = false
    WOW.advance(60)                         -- t = 115
    WOW.fire("PLAYER_LEAVING_WORLD")        -- the loading screen into the instance
    -- the map API has no map inside (like the classic client): the instance is its own zone anyway
    S.inInstance, S.instanceType, S.inGroup, S.mapID = true, "party", true, nil
    S.instance = { name = "Deadmines", id = 36 }
    WOW.advance(5)
    WOW.fire("PLAYER_ENTERING_WORLD", false, false)
    local idleOutside = Rec(20).s.idle
    WOW.advance(60)                                                   -- idle inside
    WOW.fire("PLAYER_REGEN_DISABLED"); S.combat = true
    WOW.advance(40)
    WOW.fire("PLAYER_REGEN_ENABLED"); S.combat = false
    WOW.advance(20)                                                   -- t = 240
    S.moving = true; WOW.advance(60); S.moving = false                 -- running between packs
    S.afk = true; WOW.advance(60); S.afk = false
    S.dead = true; WOW.fire("PLAYER_DEAD"); WOW.advance(60); S.dead = false
    WOW.advance(60)                                                   -- t = 480
    local r = Rec(20)
    T.near(r.s.combat, 25 * SEC, 1.5 * SEC, "open-world combat")
    T.near(r.s.dungeon, 240 * SEC, 2 * SEC, "idle, combat and travel inside")
    T.near(r.s.afk, 60 * SEC, 1.5 * SEC, "AFK inside stays AFK")
    T.near(r.s.dead, 60 * SEC, 1.5 * SEC, "dead inside stays dead")
    T.eq(r.s.idle, idleOutside, "no idle inside")
    T.eq(r.s.travel, nil, "no travel inside")
    T.eq(TimeLedgerDB.maps[-36], "Deadmines", "the instance is a zone")
    T.near(r.mx[-36].dungeon, 240 * SEC, 2 * SEC, "dungeon time on the instance zone")
    T.eq(r.mx[-36].combat, nil, "no open-world combat on the instance zone")
    T.eq(r.mx[40].dungeon, nil, "nothing left on the zone outside")
    T.eq(r.dm[-36], 1, "death on the instance zone")
    -- the run keeps the finer split
    local run = TimeLedgerDB.runs[#TimeLedgerDB.runs]
    T.near(run.st.dungeon, 40 * SEC, 1.5 * SEC, "run: combat")
    T.near(run.st.travel, 60 * SEC, 1.5 * SEC, "run: travel")
    T.near(run.st.idle, 140 * SEC, 1.5 * SEC, "run: idle")
    CheckInvariants(TimeLedgerDB)
    NoErrors()
end)

T.test("loading screens are not counted", function()
    Fresh({ level = 10 })
    WOW.advance(60)
    local before = Rec(10).t
    WOW.fire("PLAYER_LEAVING_WORLD")
    WOW.advance(240)
    WOW.fire("PLAYER_ENTERING_WORLD", false, false)
    T.near(Rec(10).t - before, 0, 1.5 * SEC)
    WOW.advance(60)
    T.near(Rec(10).t - before, 60 * SEC, 1.5 * SEC)
    NoErrors()
end)

T.test("taxi, AFK, dead, group, instance and mount are filed correctly", function()
    Fresh({ level = 12, mapID = 40, mapNames = { [40] = "Westfall", [41] = "Deadmines" } })
    S.taxi = true; WOW.advance(120); S.taxi = false
    S.afk = true; WOW.advance(120); S.afk = false
    S.dead = true; WOW.fire("PLAYER_DEAD"); WOW.advance(120); S.dead = false
    S.inGroup = true; WOW.advance(120)
    S.inInstance, S.instanceType, S.mapID, S.instance = true, "party", 41, { name = "Deadmines", id = 36 }; WOW.advance(120)
    S.inInstance, S.instanceType, S.inGroup, S.mapID, S.instance = false, nil, false, 40, nil
    S.mounted, S.moving = true, true; WOW.advance(120); S.mounted, S.moving = false, false
    WOW.advance(60)
    local r = Rec(12)
    T.near(r.s.taxi, 120 * SEC, 61 * SEC, "taxi")
    T.near(r.s.afk, 120 * SEC, 61 * SEC, "afk")
    T.near(r.s.dead, 120 * SEC, 61 * SEC, "dead")
    T.eq(r.d, 1); T.eq(r.dm[40], 1)
    T.near(r.cx.group, 120 * SEC, 61 * SEC, "group")
    T.near(r.cx.inst, 120 * SEC, 61 * SEC, "instance")
    T.ok((r.m[-36] or 0) > 0, "instance recorded as a zone")
    T.eq(r.m[41], nil, "not under the map the map API reported")
    T.near(r.tm, 120 * SEC, 61 * SEC, "mounted travel")
    T.eq(TimeLedgerDB.mountLv, 12)
    T.eq(TimeLedgerDB.maps[-36], "Deadmines")
    CheckInvariants(TimeLedgerDB)
    NoErrors()
end)

---------------------------------------------------------------------------
-- XP
---------------------------------------------------------------------------
T.test("XP gains, quest XP and rested bonus", function()
    Fresh({ level = 5, xp = 100, xpMax = 1000, exhaustion = 1000 })
    S.xp, S.exhaustion = 300, 900          -- 200 XP, 100 of it rested bonus
    WOW.fire("PLAYER_XP_UPDATE", "player")
    S.xp = 550
    WOW.fire("QUEST_TURNED_IN", 123, 250, 0)
    WOW.fire("PLAYER_XP_UPDATE", "player")
    local r = Rec(5)
    T.eq(r.xp, 450); T.eq(r.xq, 250); T.eq(r.xr, 100); T.eq(r.xmax, 1000)
    T.eq(r.mxp[S.mapID], 450)
    CheckInvariants(TimeLedgerDB)
    NoErrors()
end)

T.test("level-up: PLAYER_LEVEL_UP first, then the XP update", function()
    Fresh({ level = 5, xp = 100, xpMax = 1000 })
    S.level, S.xp, S.xpMax = 6, 50, 1200
    WOW.fire("PLAYER_LEVEL_UP", 6)
    WOW.fire("PLAYER_XP_UPDATE", "player")
    WOW.advance(3)
    T.eq(Rec(5).xp, 900, "rest of level 5")
    T.eq(Rec(6).xp, 50, "start of level 6")
    T.eq(Rec(6).xmax, 1200)
    CheckInvariants(TimeLedgerDB)
    NoErrors()
end)

T.test("level-up: XP bar wraps before the level changes", function()
    Fresh({ level = 5, xp = 100, xpMax = 1000 })
    S.xp = 80                               -- UnitLevel still says 5
    WOW.fire("PLAYER_XP_UPDATE", "player")
    S.level, S.xpMax = 6, 1200
    WOW.fire("PLAYER_LEVEL_UP", 6)
    WOW.advance(3)
    WOW.fire("PLAYER_XP_UPDATE", "player")
    T.eq(Rec(5).xp, 900)
    T.eq(Rec(6).xp, 80)
    NoErrors()
end)

T.test("level-up: UnitLevel already updated when the XP update arrives", function()
    Fresh({ level = 5, xp = 100, xpMax = 1000 })
    S.level, S.xp, S.xpMax = 6, 70, 1200
    WOW.fire("PLAYER_XP_UPDATE", "player")
    WOW.fire("PLAYER_LEVEL_UP", 6)
    WOW.advance(3)
    T.eq(Rec(5).xp, 900)
    T.eq(Rec(6).xp, 70)
    NoErrors()
end)

T.test("time before a level-up goes to the old level", function()
    Fresh({ level = 5 })
    WOW.advance(30)
    S.level = 6
    WOW.fire("PLAYER_LEVEL_UP", 6)
    WOW.advance(90)                      -- the next samples are at 60 s and 120 s
    T.near(Rec(5).t, 30 * SEC, 1.5 * SEC)
    T.near(Rec(6).t, 90 * SEC, 1.5 * SEC)
    NoErrors()
end)

T.test("no XP tracking at max level", function()
    Fresh({ level = 60, maxLevel = 60, xp = 0, xpMax = 0 })
    WOW.fire("QUEST_TURNED_IN", 1, 5000, 0)
    WOW.fire("PLAYER_XP_UPDATE", "player")
    WOW.advance(60)
    T.eq(Rec(60).xq, nil)
    T.eq(Rec(60).xp, nil)
    NoErrors()
end)

---------------------------------------------------------------------------
-- sessions, heat, account
---------------------------------------------------------------------------
T.test("sessions survive /reload and a new login starts a new one", function()
    Fresh({ level = 8 })
    WOW.advance(600)
    WOW.logout()
    local db, adb = TimeLedgerDB, TimeLedgerAccountDB
    Fresh({ level = 8, epoch = S.epoch + 30, gameTime = S.gameTime + 30 }, db, adb)  -- /reload
    WOW.advance(300)
    T.eq(#TimeLedgerDB.sess, 1, "reload continues the session")
    WOW.logout()
    Fresh({ level = 8, epoch = S.epoch + 7200, gameTime = S.gameTime + 7200 }, TimeLedgerDB, TimeLedgerAccountDB)
    WOW.advance(120)
    T.eq(#TimeLedgerDB.sess, 2, "a login two hours later is a new session")
    local s1 = TimeLedgerDB.sess[1]
    T.near(s1.e - s1.s, 930, 5)
    T.near(s1.t, 900 * SEC, 3 * SEC)
    NoErrors()
end)

T.test("heatmap and account summary match the recorded time", function()
    Fresh({ level = 9, name = "Aldric", realm = "Realm" })
    WOW.advance(3 * 3600 + 30)
    local heat = 0
    for _, c in pairs(TimeLedgerDB.heat) do heat = heat + (c.t or 0) end
    T.eq(heat, Rec(9).t)
    local n = 0
    for _ in pairs(TimeLedgerDB.heat) do n = n + 1 end
    T.ok(n >= 3, "time spread over several hours")
    WOW.logout()
    local c = TimeLedgerAccountDB.chars["Aldric-Realm"]
    T.ok(c, "account entry")
    T.eq(c.level, 9)
    T.eq(c.lv[9].t, Rec(9).t + Rec(9).p)
    NoErrors()
end)

---------------------------------------------------------------------------
-- robustness
---------------------------------------------------------------------------
T.test("restricted (secret) values never break recording", function()
    Fresh({ level = 15, xp = 100, xpMax = 2000, secret = {
        UnitIsAFK = true, IsPlayerMoving = true, UnitIsDeadOrGhost = true, UnitOnTaxi = true,
        ["C_Map.GetBestMapForUnit"] = true, IsInInstance = true, IsInGroup = true, IsMounted = true,
        UnitXP = true, GetXPExhaustion = true, UnitAffectingCombat = true,
    } })
    WOW.fire("PLAYER_REGEN_DISABLED"); WOW.advance(20); WOW.fire("PLAYER_REGEN_ENABLED")
    WOW.fire("PLAYER_XP_UPDATE", "player")
    WOW.fire("PLAYER_DEAD")
    WOW.fire("QUEST_TURNED_IN", 1, WOW.SECRET, 0)
    WOW.fire("TIME_PLAYED_MSG", WOW.SECRET, WOW.SECRET)
    WOW.advance(180)
    for _, tab in ipairs({ "overview", "charts", "insights", "zones", "habits", "alts" }) do SlashCmdList.TIMELEDGER(tab) end
    T.near(Rec(15).t, 200 * SEC, 61 * SEC, "time still recorded")
    T.near(Rec(15).s.combat, 20 * SEC, 1.5 * SEC)
    CheckInvariants(TimeLedgerDB)
    NoErrors()
end)

T.test("v4 data: time inside recorded runs moves to dungeon in the run's level (v5)", function()
    local M = 60 * SEC
    local ns = {}
    assert(loadfile(ROOT .. "/Util.lua"))("TimeLedger", ns)
    local run = ns.U.Pack({ i = 109, n = "Temple", k = "party", lv = 53, s = 1000, e = 7000, t = 94 * M,
        st = { dungeon = 43 * M, travel = 17 * M, idle = 26 * M, afk = 7 * M, dead = 1 * M } })
    local v4 = { ver = 4, baselined = true, preLv = 42, maps = { [51] = "Swamp", [1657] = "Darnassus" },
        runs = { run },
        lv = { [53] = { t = 300 * M, p = 0, tm = 30 * M,
            s = { combat = 20 * M, dungeon = 43 * M, travel = 40 * M, idle = 150 * M, afk = 40 * M, dead = 7 * M },
            m = { [51] = 130 * M, [1657] = 170 * M },
            mx = { [51] = { combat = 20 * M, dungeon = 43 * M, travel = 30 * M, idle = 30 * M, dead = 7 * M },
                   [1657] = { travel = 10 * M, idle = 120 * M, afk = 40 * M } } } } }
    Fresh({ level = 54 }, v4)
    local r = Rec(53)
    T.eq(TimeLedgerDB.ver, 5)
    T.eq(r.s.dungeon, (43 + 17 + 26) * M, "the run's travel and idle are now dungeon")
    T.eq(r.s.travel, 23 * M); T.eq(r.s.idle, 124 * M)
    T.eq(r.s.afk, 40 * M, "AFK stays"); T.eq(r.s.dead, 7 * M, "dead stays")
    T.eq(r.mx[51].dungeon, (43 + 17 + 26) * M, "taken from the zone with the instance combat")
    T.eq(r.mx[51].travel, 13 * M); T.eq(r.mx[51].idle, 4 * M)
    T.eq(r.mx[1657].idle, 120 * M, "the city is untouched")
    T.eq(r.tm, 23 * M, "mounted travel never exceeds travel")
    CheckInvariants(TimeLedgerDB)
    -- runs once only
    WOW.logout(); WOW.reset(); WOW.login(ROOT .. "/TimeLedger.toc")
    T.eq(Rec(53).s.dungeon, (43 + 17 + 26) * M)
    NoErrors()
end)

-- the v4 record of the test above, and what a correct v5 upgrade makes of level 53
local function V4Data(M)
    local ns = {}
    assert(loadfile(ROOT .. "/Util.lua"))("TimeLedger", ns)
    local run = ns.U.Pack({ i = 109, n = "Temple", k = "party", lv = 53, s = 1000, e = 7000, t = 94 * M,
        st = { dungeon = 43 * M, travel = 17 * M, idle = 26 * M, afk = 7 * M, dead = 1 * M } })
    return { ver = 4, baselined = true, preLv = 42, maps = { [51] = "Swamp", [1657] = "Darnassus" },
        runs = { run },
        lv = { [53] = { t = 300 * M, p = 0, tm = 30 * M,
            s = { combat = 20 * M, dungeon = 43 * M, travel = 40 * M, idle = 150 * M, afk = 40 * M, dead = 7 * M },
            m = { [51] = 130 * M, [1657] = 170 * M },
            mx = { [51] = { combat = 20 * M, dungeon = 43 * M, travel = 30 * M, idle = 30 * M, dead = 7 * M },
                   [1657] = { travel = 10 * M, idle = 120 * M, afk = 40 * M } } } } }
end

local function Relogin()
    WOW.logout(); WOW.reset(); WOW.clearOutput(); WOW.login(ROOT .. "/TimeLedger.toc")
end

local function Chatted(text)
    for _, line in ipairs(WOW.chat) do if line:find(text, 1, true) then return true end end
    return false
end

T.test("records set back to version 2 by the outdated 0.4.0 build are not upgraded twice", function()
    local M = 60 * SEC
    Fresh({ level = 54 }, V4Data(M))                 -- correct v5 upgrade
    WOW.logout()
    local db = TimeLedgerDB
    db.ver, db.chk040 = 2, nil                        -- what 0.4.0 left behind
    WOW.reset(); WOW.clearOutput(); WOW.login(ROOT .. "/TimeLedger.toc")
    local r = Rec(53)
    T.eq(TimeLedgerDB.ver, 5)
    T.eq(r.s.dungeon, (43 + 17 + 26) * M, "dungeon time not moved again")
    T.eq(r.s.travel, 23 * M); T.eq(r.s.idle, 124 * M)
    T.ok(TimeLedgerDB.chk040, "checked")
    T.ok(not Chatted(WOW.ns.L.repaired040:sub(1, 20)), "nothing to repair")
    CheckInvariants(TimeLedgerDB)
    NoErrors()
end)

T.test("dungeon time moved a second time by 2.1.0 after 0.4.0 is moved back once", function()
    local M = 60 * SEC
    Fresh({ level = 54 }, V4Data(M))
    WOW.ns.T.MigrateDungeonTime(TimeLedgerDB)         -- 2.1.0 opening the downgraded records
    TimeLedgerDB.chk040 = nil                         -- records from before this check existed
    T.eq(Rec(53).s.dungeon, (86 + 17 + 26) * M, "set-up: moved twice")
    Relogin()
    local r = Rec(53)
    T.eq(r.s.dungeon, 86 * M, "back to the run's time inside")
    T.eq(r.s.travel, 23 * M); T.eq(r.s.idle, 124 * M)
    T.eq(r.s.afk, 40 * M); T.eq(r.s.dead, 7 * M); T.eq(r.s.combat, 20 * M)
    T.eq(r.mx[51].dungeon + r.mx[51].travel + r.mx[51].idle + r.mx[51].combat + r.mx[51].dead, 130 * M, "zone total kept")
    T.eq(r.mx[1657].idle, 120 * M, "the city is untouched")
    T.ok(Chatted(WOW.ns.U.Fmt(43 * M)), "the player is told what was moved back")
    CheckInvariants(TimeLedgerDB)
    Relogin()
    T.eq(Rec(53).s.dungeon, 86 * M, "repaired once only")
    NoErrors()
end)

T.test("correct records are left alone by the repeated-upgrade check", function()
    local M = 60 * SEC
    local d = V4Data(M)
    -- a run that went on after the level-up: its time inside at level 54 has no run of that level
    d.lv[54] = { t = 30 * M, p = 0, s = { dungeon = 10 * M, idle = 20 * M }, m = { [51] = 30 * M } }
    -- dungeon time from 1.62.0, before runs were recorded
    d.lv[50] = { t = 60 * M, p = 0, s = { dungeon = 50 * M, travel = 10 * M }, m = { [51] = 60 * M } }
    Fresh({ level = 55 }, d)
    TimeLedgerDB.chk040 = nil
    Relogin()
    T.eq(Rec(53).s.dungeon, 86 * M); T.eq(Rec(53).s.travel, 23 * M)
    T.eq(Rec(54).s.dungeon, 10 * M); T.eq(Rec(50).s.dungeon, 50 * M)
    T.ok(not Chatted(WOW.ns.L.repaired040:sub(1, 20)), "no repair message")
    -- records whose runs were all recorded by 2.1.0 (no travel / idle in the runs) are not looked at
    local d2 = V4Data(M)
    d2.ver = 5
    Fresh({ level = 54 }, d2)
    T.eq(Rec(53).s.dungeon, 43 * M, "v5 records are not upgraded")
    NoErrors()
end)

T.test("account summary carries the merged pre-install time for the time to reach a level", function()
    Fresh({ level = 5, xp = 100, xpMax = 1000, played = 7200, playedLevel = 600, name = "Bryn", realm = "Realm" })
    WOW.advance(70)
    WOW.logout()
    local c = TimeLedgerAccountDB.chars["Bryn-Realm"]
    T.eq(c.v, 2); T.eq(c.preLv, 5)
    T.near(c.pre, (7200 - 600) * SEC, 6 * SEC)
    T.eq(c.lv[-1], nil, "the merged row is not a level")
    T.near(WOW.ns.A.AltValue(c, 5, "cum"), (7200 - 600) * SEC, 6 * SEC)
    NoErrors()
end)

T.test("data from 0.1 (v1) and 0.3 (v2) is upgraded and shown", function()
    local v1 = { lv = { [3] = { t = 600000, s = { combat = 200000, safe = 100000, load = 50000, prior = 150000, travel = 100000 }, m = { [1] = 600000 } } }, maps = {} }
    Fresh({ level = 4 }, v1)
    local r = Rec(3)
    T.eq(TimeLedgerDB.ver, 5)
    T.eq(r.p, 150000); T.eq(r.t, 450000); T.eq(r.s.idle, 150000); T.eq(r.s.safe, nil); T.eq(r.s.prior, nil)
    local v2 = { ver = 2, baselined = true, preLv = 3, maps = { [1] = "Zone" }, interval = 30,
        lv = { [-1] = { t = 0, p = 500000, s = {}, m = {} }, [3] = { t = 600000, p = 1000, s = { combat = 600000 }, m = { [1] = 600000 } } } }
    Fresh({ level = 4 }, v2)
    T.eq(TimeLedgerDB.ver, 5)
    for _, tab in ipairs({ "overview", "charts", "insights", "zones", "habits", "alts" }) do SlashCmdList.TIMELEDGER(tab) end
    WOW.advance(65)
    T.near(Rec(4).t, 60 * SEC, 31 * SEC, "interval 30 kept")
    NoErrors()
end)

T.test("slash commands", function()
    Fresh({ level = 20, played = 50000, playedLevel = 100 })
    WOW.advance(5)
    for _, cmd in ipairs({ "", "", "overview", "charts", "chart", "insights", "zones", "habits", "alts",
        "rep", "reputation", "honor", "pvp", "prof", "professions", "combat", "endgame", "week", "inst", "gold", "level",
        "help", "something", "interval", "interval 30", "interval 0", "interval 9999", "check", "reset", " RESET  CONFIRM " }) do
        SlashCmdList.TIMELEDGER(cmd)
        WOW.advance(2)
    end
    local text = table.concat(WOW.chat, "\n")
    T.ok(text:find("Now recording every 30 s"), "interval set")
    T.ok(text:find("Now recording every 600 s"), "interval clamped")
    T.ok(text:find("Game total"), "check answered")
    T.ok(text:find("were deleted"), "reset done")
    T.eq(next(TimeLedgerDB.sess) ~= nil, true, "a session restarts after reset")
    NoErrors()
end)

---------------------------------------------------------------------------
-- domain ledgers (Ledger.lua)
---------------------------------------------------------------------------
local function Faction(id, name, v, r, lo, hi)
    return { factionID = id, name = name, currentStanding = v, reaction = r, currentReactionThreshold = lo, nextReactionThreshold = hi }
end
local function Today() return TimeLedgerDB.day[WOW.ns.D.DayKey()] end
local function Ctx()
    local D = WOW.ns.D
    return { db = TimeLedgerDB, now = S.epoch, today = D.DayKey(), week = D.WeekKey() }
end

T.test("reputation: the first scan is a baseline, gains go to zone, activity and day", function()
    Fresh({ level = 30, mapID = 52, factions = {
        { factionID = 1, name = "Alliance", isHeader = true },
        Faction(72, "Stormwind", 3500, 5, 3000, 9000), Faction(730, "Stormpike Guard", 41000, 7, 21000, 42000),
    }, hiddenFactions = { Faction(2800, "PvP rank points", 0, 4, 0, 3000) } })
    WOW.advance(5)
    local rep = TimeLedgerDB.rep
    T.eq(rep[72].v, 3500, "baseline value")
    T.eq(rep[72].g, nil, "no gain from the baseline")
    T.eq(rep[1], nil, "headers without reputation are skipped")
    S.factions[2].currentStanding = 3750
    for _ = 1, 20 do WOW.fire("UPDATE_FACTION") end     -- a burst of events is one scan
    WOW.fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Reputation with Stormwind increased by 250.")
    WOW.advance(3)
    T.eq(rep[72].g, 250)
    T.eq(rep[72].m[52], 250, "by zone")
    T.eq(rep[72].a.world, 250, "by activity")
    T.eq(Today().rep[72], 250, "by day")
    -- a jump that cannot be a gain only moves the baseline
    S.factions[2].currentStanding = 21000
    WOW.fire("UPDATE_FACTION"); WOW.advance(3)
    T.eq(rep[72].g, 250, "glitch not credited")
    T.eq(rep[72].v, 21000)
    -- a faction that shows up later (header expanded) starts with a baseline
    S.factions[4] = Faction(529, "Argent Dawn", 9500, 6, 9000, 21000)
    WOW.fire("UPDATE_FACTION"); WOW.advance(3)
    T.eq(rep[529].v, 9500); T.eq(rep[529].g, nil)
    WOW.advance(30 * 60)                                  -- enough play for a rate
    S.factions[3].currentStanding = 41500
    WOW.fire("UPDATE_FACTION"); WOW.advance(3)
    local res = WOW.ns.AD.Reputation(Ctx())
    T.eq(res.list[1].id, 730, "most recent gains first")
    T.ok(res.list[1].legacy, "battleground reputation gives a legacy point")
    T.ok(res.list[1].exalted and res.list[1].exalted.ms > 0, "time to Exalted")
    for _, e in ipairs(res.list) do T.ok(e.id ~= 2800, "the rank faction is not listed") end
    NoErrors()
end)

T.test("professions: skill-ups on the played-time clock, crafting window time", function()
    Fresh({ level = 30, skills = {
        { skillID = 164, name = "Blacksmithing", rank = 50, maxRank = 75, skillLineCategoryID = 11 },
        { skillID = 2575, name = "Unknown craft", rank = 5, maxRank = 75, skillLineCategoryID = 11 },
        { skillID = 162, name = "Unarmed", rank = 40, maxRank = 150, skillLineCategoryID = 6 },
    } })
    WOW.advance(5)
    local prof = TimeLedgerDB.prof
    T.eq(prof[164].r, 50)
    T.eq(#prof[164].h, 1, "history starts at the baseline")
    T.ok(prof[2575], "same category as a known profession is picked up")
    T.eq(prof[162], nil, "weapon skills are ignored")
    WOW.advance(120)
    S.skills[1].rank = 52
    for _ = 1, 10 do WOW.fire("SKILL_LINES_CHANGED") end
    WOW.advance(3)
    T.eq(prof[164].r, 52)
    T.eq(#prof[164].h, 1, "no history entry inside the same 5 points")
    S.skills[1].rank = 56
    WOW.fire("SKILL_LINES_CHANGED"); WOW.advance(3)
    T.eq(#prof[164].h, 2, "an entry when crossing 55")
    T.ok(prof[164].h[2][2] > prof[164].h[1][2], "history keeps the played-time clock")
    T.eq(Today().sk[164], 6, "every point counts for the recent pace")
    S.skills[1].rank = 75
    WOW.fire("SKILL_LINES_CHANGED"); WOW.advance(3)
    T.eq(prof[164].h[#prof[164].h][1], 75, "an entry at the cap")
    WOW.fire("TRADE_SKILL_SHOW"); WOW.advance(30); WOW.fire("TRADE_SKILL_CLOSE")
    T.near(TimeLedgerDB.craft, 30 * SEC, SEC, "crafting window time")
    NoErrors()
end)

T.test("professions: gold for training, recipes and vendor supplies, confirmed by the money change", function()
    Fresh({ level = 30, money = 100000, skills = {
        { skillID = 197, name = "Tailoring", rank = 100, maxRank = 150, skillLineCategoryID = 11 },
        { skillID = 165, name = "Leatherworking", rank = 60, maxRank = 75, skillLineCategoryID = 11 },
        { skillID = 171, name = "Alchemy", rank = 80, maxRank = 150, skillLineCategoryID = 11 },
    },
        trainer = { { line = "Tailoring", cost = 500 }, { line = "Warrior", cost = 900 } },
        merchant = {
            { id = 6271, price = 400 },                 -- Pattern: Red Linen Vest (recipe, tailoring)
            { id = 3371, price = 20, stack = 5 },       -- Empty Vial, sold 5 for 20
            { id = 2321, price = 100 },                 -- Fine Thread: tailoring and leatherworking
            { id = 6325, price = 300 },                 -- Recipe: Brilliant Smallfish (cooking: not learned)
            { id = 159, price = 25 },                   -- water: not a profession purchase
        },
        items = { [6271] = { 9, 2 }, [3371] = { 7, 11 }, [2321] = { 7, 5 }, [6325] = { 9, 5 }, [159] = { 0, 5 } },
    })
    WOW.advance(5)
    local prof = TimeLedgerDB.prof
    T.eq(prof[197].c.r, 100, "gold tracking starts at the current rank")
    T.ok(prof[197].c.at, "and remembers when")
    local function Settle() WOW.fire("PLAYER_MONEY"); WOW.advance(1) end
    WOW.fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 7)
    BuyTrainerService(1); Settle()
    BuyTrainerService(2); Settle()                      -- class training: not a profession
    WOW.fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 7)
    WOW.advance(5)
    WOW.fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 5)
    BuyMerchantItem(1); Settle()
    BuyMerchantItem(2, 10); Settle()                    -- 10 vials = 40
    BuyMerchantItem(3); BuyMerchantItem(5); Settle()    -- two purchases in one money change
    BuyMerchantItem(4); Settle()
    S.buyFails = true
    BuyMerchantItem(1); Settle()                        -- refused by the game: nothing is spent
    WOW.advance(5)
    S.buyFails = false
    S.money = S.money - 2000; Settle()                  -- a repair later is not the refused recipe
    WOW.fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 5)
    T.eq(prof[197].c.tr, 500, "tailoring training")
    T.eq(prof[197].c.rc, 400, "tailoring pattern")
    T.eq(prof[171].c.sp, 40, "vials for alchemy")
    T.eq(TimeLedgerDB.profShared, 100, "thread fits tailoring and leatherworking")
    T.eq(prof[165].c.sp, nil)
    T.eq(prof[185], nil, "an unlearned profession gets nothing")
    T.eq(TimeLedgerDB.gold.o.trainer, 1400, "the gold page still has all training")
    -- analysis: totals and gold per skill point since tracking started
    S.skills[1].rank = 110
    WOW.fire("SKILL_LINES_CHANGED"); WOW.advance(3)
    local res = WOW.ns.AD.Professions(Ctx())
    local tai
    for _, e in ipairs(res.list) do if e.id == 197 then tai = e end end
    T.eq(tai.gold.total, 900); T.eq(tai.gold.perPt, 90, "900 copper over 10 points")
    T.eq(res.shared, 100)
    NoErrors()
end)

T.test("battlegrounds: queue wait, honor, kills, result; spending honor is no loss", function()
    Fresh({ level = 60, maxLevel = 60, currencies = { [1792] = 1000, [3468] = 500 }, lifetimeHK = 10,
        battlefields = { { status = "queued" } } })
    WOW.advance(5)
    WOW.fire("UPDATE_BATTLEFIELD_STATUS")
    WOW.advance(120)
    S.battlefields[1].status = "confirm"
    WOW.fire("UPDATE_BATTLEFIELD_STATUS")
    S.battlefields[1].status = "active"
    S.inInstance, S.instanceType, S.instance = true, "pvp", { name = "Warsong Gulch", id = 489 }
    WOW.fire("PLAYER_ENTERING_WORLD", false, false)
    WOW.advance(600)
    S.currencies[1792], S.currencies[3468], S.lifetimeHK = 1300, 800, 14
    WOW.fire("CURRENCY_DISPLAY_UPDATE", 1792); WOW.fire("PLAYER_PVP_KILLS_CHANGED")
    WOW.fire("CURRENCY_DISPLAY_UPDATE", 9999)
    WOW.advance(2)
    S.battlefieldWinner = 1
    WOW.fire("UPDATE_BATTLEFIELD_SCORE")
    S.inInstance, S.instanceType, S.instance = false, nil, nil
    S.battlefields[1].status = "none"
    WOW.fire("PLAYER_ENTERING_WORLD", false, false)
    WOW.advance(5)
    local runs = TimeLedgerDB.runs
    T.eq(#runs, 1)
    local r = runs[1]
    T.eq(r.k, "pvp"); T.eq(r.i, 489); T.eq(r.q, 120, "queue wait"); T.eq(r.w, 1, "win")
    T.eq(r.hon, 300); T.eq(r.rp, 300); T.eq(r.hk, 4)
    T.near(r.t, 602 * SEC, 61 * SEC, "time inside")
    local pvp = TimeLedgerDB.pvp
    T.eq(pvp.gh, 300); T.eq(pvp.ah.pvp, 300); T.eq(Today().hon, 300)
    T.ok((TimeLedgerDB.act.pvp or 0) > 0, "battleground activity time")
    S.currencies[1792] = 500                               -- bought something
    WOW.fire("CURRENCY_DISPLAY_UPDATE", 1792); WOW.advance(2)
    T.eq(pvp.gh, 300, "spending is not counted"); T.eq(pvp.hon, 500, "new baseline")
    local h = WOW.ns.AD.Honor(Ctx())
    T.eq(h.bg[1].n, 1); T.eq(h.bg[1].winRate, 1)
    T.eq(h.rank.n, 1, "800 rank points"); T.ok(h.rank.legacy and h.rank.legacy.n == 3, "next legacy rank is 3")
    NoErrors()
end)

T.test("dungeon runs: boss fights, wipes, deaths; a corpse run continues the run", function()
    Fresh({ level = 20 })
    WOW.advance(5)
    local function Enter()
        S.inInstance, S.instanceType, S.instance = true, "party", { name = "The Deadmines", id = 36 }
        WOW.fire("PLAYER_ENTERING_WORLD", false, false)
    end
    local function Leave()
        S.inInstance, S.instanceType, S.instance = false, nil, nil
        WOW.fire("PLAYER_ENTERING_WORLD", false, false)
    end
    Enter()
    WOW.advance(300)
    WOW.fire("ENCOUNTER_START", 1001, "Edwin VanCleef", 1, 5)
    WOW.advance(60)
    WOW.fire("ENCOUNTER_END", 1001, "Edwin VanCleef", 1, 5, 0)
    S.dead = true
    WOW.fire("PLAYER_DEAD")
    Leave()                                               -- released: the corpse run is outside
    WOW.advance(120)
    S.dead = false
    Enter()
    WOW.advance(60)
    WOW.fire("ENCOUNTER_START", 1001, "Edwin VanCleef", 1, 5)
    WOW.advance(45)
    WOW.fire("ENCOUNTER_END", 1001, "Edwin VanCleef", 1, 5, 1)
    WOW.advance(30)
    Leave()
    WOW.advance(5)
    -- a short look into another instance is not a run
    S.inInstance, S.instanceType, S.instance = true, "party", { name = "Wailing Caverns", id = 43 }
    WOW.fire("PLAYER_ENTERING_WORLD", false, false)
    WOW.advance(20)
    Leave()
    local runs = TimeLedgerDB.runs
    T.eq(#runs, 1, "one run")
    local r = runs[1]
    T.eq(r.n, "The Deadmines"); T.eq(r.lv, 20); T.eq(r.d, 1)
    T.eq(#r.b, 2); T.eq(r.b[1][2], 0, "wipe"); T.eq(r.b[2][2], 1, "kill")
    T.near(r.b[1][3], 60 * SEC, 2 * SEC, "fight length")
    T.ok((r.st.dead or 0) >= 100 * SEC, "corpse run counted in the run")
    T.eq(TimeLedgerDB.enc[1001], "Edwin VanCleef")
    local inst = WOW.ns.AD.Instances(Ctx())
    T.eq(inst.list[1].kills, 1); T.eq(inst.list[1].wipes, 1)
    NoErrors()
end)

-- visible texts of the main window
local function VisibleTexts()
    local out = {}
    for _, f in ipairs(WOW.frames) do
        if f:IsVisible() then
            for _, r in ipairs(f._regions) do
                if r._kind == "FontString" and r:IsVisible() and r._text ~= "" then out[#out + 1] = r._text end
            end
        end
    end
    return table.concat(out, "\n")
end

T.test("a dungeon while leveling stays in the Leveling topic, not in Endgame", function()
    Fresh({ level = 53, mapID = 51, mapNames = { [51] = "Swamp of Sorrows" } })
    WOW.advance(5)
    WOW.fire("PLAYER_LEAVING_WORLD")
    S.inInstance, S.instanceType, S.instance, S.mapID = true, "party", { name = "Sunken Temple", id = 109 }, nil
    WOW.fire("PLAYER_ENTERING_WORLD", false, false)
    WOW.fire("PLAYER_REGEN_DISABLED"); S.combat = true
    WOW.advance(600)
    WOW.fire("PLAYER_REGEN_ENABLED"); S.combat = false
    WOW.advance(1200)                                       -- waiting, looting, running
    WOW.fire("PLAYER_LEAVING_WORLD")
    S.inInstance, S.instanceType, S.instance, S.mapID = false, nil, nil, 51
    WOW.fire("PLAYER_ENTERING_WORLD", false, false)
    WOW.advance(60)
    local UI = WOW.ns.UI
    SlashCmdList.TIMELEDGER("week")
    T.eq(UI.Get("inst").n, 0, "no endgame runs")
    T.eq(UI.Get("lvinst").n, 1, "one leveling run")
    local txt = VisibleTexts()
    T.ok(not txt:find(WOW.ns.L.wInst, 1, true), "no instance summary on the week page below max level")
    T.ok(txt:find(WOW.ns.L.wNotMax, 1, true), "the note explains where the time is")
    SlashCmdList.TIMELEDGER("inst")
    T.ok(VisibleTexts():find(WOW.ns.L.iNone, 1, true), "endgame instances page is empty")
    SlashCmdList.TIMELEDGER("dungeons")
    T.ok(VisibleTexts():find("Sunken Temple", 1, true), "the run is on the leveling page")
    local r = Rec(53)
    T.near(r.s.dungeon, 1800 * SEC, 61 * SEC, "the whole run is dungeon time in the level")
    T.near(r.m[-109], 1800 * SEC, 61 * SEC, "and the instance is a zone of the level")
    NoErrors()
end)

T.test("gold: each change is filed under the window that is or just was open", function()
    Fresh({ level = 20, mapID = 52, money = 10000 })
    WOW.advance(5)
    local g = TimeLedgerDB.gold
    local function Money(delta) S.money = S.money + delta; WOW.fire("PLAYER_MONEY"); WOW.advance(1) end
    WOW.fire("LOOT_OPENED"); Money(500); WOW.fire("LOOT_CLOSED")
    WOW.fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 5); Money(-200); WOW.fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 5)
    WOW.advance(5)
    WOW.fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 17); WOW.fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 17)
    Money(1000)                                           -- mail taken just before the window closed
    WOW.advance(5)
    WOW.fire("QUEST_TURNED_IN", 1, 300, 0); Money(300)
    WOW.advance(5)
    Money(-50)
    T.eq(g.i.loot, 500); T.eq(g.lm[52], 500, "loot by zone"); T.eq(g.la.world, 500, "loot by activity")
    T.eq(g.o.vendor, 200); T.eq(g.i.mail, 1000); T.eq(g.i.quest, 300); T.eq(g.o.other, 50)
    T.eq(g.m, 11550)
    local d = Today()
    T.eq(sum(d.gi), 1800); T.eq(sum(d.go), 250)
    -- money changed while logged out is not income
    WOW.logout()
    S.money = 99999
    local db = TimeLedgerDB
    Fresh({ level = 20, mapID = 52, money = 99999 }, db, TimeLedgerAccountDB)
    WOW.advance(3)
    T.eq(TimeLedgerDB.gold.i.loot, 500); T.eq(sum(TimeLedgerDB.gold.i), 1800)
    local res = WOW.ns.AD.Gold(Ctx())
    T.eq(res.net, 1550); T.eq(res.income[1].key, "mail")
    NoErrors()
end)

T.test("day buckets always, weekly buckets at max level only", function()
    Fresh({ level = 30, moving = true })
    WOW.advance(125)
    T.near(Today().t, 120 * SEC, 61 * SEC, "day time")
    T.eq(next(TimeLedgerDB.wk), nil, "no weeks below max level")
    Fresh({ level = 60, maxLevel = 60, moving = true, weeklyReset = 2 * 86400 + 600 })
    WOW.advance(125)
    local key = WOW.ns.D.WeekKey()
    T.eq(key, math.floor((S.epoch + 2 * 86400 + 600 - 7 * 86400) / 3600 + 0.5) * 3600, "week from the game's reset")
    local w = TimeLedgerDB.wk[key]
    T.ok(w and w.t > 0, "week bucket")
    T.near(w.a.world.travel, 120 * SEC, 61 * SEC, "state per activity")
    NoErrors()
end)

T.test("domain scans stay cheap: bursts are coalesced, unrelated currencies ignored", function()
    local factions = {}
    for i = 1, 40 do factions[i] = Faction(100 + i, "F" .. i, 1000, 4, 0, 3000) end
    Fresh({ level = 30, factions = factions, currencies = { [1792] = 0 } })
    WOW.advance(6)
    WOW.calls = {}
    for _ = 1, 200 do WOW.fire("UPDATE_FACTION"); WOW.fire("CURRENCY_DISPLAY_UPDATE", 42) end
    WOW.advance(3)
    T.ok((WOW.calls["C_Reputation.GetFactionDataByID"] or 0) <= 41, "one scan for 200 events")
    T.eq(WOW.calls["C_CurrencyInfo.GetCurrencyInfo"] or 0, 2, "only the honor scan reads currencies")
    NoErrors()
end)

T.test("secret values in the domain APIs never break anything", function()
    Fresh({ level = 30, money = 100, factions = { Faction(72, "Stormwind", 3500, 5, 3000, 9000) },
        currencies = { [1792] = 10 }, secret = {
            ["C_Reputation.GetFactionDataByID"] = true, ["C_CurrencyInfo.GetCurrencyInfo"] = true, GetMoney = true,
            GetInstanceInfo = true, ["C_SkillInfo.GetSkillLineInfoByID"] = true,
        } })
    WOW.advance(5)
    WOW.fire("UPDATE_FACTION"); WOW.fire("PLAYER_MONEY"); WOW.fire("CURRENCY_DISPLAY_UPDATE", 1792)
    S.inInstance, S.instanceType = true, "party"
    WOW.fire("PLAYER_ENTERING_WORLD", false, false)
    WOW.advance(5)
    T.eq(next(TimeLedgerDB.rep), nil); T.eq(#TimeLedgerDB.runs, 0)
    for _, tab in ipairs({ "rep", "honor", "prof", "week", "inst", "gold" }) do SlashCmdList.TIMELEDGER(tab) end
    NoErrors()
end)

T.test("history is never dropped: old records are packed, not pruned", function()
    -- a long history from earlier versions: 600 days, 120 weeks, 900 runs, 800 sessions
    local db = { ver = 4, lv = {}, maps = {}, heat = {}, sess = {}, day = {}, wk = {}, runs = {} }
    local day0 = 1764500000 - 600 * 86400
    for i = 0, 599 do db.day[tonumber(os.date("!%Y%m%d", day0 + i * 86400))] = { t = 3600000 + i, a = { world = 3600000 + i } } end
    for i = 1, 120 do db.wk[1700000000 + i * 604800] = { t = i, a = { world = { combat = i } } } end
    for i = 1, 900 do
        db.runs[i] = { i = 36, n = "The Deadmines", k = "party", lv = 20, s = 1700000000 + i * 3600, e = 1700000000 + i * 3600 + 1800,
            t = 1800000, st = { dungeon = 1000000, travel = 800000 }, d = i % 3, b = { { 1001, 1, 60000 } } }
    end
    for i = 1, 800 do db.sess[i] = { s = 1700000000 + i * 7200, e = 1700000000 + i * 7200 + 3600, t = 3600000, xp = 0, l0 = 20, l1 = 20 } end
    Fresh({ level = 20 }, db)
    local AD = WOW.ns.AD
    local inst1 = AD.Instances(Ctx())
    local c = 0
    for _ in pairs(TimeLedgerDB.day) do c = c + 1 end
    T.ok(c >= 600, "all days kept")
    T.eq(#TimeLedgerDB.runs, 900, "all runs kept")
    T.ok(#TimeLedgerDB.sess >= 800, "all sessions kept")
    c = 0
    for _ in pairs(TimeLedgerDB.wk) do c = c + 1 end
    T.eq(c, 120, "all weeks kept")
    T.eq(type(TimeLedgerDB.runs[1]), "string", "old runs are packed")
    T.eq(type(TimeLedgerDB.day[tonumber(os.date("!%Y%m%d", day0))]), "string", "old days are packed")
    T.eq(inst1.n, 900); T.eq(inst1.list[1].kills, 900); T.eq(inst1.list[1].d, 900)
    -- play on, log out and in: everything still there, today's record reopened and packed again
    S.moving = true
    WOW.advance(70)
    WOW.logout()
    T.eq(type(TimeLedgerDB.day[WOW.ns.D.DayKey()]), "string", "packed on logout")
    Fresh({ level = 20, moving = true }, TimeLedgerDB, TimeLedgerAccountDB)
    WOW.advance(70)
    T.eq(type(Today()), "table", "today's record is reopened")
    T.near(Today().t, 120 * SEC, 62 * SEC, "and keeps counting")
    T.eq(#TimeLedgerDB.runs, 900)
    NoErrors()
end)

T.test("a run continues after logging out and back in inside the instance", function()
    Fresh({ level = 20, inInstance = true, instanceType = "party", instance = { name = "The Deadmines", id = 36 } })
    WOW.advance(300)
    WOW.fire("ENCOUNTER_START", 1001, "Edwin VanCleef", 1, 5)
    WOW.advance(30)
    WOW.fire("ENCOUNTER_END", 1001, "Edwin VanCleef", 1, 5, 1)
    WOW.logout()
    T.eq(type(TimeLedgerDB.runs[1]), "string", "packed on logout")
    Fresh({ level = 20, inInstance = true, instanceType = "party", instance = { name = "The Deadmines", id = 36 } },
        TimeLedgerDB, TimeLedgerAccountDB)
    WOW.advance(120)
    T.eq(#TimeLedgerDB.runs, 1, "same run")
    local r = TimeLedgerDB.runs[1]
    T.eq(type(r), "table", "reopened")
    T.near(r.t, 450 * SEC, 62 * SEC, "time before and after the relog")
    T.eq(#r.b, 1, "boss fight kept")
    NoErrors()
end)

T.test("reset clears the domain ledgers too", function()
    Fresh({ level = 30, money = 100, factions = { Faction(72, "Stormwind", 3500, 5, 3000, 9000) } })
    WOW.advance(5)
    S.factions[1].currentStanding = 3600
    WOW.fire("UPDATE_FACTION"); WOW.advance(3)
    T.eq(TimeLedgerDB.rep[72].g, 100)
    SlashCmdList.TIMELEDGER("reset confirm")
    T.eq(TimeLedgerDB.rep[72].g, nil, "gains gone, baseline kept")
    T.eq(TimeLedgerDB.rep[72].v, 3600)
    T.eq(next(TimeLedgerDB.day), nil)
    NoErrors()
end)

---------------------------------------------------------------------------
-- UI: click and hover everything on every tab, both languages, rich and empty data
---------------------------------------------------------------------------
local function Exercise()
    for _, tab in ipairs({ "overview", "charts", "insights", "zones", "habits", "alts", "dungeons", "rep", "honor", "prof", "week", "inst", "gold" }) do
        SlashCmdList.TIMELEDGER(tab)
        local main = TimeLedgerFrame
        for _ = 1, 3 do WOW.runScript(main, "OnMouseWheel", -1) end
        for _ = 1, 5 do WOW.runScript(main, "OnMouseWheel", 1) end
        for _, f in ipairs(WOW.frames) do
            if f:IsVisible() then
                if f:GetScript("OnEnter") then WOW.runScript(f, "OnEnter"); WOW.runScript(f, "OnLeave") end
            end
        end
        -- click every visible button except the tab bar (clicked separately) and close
        for _, f in ipairs(WOW.frames) do
            if f:IsVisible() and f:GetScript("OnClick") and f:GetParent() ~= main then
                WOW.runScript(f, "OnClick", "LeftButton")
                WOW.runScript(f, "OnClick", "LeftButton")
            end
        end
    end
end

for _, locale in ipairs({ "enUS", "zhCN" }) do
    T.test("UI exercise with rich demo data (" .. locale .. ")", function()
        WOW_STATE.locale = locale
        dofile(ROOT .. "/tools/preview/demo_data.lua")
        local state = {}
        for k, v in pairs(WOW_STATE) do state[k] = v end
        state.locale = locale
        Fresh(state, TimeLedgerDB, TimeLedgerAccountDB)
        Exercise()
        WOW.advance(130)
        Exercise()
        CheckInvariants(TimeLedgerDB)
        NoErrors()
    end)
    T.test("UI exercise on a brand-new character (" .. locale .. ")", function()
        Fresh({ locale = locale, level = 1, xp = 0, xpMax = 400, played = 0, playedLevel = 0 })
        Exercise()
        WOW.advance(70)
        Exercise()
        NoErrors()
    end)
    T.test("UI exercise at max level (" .. locale .. ")", function()
        WOW_STATE.locale = locale
        dofile(ROOT .. "/tools/preview/data_maxlevel.lua")
        local state = {}
        for k, v in pairs(WOW_STATE) do state[k] = v end
        state.locale = locale
        Fresh(state, TimeLedgerDB, TimeLedgerAccountDB)
        Exercise()
        NoErrors()
    end)
end

T.test("Alts by level: picking characters, modes, pages and tooltips", function()
    WOW_STATE.locale = "enUS"
    dofile(ROOT .. "/tools/preview/demo_data.lua")
    local state = {}
    for k, v in pairs(WOW_STATE) do state[k] = v end
    Fresh(state, TimeLedgerDB, TimeLedgerAccountDB)
    local L, A = WOW.ns.L, WOW.ns.A
    SlashCmdList.TIMELEDGER("alts")
    local function click(text)
        local b = WOW.findButton(text)
        T.ok(b, "button " .. text)
        WOW.runScript(b, "OnClick", "LeftButton")
    end
    local function visible(pred)
        local out = {}
        for _, f in ipairs(WOW.frames) do if f:IsVisible() and pred(f) then out[#out + 1] = f end end
        return out
    end
    local function chips() return visible(function(f) return f.charKey ~= nil end) end
    local function cluster(lv)
        return visible(function(f) return f.key == lv and f.bars ~= nil end)[1]
    end
    local function tip(lv)
        local f = cluster(lv)
        T.ok(f, "column for level " .. lv)
        WOW.runScript(f, "OnEnter")
        local lines = GameTooltip._lines
        WOW.runScript(f, "OnLeave")
        return lines
    end
    click(L.aViewCompare)
    T.eq(#chips(), 3, "every character of the account is offered")
    local chars = TimeLedgerAccountDB.chars
    local lines = tip(35)
    T.eq(lines[1].l, "Lv 35")
    T.eq(#lines, 4, "all three characters picked by default")
    for i = 2, 4 do
        local c
        for _, x in pairs(chars) do if x.name == lines[i].l then c = x end end
        local v = A.AltValue(c, 35, "total")
        T.eq(lines[i].r, v and WOW.ns.U.Fmt(v) or "-", lines[i].l)
    end
    T.eq(tip(35)[2].l, chars[WOW.ns.T.CharKey()].name, "own character first")
    click(L.aModeCum)
    lines = tip(36)
    local shown = 0
    for i = 2, #lines do if lines[i].r ~= "-" then shown = shown + 1 end end
    T.ok(shown >= 2, "time to reach level 36 for the characters that reached it")
    -- drop one character
    WOW.runScript(chips()[3], "OnClick", "LeftButton")
    T.eq(#tip(36), 3, "two characters left")
    -- level pages: 31-40 holds the current level 38
    click(">")
    T.ok(cluster(41) and not cluster(40), "next page")
    click("<"); click("<")
    T.ok(cluster(21), "two pages back")
    WOW.runScript(TimeLedgerFrame, "OnMouseWheel", 1)
    T.ok(cluster(11), "the wheel turns pages")
    click(L.aModeEff)
    tip(15)
    click(L.aViewBands)
    T.eq(#chips(), 0, "the band table is back")
    NoErrors()
end)

T.test("a long simulated leveling run stays consistent and analysable", function()
    Fresh({ level = 10, xp = 0, xpMax = 2000, exhaustion = 3000, played = 36000, playedLevel = 0 })
    WOW.advance(5)
    local seed = 7
    local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n end
    for lv = 10, 24 do
        S.mapID = 40 + math.floor(lv / 4)
        S.mapNames = S.mapNames or {}
        S.mapNames[S.mapID] = "Zone " .. S.mapID
        local minutes = 20 + lv + rnd(15)
        for m = 1, minutes do
            local r = rnd(10)
            S.moving = r < 4
            S.mounted = lv >= 20 and S.moving
            S.afk = r == 9
            S.inGroup = lv % 5 == 0
            if r >= 4 and r <= 6 then WOW.fire("PLAYER_REGEN_DISABLED"); S.combat = true end
            WOW.advance(60, 5)
            if S.combat then WOW.fire("PLAYER_REGEN_ENABLED"); S.combat = false end
            S.xp = math.min(S.xpMax - 1, S.xp + math.floor(S.xpMax / minutes))
            if S.exhaustion and S.exhaustion > 0 then S.exhaustion = math.max(0, S.exhaustion - 20) end
            WOW.fire("PLAYER_XP_UPDATE", "player")
            if m % 10 == 0 then WOW.fire("QUEST_TURNED_IN", m, 100, 0) end
            if rnd(40) == 0 then S.dead = true; WOW.fire("PLAYER_DEAD"); WOW.advance(30); S.dead = false end
        end
        S.level, S.xp, S.xpMax = lv + 1, 10, S.xpMax + 300
        WOW.fire("PLAYER_LEVEL_UP", lv + 1)
        WOW.fire("PLAYER_XP_UPDATE", "player")
        WOW.advance(2)
        if lv % 5 == 0 then   -- relog now and then
            WOW.logout()
            S.epoch, S.gameTime = S.epoch + 36000, S.gameTime + 36000
            Fresh((function() local c = {}; for k, v in pairs(S) do c[k] = v end; return c end)(), TimeLedgerDB, TimeLedgerAccountDB)
        end
    end
    local db = TimeLedgerDB
    CheckInvariants(db)
    for lv = 10, 24 do
        local r = db.lv[lv]
        T.ok(r.xp and r.xmax and math.abs(r.xp - r.xmax) <= r.xmax * 0.02 + 20,
            "Lv " .. lv .. " XP " .. tostring(r.xp) .. " vs needed " .. tostring(r.xmax))
    end
    T.ok(#db.sess >= 3, "several sessions")
    T.eq(db.mountLv, 20)
    local A, ctx = WOW.ns.A, { db = db, adb = TimeLedgerAccountDB, cur = S.level, maxLevel = 60, now = S.epoch, key = "Tester-Test Realm" }
    local levels = A.Levels(ctx)
    T.ok(A.Trend(levels), "trend available")
    T.ok(A.ETA(ctx, levels).point > 0, "ETA available")
    T.ok(#A.Findings(ctx, WOW.ns.L, db.maps) >= 4, "findings available")
    Exercise()
    NoErrors()
end)

T.test("parchment background: quest atlas, then the classic file, then a plain colour", function()
    local function Background()
        for _, t in ipairs(TimeLedgerFrame._regions) do
            if t._layer == "BACKGROUND" and t._kind == "Texture" then return t end
        end
    end
    local UI
    Fresh({ level = 5, atlases = { ["QuestBG-Parchment"] = true } })
    T.eq(Background()._atlas, "QuestBG-Parchment")
    UI = WOW.ns.UI
    Fresh({ level = 5 })
    T.eq(Background()._tex, UI.PARCHMENT_FILE)
    Fresh({ level = 5, missingTextures = { [UI.PARCHMENT_FILE] = true } })
    local bg = Background()
    T.ok(bg._color and math.abs(bg._color[1] - 0.86) < 1e-6, "falls back to a parchment colour")
    NoErrors()
end)

T.done("simulation tests:")
