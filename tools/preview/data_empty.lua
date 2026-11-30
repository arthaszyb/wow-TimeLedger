-- Brand-new install: no SavedVariables at all, level 1.
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local lib = dofile(here .. "/demo_lib.lua")
local ident = lib.identity("main")
TimeLedgerDB, TimeLedgerAccountDB = nil, nil
WOW_STATE.level, WOW_STATE.xp, WOW_STATE.xpMax, WOW_STATE.maxLevel = 1, 0, lib.xmaxFor(1), 60
WOW_STATE.name, WOW_STATE.realm = ident.name, ident.realm
WOW_STATE.className, WOW_STATE.classFile, WOW_STATE.raceName = ident.class, ident.classFile, ident.race
WOW_STATE.mapID = 37
WOW_STATE.mapNames = lib.mapNames()
WOW_STATE.epoch = lib.EPOCH
WOW_STATE.played, WOW_STATE.playedLevel = 0, 0
