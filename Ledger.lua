-- Domain ledgers: day and week buckets, reputation, professions, honor and battlegrounds,
-- instance runs and gold.
--
-- Everything is event driven or rides on the tracker's sample (no polling of its own).
-- Bursty events (UPDATE_FACTION, SKILL_LINES_CHANGED, CURRENCY_DISPLAY_UPDATE, PLAYER_MONEY)
-- only mark a scan as pending; each scan runs at most once per SCAN_DELAY seconds.
--
-- Fields in TimeLedgerDB (data version 4, all created on first use). day, wk and runs entries are
-- tables while in use and packed strings (U.Pack) otherwise; read them through U.Unpacked.
--   tp            cumulative recorded ms over all levels (the played-time clock of the profession history)
--   act[act]      ms per activity, all time
--   day[YYYYMMDD] = { t = ms, a = { [act] = ms }, rep = { [factionID] = gain }, hon, rp, hk,
--                     sk = { [skillID] = points }, gi = { [src] = copper }, go = { [src] = copper }, m = money }
--   wk[weekStart] = { t = ms, a = { [act] = { [state] = ms } } }     only at max level; weekStart = epoch of the weekly reset
--   rep[factionID] = { n = name, v = standing, r = reaction, lo, hi = thresholds of the reaction,
--                      g = net gain, m = { [mapID] = gain }, a = { [act] = gain }, at = epoch of the last gain }
--   prof[skillID] = { n = name, r = rank, mx = max rank, h = { { rank, tp, epoch }, ... },  first rank seen, then one
--                   entry each time the rank crosses a multiple of 5 (and at the cap)
--                   c = { r = rank, at = epoch when gold tracking started, tr = training, rc = recipes,
--                         sp = supplies bought from vendors (copper) } }
--   profShared    copper of vendor supplies that fit more than one of the character's professions
--   craft         ms with a profession window open
--   pvp = { hon, rp, hk = last seen honor / rank points / lifetime HKs; gh, grp, ghk = gained;
--           ah = { [act] = honor }, ahk = { [act] = HKs }, rank = { v, r, lo, hi } (faction "PvP rank points") }
--   runs = { { i = instanceID, n = name, k = party|raid|pvp, df = difficultyID, lv = level, s, e = epoch,
--              t = ms, st = { [state] = ms }, d = deaths, b = { { encounterID, 1 = kill / 0 = wipe, ms }, ... },
--              pvp only: w = 1 win / 0 loss, hon, rp, hk, q = queue wait in s }, ... }   newest last
--   enc[encounterID] = name
--   gold = { m = money, i = { [src] = copper }, o = { [src] = copper }, lm = { [mapID] = looted copper },
--            la = { [act] = looted copper } }
-- act: world, city (resting area: cities and inns), party, raid, pvp
-- src: loot, quest, vendor, ah, mail, trade, trainer, taxi, other
local _, ns = ...
local U = ns.U
local D = {}
ns.D = D

local floor, min = math.floor, math.min
local Safe, SafeNum, SafeBool, Sub, Add, Num = U.Safe, U.SafeNum, U.SafeBool, U.Sub, U.Add, U.Num

D.ACTS = { "world", "city", "party", "raid", "pvp" }
D.SOURCES = { "loot", "quest", "vendor", "ah", "mail", "trade", "trainer", "taxi", "other" }
D.HONOR_CURRENCY, D.RANK_CURRENCY, D.RANK_FACTION = 1792, 3468, 2800
-- classic profession and secondary skill lines; others in the same skill category are picked up too
D.PROF_IDS = {
    [164] = true, [165] = true, [171] = true, [182] = true, [186] = true, [197] = true, [202] = true,
    [333] = true, [393] = true, [185] = true, [129] = true, [356] = true,
}

local SCAN_DELAY = 2
-- Nothing is ever dropped: records that are complete (past days and weeks, finished runs) are
-- packed into one line of text each (U.Pack) at login and logout, and unpacked when used again.
local HIST_STEP = 5              -- profession history: one entry per 5 skill points is enough for step costs
local RUN_GAP = 15 * 60          -- re-entering the same instance within this continues the run
local MIN_RUN_MS = 60000         -- shorter visits without a boss fight are dropped
local REP_JUMP = 5000            -- a bigger jump in one scan is a data glitch, not a gain
local WEEK = 7 * 86400

