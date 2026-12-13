-- Shared deterministic generator for the preview data files (demo_data.lua, data_maxlevel.lua).
-- Returns a table; call lib.new(seed) to get an independent generator.
local lib = {}

local MIN, HOUR = 60000, 3600000
lib.MIN, lib.HOUR = MIN, HOUR
lib.EPOCH = 1764500000

-- id, en, zh, minLevel, maxLevel
lib.ZONES = {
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
    -- a few higher zones so level 40-60 data has places to live
    { 71, "Tanaris", "塔纳利斯", 40, 50 },
    { 78, "Un'Goro Crater", "安戈洛环形山", 48, 55 },
    { 83, "Winterspring", "冬泉谷", 53, 60 },
}
-- dungeons: id, en, zh, minLevel, maxLevel (ids outside the zone range)
lib.DUNGEONS = {
    { 1001, "The Deadmines", "死亡矿井", 18, 23 },
    { 1002, "Shadowfang Keep", "影牙城堡", 22, 30 },
    { 1003, "Blackfathom Deeps", "黑暗深渊", 24, 32 },
    { 1004, "Scarlet Monastery", "血色修道院", 30, 45 },
    { 1005, "Uldaman", "奥达曼", 41, 51 },
    { 1006, "Zul'Farrak", "祖尔法拉克", 44, 54 },
    { 1007, "Blackrock Depths", "黑石深渊", 52, 60 },
}
lib.CAPITALS = {
    { 84, "Stormwind City", "暴风城" },
    { 87, "Ironforge", "铁炉堡" },
    { 89, "Darnassus", "达纳苏斯" },
}

function lib.isZh() return (WOW_STATE and WOW_STATE.locale or LOCALE) == "zhCN" end

-- Fill WOW_STATE.mapNames with every zone/capital in the current locale.
function lib.mapNames()
    local zh, names = lib.isZh(), {}
    for _, z in ipairs(lib.ZONES) do names[z[1]] = zh and z[3] or z[2] end
    for _, z in ipairs(lib.CAPITALS) do names[z[1]] = zh and z[3] or z[2] end
    for _, z in ipairs(lib.DUNGEONS) do names[z[1]] = zh and z[3] or z[2] end
    return names
end

-- Localized identity of the three demo characters.
function lib.identity(which)
    local zh = lib.isZh()
    local realm = zh and "死亡之翼" or "Stormrage"
    local ids = {
        main = { "Aldric", "Warrior", "WARRIOR", "Human", zh and "战士" or "Warrior", zh and "人类" or "Human" },
        mage = { "Brynna", "Mage", "MAGE", "Gnome", zh and "法师" or "Mage", zh and "侏儒" or "Gnome" },
        rogue = { "Corvus", "Rogue", "ROGUE", "Night Elf", zh and "潜行者" or "Rogue", zh and "暗夜精灵" or "Night Elf" },
    }
    local d = ids[which]
    return { name = d[1], realm = realm, classFile = d[3], class = d[5], race = d[6] }
end

function lib.xmaxFor(lv) return math.floor(400 + lv * lv * 45 + lv * 300) end
function lib.baseMinutes(lv) return 2 * 40 * (180 / 40) ^ ((lv - 12) / 25) end

-- "dungeon" (combat inside an instance) is carved out of combat afterwards, see makeLevel
local STATES = { "combat", "travel", "taxi", "idle", "afk", "dead" }
local RANGE = { combat = { 34, 46 }, travel = { 24, 34 }, taxi = { 2, 8 }, idle = { 7, 15 }, afk = { 1, 10 }, dead = { 0.5, 3 } }

