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

T.test("combat inside an instance is filed as dungeon, open-world combat as combat", function()
    Fresh({ level = 20, mapID = 40, mapNames = { [40] = "Westfall", [41] = "Deadmines" } })
    WOW.advance(30)
    WOW.fire("PLAYER_REGEN_DISABLED"); S.combat = true
    WOW.advance(25)
    WOW.fire("PLAYER_REGEN_ENABLED"); S.combat = false
    WOW.advance(60)
    S.inInstance, S.instanceType, S.inGroup, S.mapID = true, "party", true, 41
    WOW.advance(30)
    WOW.fire("PLAYER_REGEN_DISABLED"); S.combat = true
    WOW.advance(40)
    WOW.fire("PLAYER_REGEN_ENABLED"); S.combat = false
    WOW.advance(60)
    local r = Rec(20)
    T.near(r.s.combat, 25 * SEC, 1.5 * SEC, "open-world combat")
    T.near(r.s.dungeon, 40 * SEC, 1.5 * SEC, "instance combat")
    T.near(r.mx[41].dungeon, 40 * SEC, 1.5 * SEC, "instance combat on the instance map")
    T.eq(r.mx[41].combat, nil, "no open-world combat on the instance map")
    T.near(WOW.ns.U.EffOf(r.s) - (r.s.travel or 0) - (r.s.taxi or 0), 65 * SEC, 3 * SEC, "both count as effective")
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
    S.inInstance, S.instanceType, S.mapID = true, "party", 41; WOW.advance(120)
    S.inInstance, S.instanceType, S.inGroup, S.mapID = false, nil, false, 40
    S.mounted, S.moving = true, true; WOW.advance(120); S.mounted, S.moving = false, false
    WOW.advance(60)
    local r = Rec(12)
    T.near(r.s.taxi, 120 * SEC, 61 * SEC, "taxi")
    T.near(r.s.afk, 120 * SEC, 61 * SEC, "afk")
    T.near(r.s.dead, 120 * SEC, 61 * SEC, "dead")
    T.eq(r.d, 1); T.eq(r.dm[40], 1)
    T.near(r.cx.group, 120 * SEC, 61 * SEC, "group")
    T.near(r.cx.inst, 120 * SEC, 61 * SEC, "instance")
    T.ok((r.m[41] or 0) > 0, "instance map recorded")
    T.near(r.tm, 120 * SEC, 61 * SEC, "mounted travel")
    T.eq(TimeLedgerDB.mountLv, 12)
    T.eq(TimeLedgerDB.maps[41], "Deadmines")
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

T.test("data from 0.1 (v1) and 0.3 (v2) is upgraded and shown", function()
    local v1 = { lv = { [3] = { t = 600000, s = { combat = 200000, safe = 100000, load = 50000, prior = 150000, travel = 100000 }, m = { [1] = 600000 } } }, maps = {} }
    Fresh({ level = 4 }, v1)
    local r = Rec(3)
    T.eq(TimeLedgerDB.ver, 3)
    T.eq(r.p, 150000); T.eq(r.t, 450000); T.eq(r.s.idle, 150000); T.eq(r.s.safe, nil); T.eq(r.s.prior, nil)
    local v2 = { ver = 2, baselined = true, preLv = 3, maps = { [1] = "Zone" }, interval = 30,
        lv = { [-1] = { t = 0, p = 500000, s = {}, m = {} }, [3] = { t = 600000, p = 1000, s = { combat = 600000 }, m = { [1] = 600000 } } } }
    Fresh({ level = 4 }, v2)
    T.eq(TimeLedgerDB.ver, 3)
    for _, tab in ipairs({ "overview", "charts", "insights", "zones", "habits", "alts" }) do SlashCmdList.TIMELEDGER(tab) end
    WOW.advance(65)
    T.near(Rec(4).t, 60 * SEC, 31 * SEC, "interval 30 kept")
    NoErrors()
end)

T.test("slash commands", function()
    Fresh({ level = 20, played = 50000, playedLevel = 100 })
    WOW.advance(5)
    for _, cmd in ipairs({ "", "", "overview", "charts", "chart", "insights", "zones", "habits", "alts",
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
-- UI: click and hover everything on every tab, both languages, rich and empty data
---------------------------------------------------------------------------
local function Exercise()
    for _, tab in ipairs({ "overview", "charts", "insights", "zones", "habits", "alts" }) do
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
