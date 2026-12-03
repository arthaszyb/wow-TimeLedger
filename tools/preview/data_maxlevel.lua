-- Level 60 (max) character with full v3 history for levels 1-59 and no pre-install time, plus
-- endgame data for the domain topics; the account DB only contains this character.
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local lib = dofile(here .. "/demo_lib.lua")
local EPOCH = lib.EPOCH
local g = lib.new(60606)
local ident = lib.identity("main")
local db = g.character({
    level = 60, preLv = 1, legacyBelow = 1, maxLevel = 60, curFrac = 0.02, ident = ident,
    minutesFor = function(lv) return 0.5 * lib.baseMinutes(lv) * g.between(0.9, 1.1) end,
})
local totalT, totalXp = 0, 0
for _, rec in pairs(db.lv) do totalT = totalT + rec.t; totalXp = totalXp + (rec.xp or 0) end
db.heat = g.heat(totalT, totalXp)
db.sess = g.sessions(db, 60, EPOCH, 60, 50)

-- endgame: reputation, rank, professions, dungeons, raids, battlegrounds, gold and weekly buckets
dofile(here .. "/demo_domains.lua")(db, { seed = 6060, lib = lib, epoch = EPOCH, endgame = true })

TimeLedgerDB = db
TimeLedgerAccountDB = { ver = 1, chars = { [ident.name .. "-" .. ident.realm:gsub("[%s%-']", "")] = g.accountRow(db, 60, EPOCH) } }

WOW_STATE.level, WOW_STATE.xp, WOW_STATE.xpMax, WOW_STATE.maxLevel = 60, 0, 0, 60
WOW_STATE.name, WOW_STATE.realm = ident.name, ident.realm
WOW_STATE.className, WOW_STATE.classFile, WOW_STATE.raceName = ident.class, ident.classFile, ident.race
WOW_STATE.mapID = 84
WOW_STATE.mapNames = lib.mapNames()
WOW_STATE.epoch = EPOCH
WOW_STATE.played, WOW_STATE.playedLevel = math.floor(totalT / 1000), math.floor(db.lv[60].t / 1000)
