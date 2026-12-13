-- Data collection.
--
-- Time: combat is timed exactly from PLAYER_REGEN_DISABLED/ENABLED and filed as
-- "combat" in the open world; the rest of each sampling interval is filed under a
-- snapshot of the state at sample time (dead > AFK > flight > travel > idle).
-- Inside an instance (dungeon, raid, battleground) all time is "dungeon" except AFK
-- and dead: the whole run is the leveling activity (data version 5; the instance
-- run records in Ledger.lua keep the finer split). Inside an instance the zone is the
-- instance itself, as map ID -instanceID. Everything is stored per character in
-- TimeLedgerDB as integer milliseconds; a compact per-level summary of every
-- character is mirrored into TimeLedgerAccountDB for the alt comparison
-- (chars[key].lv[level] = { t = total ms incl. pre-install, r = recorded ms, e = effective ms, x = XP },
-- pre = merged pre-install ms of levels 1..preLv-1, preLv, v = 2).
--
-- Per-level record db.lv[level] (fields marked * exist from data version 3 on):
--   t   recorded ms (sum of s)          p   ms played before install (no breakdown)
--   s   ms per state                    m   ms per map ID
--   mx* ms per map ID per state         xp* XP gained at this level
--   xq* quest XP                        xr* rested bonus XP
--   xmax* XP needed for the level       mxp* XP per map ID
--   d*  deaths                          dm* deaths per map ID
--   cx* ms per context (solo / group / inst)   cxp* XP per context
--   tm* travel ms while mounted
-- db.lv[-1] holds the merged pre-install time of levels 1..preLv-1 (only p).
-- db.heat[(wday-1)*24+hour] = { t = ms, xp = n }  (local time, wday 1 = Sunday)
-- db.sess = { { s = start, e = end (epoch s), t = ms, xp = n, l0 = level, l1 = level }, ... }
local _, ns = ...
local U = ns.U
local T = {}
ns.T = T

local floor, max, min = math.floor, math.max, math.min
local Safe, SafeNum, SafeBool, Sub, Add = U.Safe, U.SafeNum, U.SafeBool, U.Sub, U.Add

T.DB_VERSION = 5
T.DEFAULT_INTERVAL = 60
T.MIN_INTERVAL, T.MAX_INTERVAL = 1, 600
local SESSION_GAP = 300      -- a login within 5 minutes of the last activity continues the session (/reload, disconnects)

local db, adb
local interval = T.DEFAULT_INTERVAL
local gapMax = interval * 3   -- longer gaps (freeze, system sleep) are discarded
local lastTime, lastMap, loading, pendingLevel, curLevel, ticker
local combatStart, combatAccum = nil, 0
local xs                       -- XP tracker: { lv, xp, max, ex }
local session                  -- current entry of db.sess
local calibrating, quietChats, checking

T.onSample = nil               -- set by the UI: called after every sample

---------------------------------------------------------------------------
-- Snapshot of the player's situation
---------------------------------------------------------------------------
function T.CurLevel()
    local lv = SafeNum(UnitLevel, "player") or curLevel or 1
    if pendingLevel and pendingLevel > lv then return pendingLevel end
    return lv
end

function T.MaxLevel()
    return SafeNum(GetMaxPlayerLevel) or 60
end

local function CurrentState()
    if SafeBool(UnitIsDeadOrGhost, "player") then return "dead" end
    if SafeBool(UnitIsAFK, "player") then return "afk" end
    if SafeBool(UnitOnTaxi, "player") then return "taxi" end
    if SafeBool(IsPlayerMoving) then return "travel" end
    return "idle"
end

local function CurrentContext()
    local inInst, kind = Safe(IsInInstance)
    if inInst and kind and kind ~= "none" then return "inst" end
    if SafeBool(IsInGroup) or SafeBool(IsInRaid) then return "group" end
    return "solo"
end

