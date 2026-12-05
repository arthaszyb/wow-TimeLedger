-- Events and slash commands.
local ADDON, ns = ...
local T, D, UI, L = ns.T, ns.D, ns.UI, ns.L

function ns.Print(msg)
    print("|cff66ccff" .. L.title .. "|r " .. msg)
end

local function SafeRefresh()
    ns.S.Invalidate()
    local ok, err = pcall(UI.Refresh)
    if not ok then T.Report(err) end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
local handlers = {
    PLAYER_REGEN_DISABLED = T.OnCombatStart,
    PLAYER_REGEN_ENABLED = T.OnCombatEnd,
    PLAYER_LEAVING_WORLD = T.OnLeavingWorld,
    PLAYER_ENTERING_WORLD = T.OnEnteringWorld,
    PLAYER_LOGOUT = T.OnLogout,
    PLAYER_LEVEL_UP = function(newLevel) T.OnLevelUp(newLevel); SafeRefresh() end,
    PLAYER_XP_UPDATE = function(unit) if unit == nil or unit == "player" then T.OnXP() end end,
    QUEST_TURNED_IN = function(_, xpReward) T.OnQuestTurnedIn(xpReward) end,
    PLAYER_DEAD = T.OnDeath,
    TIME_PLAYED_MSG = function(total, level) if T.OnTimePlayed(total, level) then SafeRefresh() end end,
    -- domain ledgers (Ledger.lua)
    ZONE_CHANGED_NEW_AREA = D.CheckInstance,
    UPDATE_FACTION = D.OnFactionEvent,
    CHAT_MSG_COMBAT_FACTION_CHANGE = D.OnFactionEvent,
    SKILL_LINES_CHANGED = D.OnSkillEvent,
    TRADE_SKILL_SHOW = D.OnCraftShow,
    TRADE_SKILL_CLOSE = D.OnCraftClose,
    CURRENCY_DISPLAY_UPDATE = D.OnCurrency,
    PLAYER_PVP_KILLS_CHANGED = D.OnPvPKills,
    UPDATE_BATTLEFIELD_STATUS = D.OnBattlefieldStatus,
    UPDATE_BATTLEFIELD_SCORE = D.CheckWinner,
    ENCOUNTER_START = D.OnEncounterStart,
    ENCOUNTER_END = D.OnEncounterEnd,
    PLAYER_MONEY = D.OnMoney,
    PLAYER_INTERACTION_MANAGER_FRAME_SHOW = D.OnInteractionShow,
    PLAYER_INTERACTION_MANAGER_FRAME_HIDE = D.OnInteractionHide,
    LOOT_OPENED = D.OnLootOpened,
    LOOT_CLOSED = D.OnLootClosed,
    CHAT_MSG_MONEY = D.OnMoneyLooted,
}

ev:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        T.Init()
        UI.Build()
        T.onSample = UI.Refresh
        -- an event this client does not know must not stop the others from registering
        for name in pairs(handlers) do pcall(ev.RegisterEvent, ev, name) end
        return
    end
    local h = handlers[event]
    if h then
        local ok, err = pcall(h, ...)
        if not ok then T.Report(err) end
    end
end)

-- slash words: pages and topics (true = the word itself), and a few aliases
local TABS = {
    overview = true, charts = true, chart = "charts", insights = true, zones = true, habits = true, alts = true,
    dungeons = true, dungeon = "dungeons",
    level = true, leveling = "level", rep = true, reputation = "rep", honor = true, pvp = "honor",
    prof = true, professions = "prof", profession = "prof", combat = true, endgame = "combat",
    week = true, inst = true, instances = "inst", gold = true, money = "gold",
}

SLASH_TIMELEDGER1 = "/tl"
SLASH_TIMELEDGER2 = "/timeledger"
SlashCmdList["TIMELEDGER"] = function(msg)
    msg = strtrim(strlower(msg or "")):gsub("%s+", " ")
    local tab = TABS[msg]
    if msg == "" then
        UI.ToggleWindow()
    elseif tab then
        UI.Show(tab == true and msg or tab)
    elseif msg == "reset confirm" then
        T.Reset()
        ns.Print(L.resetDone)
        SafeRefresh()
    elseif msg == "reset" then
        ns.Print(L.resetAsk)
    elseif msg == "export" then
        UI.ShowSync("export")
    elseif msg == "import" or msg == "sync" then
        UI.ShowSync(msg == "import" and "import" or nil)
    elseif msg == "import clear confirm" then
        local n = ns.S.ClearImported(select(1, T.DB()))
        ns.Print(string.format(L.syncCleared, n))
        T.UpdateAccount()
        SafeRefresh()
    elseif msg == "import clear" then
        ns.Print(L.syncClearAsk)
    elseif msg == "check" then
        T.CheckPlayed()
    elseif msg:match("^interval") then
        local n = tonumber(msg:match("^interval%s+(%d+)"))
        if n then
            ns.Print(string.format(L.intervalSet, T.SetInterval(n)))
        else
            ns.Print(string.format(L.intervalCur, T.GetInterval(), T.MIN_INTERVAL, T.MAX_INTERVAL))
        end
    else
        for _, line in ipairs(L.help) do ns.Print(line) end
    end
end

ns.ADDON = ADDON
