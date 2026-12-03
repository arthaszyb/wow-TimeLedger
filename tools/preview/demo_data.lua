-- Deterministic v3 demo data for the preview renderer: the current character (level 38) plus an
-- account DB with two alts. Expects WOW_STATE (wowapi.lua) and reads WOW_STATE.locale.
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local lib = dofile(here .. "/demo_lib.lua")
local MIN, HOUR, EPOCH = lib.MIN, lib.HOUR, lib.EPOCH

local g = lib.new(20240607)
local OUTLIER = { [24] = 1.7, [31] = 0.55 }
local mins = {}   -- nominal full-level minutes of the main character (also the reference for the alts)
local function mainMinutes(lv)
    if not mins[lv] then mins[lv] = lib.baseMinutes(lv) * g.between(0.88, 1.12) * (OUTLIER[lv] or 1) end
    return mins[lv]
end

local ident = lib.identity("main")
local db = g.character({
    level = 38, preLv = 12, prePartialMin = 25, preMs = math.floor(4.5 * HOUR), legacyBelow = 26,
    minutesFor = mainMinutes, curFrac = g.between(0.4, 0.6), ident = ident,
})

local totalT, totalXp, totalAll = 0, 0, 0
for lv, rec in pairs(db.lv) do
    totalT = totalT + rec.t
    totalAll = totalAll + rec.t + rec.p
    totalXp = totalXp + (rec.xp or 0)
end
db.heat = g.heat(totalT, totalXp)
db.sess = g.sessions(db, 38, EPOCH, 60, 50)

-- alts: A = level 60, ~15% slower on the levels the main has; B = level 24, ~20% faster
local function altMinutes(factor)
    local jit = lib.new(777 + math.floor(factor * 100))
    return function(lv)
        local ref = (lv >= 12 and lv <= 38) and mainMinutes(lv) or lib.baseMinutes(lv)
        return ref * factor * jit.between(0.97, 1.03)
    end
end
local ga, gb = lib.new(4242), lib.new(9191)
local alt1 = ga.character({
    level = 60, preLv = 5, prePartialMin = 20, preMs = math.floor(1.2 * HOUR), legacyBelow = 26, maxLevel = 60,
    minutesFor = altMinutes(1.15), curFrac = 0.05, ident = lib.identity("mage"),
})
local alt2 = gb.character({
    level = 24, preLv = 8, prePartialMin = 15, preMs = math.floor(0.8 * HOUR), legacyBelow = 26, maxLevel = 60,
    minutesFor = altMinutes(0.8), curFrac = 0.35, ident = lib.identity("rogue"),
})

-- reputation, professions, honor, dungeon runs and gold of a leveling character
dofile(here .. "/demo_domains.lua")(db, { seed = 3838, lib = lib, epoch = EPOCH, endgame = false })

local function key(c) return c.name .. "-" .. c.realm:gsub("[%s%-']", "") end
TimeLedgerDB = db
TimeLedgerAccountDB = { ver = 1, chars = {} }
TimeLedgerAccountDB.chars[key(db.char)] = g.accountRow(db, 38, EPOCH)
TimeLedgerAccountDB.chars[key(alt1.char)] = ga.accountRow(alt1, 60, EPOCH - 3 * 86400)
TimeLedgerAccountDB.chars[key(alt2.char)] = gb.accountRow(alt2, 24, EPOCH - 11 * 86400)

local cur = db.lv[38]
WOW_STATE.level, WOW_STATE.xp, WOW_STATE.xpMax, WOW_STATE.maxLevel = 38, cur.xp, cur.xmax, 60
WOW_STATE.exhaustion = 2400
WOW_STATE.name, WOW_STATE.realm = ident.name, ident.realm
WOW_STATE.className, WOW_STATE.classFile, WOW_STATE.raceName = ident.class, ident.classFile, ident.race
WOW_STATE.mapID = 224
WOW_STATE.mapNames = lib.mapNames()
WOW_STATE.epoch = EPOCH
WOW_STATE.played, WOW_STATE.playedLevel = math.floor(totalAll / 1000), math.floor(cur.t / 1000)