-- Inside an instance the zone is the instance (the map API often has no map there and would
-- leave the time on the zone outside): key -instanceID, named after the instance.
local function InstanceMap()
    local inst = ns.D.InstanceNow()
    if not (inst and inst.id and inst.id > 0) then return nil end
    local key = -inst.id
    if not db.maps[key] and inst.name and inst.name ~= "" then db.maps[key] = inst.name end
    return key
end

local function CurrentMap()
    local im = InstanceMap()
    if im then return im end
    local m = SafeNum(C_Map and C_Map.GetBestMapForUnit, "player")
    if m then
        lastMap = m
        if db.maps[m] == nil then
            local info = Safe(C_Map.GetMapInfo, m)
            db.maps[m] = (type(info) == "table" and type(info.name) == "string" and info.name) or false
        end
    end
    return lastMap or 0
end
T.CurrentMap = CurrentMap

local function HeatCell()
    if type(date) ~= "function" then return nil end
    local ok, d = pcall(date, "*t")
    if not ok or type(d) ~= "table" or not d.wday then return nil end
    return Sub(db.heat, (d.wday - 1) * 24 + d.hour)
end

local function Now()
    return SafeNum(time) or 0
end

function T.Rec(lv)
    local rec = db.lv[lv]
    if not rec then
        rec = { t = 0, p = 0, s = {}, m = {} }
        db.lv[lv] = rec
    end
    return rec
end

---------------------------------------------------------------------------
-- Time
---------------------------------------------------------------------------
-- The category a slice of time gets in the level records: inside an instance everything
-- but AFK and dead counts as the dungeon run
function T.LevelState(st, inInst)
    if inInst and st ~= "afk" and st ~= "dead" then return "dungeon" end
    return st
end

local function Record(ms, lvOverride, combatMs)
    local lv = lvOverride or SafeNum(UnitLevel, "player")
    if not lv or lv < 1 then return end
    if pendingLevel and not lvOverride then -- PLAYER_LEVEL_UP fires before UnitLevel updates
        if pendingLevel > lv then lv = pendingLevel else pendingLevel = nil end
    end
    curLevel = lv
    local rec = T.Rec(lv)
    local map = CurrentMap()
    local ctx = CurrentContext()
    local mx = Sub(Sub(rec, "mx"), map)
    rec.t = rec.t + ms
    Add(rec.m, map, ms)
    Add(Sub(rec, "cx"), ctx, ms)

    combatMs = min(combatMs or 0, ms)
    local inInst = ctx == "inst"
    local cst = inInst and "dungeon" or "combat"
    if combatMs > 0 then
        Add(rec.s, cst, combatMs)
        Add(mx, cst, combatMs)
    end
    local rest = ms - combatMs
    local st
    if rest > 0 then
        st = CurrentState()
        local lst = T.LevelState(st, inInst)
        Add(rec.s, lst, rest)
        Add(mx, lst, rest)
        local mounted = SafeBool(IsMounted)
        if lst == "travel" and mounted then Add(rec, "tm", rest) end
        if mounted and not db.mountLv then db.mountLv = lv end
    end

    local cell = HeatCell()
    if cell then Add(cell, "t", ms) end
    if session then
        session.t = session.t + ms
        session.e = Now()
        session.l1 = lv
    end
    ns.D.OnTime(ms, combatMs, cst, st, lv)
end

local errShown
function T.Report(err)
    if not errShown then
        errShown = true
        ns.Print(ns.L.err .. tostring(err))
    end
end

local function SafeRecord(ms, lvOverride, combatMs)
    local ok, err = pcall(Record, ms, lvOverride, combatMs)
    if not ok then T.Report(err) end
end

-- Credit the time since the last sample; lvOverride files it under an old level on level-up
function T.Sample(lvOverride)
    local now = GetTime()
    local from = lastTime or now
    local dt = now - from
    lastTime = now
    if loading then          -- loading screens are not counted
        combatAccum = 0
        if combatStart then combatStart = now end
        return
    end
    local combatSec = combatAccum
    if combatStart then
        combatSec = combatSec + (now - max(combatStart, from))
        combatStart = now
    end
    combatAccum = 0
    if dt > 0 and dt <= gapMax then
        SafeRecord(floor(dt * 1000 + 0.5), lvOverride, floor(combatSec * 1000 + 0.5))
    end
