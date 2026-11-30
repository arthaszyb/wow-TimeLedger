-- Deterministic demo data for the preview renderer. Reads global LOCALE (set by wowmock.lua).
DEMO_LEVEL = 38
local zh = (LOCALE == "zhCN")
local MIN, HOUR = 60000, 3600000

local seed = 20240607
local function rnd()   -- LCG, returns [0,1)
    seed = (seed * 1103515245 + 12345) % 2147483648
    return seed / 2147483648
end
local function between(a, b) return a + (b - a) * rnd() end

-- id, en, zh, minLevel, maxLevel, capital
local ZONES = {
    { 37, "Elwynn Forest", "艾尔文森林", 1, 14 },
    { 52, "Westfall", "西部荒野", 10, 20 },
    { 48, "Loch Modan", "洛克莫丹", 10, 20 },
    { 49, "Redridge Mountains", "赤脊山", 15, 25 },
    { 47, "Duskwood", "暮色森林", 18, 30 },
    { 56, "Wetlands", "湿地", 20, 30 },
    { 63, "Ashenvale", "灰谷", 18, 30 },
    { 25, "Hillsbrad Foothills", "希尔斯布莱德丘陵", 20, 30 },
    { 14, "Arathi Highlands", "阿拉希高地", 30, 40 },
    { 224, "Stranglethorn Vale", "荆棘谷", 30, 45 },
    { 64, "Thousand Needles", "千针石林", 25, 35 },
    { 66, "Desolace", "凄凉之地", 30, 40 },
    { 70, "Dustwallow Marsh", "尘泥沼泽", 35, 45 },
}
local CAPITALS = {
    { 84, "Stormwind City", "暴风城" },
    { 87, "Ironforge", "铁炉堡" },
    { 89, "Darnassus", "达纳苏斯" },
}

local db = { ver = 2, baselined = true, preLv = 12, lv = {}, maps = {} }
TimeLedgerDB = db

local function name(z) return zh and z[3] or z[2] end

-- split total t into n integer parts by random weights (last gets remainder)
local function split(t, weights)
    local sum, out, used = 0, {}, 0
    for _, w in ipairs(weights) do sum = sum + w end
    for i, w in ipairs(weights) do
        if i < #weights then out[i] = math.floor(t * w / sum); used = used + out[i] else out[i] = t - used end
    end
    return out
end

local STATES = { "combat", "travel", "taxi", "idle", "afk", "dead" }
local RANGE = { combat = { 34, 46 }, travel = { 24, 34 }, taxi = { 2, 8 }, idle = { 7, 15 }, afk = { 1, 10 }, dead = { 0.5, 3 } }

local function makeLevel(lv, t)
    local w = {}
    for i, st in ipairs(STATES) do w[i] = between(RANGE[st][1], RANGE[st][2]) end
    local parts = split(t, w)
    local s = {}
    for i, st in ipairs(STATES) do s[st] = parts[i] end

    -- zones
    local cand = {}
    for _, z in ipairs(ZONES) do if lv >= z[4] and lv <= z[5] then cand[#cand + 1] = z end end
    local n = math.min(#cand, 2 + math.floor(rnd() * 3))
    local picked = {}
    while #picked < n do
        local k = 1 + math.floor(rnd() * #cand)
        local z = table.remove(cand, k)
        picked[#picked + 1] = z
    end
    local weights = {}
    for i = 1, #picked do weights[i] = between(1, 5) end
    if rnd() < 0.4 then
        local c = CAPITALS[1 + math.floor(rnd() * #CAPITALS)]
        picked[#picked + 1] = c
        weights[#weights + 1] = between(0.4, 1.2)
    end
    local mt = split(t, weights)
    local m = {}
    for i, z in ipairs(picked) do
        m[z[1]] = (m[z[1]] or 0) + mt[i]
        db.maps[z[1]] = name(z)
    end
    return s, m
end

local OUTLIER = { [24] = 1.7, [31] = 0.55 }
for lv = 12, 37 do
    local base = 40 * (180 / 40) ^ ((lv - 12) / 25)           -- minutes
    local mins = base * between(0.88, 1.12) * (OUTLIER[lv] or 1)
    local total = math.floor(mins * MIN)
    local rec = { p = 0 }
    if lv == 12 then
        rec.p = 25 * MIN
        total = math.floor(between(18, 24) * MIN)
    end
    rec.t = total
    rec.s, rec.m = makeLevel(lv, total)
    db.lv[lv] = rec
end
do -- current, partial level
    local total = math.floor(between(55, 65) * MIN)
    local rec = { t = total, p = 0 }
    rec.s, rec.m = makeLevel(38, total)
    db.lv[38] = rec
end
db.lv[-1] = { t = 0, p = math.floor(4.5 * HOUR), s = {}, m = {} }