local db
local T                          -- ns.T, set in Init (Tracker loads first)
local repKnown, profKnown = {}, {}
local pending = {}
local run, lastRun               -- current instance run, and the one just left (for corpse runs)
local encStart = {}
local queuedAt, queueWait = {}, nil
local craftFrom
local buys = {}                  -- profession purchases waiting for the money change that confirms them
local hooked
local openSrc, closedAt = {}, {}
local lootOpen, lootAt, questAt = false, nil, nil

local function Now() return SafeNum(time) or 0 end

local function Report(err) if T then T.Report(err) end end

-- run fn at most once per delay seconds, however often it is asked for
local function Later(key, fn, delay)
    if pending[key] then return end
    pending[key] = true
    C_Timer.After(delay or SCAN_DELAY, function()
        pending[key] = nil
        if not db then return end
        local ok, err = pcall(fn)
        if not ok then Report(err) end
    end)
end

---------------------------------------------------------------------------
-- Buckets
---------------------------------------------------------------------------
function D.DayKey(epoch)
    if type(date) ~= "function" then return nil end
    local ok, d = pcall(date, "*t", epoch)
    if not ok or type(d) ~= "table" or not d.year then return nil end
    return d.year * 10000 + d.month * 100 + d.day
end

-- a record of t that may be packed, as a table that can be changed
local function Open(t, k)
    local v = t[k]
    if type(v) == "string" then
        v = U.Unpack(v) or {}
        t[k] = v
    end
    return Sub(t, k)
end

local function Day()
    local k = D.DayKey()
    return k and Open(db.day, k) or nil
end

-- Start of the current reset week (epoch), from the game's weekly reset when it is known,
-- else Monday 00:00 local time
function D.WeekKey(now)
    now = now or Now()
    local left = SafeNum(C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset)
    if left and left > 0 and left <= WEEK then
        return floor((now + left - WEEK) / 3600 + 0.5) * 3600
    end
    local ok, d = pcall(date, "*t", now)
    if not ok or type(d) ~= "table" or not d.wday then return nil end
    local sinceMonday = (d.wday + 5) % 7
    return now - sinceMonday * 86400 - d.hour * 3600 - d.min * 60 - d.sec
end

function D.Activity()
    local inInst, kind = Safe(IsInInstance)
    if inInst and kind and kind ~= "none" then
        if kind == "raid" then return "raid" end
        if kind == "pvp" or kind == "arena" then return "pvp" end
        return "party"
    end
    if SafeBool(IsResting) then return "city" end
    return "world"
end

-- pack every record that is still a table (the current ones are unpacked again when touched)
function D.PackAll()
    for _, t in ipairs({ db.day, db.wk }) do
        for k, v in pairs(t) do if type(v) == "table" then t[k] = U.Pack(v) end end
    end
    for i, r in ipairs(db.runs) do
        if type(r) == "table" and r ~= run then db.runs[i] = U.Pack(r) end
    end
end

-- Called by the tracker for every recorded slice of time.
-- combatMs of it was combat (state cst), the rest was state st.
function D.OnTime(ms, combatMs, cst, st, lv)
    if not db or ms <= 0 then return end
    db.tp = (db.tp or 0) + ms
    local act = D.Activity()
    Add(db.act, act, ms)
    local day = Day()
    if day then
        Add(day, "t", ms)
        Add(Sub(day, "a"), act, ms)
    end
    local rest = ms - combatMs
    if lv and lv >= T.MaxLevel() then
        local wk = D.WeekKey()
        if wk then
            local w = Open(db.wk, wk)
            Add(w, "t", ms)
            local wa = Sub(Sub(w, "a"), act)
            if combatMs > 0 then Add(wa, cst, combatMs) end
            if rest > 0 and st then Add(wa, st, rest) end
        end
    end
    -- instance run: time inside it, and corpse runs outside it shortly after dying in it
    local target = run
    if not target and lastRun and st == "dead" and Now() - (lastRun.e or 0) <= RUN_GAP then target = lastRun end
    if target then
        target.t = target.t + ms
        local s = Sub(target, "st")
        if combatMs > 0 then Add(s, cst, combatMs) end
        if rest > 0 and st then Add(s, st, rest) end
        if target == lastRun then lastRun.e = Now() end
    end
