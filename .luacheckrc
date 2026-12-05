-- Static checks for the addon files (run: luacheck .)
std = "lua51"
max_line_length = false
exclude_files = { "tools/", "tests/", ".luacheckrc" }
ignore = {
    "212/self",   -- unused self in methods
}

-- globals the addon defines
globals = {
    "TimeLedgerDB", "TimeLedgerAccountDB", "SlashCmdList", "SLASH_TIMELEDGER1", "SLASH_TIMELEDGER2",
}

-- WoW API used by the addon
read_globals = {
    "hooksecurefunc", "C_Item", "C_MerchantFrame", "GetItemInfoInstant", "GetMerchantItemID", "GetMerchantItemInfo",
    "GetTrainerServiceCost", "GetTrainerServiceSkillLine",
    "CreateFrame", "UIParent", "GameTooltip", "UISpecialFrames", "C_Timer", "C_Map", "C_GameRules",
    "GetLocale", "GetTime", "GetMaxPlayerLevel", "GetXPExhaustion", "GetRealmName", "GetNormalizedRealmName",
    "UnitLevel", "UnitXP", "UnitXPMax", "UnitName", "UnitClass", "UnitRace", "UnitIsDeadOrGhost", "UnitIsAFK",
    "UnitOnTaxi", "UnitAffectingCombat", "IsPlayerMoving", "IsMounted", "IsInInstance", "IsInGroup", "IsInRaid",
    "IsXPUserDisabled", "RequestTimePlayed", "NUM_CHAT_WINDOWS", "RAID_CLASS_COLORS",
    "C_Texture", "issecretvalue", "wipe", "tinsert", "strtrim", "strlower", "date", "time",
    -- domain ledgers
    "IsResting", "C_DateAndTime", "C_Reputation", "C_SkillInfo", "C_CurrencyInfo", "GetPVPLifetimeStats",
    "GetMaxBattlefieldID", "GetBattlefieldStatus", "GetBattlefieldTimeWaited", "GetBattlefieldWinner",
    "UnitFactionGroup", "GetInstanceInfo", "GetMoney", "GetServerTime", "ChatFontNormal", "IsControlKeyDown", "FACTION_STANDING_LABEL1", "FACTION_STANDING_LABEL2",
    "FACTION_STANDING_LABEL3", "FACTION_STANDING_LABEL4", "FACTION_STANDING_LABEL5", "FACTION_STANDING_LABEL6",
    "FACTION_STANDING_LABEL7", "FACTION_STANDING_LABEL8",
}