end

function T.StartTicker()
    if ticker then ticker:Cancel() end
    gapMax = max(interval * 3, 5)
    ticker = C_Timer.NewTicker(interval, function()
        T.Sample()
        if T.onSample then
            local ok, err = pcall(T.onSample)
            if not ok then T.Report(err) end
        end
    end)
end

function T.GetInterval() return interval end

function T.SetInterval(n)
    interval = max(T.MIN_INTERVAL, min(T.MAX_INTERVAL, n))
    db.interval = interval
    T.Sample()
    T.StartTicker()
    return interval
end

---------------------------------------------------------------------------
-- XP. Gains are credited to the level they were earned at, together with the
-- map, context, hour of the week and session. A level-up is detected from
-- PLAYER_LEVEL_UP or from the XP bar wrapping, whichever comes first.
---------------------------------------------------------------------------
local function XPTracked()
    local lv = T.CurLevel()
    if lv >= T.MaxLevel() then return false end
    if SafeBool(IsXPUserDisabled) then return false end
    return true
end

local function CreditXP(lv, amount)
    if not amount or amount <= 0 then return end
    local rec = T.Rec(lv)
    Add(rec, "xp", amount)
    Add(Sub(rec, "mxp"), CurrentMap(), amount)
    Add(Sub(rec, "cxp"), CurrentContext(), amount)
    local cell = HeatCell()
    if cell then Add(cell, "xp", amount) end
    if session then Add(session, "xp", amount) end
end

local function SetXMax(lv, mx)
    if mx and mx > 0 and lv == SafeNum(UnitLevel, "player") then T.Rec(lv).xmax = mx end
end

-- Rested bonus: while rested, kill XP is doubled and the rested pool shrinks by the bonus
local function TrackRested(lv, gain)
    local ex = SafeNum(GetXPExhaustion) or 0
    if xs.ex and ex < xs.ex and gain > 0 then
        Add(T.Rec(lv), "xr", min(xs.ex - ex, gain))
    end
    xs.ex = ex
end

local function LevelUpTo(newLv)
    -- finish the old level: whatever was left on the bar was earned there
    if xs.max and xs.max > xs.xp then CreditXP(xs.lv, xs.max - xs.xp) end
    xs.lv, xs.xp, xs.max = newLv, 0, nil
end

function T.OnXP()
    if not db then return end
    local xp = SafeNum(UnitXP, "player")
    local mx = SafeNum(UnitXPMax, "player")
    if not xp then return end
    local lv = T.CurLevel()
    if not xs then
        xs = { lv = lv, xp = xp, max = mx, ex = SafeNum(GetXPExhaustion) or 0 }
        SetXMax(lv, mx)
        return
    end
    if not XPTracked() and lv <= xs.lv then xs.xp = xp; return end
    if lv < xs.lv then lv = xs.lv end      -- UnitLevel lagging behind a detected level-up
    local gain
    if lv > xs.lv then
        LevelUpTo(lv)
        -- UnitXP may still show the old level's value right after PLAYER_LEVEL_UP;
        -- the resync shortly after credits the new level's XP from zero
        C_Timer.After(1, T.OnXP)
        TrackRested(xs.lv, 0)
        return
    elseif xp >= xs.xp then
        gain = xp - xs.xp
        CreditXP(lv, gain)
    else
        -- the bar wrapped before the level changed: a level-up happened
        LevelUpTo(lv + 1)
        lv = lv + 1
        gain = xp
        CreditXP(lv, gain)
    end
    TrackRested(lv, gain)
    xs.xp = xp
    if mx and lv == SafeNum(UnitLevel, "player") then
        xs.max = mx
        SetXMax(lv, mx)
    end
