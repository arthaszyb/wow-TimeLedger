-- Shared helpers: formatting, small statistics toolkit, guarded game API reads.
local _, ns = ...
local U = {}
ns.U = U

local floor, ceil, abs, min, exp, log = math.floor, math.ceil, math.abs, math.min, math.exp, math.log
local format, sort = string.format, table.sort

U.STATES = { "combat", "dungeon", "travel", "taxi", "idle", "afk", "dead" }
U.EFF_LIST = { "combat", "dungeon", "travel", "taxi" }
U.INV_LIST = { "idle", "afk", "dead" }
U.CONTEXTS = { "solo", "group", "inst" }
U.HOUR = 3600000

---------------------------------------------------------------------------
-- Guarded reads. Some APIs return "secret" values in restricted states
-- (combat, chat lockdown, ...); any comparison or arithmetic on them errors.
-- Safe() returns nil for missing functions, errors and secret results.
---------------------------------------------------------------------------
local function isSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end
U.IsSecret = isSecret

function U.Safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok or isSecret(a) then return nil end
    if isSecret(b) then b = nil end
    return a, b
end

function U.SafeNum(fn, ...)
    local v = U.Safe(fn, ...)
    if type(v) == "number" then return v end
    return nil
end

function U.SafeBool(fn, ...)
    local v = U.Safe(fn, ...)
    return v and true or false
end

-- All return values; secret ones become nil. Returns a table { n = count, ... } or nil.
function U.SafeMulti(fn, ...)
    if type(fn) ~= "function" then return nil end
    local function collect(ok, ...)
        if not ok then return nil end
        local res = { n = select("#", ...) }
        for i = 1, res.n do
            local v = select(i, ...)
            if not isSecret(v) then res[i] = v end
        end
        return res
    end
    return collect(pcall(fn, ...))
end

-- A number that is safe to use (not nil, not secret), else nil
function U.Num(v)
    if type(v) == "number" and not isSecret(v) then return v end
    return nil
end

---------------------------------------------------------------------------
-- Formatting
---------------------------------------------------------------------------
-- Minute precision: 1h23m / 5m; non-zero amounts under half a minute show <1m
function U.Fmt(ms)
    ms = ms or 0
    local neg = ms < 0
    if neg then ms = -ms end
    local mins = floor(ms / 60000 + 0.5)
    local s
    if mins >= 60 then s = format("%dh%02dm", floor(mins / 60), mins % 60)
    elseif mins == 0 and ms > 0 then s = "<1m"
    else s = mins .. "m" end
    return neg and ("-" .. s) or s
end

-- Hours with one decimal above 10 h, else Fmt: 37.5h
function U.FmtLong(ms)
    if (ms or 0) >= 100 * U.HOUR then return format("%dh", floor(ms / U.HOUR + 0.5)) end
    if (ms or 0) >= 10 * U.HOUR then return format("%.1fh", ms / U.HOUR) end
    return U.Fmt(ms)
end

-- Seconds precision for short durations (corpse runs): 1m40s / 35s
function U.FmtShort(ms)
    local sec = floor((ms or 0) / 1000 + 0.5)
    if sec >= 60 then return format("%dm%02ds", floor(sec / 60), sec % 60) end
    return sec .. "s"
end

-- Axis ticks: whole hours as 2h
function U.FmtAxis(ms)
    local mins = floor(ms / 60000 + 0.5)
    if mins >= 60 and mins % 60 == 0 then return format("%dh", mins / 60) end
    return U.Fmt(ms)
end

-- Large numbers: 950 / 12.3k / 1.25M
function U.FmtNum(n)
    n = n or 0
    if n >= 1e6 then return format("%.2fM", n / 1e6) end
    if n >= 1e4 then
        if n % 1000 == 0 then return format("%dk", n / 1e3) end
        return format("%.1fk", n / 1e3)
    end
    if n >= 1e3 then return format("%.2fk", n / 1e3) end
    return tostring(floor(n + 0.5))
end

-- Money in copper: 12g 34s / 56s 7c / 8c (letters come from the locale)
function U.FmtMoney(c, L)
    c = floor((c or 0) + 0.5)
    local neg = c < 0
    if neg then c = -c end
    local g, s, cu = floor(c / 10000), floor(c / 100) % 100, c % 100
    local gl, sl, cl = (L and L.mG) or "g", (L and L.mS) or "s", (L and L.mC) or "c"
    local out
    if g >= 100 then out = g .. gl
    elseif g > 0 then out = format("%d%s %d%s", g, gl, s, sl)
    elseif s > 0 then out = format("%d%s %d%s", s, sl, cu, cl)
    else out = cu .. cl end
    return neg and ("-" .. out) or out