end

---------------------------------------------------------------------------
-- Reputation
---------------------------------------------------------------------------
local function FactionData(id)
    local d = Safe(C_Reputation and C_Reputation.GetFactionDataByID, id)
    if type(d) == "table" then return d end
    return nil
end

local function DiscoverFactions()
    local R = C_Reputation
    if not R then return end
    local n = SafeNum(R.GetNumFactions) or 0
    for i = 1, min(n, 500) do
        local d = Safe(R.GetFactionDataByIndex, i)
        if type(d) == "table" and Num(d.factionID) and (not d.isHeader or d.isHeaderWithRep) then
            repKnown[d.factionID] = true
        end
    end
    local w = Safe(R.GetWatchedFactionData)
    if type(w) == "table" and Num(w.factionID) then repKnown[w.factionID] = true end
end

-- silent: take the current values as the baseline without crediting a gain
function D.ScanRep(silent)
    DiscoverFactions()
    local map, act, day
    for id in pairs(repKnown) do
        local d = FactionData(id)
        local v = d and Num(d.currentStanding)
        if v then
            local r = Sub(db.rep, id)
            if type(d.name) == "string" and not U.IsSecret(d.name) then r.n = d.name end
            local gain = r.v and (v - r.v) or 0
            if gain ~= 0 and not silent and math.abs(gain) <= REP_JUMP then
                map = map or T.CurrentMap()
                act = act or D.Activity()
                day = day or Day()
                r.g = (r.g or 0) + gain
                Add(Sub(r, "m"), map, gain)
                Add(Sub(r, "a"), act, gain)
                if day then Add(Sub(day, "rep"), id, gain) end
                r.at = Now()
            end
            r.v, r.r = v, Num(d.reaction) or r.r
            r.lo, r.hi = Num(d.currentReactionThreshold) or r.lo, Num(d.nextReactionThreshold) or r.hi
        end
    end
end

function D.OnFactionEvent()
    Later("rep", function() D.ScanRep(false) end)
    Later("pvp", function() D.ScanPvP(false) end)
end

---------------------------------------------------------------------------
-- Professions
---------------------------------------------------------------------------
local function SkillByID(id)
    local s = Safe(C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID, id)
    if type(s) == "table" then return s end
    return nil
end