end

function T.OnQuestTurnedIn(xpReward)
    ns.D.OnQuestTurnedIn()
    if not db or type(xpReward) ~= "number" or U.IsSecret(xpReward) or xpReward <= 0 then return end
    if not XPTracked() then return end
    Add(T.Rec(T.CurLevel()), "xq", xpReward)
end

---------------------------------------------------------------------------
-- Deaths, combat, loading screens, level-up
---------------------------------------------------------------------------
function T.OnDeath()
    if not db then return end
    local rec = T.Rec(T.CurLevel())
    Add(rec, "d", 1)
    Add(Sub(rec, "dm"), CurrentMap(), 1)
    ns.D.OnDeath()
end

function T.OnCombatStart()
    if not combatStart then combatStart = GetTime() end
end

function T.OnCombatEnd()
    if combatStart then
        combatAccum = combatAccum + (GetTime() - max(combatStart, lastTime or combatStart))
        combatStart = nil
    end
end

function T.OnLeavingWorld()
    T.Sample()
    loading = true
end

function T.OnEnteringWorld()
    local now = GetTime()
    loading = false
    lastTime = now
    combatAccum = 0
    combatStart = SafeBool(UnitAffectingCombat, "player") and now or nil
    CurrentMap()
    ns.D.CheckInstance()
end

function T.OnLevelUp(newLevel)
    -- the time since the last sample belongs to the old level
    local oldLv = (type(newLevel) == "number" and newLevel > 1) and (newLevel - 1) or curLevel
    if oldLv then T.Sample(oldLv) else lastTime = GetTime() end
    if type(newLevel) == "number" then
        pendingLevel = newLevel
        if xs and newLevel > xs.lv then
            LevelUpTo(newLevel)
            C_Timer.After(1, T.OnXP)
        end
    end
    T.UpdateAccount()
end

function T.OnLogout()
    T.Sample()
    ns.D.OnLogout()
    if session then session.e = Now() end
    T.UpdateAccount()
end