function lib.new(seed)
    local g = {}
    local function rnd()   -- LCG, returns [0,1)
        seed = (seed * 1103515245 + 12345) % 2147483648
        return seed / 2147483648
    end
    local function between(a, b) return a + (b - a) * rnd() end
    g.rnd, g.between = rnd, between

    -- split integer t into parts proportional to weights (last part takes the remainder)
    local function split(t, weights)
        local sum, res, used = 0, {}, 0
        for _, w in ipairs(weights) do sum = sum + w end
        for i, w in ipairs(weights) do
            if i < #weights then res[i] = math.floor(t * w / sum); used = used + res[i] else res[i] = t - used end
        end
        return res
    end
    g.split = split

    local function sumOf(t) local s = 0; for _, v in pairs(t) do s = s + v end return s end

    -- integer matrix with row sums `rows[i]` and column sums `cols[j]` (both total t)
    local function matrix(rows, cols, t)
        local R, C = #rows, #cols
        local a = {}
        for i = 1, R do a[i] = {} end
        for i = 1, R - 1 do for j = 1, C - 1 do a[i][j] = math.floor(rows[i] * cols[j] / t) end end
        for i = 1, R - 1 do
            local s = 0; for j = 1, C - 1 do s = s + a[i][j] end
            a[i][C] = rows[i] - s
        end
        for j = 1, C - 1 do
            local s = 0; for i = 1, R - 1 do s = s + a[i][j] end
            a[R][j] = cols[j] - s
        end
        local s = 0; for j = 1, C - 1 do s = s + a[R][j] end
        a[R][C] = rows[R] - s
        for i = 1, R do for j = 1, C do assert(a[i][j] >= 0, "negative matrix cell") end end
        return a
    end

    -- Build one level record. opts: full (xp & friends), mountLv, db (for map names), maxed (no xp needed)
    local function makeLevel(db, lv, t, o)
        local w = {}
        for i, st in ipairs(STATES) do w[i] = between(RANGE[st][1], RANGE[st][2]) end
        local parts = split(t, w)
        local s = {}
        for i, st in ipairs(STATES) do s[st] = parts[i] end

        local cand = {}
        for _, z in ipairs(lib.ZONES) do if lv >= z[4] and lv <= z[5] then cand[#cand + 1] = z end end
        if #cand == 0 then cand[1] = lib.ZONES[#lib.ZONES] end
        local n = math.min(#cand, 2 + math.floor(rnd() * 3))
        local picked = {}
        while #picked < n do picked[#picked + 1] = table.remove(cand, 1 + math.floor(rnd() * #cand)) end
        local weights = {}
        for i = 1, #picked do weights[i] = between(1, 5) end
        if rnd() < 0.4 then
            picked[#picked + 1] = lib.CAPITALS[1 + math.floor(rnd() * #lib.CAPITALS)]
            weights[#weights + 1] = between(0.4, 1.2)
        end
        local mt = split(t, weights)
        local m, ids = {}, {}
        for i, z in ipairs(picked) do
            if not m[z[1]] then ids[#ids + 1] = z[1] end
            m[z[1]] = (m[z[1]] or 0) + mt[i]
            db.maps[z[1]] = lib.isZh() and z[3] or z[2]
        end
        local rec = { t = t, p = 0, s = s, m = m }
        if not o.full then return rec end

        -- mx: map x state matrix
        local rows, cols = {}, {}
        for i, id in ipairs(ids) do rows[i] = m[id] end
        for j, st in ipairs(STATES) do cols[j] = s[st] end
        local mat = matrix(rows, cols, t)
        local mx = {}
        for i, id in ipairs(ids) do
            mx[id] = {}
            for j, st in ipairs(STATES) do mx[id][st] = mat[i][j] end
        end
        rec.mx = mx

        -- xp
        local xmax = lib.xmaxFor(lv)
        local xp = o.xp
        if not xp then xp = math.floor(xmax * between(0.97, 1.0)) end
        if o.maxed then xp = 0 end
        rec.xp = xp
        rec.xq = math.floor(xp * between(0.35, 0.65))
        rec.xr = math.floor(xp * between(0, 0.2))
        if not o.maxed then rec.xmax = xmax end
        local xw = {}
        for i, id in ipairs(ids) do xw[i] = m[id] * between(0.7, 1.3) end
        local xs = split(xp, xw)
        rec.mxp = {}
        for i, id in ipairs(ids) do rec.mxp[id] = xs[i] end

        -- deaths
        local d = math.floor(between(0, 4.999))
        rec.d, rec.dm = d, {}
        for _ = 1, d do
            local id = ids[1 + math.floor(rnd() * #ids)]
            rec.dm[id] = (rec.dm[id] or 0) + 1
        end

        -- context: solo / group / instance
        local gShare = between(0, 0.2)
        local iShare = lv >= 18 and between(0, 0.15) or 0
        local sh = split(t, { 1 - gShare - iShare, gShare, iShare })
        rec.cx = { solo = sh[1], group = sh[2], inst = sh[3] }
        local cw = { sh[1] * between(0.9, 1.1), sh[2] * between(0.9, 1.1) + 1e-9, sh[3] * between(0.9, 1.1) + 1e-9 }
        local cp = split(xp, cw)
        rec.cxp = { solo = cp[1], group = cp[2], inst = cp[3] }

        -- mounted travel
        rec.tm = 0
        if o.mountLv and lv >= o.mountLv then rec.tm = math.floor(s.travel * between(0.5, 0.8)) end

        -- combat inside an instance: part of the instance time, moved from the busiest zone's
        -- combat onto a dungeon map (no extra random draws, so the rest of the data is unchanged)
        local dz
        for _, z in ipairs(lib.DUNGEONS) do if lv >= z[4] and lv <= z[5] then dz = z end end
        local big = ids[1]
        for _, id in ipairs(ids) do if m[id] > m[big] then big = id end end
        local D = dz and math.min(math.floor(rec.cx.inst * 0.6), mx[big].combat or 0) or 0
        if D > 0 then
            local dxp = math.floor(rec.mxp[big] * D / m[big])
            s.combat, s.dungeon = s.combat - D, D
            mx[big].combat = mx[big].combat - D
            m[big] = m[big] - D
            rec.mxp[big] = rec.mxp[big] - dxp
            m[dz[1]], mx[dz[1]], rec.mxp[dz[1]] = D, { dungeon = D }, dxp
            db.maps[dz[1]] = lib.isZh() and dz[3] or dz[2]
        end
        return rec
    end
    g.makeLevel = makeLevel

    -- Build a character DB.
    -- o: level (current), preLv (first recorded level), preMs (pre-install ms below preLv, or nil),
    --    legacyBelow (levels < this lack the v3 fields), minutesFor(lv) -> minutes, curFrac, maxLevel,
    --    first (first level of recorded data), ident, hc
    function g.character(o)
        local db = { ver = 3, baselined = true, preLv = o.preLv, interval = 60, maps = {}, lv = {}, hc = false }
        db.char = { name = o.ident.name, realm = o.ident.realm, class = o.ident.class, classFile = o.ident.classFile, race = o.ident.race }
        local maxLevel = o.maxLevel or 60
        local mountLv = (o.level >= 40) and 40 or nil
        db.mountLv = mountLv
        for lv = o.preLv, o.level - 1 do
            local total = math.floor(o.minutesFor(lv) * MIN)
            local p = 0
            if lv == o.preLv and o.prePartialMin then
                p = math.floor(o.prePartialMin * MIN)
                total = math.floor(total * between(0.45, 0.55))
            end
            local rec = makeLevel(db, lv, total, { full = lv >= o.legacyBelow, mountLv = mountLv })
            rec.p = p
            db.lv[lv] = rec
        end
        do -- current partial level
            local lv = o.level
            local full = o.minutesFor(lv)
            local total = math.floor(full * (o.curFrac or 0.5) * MIN)
            local maxed = lv >= maxLevel
            local xo = { full = lv >= o.legacyBelow, mountLv = mountLv, maxed = maxed }
            if not maxed then xo.xp = math.floor(lib.xmaxFor(lv) * (o.curFrac or 0.5) * between(0.97, 1.0)) end
            local rec = makeLevel(db, lv, total, xo)
            db.lv[lv] = rec
        end
        if o.preMs and o.preMs > 0 then db.lv[-1] = { t = 0, p = o.preMs, s = {}, m = {} } end
        return db
    end

    -- Account-DB row of a character DB.
    function g.accountRow(db, level, epoch)
        local row = { name = db.char.name, realm = db.char.realm, class = db.char.class, classFile = db.char.classFile,
            race = db.char.race, level = level, hc = false, updated = epoch, lv = {} }
        for lv, rec in pairs(db.lv) do
            local s = rec.s or {}
            if lv > 0 then
                row.lv[lv] = {
                    t = (rec.t or 0) + (rec.p or 0), r = rec.t or 0,
                    e = (s.combat or 0) + (s.dungeon or 0) + (s.travel or 0) + (s.taxi or 0), x = rec.xp or 0,
                }
            end
        end
        -- same shape as Tracker's account summary (v2)
        row.pre = db.lv[-1] and (db.lv[-1].p or 0) > 0 and db.lv[-1].p or nil
        row.preLv, row.v = db.preLv, 2
        return row
    end

    -- heat map: weekday evenings 19-23 and weekend afternoons carry the play time
    function g.heat(totalMs, totalXp)
        local w, sum = {}, 0
        for wday = 1, 7 do
            for hour = 0, 23 do
                local weekend = (wday == 1 or wday == 7)
                local base
                if weekend then base = (hour >= 13 and hour <= 19) and 6 or ((hour >= 10 and hour <= 12) and 2.5 or ((hour >= 20 and hour <= 22) and 3 or 0.3))
                else base = (hour >= 19 and hour <= 23) and 5 or ((hour == 12 or hour == 13) and 1.2 or ((hour >= 17 and hour <= 18) and 0.8 or 0.1)) end
                if (wday == 4 or wday == 5) then base = base * 0.8 end
                local v = base * between(0.6, 1.4)
                w[(wday - 1) * 24 + hour] = v; sum = sum + v
            end
        end
        local keys = {}
        for i = 0, 167 do keys[#keys + 1] = i end
        local tw = {}
        for i, k in ipairs(keys) do tw[i] = w[k] end
        local tparts = split(totalMs, tw)
        local xw = {}
        for i = 1, #keys do xw[i] = tparts[i] * between(0.85, 1.15) + 1e-9 end
        local xparts = split(totalXp, xw)
        local heat = {}
        for i, k in ipairs(keys) do heat[k] = { t = tparts[i], xp = xparts[i] } end
        return heat
    end

    -- sessions walking backwards from `epoch` through the recorded levels of db.
    function g.sessions(db, level, epoch, count, days)
        local sess = {}
        -- per-level xp rate (xp per ms), legacy levels use the nominal xp
        local function rate(lv)
            local r = db.lv[lv]
            if not r or r.t == 0 then return 0 end
            return (r.xp or math.floor(lib.xmaxFor(lv) * 0.985)) / r.t
        end
        local cur = db.lv[level].t         -- position inside current level (ms)
        local lvl = level
        local cursor = epoch - math.floor(between(0.5, 3) * 3600)
        while #sess < count and cursor > epoch - days * 86400 do
            local len = math.floor((20 + 220 * rnd() ^ 3.2) * 60)
            local startSec = cursor - len
            -- snap the start to a typical hour of its weekday (evening / weekend afternoon)
            local d = os.date("!*t", startSec)
            local weekend = (d.wday == 1 or d.wday == 7)
            local hour = weekend and math.floor(between(12, 20)) or math.floor(between(19, 23))
            local snapped = (startSec - (d.hour * 3600 + d.min * 60 + d.sec)) + hour * 3600 + math.floor(rnd() * 3000)
            if snapped + len > cursor then snapped = snapped - 86400 end
            local s, e = snapped, snapped + len
            local tms = math.floor(len * 1000 * between(0.85, 0.99))
            -- walk backwards through levels
            local l1, remain, xp = lvl, tms, 0
            local pos = cur
            local l0 = lvl
            while remain > 0 do
                if pos >= remain then
                    xp = xp + remain * rate(l0); pos = pos - remain; remain = 0
                else
                    xp = xp + pos * rate(l0); remain = remain - pos
                    if not db.lv[l0 - 1] or l0 - 1 < db.preLv then remain = 0; pos = 0; break end
                    l0 = l0 - 1; pos = db.lv[l0].t
                end
            end
            sess[#sess + 1] = { s = s, e = e, t = tms, xp = math.floor(xp + 0.5), l0 = l0, l1 = l1 }
            lvl, cur = l0, pos
            if cur <= 0 and (not db.lv[lvl - 1] or lvl - 1 < db.preLv) then break end
            cursor = s - math.floor(between(0.0, 0.4) * 86400 * days / count)
        end
        -- chronological order
        table.sort(sess, function(a, b) return a.s < b.s end)
        return sess
    end

    return g
end

return lib
