-- Deterministic demo data for the domain ledgers (Ledger.lua): day and week buckets, reputation,
-- professions, honor, instance runs and gold. Used by demo_data.lua (level 38, leveling) and
-- data_maxlevel.lua (level 60, endgame).
--   local fill = dofile(here .. "/demo_domains.lua")
--   fill(db, { seed = n, lib = lib, epoch = EPOCH, endgame = bool })
local DAY, WEEK, HOUR, MIN = 86400, 7 * 86400, 3600000, 60000

-- id, en, zh
local FACTIONS = {
    { 72, "Stormwind", "暴风城" }, { 47, "Ironforge", "铁炉堡" }, { 69, "Darnassus", "达纳苏斯" },
    { 54, "Gnomeregan Exiles", "诺莫瑞根流亡者" }, { 21, "Booty Bay", "藏宝海湾" },
    { 529, "Argent Dawn", "银色黎明" }, { 609, "Cenarion Circle", "塞纳里奥议会" },
    { 59, "Thorium Brotherhood", "瑟银兄弟会" }, { 576, "Timbermaw Hold", "木喉要塞" },
    { 749, "Hydraxian Waterlords", "海达希亚水元素" }, { 270, "Zandalar Tribe", "赞达拉部族" },
    { 730, "Stormpike Guard", "雷矛卫队" }, { 890, "Silverwing Sentinels", "银翼要塞" },
    { 509, "The League of Arathor", "阿拉索联军" },
}
-- reaction thresholds: Hated .. Exalted
local THRESH = { -42000, -6000, -3000, 0, 3000, 9000, 21000, 42000, 42999 }

local PROFS = {
    { 164, "Blacksmithing", "锻造" }, { 186, "Mining", "采矿" }, { 129, "First Aid", "急救" },
    { 185, "Cooking", "烹饪" }, { 356, "Fishing", "钓鱼" },
}

-- id, en, zh, kind, bosses = { { encounterID, en, zh }, ... }
local INSTANCES = {
    { 230, "Blackrock Depths", "黑石深渊", "party", { { 227, "Lord Incendius", "伊森迪奥斯" }, { 228, "Ambassador Flamelash", "弗莱拉斯大使" }, { 230, "Emperor Dagran Thaurissan", "达格兰·索瑞森大帝" } } },
    { 329, "Stratholme", "斯坦索姆", "party", { { 478, "Timmy the Cruel", "悲惨的提米" }, { 484, "Ramstein the Gorger", "吞咽者拉姆斯登" }, { 486, "Baron Rivendare", "瑞文戴尔男爵" } } },
    { 289, "Scholomance", "通灵学院", "party", { { 455, "Rattlegore", "血骨傀儡" }, { 463, "Darkmaster Gandling", "黑暗院长加丁" } } },
    { 429, "Dire Maul", "厄运之槌", "party", { { 345, "Immol'thar", "伊莫塔尔" }, { 349, "King Gordok", "戈多克大王" } } },
    { 409, "Molten Core", "熔火之心", "raid", { { 663, "Lucifron", "鲁西弗隆" }, { 664, "Magmadar", "玛格曼达" }, { 668, "Baron Geddon", "迦顿男爵" }, { 671, "Majordomo Executus", "管理者埃克索图斯" }, { 672, "Ragnaros", "拉格纳罗斯" } } },
    { 249, "Onyxia's Lair", "奥妮克希亚的巢穴", "raid", { { 1084, "Onyxia", "奥妮克希亚" } } },
}
local LEVELING_INSTANCES = {
    { 36, "The Deadmines", "死亡矿井", "party", { { 1001, "Edwin VanCleef", "艾德温·范克里夫" } } },
    { 33, "Shadowfang Keep", "影牙城堡", "party", { { 1002, "Archmage Arugal", "大法师阿鲁高" } } },
    { 48, "Blackfathom Deeps", "黑暗深渊", "party", { { 1003, "Aku'mai", "阿库麦尔" } } },
    { 189, "Scarlet Monastery", "血色修道院", "party", { { 1004, "Herod", "赫洛德" }, { 1005, "High Inquisitor Whitemane", "大检察官怀特迈恩" } } },
}
local BATTLEGROUNDS = {
    { 489, "Warsong Gulch", "战歌峡谷" }, { 529, "Arathi Basin", "阿拉希盆地" }, { 30, "Alterac Valley", "奥特兰克山谷" },
}

