-- Unit tests for Util.lua, Analysis.lua and Locale.lua (no game API needed).
-- Run from the repository root: lua5.1 tests/test_analysis.lua
local ROOT = arg and arg[1] or "."
package.path = ROOT .. "/tests/?.lua;" .. package.path
local T = require("testlib")

GetLocale = function() return "enUS" end
local ns = T.loadModules(ROOT, { "Locale.lua", "Util.lua", "Analysis.lua", "Analysis_Domains.lua" })
local U, A, AD = ns.U, ns.A, ns.AD
local EN, ZH = ns.LOCALES.enUS, ns.LOCALES.zhCN
local MIN = 60000
local HOUR = 3600000

---------------------------------------------------------------------------
-- builders
---------------------------------------------------------------------------
local SHARES = { combat = 0.36, dungeon = 0.06, travel = 0.30, taxi = 0.05, idle = 0.13, afk = 0.07, dead = 0.03 }

-- a level record whose states sum exactly to t
local function Level(t, shares, extra)
    shares = shares or SHARES
    local s, acc = {}, 0
    for _, st in ipairs(U.STATES) do
        local v = math.floor(t * (shares[st] or 0))
        s[st] = v
        acc = acc + v
    end
    s.idle = s.idle + (t - acc)
    local rec = { t = t, p = 0, s = s, m = { [100] = t } }
    for k, v in pairs(extra or {}) do rec[k] = v end
    return rec
end

-- levels from..to with time = base * growth^(lv - from)
local function Ctx(from, to, base, growth, cur, opts)
    opts = opts or {}
    local db = { lv = {}, maps = { [100] = "Westfall", [101] = "Duskwood", [102] = "Wetlands" }, heat = {}, sess = {} }
    for lv = from, to do
        local t = math.floor(base * growth ^ (lv - from))
        db.lv[lv] = Level(t)
    end
    return { db = db, adb = opts.adb, cur = cur or (to + 1), maxLevel = opts.maxLevel or 60, now = opts.now or 2000000000, key = opts.key }
end

---------------------------------------------------------------------------
-- Util
---------------------------------------------------------------------------
T.test("Fmt formats minutes, hours, tiny and negative values", function()
    T.eq(U.Fmt(0), "0m")
    T.eq(U.Fmt(20000), "<1m")
    T.eq(U.Fmt(5 * MIN), "5m")
    T.eq(U.Fmt(83 * MIN), "1h23m")
    T.eq(U.Fmt(-3 * MIN), "-3m")
    T.eq(U.FmtLong(37.5 * HOUR), "37.5h")
    T.eq(U.FmtShort(100000), "1m40s")
    T.eq(U.FmtAxis(2 * HOUR), "2h")
    T.eq(U.FmtNum(12345), "12.3k")
    T.eq(U.FmtNum(950), "950")
    T.eq(U.FmtChange(0.48), "+48%")
    T.eq(U.FmtChange(-0.3), "-30%")
end)

T.test("NiceStep picks round steps", function()
    T.eq(U.NiceStep(3.2 * HOUR, 4), HOUR)
    T.eq(U.NiceStep(50 * MIN, 4), 15 * MIN)
    T.eq(U.NiceNumStep(14000, 4), 5000)
end)

T.test("Quantile and median interpolate", function()
    T.eq(U.Median({ 3, 1, 2 }), 2)
    T.eq(U.Median({ 1, 2, 3, 4 }), 2.5)
    T.eq(U.Quantile({ 0, 10 }, 0.25), 2.5)
    T.eq(U.Quantile({}, 0.5), nil)
end)

T.test("Theil-Sen recovers a line and ignores one outlier", function()
    local xs, ys = {}, {}
    for i = 1, 10 do xs[i] = i; ys[i] = 2 * i + 1 end
    ys[5] = 100
    local a, b = U.TheilSen(xs, ys)
    T.near(b, 2, 1e-9, "slope")
    T.near(a, 1, 1e-9, "intercept")
end)

T.test("Safe returns nil for secret values, errors and missing functions", function()
    local SECRET = setmetatable({}, {})
    issecretvalue = function(v) return v == SECRET end
    T.eq(U.Safe(function() return SECRET end), nil)
    T.eq(U.Safe(function() error("x") end), nil)
    T.eq(U.Safe(nil), nil)
    T.eq(U.SafeBool(function() return SECRET end), false)
    T.eq(U.SafeNum(function() return 5 end), 5)
    issecretvalue = nil
end)