---------------------------------------------------------------------------
-- Sessions
---------------------------------------------------------------------------
local function StartSession()
    local now = Now()
    if now <= 0 then return end
    local last = db.sess[#db.sess]
    local lv = T.CurLevel()
    if last and last.e and now - last.e <= SESSION_GAP then
        session = last
        session.e = now
        return
    end
    session = { s = now, e = now, t = 0, xp = 0, l0 = lv, l1 = lv }
    db.sess[#db.sess + 1] = session
end

---------------------------------------------------------------------------
-- Time played before install: read once from the official /played total.
-- Only the current level's part can be attributed exactly; earlier levels are
-- merged into db.lv[-1]. It only adds to totals and has no breakdown.
---------------------------------------------------------------------------
local function QuietPlayed()      -- keep /played's two chat lines from showing
    quietChats = {}
    for i = 1, (NUM_CHAT_WINDOWS or 0) do
        local cf = _G["ChatFrame" .. i]
        if cf and cf.IsEventRegistered and cf:IsEventRegistered("TIME_PLAYED_MSG") then
            cf:UnregisterEvent("TIME_PLAYED_MSG")
            quietChats[#quietChats + 1] = cf
        end
    end
end

local function RestorePlayed()
    if quietChats then
        for _, cf in ipairs(quietChats) do cf:RegisterEvent("TIME_PLAYED_MSG") end
        quietChats = nil
    end
end

function T.Calibrate()
    if db.baselined or calibrating then return end
    calibrating = true
    QuietPlayed()
    C_Timer.After(5, RestorePlayed)   -- restore chat even if no reply arrives
    RequestTimePlayed()
end

local function ApplyBaseline(totalSec, levelSec)
    T.Sample()
    local lv = T.CurLevel()
    local totalMs, levelMs = floor((totalSec or 0) * 1000 + 0.5), floor((levelSec or 0) * 1000 + 0.5)
    local recordedAll = 0
    for _, r in pairs(db.lv) do recordedAll = recordedAll + r.t + (r.p or 0) end
    local rec = db.lv[lv]
    local levelPre = max(0, levelMs - (rec and (rec.t + (rec.p or 0)) or 0))
    local olderPre = max(0, totalMs - recordedAll - levelPre)
    if levelPre > 0 then T.Rec(lv).p = T.Rec(lv).p + levelPre end
    if olderPre > 0 and lv > 1 then
        db.lv[-1] = { t = 0, p = olderPre, s = {}, m = {} }
    end
    db.preLv = lv
    db.baselined = true
end

function T.CheckPlayed()
    checking = true
    RequestTimePlayed()
end

-- returns true when the UI should refresh
function T.OnTimePlayed(totalSec, levelSec)
    if U.IsSecret(totalSec) or U.IsSecret(levelSec) then return false end
    local changed = false
    if calibrating then
        calibrating = false
        RestorePlayed()
        local ok, err = pcall(ApplyBaseline, totalSec, levelSec)
        if not ok then T.Report(err) end
        changed = true
    end
    if checking then
        checking = false
        local t, p = 0, 0
        for _, r in pairs(ns.S.View(db).lv) do t = t + r.t; p = p + (r.p or 0) end
        local official = (totalSec or 0) * 1000
        ns.Print(string.format(ns.L.check, U.Fmt(official), U.Fmt(t + p), U.Fmt(official - t - p)))
    end
    return changed
end

---------------------------------------------------------------------------
-- Account-wide summary of this character (for the alt comparison)
---------------------------------------------------------------------------
function T.CharKey()
    local name = Safe(UnitName, "player")
    local realm = Safe(GetNormalizedRealmName) or Safe(GetRealmName) or ""
    if type(name) ~= "string" then return nil end
    return name .. "-" .. tostring(realm), name, realm
end

function T.UpdateAccount()
    if not db or not adb then return end
    local key, name, realm = T.CharKey()
    if not key then return end
    local className, classFile = Safe(UnitClass, "player")
    local raceName = Safe(UnitRace, "player")
    db.char = { name = name, realm = realm, class = className, classFile = classFile, race = raceName }
    local c = Sub(adb.chars, key)
    c.name, c.realm, c.class, c.classFile, c.race = name, realm, className, classFile, raceName
    c.level = T.CurLevel()
    c.hc = db.hc
    c.updated = Now()
    c.lv = {}
    ns.S.Invalidate()            -- called on level-up, logout and when the window opens: use fresh records
    local view = ns.S.View(db)
    for lv, r in pairs(view.lv) do
        if lv > 0 then
            c.lv[lv] = { t = r.t + (r.p or 0), r = r.t, e = U.EffOf(r.s), x = r.xp }
        end
    end
    -- time played before install on levels 1..preLv-1 (one merged amount), for the time to reach a level
    local older = view.lv[-1]
    c.pre = older and (older.p or 0) > 0 and older.p or nil
    c.preLv = view.preLv
    c.v = 2                      -- summary format: v2 has pre / preLv
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------
-- v5: up to v4 only combat inside an instance was "dungeon"; the rest of the time inside
-- (travel, idle) was filed like time outside. The instance run records (v4) hold that time per
-- run, so it is moved to "dungeon" in the level the run started at. A run that spanned a
-- level-up moves its later part from the earlier level (totals per level stay exact).
-- In the zone breakdown it is taken from the zones that have instance combat at that level.
function T.MigrateDungeonTime(d)
    if type(d.runs) ~= "table" or type(d.lv) ~= "table" then return end
    for _, r in ipairs(d.runs) do
        r = type(r) == "string" and U.Unpack(r) or r
        local rec = type(r) == "table" and r.lv and d.lv[r.lv]
        if rec and type(r.st) == "table" and rec.s then
            for _, st in ipairs({ "travel", "idle", "taxi" }) do
                local v = min(r.st[st] or 0, rec.s[st] or 0)
                if v > 0 then
                    rec.s[st] = rec.s[st] - v
                    Add(rec.s, "dungeon", v)
                    -- zones: the ones with instance combat first, most combat first
                    local zones = {}
                    for id, sm in pairs(rec.mx or {}) do
                        if (sm.dungeon or 0) > 0 and (sm[st] or 0) > 0 then zones[#zones + 1] = id end
                    end
                    table.sort(zones, function(a, b) return rec.mx[a].dungeon > rec.mx[b].dungeon end)
                    local left = v
                    for _, id in ipairs(zones) do
                        local sm = rec.mx[id]
                        local take = min(left, sm[st])
                        sm[st] = sm[st] - take
                        Add(sm, "dungeon", take)
                        left = left - take
                        if left <= 0 then break end
                    end
                end
            end
            if rec.tm then rec.tm = min(rec.tm, rec.s.travel or 0) end
        end
    end
end

-- An outdated TimeLedger build (0.4.0, made from the 0.3 source and never released) set the data
-- version of newer records back to 2. Version 2 records never have fields from version 3 on, so
-- records that do are restored to the current version without running the upgrades again.
function T.DowngradedRecords(d)
    if d.ver ~= 2 then return false end
    if d.dev or d.tp or d.runs or d.act or d.day or d.char or d.ext then return true end
    if type(d.heat) == "table" and next(d.heat) ~= nil then return true end
    if type(d.sess) == "table" and next(d.sess) ~= nil then return true end
    for _, rec in pairs(type(d.lv) == "table" and d.lv or {}) do
        if type(rec) == "table" and (rec.mx or rec.cx or rec.xp or rec.xmax) then return true end
    end
    return false
end

-- If such records were then opened by 2.1.0, its v5 upgrade ran a second time and moved the
-- travel, idle and flight time of every run recorded by 2.0.0 into "dungeon" once more. That
-- is visible against the run records: a level's dungeon time should match the time its runs
-- spent inside (except AFK and dead). When the levels with runs hold clearly more dungeon time
-- than their runs (at least 60% of what a repeat would add), the repeat is undone: each run's
-- travel, idle and flight time moves back from dungeon in the level the run started at.
-- Checked once per character; returns the ms moved back.
function T.RepairRepeatedDungeonMove(d)
    if d.chk040 then return 0 end
    d.chk040 = true
    if type(d.runs) ~= "table" or type(d.lv) ~= "table" then return 0 end
    local moved, expect, total = {}, {}, 0
    for _, r in ipairs(d.runs) do
        r = type(r) == "string" and U.Unpack(r) or r
        local rec = type(r) == "table" and r.lv and d.lv[r.lv]
        if rec and rec.s and type(r.st) == "table" then
            local st = r.st
            Add(expect, r.lv, (st.dungeon or 0) + (st.travel or 0) + (st.idle or 0) + (st.taxi or 0))
            for _, k in ipairs({ "travel", "idle", "taxi" }) do
                local v = st[k] or 0
                if v > 0 then
                    Add(Sub(moved, r.lv), k, v)   -- runs from 2.0.0 only: later runs file this as dungeon
                    total = total + v
                end
            end
        end
    end
    if total < 60000 then return 0 end
    -- compare over the levels with runs and the level after each (a run can span a level-up)
    local excess, seen = 0, {}
    for lv in pairs(expect) do
        for _, l in ipairs({ lv, lv + 1 }) do
            local rec = d.lv[l]
            if not seen[l] and rec and rec.s then
                seen[l] = true
                excess = excess + (rec.s.dungeon or 0) - (expect[l] or 0)
            end
        end
    end
    if excess < 0.6 * total then return 0 end
    local k = min(3, excess / total)
    local back = 0
    for lv, m in pairs(moved) do
        local rec = d.lv[lv]
        for _, st in ipairs({ "travel", "idle", "taxi" }) do
            local v = min(floor((m[st] or 0) * k + 0.5), rec.s.dungeon or 0)
            if v > 0 then
                rec.s.dungeon = rec.s.dungeon - v
                Add(rec.s, st, v)
                back = back + v
                -- zones: back to the ones with the most dungeon time
                local zones = {}
                for id, sm in pairs(rec.mx or {}) do
                    if (sm.dungeon or 0) > 0 then zones[#zones + 1] = id end
                end
                table.sort(zones, function(a, b) return rec.mx[a].dungeon > rec.mx[b].dungeon end)
                local left = v
                for _, id in ipairs(zones) do
                    local sm = rec.mx[id]
                    local take = min(left, sm.dungeon)
                    sm.dungeon = sm.dungeon - take
                    Add(sm, st, take)
                    left = left - take
                    if left <= 0 then break end
                end
            end
        end
    end
    return back
end

-- Upgrade records of any data version to the current one: ours at login, and records imported
-- from another computer (Sync.lua)
function T.MigrateData(d)
    if T.DowngradedRecords(d) then
        d.ver = T.DB_VERSION
        d.chk040 = true      -- the upgrades did not run twice
    end
    local ver = d.ver or 1
    d.lv = d.lv or {}
    if ver < 2 then
        -- v1 kept pre-install time as a category and had safe-zone / loading categories
        for _, rec in pairs(d.lv) do
            local s = rec.s
            local p = s.prior or 0
            if p > 0 then
                rec.p = (rec.p or 0) + p
                rec.t = max(0, rec.t - p)
                s.prior = nil
            end
            for _, old in ipairs({ "safe", "load" }) do
                if s[old] then s.idle = (s.idle or 0) + s[old]; s[old] = nil end
            end
            rec.p = rec.p or 0
        end
    end
    -- v3 and v4 only add fields, created on first use (v4: see Ledger.lua)
    if ver < 5 then T.MigrateDungeonTime(d) end
    d.ver = T.DB_VERSION
end

function T.Init()
    TimeLedgerDB = TimeLedgerDB or {}
    TimeLedgerAccountDB = TimeLedgerAccountDB or {}
    db, adb = TimeLedgerDB, TimeLedgerAccountDB
    db.lv = db.lv or {}
    db.maps = db.maps or {}
    db.heat = db.heat or {}
    db.sess = db.sess or {}
    if next(db.lv) == nil and not db.ver then db.ver = T.DB_VERSION end
    T.MigrateData(db)
    local repaired = T.RepairRepeatedDungeonMove(db)
    if repaired > 0 then ns.Print(string.format(ns.L.repaired040, U.Fmt(repaired))) end
    ns.S.DeviceID(db)
    adb.ver = adb.ver or 1
    adb.chars = adb.chars or {}
    db.hc = SafeBool(C_GameRules and C_GameRules.IsHardcoreActive) or nil
    interval = max(T.MIN_INTERVAL, min(T.MAX_INTERVAL, tonumber(db.interval) or T.DEFAULT_INTERVAL))
    lastTime = GetTime()
    curLevel = SafeNum(UnitLevel, "player")
    combatStart = SafeBool(UnitAffectingCombat, "player") and lastTime or nil
    StartSession()
    ns.D.Init(db)
    T.OnXP()
    T.UpdateAccount()
    T.StartTicker()
    C_Timer.After(3, T.Calibrate)
    return db, adb
end

function T.Reset()
    wipe(db.lv); wipe(db.maps); wipe(db.heat); wipe(db.sess)
    db.baselined, db.preLv, db.mountLv = nil, nil, nil
    db.ext = nil                     -- records imported from other computers go too
    ns.D.Reset()
    session = nil
    StartSession()
    xs = nil
    T.OnXP()
    local key = T.CharKey()
    if key and adb.chars then adb.chars[key] = nil end
    T.UpdateAccount()
    T.Calibrate()
end

function T.DB() return db, adb end