return function(db, o)
    local lib, epoch, endgame = o.lib, o.epoch, o.endgame
    local g = lib.new(o.seed or 1)
    local zh = lib.isZh()
    local function name(e) return zh and e[3] or e[2] end
    local function ri(a, b) return math.floor(g.between(a, b + 1)) end
    local function dayKey(ep)
        local t = os.date("!*t", ep + (WOW_STATE.tzOffset or 0))
        return t.year * 10000 + t.month * 100 + t.day
    end
    local function add(t, k, v) t[k] = (t[k] or 0) + v end
    local function sub(t, k) t[k] = t[k] or {}; return t[k] end

    db.act, db.day, db.wk, db.rep, db.prof, db.pvp, db.runs, db.enc, db.gold = {}, {}, {}, {}, {}, {}, {}, {}, {}
    local tp = 0
    for lv, r in pairs(db.lv) do if lv > 0 then tp = tp + r.t end end
    db.tp = tp

    -- maps the character spent the most time in (for looted gold by zone)
    local mapT = {}
    for lv, r in pairs(db.lv) do
        if lv > 0 then for m, ms in pairs(r.m or {}) do mapT[m] = (mapT[m] or 0) + ms end end
    end
    local maps = {}
    for m, ms in pairs(mapT) do if ms > 30 * MIN then maps[#maps + 1] = m end end
    table.sort(maps, function(a, b) if mapT[a] ~= mapT[b] then return mapT[a] > mapT[b] end return a < b end)

    -------------------------------------------------------------------
    -- days: the last 50 days, most of them played
    -------------------------------------------------------------------
    local NDAYS = 50
    local days = {}
    local acts = endgame and { world = 0.25, city = 0.15, party = 0.25, raid = 0.15, pvp = 0.20 }
        or { world = 0.78, city = 0.10, party = 0.10, raid = 0, pvp = 0.02 }
    for i = NDAYS - 1, 0, -1 do
        local ep = epoch - i * DAY
        if i == 0 or g.rnd() < 0.78 then
            local t = math.floor(g.between(0.7, 4.2) * HOUR)
            local d = { t = t, a = {} }
            for act, share in pairs(acts) do
                if share > 0 then d.a[act] = math.floor(t * share * g.between(0.6, 1.4)) end
            end
            db.day[dayKey(ep)] = d
            days[#days + 1] = { ep = ep, d = d }
            for act, ms in pairs(d.a) do add(db.act, act, ms) end
        end
    end

    -------------------------------------------------------------------
    -- reputation
    -------------------------------------------------------------------
    local standing = endgame and {
        [72] = 42500, [47] = 31000, [69] = 22500, [54] = 15400, [21] = 9800, [529] = 27600, [609] = 11800,
        [59] = 6200, [576] = 3900, [749] = 13500, [270] = 24800, [730] = 34100, [890] = 19700, [509] = 40100,
    } or { [72] = 11200, [47] = 5300, [69] = 3800, [54] = 3400, [21] = 1900 }
    -- recent gain per played hour, roughly
    local pace = endgame and { [529] = 260, [270] = 420, [730] = 380, [509] = 520, [890] = 210, [609] = 140, [749] = 90 }
        or { [72] = 85, [47] = 30, [21] = 25 }
    for _, f in ipairs(FACTIONS) do
        local v = standing[f[1]]
        if v then
            local r = 1
            for i = 1, 8 do if v >= THRESH[i] then r = i end end
            local e = { n = name(f), v = v, r = r, lo = THRESH[r], hi = THRESH[r + 1], g = math.max(0, v), m = {}, a = {} }
            if maps[1] then e.m[maps[1]] = math.floor(e.g * 0.6); e.m[maps[2] or maps[1]] = math.floor(e.g * 0.4) end
            e.a = endgame and { party = math.floor(e.g * 0.5), world = math.floor(e.g * 0.3), pvp = math.floor(e.g * 0.2) }
                or { world = e.g }
            db.rep[f[1]] = e
            if pace[f[1]] then
                for _, x in ipairs(days) do
                    if (epoch - x.ep) < 14 * DAY then
                        local gain = math.floor(pace[f[1]] * x.d.t / HOUR * g.between(0.5, 1.5))
                        if gain > 0 then add(sub(x.d, "rep"), f[1], gain); e.at = x.ep end
                    end
                end
            end
        end
    end

    -------------------------------------------------------------------
    -- professions, with a history of skill-ups on the played-time clock
    -------------------------------------------------------------------
    local GOLD_PROF = {   -- copper at max level: training, recipes, supplies
        [164] = { 234000, 180000, 97500 }, [186] = { 155500, 0, 21000 }, [129] = { 60000, 10000, 0 },
        [185] = { 45000, 32000, 18500 }, [356] = { 40000, 10000, 34000 },
    }
    local skills = endgame and { [164] = { 300, 300 }, [186] = { 300, 300 }, [129] = { 300, 300 }, [185] = { 262, 300 }, [356] = { 205, 300 } }
        or { [164] = { 182, 225 }, [186] = { 171, 225 }, [129] = { 150, 225 }, [185] = { 96, 150 } }
    for _, p in ipairs(PROFS) do
        local s = skills[p[1]]
        if s then
            local rank, mx = s[1], s[2]
            local h = {}
            local start = 1
            local steps = math.min(rank - start, 60)
            -- each profession starts at another point of the journey and slows down differently
            local t0, span, curve = g.between(0.02, 0.3), g.between(0.4, 0.68), g.between(1.1, 1.8)
            for i = 0, steps do
                local rk = math.floor(start + (rank - start) * i / math.max(1, steps))
                local frac = (i / math.max(1, steps)) ^ curve
                h[#h + 1] = { rk, math.floor(tp * (t0 + span * frac)), epoch - math.floor((1 - frac) * 45 * DAY) }
            end
            db.prof[p[1]] = { n = name(p), r = rank, mx = mx, h = h }
            -- gold since the addon was installed (rank 1 here): training, recipes, vendor supplies
            local gp = GOLD_PROF[p[1]]
            if gp then
                local f = endgame and 1 or 0.35
                db.prof[p[1]].c = { r = start, at = h[1][3], tr = math.floor(gp[1] * f), rc = math.floor(gp[2] * f), sp = math.floor(gp[3] * f) }
            end
            if rank < mx then
                for _, x in ipairs(days) do
                    if (epoch - x.ep) < 14 * DAY and g.rnd() < 0.6 then add(sub(x.d, "sk"), p[1], ri(1, 4)) end
                end
            end
        end
    end
    db.craft = math.floor(g.between(2.5, 4) * HOUR)

    -------------------------------------------------------------------
    -- instance runs and battlegrounds
    -------------------------------------------------------------------
    local function makeRun(inst, kind, s, lv)
        local t
        if kind == "raid" then t = math.floor(g.between(1.6, 3.2) * HOUR)
        elseif kind == "pvp" then t = math.floor(g.between(12, 38) * MIN)
        else t = math.floor(g.between(32, 95) * MIN) end
        local r = { i = inst[1], n = name(inst), k = kind, df = 1, lv = lv, s = s, e = s + math.floor(t / 1000), t = t }
        local combat = math.floor(t * g.between(0.42, 0.6))
        local dead = math.floor(t * g.between(0, 0.06))
        local idle = math.floor(t * g.between(0.08, 0.18))
        local afk = math.floor(t * g.between(0, 0.05))
        r.st = { [kind == "pvp" and "combat" or "dungeon"] = combat, travel = t - combat - dead - idle - afk, idle = idle, afk = afk, dead = dead }
        r.d = ri(0, kind == "raid" and 4 or 2)
        if kind ~= "pvp" then
            r.b = {}
            for _, b in ipairs(inst[5]) do
                db.enc[b[1]] = name(b)
                local failed = g.rnd() < (kind == "raid" and 0.18 or 0.07)
                if failed then r.b[#r.b + 1] = { b[1], 0, math.floor(g.between(40, 150) * 1000) } end
                r.b[#r.b + 1] = { b[1], 1, math.floor(g.between(60, kind == "raid" and 300 or 140) * 1000) }
            end
        else
            r.w = g.rnd() < 0.55 and 1 or 0
            r.hon = ri(900, 3200)
            r.rp = math.floor(r.hon * 0.9)
            r.hk = ri(4, 36)
            r.q = ri(40, 600)
        end
        return r
    end

    local runs = {}
    if endgame then
        -- about 1.5 runs a day over 50 days, raids on two fixed evenings a week
        for i = NDAYS - 1, 0, -1 do
            local ep = epoch - i * DAY
            if g.rnd() < 0.75 then
                local inst = INSTANCES[ri(1, 4)]
                runs[#runs + 1] = makeRun(inst, "party", ep - ri(3, 8) * 3600, 60)
            end
            local wd = os.date("!*t", ep).wday
            if wd == 3 then runs[#runs + 1] = makeRun(INSTANCES[5], "raid", ep - 5 * 3600, 60) end
            if wd == 5 then runs[#runs + 1] = makeRun(INSTANCES[6], "raid", ep - 4 * 3600, 60) end
            for _ = 1, ri(0, 2) do
                local bg = BATTLEGROUNDS[ri(1, 3)]
                runs[#runs + 1] = makeRun(bg, "pvp", ep - ri(1, 9) * 3600, 60)
            end
        end
    else
        local lvAt = function(i) return 38 - math.floor(i / 3) end
        for i = 40, 1, -1 do
            if i % 3 == 0 then
                local lv = lvAt(i)
                local inst = (lv < 22 and LEVELING_INSTANCES[1]) or (lv < 27 and LEVELING_INSTANCES[2])
                    or (lv < 31 and LEVELING_INSTANCES[3]) or LEVELING_INSTANCES[4]
                runs[#runs + 1] = makeRun(inst, "party", epoch - i * DAY - 4 * 3600, lv)
            elseif i < 12 and i % 4 == 1 then
                runs[#runs + 1] = makeRun(BATTLEGROUNDS[1], "pvp", epoch - i * DAY - 2 * 3600, lvAt(i))
            end
        end
    end
    table.sort(runs, function(a, b) return a.s < b.s end)
    db.runs = runs

    -------------------------------------------------------------------
    -- honor
    -------------------------------------------------------------------
    local pvp = db.pvp
    local hon, rp, hk = 0, 0, 0
    for _, r in ipairs(runs) do
        if r.k == "pvp" then
            hon, rp, hk = hon + r.hon, rp + r.rp, hk + r.hk
            local x = db.day[dayKey(r.s)]
            if x then add(x, "hon", r.hon); add(x, "rp", r.rp); add(x, "hk", r.hk) end
        end
    end
    pvp.gh, pvp.grp, pvp.ghk = hon, rp, hk
    pvp.hon = endgame and 41250 or 2380
    pvp.hk = hk + (endgame and 1240 or 12)
    pvp.ah = { pvp = math.floor(hon * 0.92), world = math.floor(hon * 0.08) }
    pvp.ahk = { pvp = math.floor(hk * 0.9), world = math.floor(hk * 0.1) }
    if endgame then
        pvp.rp = 11080
        pvp.rank = { v = 11080, r = 6, lo = 9000, hi = 21000 }
    else
        pvp.rp = 420
    end

    -------------------------------------------------------------------
    -- gold (copper)
    -------------------------------------------------------------------
    local gold = db.gold
    local scale = endgame and 1 or 0.18
    local inc = { loot = 0.42, quest = 0.18, vendor = 0.22, ah = 0.14, mail = 0.03, trade = 0.01 }
    local out = { vendor = 0.36, ah = 0.22, trainer = 0.18, taxi = 0.08, mail = 0.04, trade = 0.02, other = 0.10 }
    if not endgame then inc.quest, inc.ah, out.trainer = 0.38, 0.02, 0.42 end
    gold.i, gold.o, gold.lm, gold.la = {}, {}, {}, {}
    local net = 0
    for _, x in ipairs(days) do
        local hours = x.d.t / HOUR
        local gi, go = {}, {}
        for src, share in pairs(inc) do
            local v = math.floor(hours * 2600000 * scale * share * g.between(0.4, 1.6))   -- about 26g an hour
            if v > 0 then gi[src] = v; add(gold.i, src, v); net = net + v end
        end
        for src, share in pairs(out) do
            local v = math.floor(hours * 2100000 * scale * share * g.between(0.2, 1.9))
            if v > 0 then go[src] = v; add(gold.o, src, v); net = net - v end
        end
        x.d.gi, x.d.go = gi, go
    end
    gold.m = math.max(0, math.floor((endgame and 3000000 or 150000) + net))
    for _, x in ipairs(days) do x.d.m = gold.m end
    for i, m in ipairs(maps) do
        if i > 6 then break end
        gold.lm[m] = math.floor(gold.i.loot * (0.3 / i) * g.between(0.8, 1.2))
    end
    for act, ms in pairs(db.act) do
        if ms > 0 then gold.la[act] = math.floor(gold.i.loot * (ms / tp) * g.between(0.5, 1.8)) end
    end

    -------------------------------------------------------------------
    -- weeks (max level only): the last 8 reset weeks
    -------------------------------------------------------------------
    if endgame then
        local ep = epoch
        local t = os.date("!*t", ep)
        local sinceMonday = (t.wday + 5) % 7
        local week = ep - sinceMonday * DAY - t.hour * 3600 - t.min * 60 - t.sec
        for i = 7, 0, -1 do
            local key = week - i * WEEK
            local w = { t = 0, a = {} }
            for _, x in ipairs(days) do
                if x.ep >= key and x.ep < key + WEEK then
                    for act, ms in pairs(x.d.a) do
                        local s = sub(w.a, act)
                        local fight = act == "party" or act == "raid"
                        local combat = math.floor(ms * (fight and 0.5 or (act == "city" and 0.02 or 0.38)))
                        local idle = math.floor(ms * (act == "city" and 0.6 or 0.12))
                        local afk = math.floor(ms * (act == "city" and 0.25 or 0.04))
                        local dead = math.floor(ms * (fight and 0.04 or 0.01))
                        add(s, fight and "dungeon" or "combat", combat)
                        add(s, "idle", idle); add(s, "afk", afk); add(s, "dead", dead)
                        add(s, "travel", ms - combat - idle - afk - dead)
                        w.t = w.t + ms
                    end
                end
            end
            if w.t > 0 then db.wk[key] = w end
        end
    end
end