end

-- Whole days since 1970-01-01 for a YYYYMMDD day key (local calendar date)
function U.DayNum(key)
    local y, m, d = floor(key / 10000), floor(key / 100) % 100, key % 100
    if m <= 2 then y = y - 1 end
    local era = floor(y / 400)
    local yoe = y - era * 400
    local doy = floor((153 * (m + (m > 2 and -3 or 9)) + 2) / 5) + d - 1
    local doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

function U.Pct(v, t)
    if not t or t <= 0 then return 0 end
    return floor(v / t * 100 + 0.5)
end

-- Signed percent change: +48% / -30%
function U.FmtChange(ratio)
    local p = floor(abs(ratio) * 100 + 0.5)
    return (ratio >= 0 and "+" or "-") .. p .. "%"
end

-- Round step (in minutes) so that maxMs fits in at most maxTicks ticks
local NICE_MIN = { 1, 2, 5, 10, 15, 20, 30, 60, 120, 180, 240, 300, 360, 480, 600, 720, 1200, 1800, 3000, 6000 }
function U.NiceStep(maxMs, maxTicks)
    for _, m in ipairs(NICE_MIN) do
        if maxMs <= m * 60000 * maxTicks then return m * 60000 end
    end
    return ceil(maxMs / maxTicks / 6000000) * 6000000
end

-- Round step for plain numbers (XP/hour axis)
function U.NiceNumStep(maxV, maxTicks)
    if maxV <= 0 then return 1 end
    local raw = maxV / maxTicks
    local mag = 10 ^ floor(log(raw) / log(10))
    for _, m in ipairs({ 1, 2, 2.5, 5, 10 }) do
        if m * mag >= raw then return m * mag end
    end
    return 10 * mag
end

---------------------------------------------------------------------------
-- Statistics
---------------------------------------------------------------------------
local function sorted(list)
    local c = {}
    for i = 1, #list do c[i] = list[i] end
    sort(c)
    return c
end

-- Linear-interpolated quantile, q in [0, 1]
function U.Quantile(list, q)
    local n = #list
    if n == 0 then return nil end
    local s = sorted(list)
    local pos = 1 + (n - 1) * q
    local lo = floor(pos)
    local hi = min(n, lo + 1)
    return s[lo] + (s[hi] - s[lo]) * (pos - lo)
end

function U.Median(list) return U.Quantile(list, 0.5) end

function U.Sum(list)
    local s = 0
    for i = 1, #list do s = s + list[i] end
    return s
end

-- Theil-Sen estimator: slope = median of pairwise slopes, intercept = median of y - slope * x.
-- Robust to a few outliers, which matters for per-level times (AFK sessions, deaths).
function U.TheilSen(xs, ys)
    local n = #xs
    if n < 2 then return nil end
    local slopes = {}
    for i = 1, n - 1 do
        for j = i + 1, n do
            if xs[j] ~= xs[i] then slopes[#slopes + 1] = (ys[j] - ys[i]) / (xs[j] - xs[i]) end
        end
    end
    if #slopes == 0 then return nil end
    local b = U.Median(slopes)
    local r = {}
    for i = 1, n do r[i] = ys[i] - b * xs[i] end
    return U.Median(r), b
end

-- Robust z-scores from the median absolute deviation (0.6745 makes MAD comparable to a standard deviation)
function U.RobustZ(values)
    local med = U.Median(values)
    local dev = {}
    for i = 1, #values do dev[i] = abs(values[i] - med) end
    local mad = U.Median(dev)
    local z = {}
    for i = 1, #values do
        z[i] = (mad and mad > 0) and 0.6745 * (values[i] - med) / mad or 0
    end
    return z, med, mad
end

U.exp, U.log = exp, log

---------------------------------------------------------------------------
-- Tables
---------------------------------------------------------------------------
function U.SortedKeys(t, cmp)
    local k = {}
    for key in pairs(t) do k[#k + 1] = key end
    sort(k, cmp)
    return k
end

function U.Add(t, k, v)
    t[k] = (t[k] or 0) + v
end

-- Child table, created on first use
function U.Sub(t, k)
    local s = t[k]
    if not s then s = {}; t[k] = s end
    return s
end

function U.EffOf(s)
    if not s then return 0 end
    return (s.combat or 0) + (s.dungeon or 0) + (s.travel or 0) + (s.taxi or 0)
end
