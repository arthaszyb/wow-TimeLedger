-- Analysis of the domain ledgers (reputation, honor, professions, endgame activity, gold).
-- Pure functions like Analysis.lua: ctx = { db, now = epoch, today = YYYYMMDD, week = start of the
-- current reset week (epoch) }. Rates are "per hour of play": gains in the last WINDOW days divided
-- by the time played on those days, so an estimate means "at the way you have been playing lately".
local _, ns = ...
local U = ns.U
local AD = {}
ns.AD = AD

local max, min = math.max, math.min
local sort = table.sort
local HOUR = U.HOUR
local Rec = U.Unpacked           -- day, week and run records may be packed

AD.WINDOW = 14
AD.MIN_RATE_MS = 30 * 60000      -- a rate needs this much play in the window
AD.MIN_RUN_MS = 2 * 60000        -- shorter instance visits are not counted as runs
AD.EXALTED = 42000               -- standing at which Exalted starts
AD.RANK_FACTION = 2800
-- battleground reputations: Exalted gives a legacy point (one per battleground, either side)
AD.REP_LEGACY = { [729] = true, [730] = true, [889] = true, [890] = true, [510] = true, [509] = true, [2798] = true, [2799] = true }
-- cumulative PvP rank points needed for ranks 1..14; ranks 3, 7, 10, 13, 14 give a legacy point
AD.RANK_TOTALS = { 750, 1650, 2700, 3900, 5250, 6750, 8400, 10200, 12150, 14250, 16600, 19100, 21750, 24750 }
AD.RANK_LEGACY = { [3] = true, [7] = true, [10] = true, [13] = true, [14] = true }
AD.PROF_STEPS = { 75, 150, 225, 300 }
-- crafting professions whose 150 / 225 / 300 give a legacy point
AD.PROF_LEGACY = { [171] = true, [164] = true, [333] = true, [202] = true, [165] = true, [197] = true }
AD.PROF_LEGACY_STEPS = { [150] = true, [225] = true, [300] = true }

local function Sum(t)
    local s = 0
    for _, v in pairs(t or {}) do s = s + v end
    return s
end
AD.Sum = Sum