---------------------------------------------------------------------------
-- A1 pace, outliers, A2 decomposition
---------------------------------------------------------------------------
T.test("Trend recovers the per-level growth", function()
    local ctx = Ctx(10, 30, 30 * MIN, 1.07)
    local trend = A.Trend(A.Levels(ctx))
    T.near(trend.growth, 0.07, 0.002)
    T.eq(#A.Outliers(A.Levels(ctx), trend), 0, "clean data has no outliers")
end)

T.test("Trend needs enough completed levels; the current level is excluded", function()
    local ctx = Ctx(10, 13, 30 * MIN, 1.07, 13)
    T.eq(#A.Levels(ctx), 3)
    T.eq(A.Trend(A.Levels(ctx)), nil)
end)

T.test("Outliers flag a slow and a fast level with the right size", function()
    local ctx = Ctx(10, 30, 30 * MIN, 1.07)
    local slowT = ctx.db.lv[20].t * 2
    ctx.db.lv[20] = Level(slowT)
    ctx.db.lv[25] = Level(math.floor(ctx.db.lv[25].t * 0.5))
    local levels = A.Levels(ctx)
    local trend = A.Trend(levels)
    local out = A.Outliers(levels, trend)
    local byLv = {}
    for _, o in ipairs(out) do byLv[o.lv] = o end
    T.ok(byLv[20], "slow level flagged")
    T.near(byLv[20].ratio, 1.0, 0.05)
    T.ok(byLv[25], "fast level flagged")
    T.near(byLv[25].ratio, -0.5, 0.05)
    T.eq(#out, 2)
end)

T.test("Decompose attributes extra time to the category that grew", function()
    local ctx = Ctx(10, 30, 30 * MIN, 1.07)
    local base = ctx.db.lv[20]
    local extra = 40 * MIN
    base.s.idle = base.s.idle + extra
    base.t = base.t + extra
    local levels = A.Levels(ctx)
    local dec = A.Decompose(ctx, levels, A.Trend(levels), 20)
    T.eq(dec.parts[1].state, "idle")
    T.near(dec.parts[1].excess, extra, 3 * MIN)
end)

T.test("Decompose refuses levels with pre-install time", function()
    local ctx = Ctx(10, 30, 30 * MIN, 1.07)
    ctx.db.lv[20].p = 5 * MIN
    local levels = A.Levels(ctx)
    T.eq(A.Decompose(ctx, levels, A.Trend(levels), 20), nil)
end)

---------------------------------------------------------------------------
-- A3 ETA
---------------------------------------------------------------------------
T.test("ETA sums the extrapolated levels and brackets the estimate", function()
    local ctx = Ctx(10, 29, 30 * MIN, 1.05, 30, { maxLevel = 35 })
    -- make the last 10 levels scatter a little
    for i, lv in ipairs({ 20, 22, 24, 26, 28 }) do
        ctx.db.lv[lv] = Level(math.floor(ctx.db.lv[lv].t * (i % 2 == 0 and 1.1 or 0.9)))
    end
    local eta = A.ETA(ctx, A.Levels(ctx))
    T.ok(eta and not eta.reached)
    local want = 0
    for lv = 30, 34 do want = want + 30 * MIN * 1.05 ^ (lv - 10) end
    T.near(eta.point / want, 1, 0.08, "point estimate")
    T.ok(eta.low <= eta.point and eta.point <= eta.high, "range brackets point")
    T.eq(eta.levelsLeft, 5)
end)

T.test("ETA subtracts progress on the current level from XP", function()
    local ctx = Ctx(10, 29, 30 * MIN, 1.0, 30, { maxLevel = 31 })
    ctx.db.lv[30] = Level(10 * MIN, nil, { xmax = 1000 })
    ctx.xp = 750
    local eta = A.ETA(ctx, A.Levels(ctx))
    T.near(eta.point, 7.5 * MIN, 1, "a quarter of a 30 minute level left")
end)

T.test("ETA at max level reports reached; too little data gives nil", function()
    local ctx = Ctx(10, 59, 30 * MIN, 1.02, 60, { maxLevel = 60 })
    T.ok(A.ETA(ctx, A.Levels(ctx)).reached)
    local small = Ctx(10, 12, 30 * MIN, 1.02, 13)
    T.eq(A.ETA(small, A.Levels(small)), nil)
end)

T.test("ETA with a falling pace uses the recent median instead of extrapolating to zero", function()
    local ctx = Ctx(10, 29, 60 * MIN, 0.9, 30, { maxLevel = 40 })
    local eta = A.ETA(ctx, A.Levels(ctx))
    T.ok(eta.point > 0 and eta.point < 10 * 60 * MIN)
end)

T.test("ETA converts to days from the last 14 days of sessions", function()
    local now = 2000000000
    local ctx = Ctx(10, 29, 30 * MIN, 1.0, 30, { maxLevel = 40, now = now })
    -- 14 sessions of 2 hours in the last 14 days
    for d = 1, 14 do ctx.db.sess[d] = { s = now - d * 86400, e = now - d * 86400 + 7200, t = 7200000 } end
    local eta = A.ETA(ctx, A.Levels(ctx))
    T.near(eta.perDay, 2 * HOUR, 1)
    T.near(eta.days, eta.point / (2 * HOUR), 1e-6)
end)

T.test("Play time per day counts only the days since recording started", function()
    local now = 2000000000
    local ctx = Ctx(10, 29, 30 * MIN, 1.0, 30, { maxLevel = 40, now = now })
    -- recording started 5 days ago: 3 hours on each of those days
    for d = 1, 5 do ctx.db.sess[d] = { s = now - d * 86400 + 3600, e = now - d * 86400 + 3600 + 3 * 3600, t = 3 * HOUR } end
    local s = A.Sessions(ctx)
    T.near(s.perDay, 15 * HOUR / ((5 * 86400 - 3600) / 86400), 1, "15 h over the 4.96 days since the first session")
    T.eq(s.span, 5)
    -- a first evening counts as one day, not as a fraction of one
    ctx.db.sess = { { s = now - 2 * 3600, e = now, t = 2 * HOUR } }
    s = A.Sessions(ctx)
    T.near(s.perDay, 2 * HOUR, 1); T.eq(s.span, 1)
    -- longer history: the 14-day window
    ctx.db.sess = { { s = now - 40 * 86400, e = now - 40 * 86400 + 3600, t = HOUR } }
    for d = 1, 7 do ctx.db.sess[#ctx.db.sess + 1] = { s = now - d * 86400, e = now - d * 86400 + 4 * 3600, t = 4 * HOUR } end
    s = A.Sessions(ctx)
    T.near(s.perDay, 28 * HOUR / 14, 1); T.eq(s.span, 14)
end)

---------------------------------------------------------------------------
-- A4 records, milestones; A5 route; A6 composition
---------------------------------------------------------------------------
T.test("Records and milestones", function()
    local ctx = Ctx(10, 20, 30 * MIN, 1.05)
    ctx.db.lv[15].d = 4
    ctx.db.sess[1] = { s = 100, e = 100 + 1200, t = 0 }
    ctx.db.sess[2] = { s = 9000, e = 9000 + 5400, t = 0 }
    ctx.db.sess[3] = { s = 20000, e = 20000 + 600, t = 0 }
    local r = A.Records(ctx, A.Levels(ctx))
    T.eq(r.fastest.lv, 10)
    T.eq(r.slowest.lv, 20)
    T.eq(r.deaths.lv, 15)
    T.eq(r.session.v, 5400000)
    local ms = A.Milestones(ctx)
    T.eq(ms[1].key, "played")
    T.ok(ms[1].done == 5 and ms[1].next == 10, "played between 5 and 10 hours")
end)

T.test("Route merges consecutive levels in the same zone", function()
    local ctx = Ctx(10, 15, 30 * MIN, 1.0)
    for lv = 13, 15 do ctx.db.lv[lv].m = { [101] = 10 * MIN, [100] = 1 * MIN } end
    local segs = A.Route(ctx)
    T.eq(#segs, 2)
    T.eq(segs[1].from, 10); T.eq(segs[1].to, 12); T.eq(segs[1].map, 100)
    T.eq(segs[2].from, 13); T.eq(segs[2].to, 15); T.eq(segs[2].map, 101)
end)

T.test("Composition shares sum to 1 and smooth over neighbours", function()
    local ctx = Ctx(10, 20, 30 * MIN, 1.0)
    for _, e in ipairs(A.Composition(ctx, 1)) do
        local sum = 0
        for _, st in ipairs(U.STATES) do sum = sum + e.shares[st] end
        T.near(sum, 1, 1e-9)
    end
end)

---------------------------------------------------------------------------
-- B: XP, zones, deaths, habits, contexts, mount
---------------------------------------------------------------------------
local function RichCtx()
    local ctx = Ctx(20, 39, 60 * MIN, 1.04, 40, { maxLevel = 60 })
    for lv = 20, 39 do
        local rec = ctx.db.lv[lv]
        rec.xp = 10000 + lv * 500
        rec.xq = math.floor(rec.xp * 0.5)
        rec.xr = math.floor(rec.xp * 0.1)
        rec.mx = { [100] = { combat = rec.s.combat, travel = rec.s.travel, idle = rec.t - rec.s.combat - rec.s.travel } }
        rec.mxp = { [100] = rec.xp }
        rec.d = lv % 3 == 0 and 1 or 0
        rec.dm = { [100] = rec.d }
        rec.cx = { solo = math.floor(rec.t * 0.8), group = rec.t - math.floor(rec.t * 0.8) }
        rec.cxp = { solo = math.floor(rec.xp * 0.7), group = rec.xp - math.floor(rec.xp * 0.7) }
        if lv >= 30 then rec.tm = math.floor(rec.s.travel * 0.6) end
    end
    ctx.db.mountLv = 30
    for lv = 30, 39 do   -- less travel after the mount
        local rec = ctx.db.lv[lv]
        local cut = math.floor(rec.s.travel / 2)
        rec.s.travel = rec.s.travel - cut
        rec.s.combat = rec.s.combat + cut
    end
    return ctx
end

T.test("XP rates and sources", function()
    local ctx = RichCtx()
    local rates = A.XPRates(ctx)
    T.eq(#rates, 20)
    T.near(rates[1].rate, ctx.db.lv[20].xp / (ctx.db.lv[20].t / HOUR), 1e-6)
    local src = A.XPSources(A.Totals(ctx))
    T.near(src.quest, 0.5, 0.01)
    T.near(src.rested, 0.1, 0.01)
    T.near(src.quest + src.other, 1, 1e-9)
end)

T.test("Quest and rested XP are clamped to the XP actually recorded", function()
    local ctx = Ctx(10, 12, 30 * MIN, 1.0)
    ctx.db.lv[11].xp, ctx.db.lv[11].xq, ctx.db.lv[11].xr = 100, 500, 900
    local tot = A.Totals(ctx)
    T.eq(tot.xq, 100); T.eq(tot.xr, 100)
end)

T.test("Zones combine time, effective share, XP rate and deaths", function()
    local ctx = RichCtx()
    local z = A.Zones(ctx)
    T.eq(z[1].id, 100)
    T.ok(z[1].effShare > 0 and z[1].effShare < 1)
    T.ok(z[1].xph > 0)
    T.eq(z[1].from, 20); T.eq(z[1].to, 39)
    local deaths = A.Deaths(ctx, z)
    T.eq(deaths.n, 7)   -- one death at each of levels 21, 24, 27, 30, 33, 36, 39
end)

T.test("Deaths are unknown for data recorded before 1.0", function()
    local ctx = Ctx(10, 20, 30 * MIN, 1.0)
    T.eq(A.Deaths(ctx), nil)
end)

T.test("Heatmap finds the busiest and the most efficient 3-hour block", function()
    local ctx = Ctx(10, 12, 30 * MIN, 1.0)
    ctx.db.heat[1 * 24 + 20] = { t = 3 * HOUR, xp = 3000 }   -- Monday 20:00, slow
    ctx.db.heat[2 * 24 + 9] = { t = 1.5 * HOUR, xp = 6000 }  -- Tuesday 09:00, fast
    local h = A.Heat(ctx)
    T.eq(h.peakBlock, 6)       -- 18-21
    T.eq(h.bestBlock.block, 3) -- 09-12
    T.eq(h.topDay, 1)
    T.eq(h.total, 4.5 * HOUR)
end)

T.test("Contexts and mount effect", function()
    local ctx = RichCtx()
    local c = A.Contexts(A.Totals(ctx))
    T.near(c[1].share, 0.8, 0.01)
    T.ok(c[2].xph > c[1].xph, "group earns more per hour in this data")
    T.eq(c[3].xph, nil)
    local m = A.Mount(ctx, A.Levels(ctx))
    T.eq(m.lv, 30)
    T.ok(m.after < m.before, "less travel after the mount")
    T.near(m.mountedShare, 1.2, 0.05)   -- tm was set before travel was halved in the builder
end)

---------------------------------------------------------------------------
-- C alts
---------------------------------------------------------------------------
T.test("Alts: bands and head-to-head on shared completed levels", function()
    local function Char(level, perLevel)
        local lv = {}
        for l = 1, level do lv[l] = { t = perLevel * l, r = perLevel * l, e = 0 } end
        return { name = "C" .. level, level = level, lv = lv }
    end
    local adb = { chars = { ["Me-R"] = Char(30, MIN), ["Alt-R"] = Char(50, 1.25 * MIN) } }
    adb.chars["Me-R"].name = "Me"
    local ctx = Ctx(10, 12, 30 * MIN, 1.0, 30, { adb = adb, key = "Me-R" })
    local res = A.Alts(ctx)
    T.eq(res.rows[1].key, "Me-R", "own character first")
    T.eq(res.bands, 6)
    T.ok(res.rows[1].band[1] < res.rows[2].band[1])
    T.near(res.h2h.ratio, -0.2, 1e-9)
    T.eq(res.h2h.n, 29)   -- levels 1..29 (level 1 is exactly the one-minute minimum)
end)

T.test("AltValue: time per level, effective time, time to reach a level", function()
    -- history from level 1: levels 1..5 of 10 minutes (level 3 partly before install), now level 6
    local full = { level = 6, v = 2, lv = {} }
    for l = 1, 6 do full.lv[l] = { t = 10 * MIN, r = 10 * MIN, e = 7 * MIN } end
    full.lv[3] = { t = 10 * MIN, r = 4 * MIN, e = 3 * MIN }   -- 6 of its 10 minutes before install
    T.eq(A.AltValue(full, 3, "total"), 10 * MIN, "total includes time before install")
    T.eq(A.AltValue(full, 3, "eff"), 3 * MIN, "effective is the recorded part only")
    T.eq(A.AltValue(full, 1, "cum"), nil, "nothing to reach level 1")
    T.eq(A.AltValue(full, 2, "cum"), 10 * MIN)
    T.eq(A.AltValue(full, 6, "cum"), 50 * MIN, "levels 1-5")
    T.eq(A.AltValue(full, 7, "cum"), nil, "not reached yet")
    T.eq(A.AltValue(full, 9, "total"), nil, "no record")
    full.lv[4] = nil                                          -- a level without time (two levels at once)
    T.eq(A.AltValue(full, 6, "cum"), 40 * MIN, "a level without a record took no time")
    full.lv[5] = { t = 2 * MIN, r = 2 * MIN, e = 0 }
    T.eq(A.AltValue(full, 5, "eff"), 0, "recorded but no effective time is 0, not blank")
    full.lv[5] = { t = 2 * MIN, r = 0, e = 0 }
    T.eq(A.AltValue(full, 5, "eff"), nil, "nothing recorded: blank")

    -- installed at level 20: levels 1-19 are one merged amount
    local late = { level = 22, v = 2, pre = 600 * MIN, preLv = 20,
        lv = { [20] = { t = 30 * MIN, r = 10 * MIN, e = 8 * MIN }, [21] = { t = 25 * MIN, r = 25 * MIN, e = 20 * MIN },
               [22] = { t = 5 * MIN, r = 5 * MIN, e = 4 * MIN } } }
    T.eq(A.AltValue(late, 19, "cum"), nil, "inside the merged levels")
    T.eq(A.AltValue(late, 20, "cum"), 600 * MIN, "reaching the install level = the merged amount")
    T.eq(A.AltValue(late, 22, "cum"), (600 + 30 + 25) * MIN)
    T.eq(A.AltValue(late, 23, "cum"), nil)

    -- a summary without the merged amount (older version) and no level 1: unknown history
    local old = { level = 30, lv = { [25] = { t = 9 * MIN, r = 9 * MIN, e = 9 * MIN }, [26] = { t = 9 * MIN, r = 9 * MIN, e = 9 * MIN } } }
    T.eq(A.AltValue(old, 27, "cum"), nil)
    T.eq(A.AltValue(old, 26, "total"), 9 * MIN)
end)

T.test("AltList: own character first, then by level", function()
    local adb = { chars = {
        ["B-R"] = { name = "B", level = 40, lv = {} }, ["Me-R"] = { name = "Me", level = 12, lv = {} },
        ["A-R"] = { name = "A", level = 40, lv = {} }, ["Bad-R"] = "corrupt", ["NoLv-R"] = { name = "X", level = 9 },
    } }
    local list = A.AltList({ adb = adb, key = "Me-R" })
    T.eq(#list, 3, "entries without level records are skipped")
    T.eq(list[1].key, "Me-R"); T.ok(list[1].me)
    T.eq(list[2].key, "A-R", "same level: by key"); T.eq(list[3].key, "B-R")
end)

---------------------------------------------------------------------------
-- A7 findings and locale
---------------------------------------------------------------------------
T.test("Findings render in both locales on rich data and return nothing odd on empty data", function()
    for _, L in ipairs({ EN, ZH }) do
        local ctx = RichCtx()
        ctx.db.lv[30] = Level(ctx.db.lv[30].t * 2, nil, ctx.db.lv[30])
        local list = A.Findings(ctx, L, ctx.db.maps)
        T.ok(#list >= 6, "expected several findings, got " .. #list)
        for _, s in ipairs(list) do T.ok(type(s) == "string" and #s > 10) end
        local empty = { db = { lv = {}, maps = {}, heat = {}, sess = {} }, cur = 1, maxLevel = 60, now = 0 }
        T.eq(#A.Findings(empty, L, {}), 0)
    end
end)

local function specs(s)
    local out = {}
    for spec in s:gmatch("%%[%-%d%.]*([%a%%])") do if spec ~= "%" then out[#out + 1] = spec end end
    return table.concat(out)
end

T.test("Locale: same keys and the same format placeholders in both languages", function()
    for k, v in pairs(EN) do
        local z = rawget(ZH, k)
        T.ok(z ~= nil, "missing in zhCN: " .. k)
        if type(v) == "string" then
            T.eq(specs(z), specs(v), "placeholders of " .. k)
            T.ok(not z:find("%%%d%$"), "positional placeholder in " .. k)
        elseif type(v) == "table" then
            T.eq(#z, #v, "list length of " .. k)
        end
    end
    for k in pairs(ZH) do T.ok(EN[k] ~= nil, "missing in enUS: " .. k) end
end)

T.test("Locale: every key the code uses exists", function()
    local files = { "UI.lua", "UI_Overview.lua", "UI_Charts.lua", "UI_Insights.lua", "UI_Zones.lua",
        "UI_Habits.lua", "UI_Alts.lua", "Main.lua", "Tracker.lua", "Analysis.lua",
        "UI_Table.lua", "UI_Rep.lua", "UI_Honor.lua", "UI_Prof.lua", "UI_Combat.lua", "UI_Gold.lua", "UI_Sync.lua", "Sync.lua" }
    for _, f in ipairs(files) do
        local src = T.read(ROOT .. "/" .. f)
        for key in src:gmatch("[^%w_]L%.([%a_][%w_]*)") do
            T.ok(EN[key] ~= nil, f .. " uses missing key L." .. key)
        end
    end
    -- keys built at runtime
    local dynamic = {}
    for _, st in ipairs(U.STATES) do dynamic[#dynamic + 1] = st end
    for _, k in ipairs({ "fastest", "slowest", "bestEff", "xph", "deaths", "session" }) do dynamic[#dynamic + 1] = "rec_" .. k end
    for _, k in ipairs({ "played", "combat", "taxi", "deaths" }) do dynamic[#dynamic + 1] = "ms_" .. k end
    for _, k in ipairs({ "name", "lv", "t", "eff", "xph", "d" }) do dynamic[#dynamic + 1] = "zCol_" .. k end
    for _, k in ipairs({ "n", "avg", "perDay", "levelsPer" }) do dynamic[#dynamic + 1] = "hS_" .. k end
    for _, k in ipairs(U.CONTEXTS) do dynamic[#dynamic + 1] = "ctx_" .. k end
    for _, k in ipairs({ "sources", "rested", "mount", "deaths" }) do dynamic[#dynamic + 1] = "hO_" .. k end
    for _, k in ipairs({ "world", "city", "party", "raid", "pvp" }) do dynamic[#dynamic + 1] = "act_" .. k end
    for _, k in ipairs({ "loot", "quest", "vendor", "ah", "mail", "trade", "trainer", "taxi", "other" }) do dynamic[#dynamic + 1] = "src_" .. k end
    for _, k in ipairs({ "party", "raid", "pvp" }) do dynamic[#dynamic + 1] = "kind_" .. k end
    for _, k in ipairs({ "notours", "broken", "newer", "char", "self" }) do dynamic[#dynamic + 1] = "syncErr_" .. k end
    for _, k in ipairs(dynamic) do T.ok(EN[k] ~= nil, "missing dynamic key " .. k) end
    T.eq(#EN.reactions, 8); T.eq(#ZH.reactions, 8)
end)

T.test("Route folds there-and-back detours but keeps real moves", function()
    local ctx = Ctx(10, 17, 30 * MIN, 1.0)
    local zone = { [10] = 100, [11] = 100, [12] = 101, [13] = 100, [14] = 102, [15] = 101, [16] = 101, [17] = 102 }
    for lv, id in pairs(zone) do ctx.db.lv[lv].m = { [id] = 10 * MIN } end
    local segs = A.Route(ctx)
    T.eq(#segs, 4)
    T.eq(segs[1].map, 100); T.eq(segs[1].from, 10); T.eq(segs[1].to, 13)
    T.eq(segs[2].map, 102); T.eq(segs[2].from, 14); T.eq(segs[2].to, 14)
    T.eq(segs[3].map, 101); T.eq(segs[3].from, 15); T.eq(segs[3].to, 16)
    T.eq(segs[4].map, 102)
end)

T.test("Route follows where you fought, not where you stood (cities, AFK)", function()
    local ctx = Ctx(52, 54, 60 * MIN, 1.0)
    local city, swamp, azshara, temple = 1657, 51, 16, -109
    -- Lv 53: hours idle in a city, the fighting in Azshara, the swamp and a dungeon
    ctx.db.lv[53].m = { [city] = 134 * MIN, [swamp] = 15 * MIN, [azshara] = 86 * MIN, [temple] = 94 * MIN }
    ctx.db.lv[53].mx = {
        [city] = { idle = 80 * MIN, afk = 50 * MIN, travel = 4 * MIN },
        [swamp] = { combat = 5 * MIN, travel = 10 * MIN },
        [azshara] = { combat = 30 * MIN, travel = 40 * MIN, idle = 16 * MIN },
        [temple] = { dungeon = 86 * MIN, afk = 7 * MIN, dead = 1 * MIN },
    }
    ctx.db.lv[52].m = { [azshara] = 60 * MIN }
    ctx.db.lv[52].mx = { [azshara] = { combat = 30 * MIN, travel = 30 * MIN } }
    ctx.db.lv[54].m = { [city] = 50 * MIN, [azshara] = 10 * MIN }   -- recorded before 1.61.0: time per zone only
    local segs = A.Route(ctx)
    T.eq(segs[1].map, azshara); T.eq(segs[1].from, 52); T.eq(segs[1].to, 52)
    T.eq(segs[2].map, temple, "the dungeon run had the most fighting at 53")
    T.eq(segs[3].map, city, "without a breakdown the time per zone decides")
end)

T.test("Small effects do not become findings", function()
    local ctx = RichCtx()
    for lv = 20, 39 do   -- group and solo earn the same per hour
        local r = ctx.db.lv[lv]
        r.cxp = { solo = math.floor(r.xp * 0.8), group = r.xp - math.floor(r.xp * 0.8) }
    end
    for _, s in ipairs(A.Findings(ctx, EN, ctx.db.maps)) do
        T.ok(not s:find("In a group"), "unexpected group finding: " .. s)
    end
end)

---------------------------------------------------------------------------
-- domain analysis (Analysis_Domains.lua) and the helpers it uses
---------------------------------------------------------------------------
T.test("FmtMoney and DayNum", function()
    T.eq(U.FmtMoney(0), "0c"); T.eq(U.FmtMoney(507), "5s 7c"); T.eq(U.FmtMoney(123456), "12g 34s")
    T.eq(U.FmtMoney(1234567), "123g"); T.eq(U.FmtMoney(-250), "-2s 50c")
    T.eq(U.FmtMoney(123456, ZH), "12金 34银")
    T.eq(U.DayNum(19700101), 0); T.eq(U.DayNum(20240301) - U.DayNum(20240228), 2, "leap year")
    T.eq(U.DayNum(20260101) - U.DayNum(20251231), 1)
end)

T.test("rates and estimates use the time played in the window", function()
    local db = { day = { [20251130] = { t = 2 * HOUR }, [20251129] = { t = HOUR }, [20251101] = { t = 9 * HOUR } } }
    local w = AD.Window({ db = db, today = 20251130 }, 14)
    T.eq(w.t, 3 * HOUR, "days outside the window are left out")
    T.eq(w.span, 14, "tracking started before the window")
    local r = AD.Rate(600, w)
    T.near(r.perHour, 200, 1e-9); T.near(r.perDay, 600 / 14, 1e-9)
    local eta = AD.ETA(1000, r)
    T.near(eta.ms, 5 * HOUR, 1); T.near(eta.days, 1000 / (600 / 14), 1e-9)
    T.ok(AD.ETA(0, r).done); T.eq(AD.ETA(10, AD.Rate(0, w)), nil, "no estimate without gains")
    T.eq(AD.Rate(5, { t = 10 * MIN, span = 1 }).perHour, nil, "too little play for a rate")
end)

T.test("PvP rank from cumulative rank points", function()
    T.eq(AD.RankOf(0), 0); T.eq(AD.RankOf(749), 0); T.eq(AD.RankOf(750), 1)
    T.eq(AD.RankOf(24750), 14); T.eq(AD.RankOf(99999), 14)
    local h = AD.Honor({ db = { pvp = { rp = 2000 }, runs = {}, day = {} }, today = 20251130 })
    T.eq(h.rank.n, 2); T.eq(h.rank.hi, 2700); T.near(h.rank.prog, (2000 - 1650) / (2700 - 1650), 1e-9)
    T.eq(h.rank.legacy.n, 3); T.eq(h.rank.legacy.need, 700)
    local top = AD.Honor({ db = { pvp = { rank = { v = 30000 } }, runs = {}, day = {} }, today = 20251130 })
    T.eq(top.rank.n, 14); T.eq(top.rank.hi, nil); T.eq(top.rank.legacy, nil)
end)

T.test("profession step costs come from the played-time history", function()
    local db = { day = {}, prof = { [164] = { n = "Blacksmithing", r = 160, mx = 225,
        h = { { 1, 0 }, { 40, 2 * HOUR }, { 75, 5 * HOUR }, { 120, 9 * HOUR }, { 151, 15 * HOUR }, { 160, 16 * HOUR } } } } }
    local res = AD.Professions({ db = db, today = 20251130 })
    local e = res.list[1]
    T.eq(e.step, 225); T.ok(e.legacy, "legacy profession")
    T.eq(#e.costs, 2)
    T.eq(e.costs[1].from, 1); T.eq(e.costs[1].to, 75); T.eq(e.costs[1].ms, 5 * HOUR)
    T.eq(e.costs[2].from, 75); T.eq(e.costs[2].to, 150); T.eq(e.costs[2].ms, 10 * HOUR)
end)

T.test("instance split: boss fights out of combat time, the rest by state", function()
    local runs = {
        { i = 1, k = "party", lv = 60, s = 100, t = 40 * MIN, st = { dungeon = 20 * MIN, travel = 10 * MIN, idle = 6 * MIN, dead = 4 * MIN },
          b = { { 7, 1, 3 * MIN }, { 8, 0, 2 * MIN } }, d = 2 },
        { i = 1, k = "party", lv = 60, s = 200, t = MIN, st = { travel = MIN } },               -- too short
        { i = 2, k = "pvp", lv = 60, s = 300, t = 20 * MIN, st = { combat = 10 * MIN } },        -- not an instance
        { i = 3, k = "party", lv = 53, s = 400, t = 94 * MIN, st = { dungeon = 43 * MIN, idle = 51 * MIN } },  -- leveling
    }
    local ctx = { db = { runs = runs }, maxLevel = 60 }
    local s = AD.InstanceSplit(ctx, 0, 1000)
    T.eq(s.n, 1, "only runs at max level"); T.eq(s.boss, 5 * MIN); T.eq(s.trash, 15 * MIN); T.eq(s.dead, 4 * MIN)
    local inst = AD.Instances(ctx, "endgame")
    T.eq(inst.n, 1); T.eq(inst.list[1].kills, 1); T.eq(inst.list[1].wipes, 1); T.eq(inst.list[1].fastest, 40 * MIN)
    local lv = AD.Instances(ctx, "level")
    T.eq(lv.n, 1, "the leveling run"); T.eq(lv.list[1].id, 3); T.eq(lv.list[1].medT, 94 * MIN)
    T.eq(AD.Instances(ctx).n, 2, "no scope: all runs")
end)

T.test("packed records round-trip exactly", function()
    local function same(a, b)
        if type(a) ~= type(b) then return false end
        if type(a) ~= "table" then return a == b end
        for k, v in pairs(a) do if not same(v, b[k]) then return false end end
        for k in pairs(b) do if a[k] == nil then return false end end
        return true
    end
    local rec = { t = 7200000, a = { world = 5, party = 6 }, rep = { [72] = 250, [-3] = -1 }, n = 'Onyxia\'s "Lair"\\\n',
        b = { { 612, 1, 30000 }, { 7, 0 } }, f = 0.1 + 0.2, big = 1764500000123, yes = true, no = false, e = {},
        mixed = { 1, 2, k = 3 }, ["not an id"] = 1, zh = "熔火之心" }
    local packed = U.Pack(rec)
    T.ok(type(packed) == "string" and not packed:find("\n"), "one line")
    T.ok(same(rec, U.Unpack(packed)), "identical after unpacking: " .. packed)
    T.eq(U.Unpack("{a=1"), nil); T.eq(U.Unpack("nonsense"), nil); T.eq(U.Unpack(nil), nil)
    T.ok(U.Unpacked(packed) == U.Unpacked(packed), "decoded once")
    T.ok(U.Unpacked(rec) == rec, "tables pass through")
end)

T.done("analysis/locale tests:")
