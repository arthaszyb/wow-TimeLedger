-- Analysis of the recorded data. Pure functions: everything comes in through
-- ctx = { db, adb, cur = current level, maxLevel, now = epoch seconds, key = this character's account key },
-- so the module can be tested outside the game.
local _, ns = ...
local U = ns.U
local A = {}
ns.A = A

local floor, max, min, abs, exp, log = math.floor, math.max, math.min, math.abs, math.exp, math.log
local sort = table.sort
local STATES, HOUR = U.STATES, U.HOUR
local EFF = {}
for _, st in ipairs(U.EFF_LIST) do EFF[st] = true end

A.MIN_LEVEL_MS = 60000          -- shorter levels (skipped by a multi-level jump) are ignored
A.MIN_TREND_LEVELS = 5
A.RECENT = 10                   -- levels used for the recent pace / ETA
A.OUTLIER_Z = 2.0
A.OUTLIER_MIN_RATIO = 0.25
A.MIN_ZONE_MS = 20 * 60000      -- zones need this much detailed time for rates
A.MIN_RATE_MS = 10 * 60000      -- levels / contexts / hours need this much time for an XP rate
A.MIN_EFFECT = 0.10             -- smaller differences are not worth a finding
A.BEST_ZONE_MS = 60 * 60000     -- "best zone" needs an hour of detailed time ...
A.BEST_ZONE_COMBAT = 0.2        -- ... and real fighting (cities look fast from quest turn-ins alone)

local function Total(rec) return rec.t + (rec.p or 0) end

---------------------------------------------------------------------------
-- Completed levels (the current level is still running)
---------------------------------------------------------------------------
function A.Levels(ctx)
    local out = {}
    for lv, rec in pairs(ctx.db.lv) do
        if lv > 0 and lv < ctx.cur and Total(rec) >= A.MIN_LEVEL_MS then
            out[#out + 1] = { lv = lv, total = Total(rec), rec = rec }
        end
    end
    sort(out, function(a, b) return a.lv < b.lv end)
    return out
end

---------------------------------------------------------------------------
-- A1 pace: log(time) = a + b * level fitted with Theil-Sen. exp(b) - 1 is the
-- typical growth from one level to the next.
---------------------------------------------------------------------------
local function Fit(levels)
    if #levels < 2 then return nil end
    local xs, ys = {}, {}
    for i, e in ipairs(levels) do xs[i] = e.lv; ys[i] = log(e.total) end
    local a, b = U.TheilSen(xs, ys)
    if not a then return nil end
    local fit = { a = a, b = b, n = #levels }
    function fit.at(lv) return exp(a + b * lv) end
    fit.resid = {}
    for i, e in ipairs(levels) do fit.resid[i] = ys[i] - (a + b * e.lv) end
    return fit
end

function A.Trend(levels)
    if #levels < A.MIN_TREND_LEVELS then return nil end
    local fit = Fit(levels)
    if fit then fit.growth = exp(fit.b) - 1 end
    return fit
end

-- Levels far from the trend: robust z of the residual >= 2 and at least 25% off
function A.Outliers(levels, trend)
    if not trend then return {} end
    local z, med = U.RobustZ(trend.resid)
    local out = {}
    for i, e in ipairs(levels) do
        local ratio = exp(trend.resid[i] - med) - 1
        if abs(z[i]) >= A.OUTLIER_Z and abs(ratio) >= A.OUTLIER_MIN_RATIO then
            out[#out + 1] = { lv = e.lv, ratio = ratio, z = z[i], expected = trend.at(e.lv) * exp(med), total = e.total }
        end
    end
    sort(out, function(a, b) return abs(a.z) > abs(b.z) end)
    return out
end

-- Expected time of a level and how far off it was (for tooltips)
function A.Expected(trend, lv, total)
    if not trend then return nil end
    local e = trend.at(lv) * exp(U.Median(trend.resid) or 0)
    return e, total and (total / e - 1) or nil
end

---------------------------------------------------------------------------
-- A2 where the extra time went: compare a level's categories with the typical
-- mix of the neighbouring levels, scaled to the expected total.
---------------------------------------------------------------------------
function A.Decompose(ctx, levels, trend, lv)
    local rec = ctx.db.lv[lv]
    if not trend or not rec or rec.t <= 0 or (rec.p or 0) > 0 then return nil end
    local shares = {}
    for _, st in ipairs(STATES) do shares[st] = {} end
    for _, e in ipairs(levels) do
        local r = e.rec
        if e.lv ~= lv and abs(e.lv - lv) <= 3 and r.t > 0 and (r.p or 0) == 0 then
            for _, st in ipairs(STATES) do
                local list = shares[st]
                list[#list + 1] = (r.s[st] or 0) / r.t
            end
        end
    end
    if #shares.combat < 2 then return nil end
    local med, sum = {}, 0
    for _, st in ipairs(STATES) do med[st] = U.Median(shares[st]) or 0; sum = sum + med[st] end
    if sum <= 0 then return nil end
    local expected = A.Expected(trend, lv)
    local parts = {}
    for _, st in ipairs(STATES) do
        local exp_s = expected * med[st] / sum
        parts[#parts + 1] = { state = st, actual = rec.s[st] or 0, expected = exp_s, excess = (rec.s[st] or 0) - exp_s }
    end
    sort(parts, function(a, b) return a.excess > b.excess end)
    return { lv = lv, expected = expected, actual = Total(rec), parts = parts }
end

---------------------------------------------------------------------------
-- A3 time to max level. The pace of the last 10 levels is extrapolated; the
-- range comes from how much those levels scattered around that pace.
---------------------------------------------------------------------------
function A.ETA(ctx, levels)
    local cur, maxLv = ctx.cur, ctx.maxLevel
    if cur >= maxLv then return { reached = true } end
    local recent = {}
    for i = max(1, #levels - A.RECENT + 1), #levels do recent[#recent + 1] = levels[i] end
    if #recent < 4 then return nil end
    local fit = Fit(recent)
    if not fit or fit.b < 0 then
        -- a falling pace would extrapolate to nothing; assume the recent median time per level instead
        local tl = {}
        for i, e in ipairs(recent) do tl[i] = e.total end
        local m = U.Median(tl)
        fit = { at = function() return m end, resid = {} }
        for i, e in ipairs(recent) do fit.resid[i] = log(e.total / m) end
    end
    local rec = ctx.db.lv[cur]
    local doneFrac = 0
    if rec and rec.xmax and rec.xmax > 0 and ctx.xp then
        doneFrac = min(0.99, max(0, ctx.xp / rec.xmax))
    elseif rec then
        doneFrac = min(0.9, Total(rec) / fit.at(cur))
    end
    local point = fit.at(cur) * (1 - doneFrac)
    for lv = cur + 1, maxLv - 1 do point = point + fit.at(lv) end
    local ratios = {}
    for i, r in ipairs(fit.resid) do ratios[i] = exp(r) end
    local mid = U.Median(ratios)
    local lo, hi = U.Quantile(ratios, 0.25) / mid, U.Quantile(ratios, 0.75) / mid
    local out = { point = point, low = point * lo, high = point * hi, levelsLeft = maxLv - cur, target = maxLv }
    local perDay = A.Sessions(ctx).perDay
    if perDay and perDay > 0 then out.days, out.perDay = point / perDay, perDay end
    -- average time per level over the recent window
    local s = 0
    for _, e in ipairs(recent) do s = s + e.total end
    out.recentAvg, out.recentN = s / #recent, #recent
    return out
end

---------------------------------------------------------------------------
-- A4 records and milestones
---------------------------------------------------------------------------
function A.Records(ctx, levels)
    local r = {}
    for _, e in ipairs(levels) do
        local rec = e.rec
        if not r.fastest or e.total < r.fastest.v then r.fastest = { lv = e.lv, v = e.total } end
        if not r.slowest or e.total > r.slowest.v then r.slowest = { lv = e.lv, v = e.total } end
        if rec.t >= A.MIN_RATE_MS then
            local eff = U.EffOf(rec.s) / rec.t
            if not r.bestEff or eff > r.bestEff.v then r.bestEff = { lv = e.lv, v = eff } end
        end
        if (rec.d or 0) > 0 and (not r.deaths or rec.d > r.deaths.v) then r.deaths = { lv = e.lv, v = rec.d } end
        if (rec.xp or 0) > 0 and rec.t >= A.MIN_RATE_MS then
            local rate = rec.xp / (rec.t / HOUR)
            if not r.xph or rate > r.xph.v then r.xph = { lv = e.lv, v = rate } end
        end
    end
    for _, s in ipairs(ctx.db.sess or {}) do
        local len = ((s.e or 0) - (s.s or 0)) * 1000
        if len > 0 and (not r.session or len > r.session.v) then r.session = { v = len, at = s.s } end
    end
    return r
end

A.MILESTONES = {
    played = { 1, 5, 10, 24, 50, 100, 200, 500, 1000 },   -- hours
    combat = { 1, 5, 10, 25, 50, 100, 250, 500 },          -- hours
    taxi = { 1, 2, 5, 10, 25, 50 },                         -- hours
    deaths = { 1, 10, 25, 50, 100, 250 },                   -- count
}

function A.Totals(ctx)
    local tot = { s = {}, m = {}, t = 0, p = 0, d = 0, xp = 0, xq = 0, xr = 0, tm = 0, cx = {}, cxp = {} }
    for _, rec in pairs(ctx.db.lv) do
        tot.t = tot.t + rec.t
        tot.p = tot.p + (rec.p or 0)
        for k, v in pairs(rec.s) do U.Add(tot.s, k, v) end
        for k, v in pairs(rec.m) do U.Add(tot.m, k, v) end
        tot.d = tot.d + (rec.d or 0)
        tot.xp = tot.xp + (rec.xp or 0)
        tot.xq = tot.xq + min(rec.xq or 0, rec.xp or 0)
        tot.xr = tot.xr + min(rec.xr or 0, rec.xp or 0)
        tot.tm = tot.tm + (rec.tm or 0)
        for k, v in pairs(rec.cx or {}) do U.Add(tot.cx, k, v) end
        for k, v in pairs(rec.cxp or {}) do U.Add(tot.cxp, k, v) end
    end
    return tot
end

function A.Milestones(ctx, tot)
    tot = tot or A.Totals(ctx)
    local value = {
        played = (tot.t + tot.p) / HOUR,
        combat = ((tot.s.combat or 0) + (tot.s.dungeon or 0)) / HOUR,
        taxi = (tot.s.taxi or 0) / HOUR,
        deaths = tot.d,
    }
    local out = {}
    for _, key in ipairs({ "played", "combat", "taxi", "deaths" }) do
        local v, done, nextT = value[key], nil, nil
        for _, th in ipairs(A.MILESTONES[key]) do
            if v >= th then done = th elseif not nextT then nextT = th end
        end
        out[#out + 1] = { key = key, value = v, done = done, next = nextT, progress = nextT and v / nextT or 1 }
    end
    return out
end

---------------------------------------------------------------------------
-- A5 leveling route: the zone where you leveled at each level, merged into
-- runs of consecutive levels. "Where you leveled" is the zone with the most
-- fighting (open-world combat and dungeon time): standing in a city for hours
-- does not make it the leveling zone. Levels recorded before 1.61.0 have no
-- per-zone breakdown and use the time per zone.
---------------------------------------------------------------------------
function A.LevelZones(rec)
    local fight, any = {}, false
    for id, sm in pairs(rec.mx or {}) do
        local v = (sm.combat or 0) + (sm.dungeon or 0)
        if v > 0 and id ~= 0 then fight[id] = v; any = true end
    end
    return any and fight or rec.m
end

function A.Route(ctx)
    local lvs = {}
    for lv, rec in pairs(ctx.db.lv) do
        if lv > 0 and rec.t > 0 then lvs[#lvs + 1] = lv end
    end
    sort(lvs)
    local segs = {}
    for _, lv in ipairs(lvs) do
        local best, bv = nil, 0
        for id, v in pairs(A.LevelZones(ctx.db.lv[lv])) do
            if v > bv and id ~= 0 then best, bv = id, v end
        end
        if best then
            local last = segs[#segs]
            if last and last.map == best and last.to == lv - 1 then last.to = lv
            else segs[#segs + 1] = { map = best, from = lv, to = lv } end
        end
    end
    -- fold one-level detours (A, B, A) into the surrounding run
    local out = {}
    for i, sg in ipairs(segs) do
        local prev, nxt = out[#out], segs[i + 1]
        if prev and nxt and sg.from == sg.to and prev.map == nxt.map then
            prev.to = sg.to
        elseif prev and prev.map == sg.map and prev.to == sg.from - 1 then
            prev.to = sg.to
        else
            out[#out + 1] = { map = sg.map, from = sg.from, to = sg.to }
        end
    end
    return out
end

-- Share of recorded time spent in the top n zones
function A.Concentration(tot, n)
    local list, all = {}, 0
    for _, v in pairs(tot.m) do list[#list + 1] = v; all = all + v end
    sort(list, function(a, b) return a > b end)
    local top = 0
    for i = 1, min(n, #list) do top = top + list[i] end
    return all > 0 and top / all or 0, #list
end

---------------------------------------------------------------------------
-- A6 mix of categories per level, smoothed over a 3-level window: with one
-- sample a minute a single level's shares are too noisy to read on their own
---------------------------------------------------------------------------
function A.Composition(ctx, window)
    window = window or 1
    local lvs = {}
    for lv, rec in pairs(ctx.db.lv) do if lv > 0 and rec.t > 0 then lvs[#lvs + 1] = lv end end
    sort(lvs)
    local out = {}
    for i, lv in ipairs(lvs) do
        local sum, s = 0, {}
        for j = max(1, i - window), min(#lvs, i + window) do
            local r = ctx.db.lv[lvs[j]]
            if abs(lvs[j] - lv) <= window then
                for _, st in ipairs(STATES) do U.Add(s, st, r.s[st] or 0) end
                sum = sum + r.t
            end
        end
        local shares = {}
        for _, st in ipairs(STATES) do shares[st] = sum > 0 and (s[st] or 0) / sum or 0 end
        out[#out + 1] = { lv = lv, shares = shares }
    end
    return out
end

---------------------------------------------------------------------------
-- B1 XP per hour and B2 XP sources
---------------------------------------------------------------------------
function A.XPRates(ctx)
    local out = {}
    for lv, rec in pairs(ctx.db.lv) do
        if lv > 0 and (rec.xp or 0) > 0 and rec.t >= A.MIN_RATE_MS then
            out[#out + 1] = { lv = lv, rate = rec.xp / (rec.t / HOUR), partial = lv >= ctx.cur }
        end
    end
    sort(out, function(a, b) return a.lv < b.lv end)
    return out
end

function A.XPSources(tot)
    if tot.xp <= 0 then return nil end
    return {
        xp = tot.xp,
        quest = tot.xq / tot.xp,
        other = (tot.xp - tot.xq) / tot.xp,
        rested = tot.xr / tot.xp,
    }
end

---------------------------------------------------------------------------
-- B3 zones and B4 deaths
---------------------------------------------------------------------------
function A.Zones(ctx)
    local z = {}
    for lv, rec in pairs(ctx.db.lv) do
        if lv > 0 then
            for id, v in pairs(rec.m) do
                local e = z[id]
                if not e then
                    e = { id = id, t = 0, detail = 0, eff = 0, xp = 0, d = 0, from = lv, to = lv, s = {} }
                    z[id] = e
                end
                e.t = e.t + v
                e.from, e.to = min(e.from, lv), max(e.to, lv)
            end
            for id, sm in pairs(rec.mx or {}) do
                local e = z[id]
                if e then
                    for st, v in pairs(sm) do
                        e.detail = e.detail + v
                        U.Add(e.s, st, v)
                        if EFF[st] then e.eff = e.eff + v end
                    end
                end
            end
            for id, v in pairs(rec.mxp or {}) do if z[id] then z[id].xp = z[id].xp + v end end
            for id, v in pairs(rec.dm or {}) do if z[id] then z[id].d = z[id].d + v end end
        end
    end
    local out = {}
    for _, e in pairs(z) do
        e.effShare = e.detail > 0 and e.eff / e.detail or nil
        e.xph = (e.detail >= A.MIN_ZONE_MS and e.xp > 0) and e.xp / (e.detail / HOUR) or nil
        out[#out + 1] = e
    end
    sort(out, function(a, b) return a.t > b.t end)
    return out
end

function A.Deaths(ctx, zones)
    local n, deadMs, tracked = 0, 0, false
    for lv, rec in pairs(ctx.db.lv) do
        if lv > 0 and rec.d ~= nil then
            tracked = true
            n = n + rec.d
            deadMs = deadMs + (rec.s.dead or 0)
        end
    end
    if not tracked then return nil end
    local worst
    for _, e in ipairs(zones or A.Zones(ctx)) do
        if e.d > 0 and (not worst or e.d > worst.d or (e.d == worst.d and e.t < worst.t)) then worst = e end
    end
    return { n = n, avgDead = n > 0 and deadMs / n or nil, worst = worst }
end

---------------------------------------------------------------------------
-- B5 when you play
---------------------------------------------------------------------------
function A.Heat(ctx)
    local grid, maxT, total = {}, 0, 0
    for i = 0, 167 do
        local c = ctx.db.heat[i]
        local t = c and c.t or 0
        grid[i] = t
        maxT = max(maxT, t)
        total = total + t
    end
    -- busiest 3-hour window of the day and best XP rate by 3-hour window (all weekdays together)
    local byBlock = {}
    for b = 0, 7 do byBlock[b] = { t = 0, xp = 0 } end
    for i = 0, 167 do
        local c = ctx.db.heat[i]
        if c then
            local blk = byBlock[floor((i % 24) / 3)]
            blk.t = blk.t + (c.t or 0)
            blk.xp = blk.xp + (c.xp or 0)
        end
    end
    local peak, best
    for b = 0, 7 do
        local blk = byBlock[b]
        if blk.t > 0 and (not peak or blk.t > byBlock[peak].t) then peak = b end
        if blk.t >= HOUR and blk.xp > 0 then
            local rate = blk.xp / (blk.t / HOUR)
            if not best or rate > best.rate then best = { block = b, rate = rate } end
        end
    end
    local byDay = {}
    for d = 0, 6 do
        local s = 0
        for h = 0, 23 do s = s + grid[d * 24 + h] end
        byDay[d] = s
    end
    local topDay
    for d = 0, 6 do if byDay[d] > 0 and (not topDay or byDay[d] > byDay[topDay]) then topDay = d end end
    for b = 0, 7 do
        local blk = byBlock[b]
        blk.rate = (blk.t >= HOUR and blk.xp > 0) and blk.xp / (blk.t / HOUR) or nil
    end
    return { grid = grid, max = maxT, total = total, peakBlock = peak, bestBlock = best, topDay = topDay, byDay = byDay, blocks = byBlock }
end

-- Sessions: count, average length, levels per session, and the play time per calendar day over
-- the last 14 days. Days before the first recorded session do not count: dividing by 14 when
-- recording started a week ago would halve the real figure.
A.PER_DAY_WINDOW = 14
function A.Sessions(ctx)
    local list = ctx.db.sess or {}
    local n, sum, levels = 0, 0, 0
    local recent = 0
    local now = ctx.now or 0
    local since = now - A.PER_DAY_WINDOW * 86400
    local first
    for _, s in ipairs(list) do
        if s.s and (not first or s.s < first) then first = s.s end
    end
    for _, s in ipairs(list) do
        local len = (s.e or 0) - (s.s or 0)
        if len >= 60 then
            n = n + 1
            sum = sum + len
            levels = levels + max(0, (s.l1 or 0) - (s.l0 or 0))
        end
        if (s.e or 0) >= since and len > 0 then
            recent = recent + min(len, (s.e or 0) - since)
        end
    end
    local out = { n = n }
    if n > 0 then
        out.avg = sum / n * 1000
        out.levelsPer = levels / n
    end
    if recent > 0 and first then
        -- at least one day, so a first evening does not count as a whole day's worth per hour
        local span = min(A.PER_DAY_WINDOW * 86400, max(86400, now - first))
        out.perDay = recent * 1000 / (span / 86400)
        out.span = min(A.PER_DAY_WINDOW, math.ceil(span / 86400))
    end
    return out
end

---------------------------------------------------------------------------
-- B6 solo / group / instance and B7 mount
---------------------------------------------------------------------------
function A.Contexts(tot)
    local all = 0
    for _, c in ipairs(U.CONTEXTS) do all = all + (tot.cx[c] or 0) end
    if all <= 0 then return nil end
    local out = {}
    for _, c in ipairs(U.CONTEXTS) do
        local t, xp = tot.cx[c] or 0, tot.cxp[c] or 0
        out[#out + 1] = {
            key = c, t = t, share = t / all,
            xph = (t >= A.MIN_RATE_MS and xp > 0) and xp / (t / HOUR) or nil,
        }
    end
    return out
end

function A.Mount(ctx, levels)
    local mlv = ctx.db.mountLv
    if not mlv then return nil end
    local before, after = {}, {}
    for _, e in ipairs(levels) do
        local r = e.rec
        if r.t >= A.MIN_RATE_MS then
            local share = (r.s.travel or 0) / r.t
            if e.lv < mlv then before[#before + 1] = share elseif e.lv > mlv then after[#after + 1] = share end
        end
    end
    local out = { lv = mlv }
    if #before >= 3 and #after >= 3 then
        out.before, out.after = U.Median(before), U.Median(after)
    end
    local travel, mounted = 0, 0
    for lv, r in pairs(ctx.db.lv) do
        if lv >= mlv and r.tm then
            travel = travel + (r.s.travel or 0)
            mounted = mounted + r.tm
        end
    end
    if travel > 0 then out.mountedShare = mounted / travel end
    return out
end

---------------------------------------------------------------------------
-- C alts: average time per completed level in 10-level bands for every
-- character, and a head-to-head on the levels both characters completed
---------------------------------------------------------------------------
function A.Alts(ctx)
    local chars = {}
    for key, c in pairs((ctx.adb and ctx.adb.chars) or {}) do
        if type(c) == "table" and c.lv then chars[#chars + 1] = { key = key, c = c } end
    end
    sort(chars, function(a, b)
        if a.key == ctx.key then return true elseif b.key == ctx.key then return false end
        return (a.c.level or 0) > (b.c.level or 0)
    end)
    local top = 0
    for _, e in ipairs(chars) do top = max(top, e.c.level or 0) end
    local bands = max(1, floor((max(top, ctx.maxLevel) - 1) / 10) + 1)
    local rows = {}
    for _, e in ipairs(chars) do
        local c = e.c
        local row = { key = e.key, name = c.name or e.key, class = c.class, classFile = c.classFile, level = c.level or 0,
            hc = c.hc, played = 0, band = {}, me = e.key == ctx.key }
        local acc = {}
        for lv, v in pairs(c.lv) do
            row.played = row.played + (v.t or 0)
            if lv < (c.level or 0) and (v.t or 0) >= A.MIN_LEVEL_MS then
                local b = floor(lv / 10)   -- band 0 = 1-9, 1 = 10-19, ...
                local a = U.Sub(acc, b)
                a.sum, a.n = (a.sum or 0) + v.t, (a.n or 0) + 1
            end
        end
        for b = 0, bands - 1 do
            local a = acc[b]
            if a and a.n >= 2 then row.band[b] = a.sum / a.n end
        end
        rows[#rows + 1] = row
    end
    -- head-to-head: this character vs the other one with the most shared completed levels
    local me = ctx.adb and ctx.adb.chars and ctx.adb.chars[ctx.key]
    local h2h
    if me and me.lv then
        for _, e in ipairs(chars) do
            if e.key ~= ctx.key then
                local n, a, b = 0, 0, 0
                for lv, v in pairs(me.lv) do
                    local o = e.c.lv[lv]
                    if o and lv < (me.level or 0) and lv < (e.c.level or 0)
                        and (v.t or 0) >= A.MIN_LEVEL_MS and (o.t or 0) >= A.MIN_LEVEL_MS then
                        n, a, b = n + 1, a + v.t, b + o.t
                    end
                end
                if n >= 3 and (not h2h or n > h2h.n) then
                    h2h = { other = e.c.name or e.key, n = n, mine = a, theirs = b, ratio = a / b - 1 }
                end
            end
        end
    end
    return { rows = rows, bands = bands, h2h = h2h }
end

-- Characters for the level-by-level comparison, in the Alts order: this character first,
-- then by level (highest first)
function A.AltList(ctx)
    local out = {}
    for key, c in pairs((ctx.adb and ctx.adb.chars) or {}) do
        if type(c) == "table" and type(c.lv) == "table" then
            out[#out + 1] = { key = key, c = c, name = c.name or key, classFile = c.classFile,
                level = c.level or 0, hc = c.hc, me = key == ctx.key }
        end
    end
    sort(out, function(a, b)
        if a.me ~= b.me then return a.me end
        if a.level ~= b.level then return a.level > b.level end
        return a.key < b.key
    end)
    return out
end

-- One character's value at one level (account summary c), or nil when there is none:
--   total  time spent on the level, time before install included
--   eff    effective time on the level, only what TimeLedger recorded itself
--   cum    time it took to reach the level, i.e. all earlier levels together. Known from the
--          first recorded level when the history starts at level 1, or from preLv on when the
--          earlier levels are one merged pre-install amount; nil for a level not reached yet.
function A.AltValue(c, lv, mode)
    local lvs = c.lv or {}
    if mode == "cum" then
        if lv <= 1 or lv > (c.level or 0) then return nil end
        local sum = 0
        if (c.pre or 0) > 0 then
            if lv < (c.preLv or lv + 1) then return nil end
            sum = c.pre
        elseif not lvs[1] then
            return nil              -- started later and the earlier levels are unknown
        end
        for l = 1, lv - 1 do
            local r = lvs[l]
            if r then sum = sum + (r.t or 0) end
        end
        return sum
    end
    local r = lvs[lv]
    if not r then return nil end
    if mode == "eff" then
        if (r.r or 0) <= 0 then return nil end
        return r.e or 0
    end
    if (r.t or 0) <= 0 then return nil end
    return r.t
end

---------------------------------------------------------------------------
-- A7 findings in plain words, most useful first
---------------------------------------------------------------------------
function A.Findings(ctx, L, maps)
    local out = {}
    local function add(s) if s then out[#out + 1] = s end end
    local function zoneName(id) return (maps and maps[id]) or L.unknown end
    local levels = A.Levels(ctx)
    local trend = A.Trend(levels)
    local tot = A.Totals(ctx)

    if trend then
        add(string.format(trend.growth >= 0 and L.fGrowthUp or L.fGrowthDown, U.Pct(abs(trend.growth), 1)))
        local outl = A.Outliers(levels, trend)
        local slow, fast
        for _, o in ipairs(outl) do
            if o.ratio > 0 and not slow then slow = o elseif o.ratio < 0 and not fast then fast = o end
        end
        if slow then
            local dec = A.Decompose(ctx, levels, trend, slow.lv)
            local why = ""
            if dec and dec.parts[1].excess > 60000 then
                why = string.format(L.fSlowWhy, L[dec.parts[1].state], U.Fmt(dec.parts[1].excess))
            end
            add(string.format(L.fSlow, slow.lv, U.Pct(slow.ratio, 1)) .. why)
        end
        if fast then add(string.format(L.fFast, fast.lv, U.Pct(-fast.ratio, 1))) end
    end

    local rates = A.XPRates(ctx)
    local full = {}
    for _, r in ipairs(rates) do if not r.partial then full[#full + 1] = r end end
    if #full >= 6 then
        local a, b = {}, {}
        for i = 1, 3 do a[i] = full[i].rate; b[i] = full[#full - 3 + i].rate end
        local ma, mb = U.Median(a), U.Median(b)
        add(string.format(L.fXPRate, U.FmtNum(ma), U.FmtNum(mb), full[#full].lv))
    end
    local src = A.XPSources(tot)
    if src then add(string.format(L.fSources, U.Pct(src.quest, 1), U.Pct(src.other, 1), U.Pct(src.rested, 1))) end

    local zones = A.Zones(ctx)
    local bestZone
    for _, e in ipairs(zones) do
        if e.xph and e.detail >= A.BEST_ZONE_MS
            and ((e.s.combat or 0) + (e.s.dungeon or 0)) / e.detail >= A.BEST_ZONE_COMBAT
            and (not bestZone or e.xph > bestZone.xph) then bestZone = e end
    end
    if bestZone then add(string.format(L.fBestZone, zoneName(bestZone.id), U.FmtNum(bestZone.xph))) end
    local share, nz = A.Concentration(tot, 3)
    if nz > 3 then add(string.format(L.fConcentration, U.Pct(share, 1))) end

    local deaths = A.Deaths(ctx, zones)
    if deaths and deaths.n > 0 and deaths.avgDead then
        local w = deaths.worst and string.format(L.fDeathsWorst, zoneName(deaths.worst.id), deaths.worst.d) or ""
        add(string.format(L.fDeaths, deaths.n, U.FmtShort(deaths.avgDead)) .. w)
    end

    local ctxs = A.Contexts(tot)
    if ctxs then
        local solo, grp
        for _, c in ipairs(ctxs) do
            if c.key == "solo" then solo = c elseif c.key == "group" then grp = c end
        end
        if solo and grp and solo.xph and grp.xph and abs(grp.xph / solo.xph - 1) >= A.MIN_EFFECT then
            local d = grp.xph / solo.xph - 1
            add(string.format(d > 0 and L.fGroupMore or L.fGroupLess, U.Pct(abs(d), 1)))
        end
    end

    local m = A.Mount(ctx, levels)
    if m and m.before and abs(m.before - m.after) >= 0.05 then
        add(string.format(L.fMount, m.lv, U.Pct(m.before, 1), U.Pct(m.after, 1)))
    end

    local heat = A.Heat(ctx)
    local peakRate = heat.peakBlock and heat.blocks[heat.peakBlock].rate
    if heat.bestBlock and heat.peakBlock and heat.bestBlock.block ~= heat.peakBlock
        and peakRate and heat.bestBlock.rate >= peakRate * (1 + A.MIN_EFFECT) then
        add(string.format(L.fBestTime, heat.bestBlock.block * 3, heat.bestBlock.block * 3 + 3, heat.peakBlock * 3, heat.peakBlock * 3 + 3))
    end

    local alts = A.Alts(ctx)
    if alts.h2h then
        local key = alts.h2h.ratio <= 0 and L.fAltFaster or L.fAltSlower
        add(string.format(key, alts.h2h.other, alts.h2h.n, U.Pct(abs(alts.h2h.ratio), 1)))
    end
    return out
end
