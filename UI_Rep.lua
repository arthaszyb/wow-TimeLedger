-- Reputation: every faction with its standing, recent gains, gain per hour played
-- and the played time to the next standing and to Exalted at that pace.
local _, ns = ...
local U, UI, L = ns.U, ns.UI, ns.L
local max = math.max
local format = string.format

local V = {}

local COLS = {
    { key = "name", x = 4, w = 200, j = "LEFT", label = L.rCol_name },
    { key = "standing", x = 208, w = 84, j = "LEFT", label = L.rCol_standing },
    { key = "prog", x = 296, w = 120, j = "RIGHT", bar = 76, label = L.rCol_prog },
    { key = "recent", x = 420, w = 64, j = "RIGHT", label = L.rCol_recent },
    { key = "rate", x = 488, w = 60, j = "RIGHT", label = L.rCol_rate },
    { key = "next", x = 552, w = 58, j = "RIGHT", label = L.rCol_next },
    { key = "exalted", x = 614, w = 60, j = "RIGHT", label = L.rCol_exalted },
}

local function Tip(row)
    local e = row.entry
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(e.name or tostring(e.id))
    local standing = UI.Reaction(e.r)
    if e.lo and e.hi and e.hi > e.lo then
        standing = format("%s  %s / %s", standing, U.FmtNum(e.v - e.lo), U.FmtNum(e.hi - e.lo))
    end
    GameTooltip:AddDoubleLine(L.rCol_standing, standing, 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(L.rTipTotal, U.FmtNum(e.g), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(L.rTipRecent, U.FmtNum(e.recent), 1, 1, 1, 1, 1, 1)
    if e.rate.perHour then GameTooltip:AddDoubleLine(L.rTipRate, U.FmtNum(e.rate.perHour), 1, 1, 1, 1, 1, 1) end
    if (e.r or 0) < 8 then
        UI.EtaTip(L.rTipNext, e.next)
        UI.EtaTip(L.rTipExalted, e.exalted)
    end
    if e.top then
        GameTooltip:AddDoubleLine(L.rTipTop, format("%s  %d%%", UI.MapName(e.top.key), U.Pct(e.top.share, 1)), 1, 1, 1, 1, 1, 1)
    end
    if e.byAct then
        local total = ns.AD.Sum(e.byAct)
        for _, act in ipairs(ns.D.ACTS) do
            local v = e.byAct[act] or 0
            if v > 0 then
                GameTooltip:AddDoubleLine("  " .. UI.ActName(act), format("%s  %d%%", U.FmtNum(v), U.Pct(v, total)),
                    0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
            end
        end
    end
    if e.legacy then GameTooltip:AddLine(L.rTipLegacy, 1, 0.82, 0.3, true) end
    GameTooltip:Show()
end

local function Build(page)
    V.summary = UI.Text(page, "GameFontNormal", "LEFT", 668)
    V.summary:SetPoint("TOPLEFT", 16, -42)
    V.table = UI.Table(page, { top = -86, rows = 19, cols = COLS, onEnter = Tip })
    V.empty = UI.Muted(page, 16, -96, 660, true)
    V.empty:SetText(L.rNoFactions)
end

local function Refresh()
    local res = UI.Get("rep")
    if res.recentTotal > 0 then
        V.summary:SetText(format(L.rSummary, ns.AD.WINDOW, U.FmtNum(res.recentTotal), res.recentFactions,
            res.rate.perHour and U.FmtNum(res.rate.perHour) or "-"))
    else
        V.summary:SetText(format(L.rNone, ns.AD.WINDOW))
    end
    local topRecent = 1
    for _, e in ipairs(res.list) do topRecent = max(topRecent, e.recent) end
    V.table:Fill(res.list, function(r, e)
        local c = r.cells
        c.name:SetText(e.name or tostring(e.id))
        if e.legacy then c.name:SetTextColor(unpack(UI.EFF)) end
        c.standing:SetText(UI.Reaction(e.r))
        if (e.r or 0) >= 8 then c.standing:SetTextColor(unpack(UI.CUR)) end
        if e.prog then
            r.minis.prog:SetValue(e.prog)
            c.prog:SetText(U.Pct(e.prog, 1) .. "%")
        else
            r.minis.prog:SetShown(false)
            c.prog:SetText("-")
        end
        c.recent:SetText(e.recent > 0 and U.FmtNum(e.recent) or "-")
        c.rate:SetText(e.rate.perHour and U.FmtNum(e.rate.perHour) or "-")
        local maxed = (e.r or 0) >= 8
        c["next"]:SetText(maxed and "" or UI.EtaText(e["next"]))
        c.exalted:SetText(maxed and L.done or UI.EtaText(e.exalted))
        r:SetBar(e.recent / topRecent)
    end)
    V.empty:SetShown(#res.list == 0)
    V.table:SetShown(#res.list > 0)
end

UI.AddTab({
    key = "rep", topic = "rep", label = L.topicRep, Build = Build, Refresh = Refresh,
    OnWheel = function(_, delta) V.table:Wheel(delta) end,
})