---------------------------------------------------------------------------
-- Windows and rates
---------------------------------------------------------------------------
-- The day buckets of the last n calendar days (today included), the time played on them,
-- and how many calendar days the window really covers (tracking may have started later).
function AD.Window(ctx, n)
    local days, t = {}, 0
    local todayN = ctx.today and U.DayNum(ctx.today)
    local first
    for k in pairs(ctx.db.day or {}) do
        local dn = U.DayNum(k)
        if not first or dn < first then first = dn end
    end
    if not todayN then return { list = days, t = 0, span = 0 } end
    for k, d in pairs(ctx.db.day or {}) do
        local age = todayN - U.DayNum(k)
        if age >= 0 and age < n then
            d = Rec(d)
            days[#days + 1] = d
            t = t + (d.t or 0)
        end
    end
    local span = first and max(0, min(n, todayN - first + 1)) or 0
    return { list = days, t = t, span = span }
end

function AD.Rate(gain, w)
    local r = { gain = gain }
    if gain > 0 and w.t >= AD.MIN_RATE_MS then r.perHour = gain / (w.t / HOUR) end
    if gain > 0 and w.span > 0 then r.perDay = gain / w.span end
    return r
end

-- Played time (ms) and calendar days to cover `remaining` at a rate; nil when there is no rate
function AD.ETA(remaining, rate)
    if remaining <= 0 then return { done = true } end
    if not rate or not rate.perHour then return nil end
    return { ms = remaining / rate.perHour * HOUR, days = rate.perDay and remaining / rate.perDay or nil }
end

local function SumWindow(w, field)
    local out = {}
    for _, d in ipairs(w.list) do
        for k, v in pairs(d[field] or {}) do out[k] = (out[k] or 0) + v end
    end
    return out
end

local function TopKey(t)
    local best, bestV, total = nil, 0, 0
    for k, v in pairs(t or {}) do
        if v > 0 then
            total = total + v
            if v > bestV then best, bestV = k, v end
        end
    end
    if not best then return nil end
    return { key = best, v = bestV, share = bestV / total }
end

---------------------------------------------------------------------------
-- Reputation
---------------------------------------------------------------------------
function AD.Reputation(ctx)
    local w = AD.Window(ctx, AD.WINDOW)
    local recent = SumWindow(w, "rep")
    local out, recentTotal, n = {}, 0, 0
    for id, r in pairs(ctx.db.rep or {}) do
        if id ~= AD.RANK_FACTION and r.v then
            local e = {
                id = id, name = r.n, v = r.v, r = r.r, lo = r.lo, hi = r.hi, g = r.g or 0,
                recent = recent[id] or 0, legacy = AD.REP_LEGACY[id] or nil, at = r.at,
            }
            if r.lo and r.hi and r.hi > r.lo then e.prog = max(0, min(1, (r.v - r.lo) / (r.hi - r.lo))) end
            e.rate = AD.Rate(max(0, e.recent), w)
            if r.hi and r.hi > r.v and (r.r or 0) < 8 then e.next = AD.ETA(r.hi - r.v, e.rate) end
            if r.r and r.r < 8 then e.exalted = AD.ETA(AD.EXALTED - r.v, e.rate) end
            e.top = TopKey(r.m)
            e.byAct = r.a
            if e.recent > 0 then
                recentTotal = recentTotal + e.recent
                n = n + 1
            end
            out[#out + 1] = e
        end
    end
    sort(out, function(a, b)
        if a.recent ~= b.recent then return a.recent > b.recent end
        if a.g ~= b.g then return a.g > b.g end
        if a.v ~= b.v then return a.v > b.v end
        return (a.name or "") < (b.name or "")
    end)
    return { list = out, recentTotal = recentTotal, recentFactions = n, rate = AD.Rate(recentTotal, w), window = w }
end

---------------------------------------------------------------------------
-- Honor, PvP rank and battlegrounds
---------------------------------------------------------------------------
function AD.RankOf(points)
    local r = 0
    for i, total in ipairs(AD.RANK_TOTALS) do
        if points >= total then r = i end
    end
    return r
end

local function Median(list)
    if #list == 0 then return nil end
    return U.Median(list)
end

function AD.Honor(ctx)
    local db = ctx.db
    local pvp = db.pvp or {}
    local w = AD.Window(ctx, AD.WINDOW)
    local hon, rp, hk = 0, 0, 0
    for _, d in ipairs(w.list) do
        hon, rp, hk = hon + (d.hon or 0), rp + (d.rp or 0), hk + (d.hk or 0)
    end
    local res = {
        honor = pvp.hon, gh = pvp.gh or 0, grp = pvp.grp or 0, ghk = pvp.ghk or 0, lifetimeHK = pvp.hk,
        recent = { hon = hon, rp = rp, hk = hk }, honRate = AD.Rate(hon, w), rpRate = AD.Rate(rp, w), window = w,
        byAct = pvp.ah,
    }
    -- cumulative rank points: the "PvP rank points" faction when the game reports it, else the currency
    local pts = (pvp.rank and pvp.rank.v) or pvp.rp
    if pts then
        local rank = AD.RankOf(pts)
        local rk = { n = rank, pts = pts, lo = AD.RANK_TOTALS[rank] or 0, hi = AD.RANK_TOTALS[rank + 1] }
        if rk.hi then
            rk.prog = (pts - rk.lo) / (rk.hi - rk.lo)
            rk.next = AD.ETA(rk.hi - pts, res.rpRate)
        end
        for i = rank + 1, #AD.RANK_TOTALS do
            if AD.RANK_LEGACY[i] then
                rk.legacy = { n = i, need = AD.RANK_TOTALS[i] - pts, eta = AD.ETA(AD.RANK_TOTALS[i] - pts, res.rpRate) }
                break
            end
        end
        res.rank = rk
    end
    -- battlegrounds
    local by, matches = {}, {}
    local bgT, bgHon = 0, 0
    for _, r in ipairs(db.runs or {}) do
        r = Rec(r)
        if r.k == "pvp" and (r.t or 0) >= AD.MIN_RUN_MS then
            matches[#matches + 1] = r
            local e = by[r.i]
            if not e then
                e = { id = r.i, name = r.n, n = 0, w = 0, l = 0, t = 0, q = {}, hon = 0, hk = 0, ts = {} }
                by[r.i] = e
            end
            e.name = r.n or e.name
            e.n = e.n + 1
            e.t = e.t + r.t
            e.ts[#e.ts + 1] = r.t
            if r.w == 1 then e.w = e.w + 1 elseif r.w == 0 then e.l = e.l + 1 end
            if r.q then e.q[#e.q + 1] = r.q * 1000 end
            e.hon = e.hon + (r.hon or 0)
            e.hk = e.hk + (r.hk or 0)
            bgT, bgHon = bgT + r.t, bgHon + (r.hon or 0)
        end
    end
    local list = {}
    for _, e in pairs(by) do
        e.medT = Median(e.ts)
        e.medQ = Median(e.q)
        e.winRate = (e.w + e.l) > 0 and e.w / (e.w + e.l) or nil
        e.honH = (e.t >= AD.MIN_RATE_MS and e.hon > 0) and e.hon / (e.t / HOUR) or nil
        e.hkPer = e.hk / e.n
        list[#list + 1] = e
    end
    sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return (a.name or "") < (b.name or "") end)
    res.bg = list
    res.bgHonH = (bgT >= AD.MIN_RATE_MS and bgHon > 0) and bgHon / (bgT / HOUR) or nil
    res.matches = {}
    for i = #matches, max(1, #matches - 9), -1 do res.matches[#res.matches + 1] = matches[i] end
    res.nMatches = #matches
    return res
end

---------------------------------------------------------------------------
-- Professions
---------------------------------------------------------------------------
function AD.Professions(ctx)
    local w = AD.Window(ctx, AD.WINDOW)
    local recent = SumWindow(w, "sk")
    local out, since = {}, nil
    for id, p in pairs(ctx.db.prof or {}) do
        if p.r then
            local e = { id = id, name = p.n, r = p.r, mx = p.mx, recent = recent[id] or 0, legacy = AD.PROF_LEGACY[id] or nil }
            e.rate = AD.Rate(e.recent, w)
            for _, step in ipairs(AD.PROF_STEPS) do
                if step > p.r and (not p.mx or step <= p.mx) then
                    e.step = step
                    e.stepEta = AD.ETA(step - p.r, e.rate)
                    break
                end
            end
            if p.mx and p.mx > p.r then e.maxEta = AD.ETA(p.mx - p.r, e.rate) end
            -- played time it took to reach each step, from the previous step (or where the history starts)
            e.costs = {}
            local h = p.h or {}
            if h[1] then
                e.from = h[1][1]
                local prevTp, prevR = h[1][2], h[1][1]
                for _, step in ipairs(AD.PROF_STEPS) do
                    if step > h[1][1] then
                        local hit
                        for _, x in ipairs(h) do
                            if x[1] >= step then hit = x break end
                        end
                        if not hit then break end
                        e.costs[#e.costs + 1] = { from = prevR, to = step, ms = max(0, hit[2] - prevTp) }
                        prevTp, prevR = hit[2], step
                    end
                end
            end
            -- gold since tracking started: training, recipes, vendor supplies, and per skill point gained
            local c = p.c
            if c then
                local g = { tr = c.tr or 0, rc = c.rc or 0, sp = c.sp or 0, at = c.at }
                g.total = g.tr + g.rc + g.sp
                local pts = p.r - (c.r or p.r)
                if pts > 0 and g.total > 0 then g.perPt = g.total / pts end
                e.gold = g
                if c.at and (not since or c.at < since) then since = c.at end
            end
            out[#out + 1] = e
        end
    end
    sort(out, function(a, b)
        if (a.legacy and 1 or 0) ~= (b.legacy and 1 or 0) then return a.legacy ~= nil end
        if a.r ~= b.r then return a.r > b.r end
        return (a.name or "") < (b.name or "")
    end)
    return { list = out, craft = ctx.db.craft or 0, window = w, shared = ctx.db.profShared or 0, goldSince = since }
end

---------------------------------------------------------------------------
-- Endgame activity: weeks and instance runs
---------------------------------------------------------------------------
local function WeekEntry(key, w)
    local e = { key = key, t = (w and w.t) or 0, acts = {} }
    for act, states in pairs((w and w.a) or {}) do
        e.acts[act] = { t = Sum(states), s = states }
    end
    return e
end

-- The last n weeks with data, oldest first, plus the current week (even without data)
function AD.Weeks(ctx, n)
    local wk = ctx.db.wk or {}
    local keys = U.SortedKeys(wk)
    local out = {}
    for i = max(1, #keys - n + 1), #keys do out[#out + 1] = WeekEntry(keys[i], Rec(wk[keys[i]])) end
    local this = WeekEntry(ctx.week, ctx.week and Rec(wk[ctx.week]))
    return { list = out, this = this }
end

local function Kills(r)
    local k, wipes = 0, 0
    for _, b in ipairs(r.b or {}) do
        if b[2] == 1 then k = k + 1 else wipes = wipes + 1 end
    end
    return k, wipes
end
AD.Kills = Kills

-- Runs belong to the leveling journey when they started below max level, else to the endgame
function AD.InScope(r, ctx, scope)
    if not scope then return true end
    local endgame = (r.lv or 0) >= (ctx.maxLevel or 60)
    if scope == "endgame" then return endgame end
    return not endgame
end

-- Time inside dungeons and raids at max level that started in [from, to): boss fights, other
-- combat (trash), and the rest by state
function AD.InstanceSplit(ctx, from, to)
    local s = { n = 0, t = 0, boss = 0, trash = 0, travel = 0, idle = 0, afk = 0, dead = 0, taxi = 0 }
    for _, r in ipairs(ctx.db.runs or {}) do
        r = Rec(r)
        if r.k ~= "pvp" and r.s and r.t and r.s >= (from or 0) and r.s < (to or math.huge) and r.t >= AD.MIN_RUN_MS
            and AD.InScope(r, ctx, "endgame") then
            s.n, s.t = s.n + 1, s.t + r.t
            local boss = 0
            for _, b in ipairs(r.b or {}) do boss = boss + (b[3] or 0) end
            local st = r.st or {}
            local combat = (st.dungeon or 0) + (st.combat or 0)
            boss = min(boss, combat)
            s.boss = s.boss + boss
            s.trash = s.trash + combat - boss
            for _, k in ipairs({ "travel", "idle", "afk", "dead", "taxi" }) do s[k] = s[k] + (st[k] or 0) end
        end
    end
    return s
end

-- Dungeon and raid runs per instance and the latest runs; scope "level" or "endgame" (nil: all)
function AD.Instances(ctx, scope)
    local by, recent = {}, {}
    for _, r in ipairs(ctx.db.runs or {}) do
        r = Rec(r)
        if r.k ~= "pvp" and (r.t or 0) >= AD.MIN_RUN_MS and AD.InScope(r, ctx, scope) then
            recent[#recent + 1] = r
            local e = by[r.i]
            if not e then
                e = { id = r.i, name = r.n, k = r.k, n = 0, ts = {}, d = 0, kills = 0, wipes = 0, last = 0 }
                by[r.i] = e
            end
            e.name = r.n or e.name
            e.n = e.n + 1
            e.ts[#e.ts + 1] = r.t
            e.d = e.d + (r.d or 0)
            local k, wipes = Kills(r)
            e.kills, e.wipes = e.kills + k, e.wipes + wipes
            if k > 0 and (not e.fastest or r.t < e.fastest) then e.fastest = r.t end
            e.last = max(e.last, r.s or 0)
        end
    end
    local list = {}
    for _, e in pairs(by) do
        e.medT = Median(e.ts)
        e.dPer = e.d / e.n
        list[#list + 1] = e
    end
    sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.last > b.last end)
    local rec = {}
    for i = #recent, max(1, #recent - 7), -1 do rec[#rec + 1] = recent[i] end
    return { list = list, recent = rec, n = #recent }
end

---------------------------------------------------------------------------
-- Gold
---------------------------------------------------------------------------
local function Shares(t)
    local total = Sum(t)
    local out = {}
    for k, v in pairs(t or {}) do
        if v > 0 then out[#out + 1] = { key = k, v = v, share = total > 0 and v / total or 0 } end
    end
    sort(out, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.key < b.key end)
    return out, total
end

-- time per map over all levels (the per-level records keep it)
local function MapTimes(db)
    local t = {}
    for lv, rec in pairs(db.lv or {}) do
        if lv > 0 then
            for map, ms in pairs(rec.m or {}) do t[map] = (t[map] or 0) + ms end
        end
    end
    return t
end

function AD.Gold(ctx)
    local db = ctx.db
    local g = db.gold or {}
    local res = { balance = g.m }
    res.income, res.inTotal = Shares(g.i)
    res.expense, res.outTotal = Shares(g.o)
    res.net = res.inTotal - res.outTotal
    local w7, w14 = AD.Window(ctx, 7), AD.Window(ctx, AD.WINDOW)
    local function Net(w)
        local i, o = 0, 0
        for _, d in ipairs(w.list) do i, o = i + Sum(d.gi), o + Sum(d.go) end
        return i, o
    end
    res.in7, res.out7 = Net(w7)
    local i14, o14 = Net(w14)
    res.net14 = i14 - o14
    if w14.t >= AD.MIN_RATE_MS then res.perHour = res.net14 / (w14.t / HOUR) end
    -- looted gold per hour by activity (all time)
    res.lootAct = {}
    for _, act in ipairs(ns.D and ns.D.ACTS or {}) do
        local c, t = (g.la or {})[act] or 0, (db.act or {})[act] or 0
        if c > 0 and t >= AD.MIN_RATE_MS then res.lootAct[#res.lootAct + 1] = { key = act, v = c, perHour = c / (t / HOUR) } end
    end
    sort(res.lootAct, function(a, b) return a.perHour > b.perHour end)
    -- best zones for looted gold per hour
    local mt = MapTimes(db)
    res.lootZones = {}
    for map, c in pairs(g.lm or {}) do
        local t = mt[map] or 0
        if c > 0 and t >= AD.MIN_RATE_MS then res.lootZones[#res.lootZones + 1] = { map = map, v = c, perHour = c / (t / HOUR) } end
    end
    sort(res.lootZones, function(a, b) return a.perHour > b.perHour end)
    -- daily net of the last 14 calendar days (today last)
    res.daily = {}
    if ctx.today then
        local todayN = U.DayNum(ctx.today)
        local byN = {}
        for k, d in pairs(db.day or {}) do byN[U.DayNum(k)] = d end
        for n, d in pairs(byN) do if todayN - n < AD.WINDOW then byN[n] = Rec(d) end end
        for i = AD.WINDOW - 1, 0, -1 do
            local d = byN[todayN - i]
            res.daily[#res.daily + 1] = { age = i, net = d and (Sum(d.gi) - Sum(d.go)) or 0, has = d ~= nil }
        end
    end
    return res
end