local function DiscoverSkills()
    local S = C_SkillInfo
    if not S then return end
    local n = SafeNum(S.GetNumSkillLines) or 0
    local list, cats = {}, {}
    for i = 1, min(n, 200) do
        local s = Safe(S.GetSkillLineInfo, i)
        local id = type(s) == "table" and not s.isHeader and Num(s.skillID)
        if id then
            list[#list + 1] = s
            if D.PROF_IDS[id] and Num(s.skillLineCategoryID) then cats[s.skillLineCategoryID] = true end
        end
    end
    for _, s in ipairs(list) do
        if D.PROF_IDS[s.skillID] or (Num(s.skillLineCategoryID) and cats[s.skillLineCategoryID]) then
            profKnown[s.skillID] = true
        end
    end
end

function D.ScanProf(silent)
    DiscoverSkills()
    for id in pairs(db.prof) do profKnown[id] = true end
    for id in pairs(D.PROF_IDS) do profKnown[id] = true end   -- also found under a collapsed header
    local day
    for id in pairs(profKnown) do
        local s = SkillByID(id)
        local rank = s and Num(s.rank)
        if rank and rank > 0 then
            local p = Sub(db.prof, id)
            if type(s.name) == "string" and not U.IsSecret(s.name) then p.n = s.name end
            p.mx = Num(s.maxRank) or p.mx
            local h = Sub(p, "h")
            if p.r and rank > p.r and not silent then
                day = day or Day()
                if day then Add(Sub(day, "sk"), id, rank - p.r) end
                local last = h[#h]
                if not last or floor(rank / HIST_STEP) > floor(last[1] / HIST_STEP) or rank == p.mx then
                    h[#h + 1] = { rank, db.tp or 0, Now() }
                end
            elseif #h == 0 then
                h[1] = { rank, db.tp or 0, Now() }
            end
            p.r = rank
            if not p.c then p.c = { r = rank, at = Now() } end
        end
    end
end

function D.OnSkillEvent()
    Later("prof", function() D.ScanProf(false) end)
end

function D.OnCraftShow()
    craftFrom = craftFrom or GetTime()
end

function D.OnCraftClose()
    if craftFrom then
        Add(db, "craft", floor((GetTime() - craftFrom) * 1000 + 0.5))
        craftFrom = nil
    end
end

-- Gold spent on professions: training, recipes and supplies bought from vendors.
-- The purchase hooks note what was bought and its price; the money change that follows confirms it,
-- so a purchase the game refused (bags full, too little money) is never counted.
-- recipe item subclass (item class 9) -> skill line
D.RECIPE_SKILL = { [1] = 165, [2] = 197, [3] = 202, [4] = 164, [5] = 185, [6] = 171, [7] = 129, [8] = 333, [9] = 356 }
-- vendor-sold reagents and tools -> the professions that use them (from the 1.60.1 recipe data).
-- Drinks that are also cooking reagents (water, milk) are left out: most are bought to drink.
local TL, TAI, LW, BS, ENG, ALC, ENC, COOK, MIN, SKN, FISH = { 197, 165 }, 197, 165, 164, 202, 171, 333, 185, 186, 393, 356
D.SUPPLY_SKILL = {
    [2320] = TL, [2321] = TL, [4291] = TL, [8343] = TL, [14341] = TL,                 -- thread
    [2324] = TL, [2325] = TL, [4340] = TL, [6260] = TL, [6261] = TL,                  -- bleach, dyes
    [2604] = TAI, [4341] = TAI, [4342] = TAI, [10290] = TAI, [2605] = { TAI, LW, BS },
    [4289] = LW, [7005] = SKN,                                                        -- salt, skinning knife
    [2880] = { BS, ENG }, [3466] = BS, [5956] = BS, [3857] = MIN, [2901] = MIN,        -- flux, hammer, coal, pick
    [4399] = ENG, [4400] = ENG, [10647] = ENG, [10648] = ENG, [6219] = ENG,           -- stocks, ink, parchment, spanner
    [3371] = ALC, [3372] = ALC, [8925] = ALC, [18256] = { ALC, ENC },                 -- vials
    [6217] = ENC, [11291] = ENC, [4470] = ENC,                                        -- copper rod, star wood, simple wood
    [2678] = COOK, [2692] = COOK, [3713] = COOK,                                      -- spices
    [6256] = FISH, [6365] = FISH, [6529] = FISH, [6530] = FISH, [6532] = FISH,        -- poles, lures
}
local BUY_WAIT = 3

local function Known(id)
    local p = db.prof[id]
    return p and p.r and p.r > 0
end

-- skill line of a vendor item for one of the character's professions, "shared" when it fits several
local function SupplySkill(itemID)
    local r = U.SafeMulti(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, itemID)
    local class, sub = r and Num(r[6]), r and Num(r[7])
    if class == 9 then
        local id = sub and D.RECIPE_SKILL[sub]
        return id and Known(id) and id or nil, "rc"
    end
    local s = D.SUPPLY_SKILL[itemID]
    if type(s) == "number" then return Known(s) and s or nil, "sp" end
    if not s then return nil end
    local hit
    for _, id in ipairs(s) do
        if Known(id) then
            if hit then return "shared", "sp" end
            hit = id
        end
    end
    return hit, "sp"
end

local function Note(skill, kind, cost)
    cost = Num(cost)
    if skill and cost and cost > 0 then
        if #buys >= 20 then buys = {} end      -- refused purchases are only cleared by a money change
        buys[#buys + 1] = { skill = skill, kind = kind, cost = floor(cost + 0.5), at = GetTime() }
    end
end

function D.OnBuyTrainerService(index)
    if not db then return end
    local line = Safe(GetTrainerServiceSkillLine, index)
    if type(line) ~= "string" or U.IsSecret(line) then return end
    for id, p in pairs(db.prof) do
        if p.n == line and Known(id) then
            Note(id, "tr", Safe(GetTrainerServiceCost, index))
            return
        end
    end
end

function D.OnBuyMerchantItem(index, quantity)
    if not db then return end
    local itemID = Num(Safe(GetMerchantItemID, index))
    if not itemID then return end
    local skill, kind = SupplySkill(itemID)
    if not skill then return end
    local price, stack
    local info = Safe(C_MerchantFrame and C_MerchantFrame.GetItemInfo, index)
    if type(info) == "table" then
        price, stack = Num(info.price), Num(info.stackCount)
    else
        local r = U.SafeMulti(GetMerchantItemInfo, index)
        price, stack = r and Num(r[3]), r and Num(r[4])
    end
    if not price then return end
    stack = (stack and stack > 0) and stack or 1
    quantity = Num(quantity)
    Note(skill, kind, quantity and price * quantity / stack or price)
end

-- money went down by spent: count the noted purchases it covers, oldest first
local function ConfirmBuys(spent)
    local now, keep = GetTime(), {}
    for _, b in ipairs(buys) do
        local fresh = now - b.at <= BUY_WAIT     -- an older one was refused by the game
        if fresh and b.cost <= spent + 1 then
            spent = spent - b.cost
            if b.skill == "shared" then
                db.profShared = (db.profShared or 0) + b.cost
            else
                local c = Sub(db.prof[b.skill], "c")
                Add(c, b.kind, b.cost)
            end
        elseif fresh then
            keep[#keep + 1] = b
        end
    end
    buys = keep
end

---------------------------------------------------------------------------
-- Honor, rank points, honorable kills, battlegrounds
---------------------------------------------------------------------------
local function Currency(id)
    local c = Safe(C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo, id)
    if type(c) == "table" then return Num(c.quantity) end
    return nil
end

function D.ScanPvP(silent)
    local pvp = db.pvp
    local act, day
    -- only increases count as gains: spending lowers the value and becomes the new baseline
    local function Gain(field, total, dayField, v)
        if not v then return 0 end
        local old = pvp[field]
        pvp[field] = v
        if not old or v <= old or silent then return 0 end
        local g = v - old
        Add(pvp, total, g)
        day = day or Day()
        if day then Add(day, dayField, g) end
        return g
    end
    local hon = Gain("hon", "gh", "hon", Currency(D.HONOR_CURRENCY))
    local rp = Gain("rp", "grp", "rp", Currency(D.RANK_CURRENCY))
    local hk = Gain("hk", "ghk", "hk", SafeNum(GetPVPLifetimeStats))
    if hon > 0 or hk > 0 then
        act = D.Activity()
        if hon > 0 then Add(Sub(pvp, "ah"), act, hon) end
        if hk > 0 then Add(Sub(pvp, "ahk"), act, hk) end
    end
    if run and run.k == "pvp" then
        if hon > 0 then Add(run, "hon", hon) end
        if rp > 0 then Add(run, "rp", rp) end
        if hk > 0 then Add(run, "hk", hk) end
    end
    local d = FactionData(D.RANK_FACTION)
    local v = d and Num(d.currentStanding)
    if v then
        pvp.rank = { v = v, r = Num(d.reaction), lo = Num(d.currentReactionThreshold), hi = Num(d.nextReactionThreshold) }
    end
end

function D.OnCurrency(currencyType)
    if currencyType == nil or currencyType == D.HONOR_CURRENCY or currencyType == D.RANK_CURRENCY then
        Later("pvp", function() D.ScanPvP(false) end, 1)
    end
end

function D.OnPvPKills()
    Later("pvp", function() D.ScanPvP(false) end, 1)
end

-- Queue wait: from our own timer when the queue started this session, else the game's count
function D.OnBattlefieldStatus()
    local n = min(SafeNum(GetMaxBattlefieldID) or 3, 6)
    for i = 1, n do
        local status = Safe(GetBattlefieldStatus, i)
        if status == "queued" then
            if not queuedAt[i] then
                local waited = SafeNum(GetBattlefieldTimeWaited, i)
                queuedAt[i] = GetTime() - ((waited and waited > 0) and waited / 1000 or 0)
            end
        elseif status == "confirm" or status == "active" then
            if queuedAt[i] then
                queueWait = floor(GetTime() - queuedAt[i] + 0.5)
                queuedAt[i] = nil
            end
        else
            queuedAt[i] = nil
        end
    end
    D.CheckWinner()
end

-- 0 = Horde, 1 = Alliance
function D.CheckWinner()
    if not (run and run.k == "pvp") or run.w then return end
    local w = SafeNum(GetBattlefieldWinner)
    if w ~= 0 and w ~= 1 then return end
    local side = Safe(UnitFactionGroup, "player")
    local mine = (side == "Horde" and 0) or (side == "Alliance" and 1) or nil
    if mine then run.w = (w == mine) and 1 or 0 end
end

---------------------------------------------------------------------------
-- Instance runs and boss encounters
---------------------------------------------------------------------------
-- The instance the player is in: { name, kind = party|raid|pvp, df = difficulty, id = instance ID }, or nil
local function InstanceNow()
    local inInst, kind = Safe(IsInInstance)
    if not (inInst and kind and kind ~= "none") then return nil end
    local r = U.SafeMulti(GetInstanceInfo)
    if not r then return nil end
    local k = (kind == "raid" and "raid") or ((kind == "pvp" or kind == "arena") and "pvp") or "party"
    return { name = type(r[1]) == "string" and r[1] or nil, kind = k, df = Num(r[3]), id = Num(r[8]) or Num(r[1]) }
end

D.InstanceNow = InstanceNow

local function CloseRun(now)
    if not run then return end
    run.e = now
    if run.t < MIN_RUN_MS and not run.b then
        for i = #db.runs, 1, -1 do
            if db.runs[i] == run then table.remove(db.runs, i) break end
        end
        lastRun = nil
    else
        lastRun = run
    end
    run = nil
end

-- Called on entering the world and on zone changes
function D.CheckInstance()
    if not db then return end
    local now = Now()
    local inst = InstanceNow()
    if run and inst and inst.id == run.i then return end
    if run then CloseRun(now) end
    if not inst or not inst.id then return end
    local last = lastRun
    if not last and db.runs[#db.runs] then last = Open(db.runs, #db.runs) end
    if last and last.i == inst.id and last.e and now - last.e <= RUN_GAP then
        run = last
    else
        run = { i = inst.id, n = inst.name, k = inst.kind, df = inst.df, lv = T.CurLevel(), s = now, e = now, t = 0 }
        if inst.kind == "pvp" and queueWait then run.q = queueWait end
        db.runs[#db.runs + 1] = run
    end
    if inst.kind == "pvp" then queueWait = nil end
    lastRun = nil
    run.e = now
end

function D.OnDeath()
    if run then Add(run, "d", 1) end
end

function D.OnEncounterStart(id, name)
    if not db or not Num(id) then return end
    encStart[id] = GetTime()
    if type(name) == "string" and not U.IsSecret(name) then db.enc[id] = name end
end

function D.OnEncounterEnd(id, name, _, _, success)
    if not db or not Num(id) then return end
    if type(name) == "string" and not U.IsSecret(name) then db.enc[id] = name end
    local t0 = encStart[id]
    encStart[id] = nil
    if not run then return end
    local b = Sub(run, "b")
    b[#b + 1] = { id, success == 1 and 1 or 0, t0 and floor((GetTime() - t0) * 1000 + 0.5) or nil }
end

---------------------------------------------------------------------------
-- Gold. A change is filed under the window that is (or just was) open when it happens.
---------------------------------------------------------------------------
-- Enum.PlayerInteractionType -> money source
D.INTERACTION_SRC = {
    [1] = "trade", [4] = "quest", [5] = "vendor", [6] = "taxi", [7] = "trainer", [12] = "vendor",
    [15] = "trainer", [17] = "mail", [21] = "ah",
}
local SRC_ORDER = { "ah", "mail", "trade", "vendor", "trainer", "taxi", "quest" }
local RECENT = 1.5

-- An open window beats one that was just closed; loot only ever adds money.
local function MoneySource(delta)
    local now = GetTime()
    if delta > 0 and lootOpen then return "loot" end
    for _, s in ipairs(SRC_ORDER) do
        if openSrc[s] then return s end
    end
    if delta > 0 and lootAt and now - lootAt <= RECENT then return "loot" end
    for _, s in ipairs(SRC_ORDER) do
        if closedAt[s] and now - closedAt[s] <= RECENT then return s end
    end
    if questAt and now - questAt <= RECENT + 1 then return "quest" end
    return "other"
end

function D.ProcessMoney()
    local m = SafeNum(GetMoney)
    if not m then return end
    local g = db.gold
    local delta = g.m and (m - g.m) or 0
    g.m = m
    local day = Day()
    if day then day.m = m end
    if delta == 0 then return end
    local src = MoneySource(delta)
    if delta > 0 then
        Add(Sub(g, "i"), src, delta)
        if day then Add(Sub(day, "gi"), src, delta) end
        if src == "loot" then
            Add(Sub(g, "lm"), T.CurrentMap(), delta)
            Add(Sub(g, "la"), D.Activity(), delta)
        end
    else
        Add(Sub(g, "o"), src, -delta)
        if day then Add(Sub(day, "go"), src, -delta) end
        if #buys > 0 then ConfirmBuys(-delta) end
    end
end

function D.OnMoney()
    Later("money", D.ProcessMoney, 0.5)
end

function D.OnInteractionShow(kind)
    local s = D.INTERACTION_SRC[kind]
    if s then openSrc[s] = true end
end

function D.OnInteractionHide(kind)
    local s = D.INTERACTION_SRC[kind]
    if s then
        openSrc[s] = nil
        closedAt[s] = GetTime()
    end
end

function D.OnLootOpened() lootOpen = true end
function D.OnLootClosed() lootOpen = false; lootAt = GetTime() end
function D.OnMoneyLooted() lootAt = GetTime() end      -- CHAT_MSG_MONEY: own loot or a share of the group's
function D.OnQuestTurnedIn() questAt = GetTime() end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------
function D.Init(database)
    T = ns.T
    db = database
    for _, k in ipairs({ "act", "day", "wk", "rep", "prof", "pvp", "runs", "enc", "gold" }) do
        db[k] = db[k] or {}
    end
    if not db.tp then
        local tp = 0
        for lv, r in pairs(db.lv) do if lv > 0 then tp = tp + r.t end end
        db.tp = tp
    end
    run, lastRun = nil, nil
    buys = {}
    D.PackAll()
    if not hooked then
        hooked = true
        for name, fn in pairs({ BuyTrainerService = D.OnBuyTrainerService, BuyMerchantItem = D.OnBuyMerchantItem }) do
            if type(_G[name]) == "function" then
                hooksecurefunc(name, function(...)
                    local ok, err = pcall(fn, ...)
                    if not ok then Report(err) end
                end)
            end
        end
    end
    -- baselines: whatever changed while the addon was not running is not a gain
    db.gold.m = SafeNum(GetMoney) or db.gold.m
    local function Baseline()
        if not db then return end
        local ok, err = pcall(function()
            D.ScanRep(true)
            D.ScanProf(true)
            D.ScanPvP(true)
        end)
        if not ok then Report(err) end
    end
    Baseline()
    C_Timer.After(4, Baseline)    -- reputation and skills may only be available a moment after login
    D.CheckInstance()
end

function D.OnLogout()
    if not db then return end
    D.OnCraftClose()
    if run then run.e = Now() end
    run, lastRun = nil, nil
    D.PackAll()
end

function D.Reset()
    if not db then return end
    for _, k in ipairs({ "act", "day", "wk", "rep", "prof", "pvp", "runs", "enc", "gold" }) do wipe(db[k]) end
    db.tp, db.craft, db.profShared = 0, nil, nil
    run, lastRun = nil, nil
    buys = {}
    db.gold.m = SafeNum(GetMoney)
    D.ScanRep(true); D.ScanProf(true); D.ScanPvP(true)
    D.CheckInstance()
end

function D.CurrentRun() return run end
