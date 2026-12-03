-- Professions: skill, recent skill-ups per hour played, played time to the next step
-- (75 / 150 / 225 / 300) and to the cap, what each step actually cost in played time,
-- and the gold spent on training, recipes and vendor supplies.
local _, ns = ...
local U, UI, L = ns.U, ns.UI, ns.L
local max = math.max
local format = string.format

local V = {}

local function Money(c) return U.FmtMoney(c, L) end

local COLS = {
    { key = "name", x = 4, w = 170, j = "LEFT", label = L.pCol_name },
    { key = "skill", x = 178, w = 70, j = "RIGHT", label = L.pCol_skill },
    { key = "prog", x = 256, w = 120, j = "RIGHT", bar = 80, label = L.pCol_prog },
    { key = "recent", x = 380, w = 60, j = "RIGHT", label = L.pCol_recent },
    { key = "rate", x = 444, w = 64, j = "RIGHT", label = L.pCol_rate },
    { key = "step", x = 512, w = 80, j = "RIGHT", label = L.pCol_step },
    { key = "max", x = 596, w = 78, j = "RIGHT", label = L.pCol_max },
}

local COST_COLS = {
    { key = "name", x = 4, w = 110, j = "LEFT", label = L.pCol_name },
    { key = "steps", x = 116, w = 338, j = "LEFT", label = L.pCol_steps },
    { key = "tr", x = 458, w = 70, j = "RIGHT", label = L.pCol_tr },
    { key = "rc", x = 532, w = 70, j = "RIGHT", label = L.pCol_rc },
    { key = "sp", x = 606, w = 68, j = "RIGHT", label = L.pCol_sp },
}

local function Rate(v)
    if not v then return "-" end
    return v >= 10 and format("%d", v + 0.5) or format("%.1f", v)
end

local function Tip(row)
    local e = row.entry
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(e.name or tostring(e.id))
    GameTooltip:AddDoubleLine(L.pCol_skill, e.mx and (e.r .. " / " .. e.mx) or tostring(e.r), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(L.pCol_recent, tostring(e.recent), 1, 1, 1, 1, 1, 1)
    if e.step then UI.EtaTip(L.pCol_step .. " " .. e.step, e.stepEta) end
    if e.mx and e.mx > e.r then UI.EtaTip(L.pCol_max .. " " .. e.mx, e.maxEta) end
    for _, c in ipairs(e.costs) do
        GameTooltip:AddDoubleLine(c.from .. " - " .. c.to, U.FmtLong(c.ms), 0.8, 0.8, 0.8, 1, 1, 1)
    end
    local g = e.gold
    if g and g.total > 0 then
        GameTooltip:AddDoubleLine(L.pGoldTotal, Money(g.total), 1, 1, 1, 1, 1, 1)
        if g.perPt then GameTooltip:AddDoubleLine(L.pGoldPerPt, Money(g.perPt), 1, 1, 1, 1, 1, 1) end
        if g.at then GameTooltip:AddLine(format(L.pGoldSince, UI.Date(g.at)), 0.7, 0.7, 0.7) end
    end
    GameTooltip:Show()
end

local function GoldCell(fs, c)
    fs:SetText(c > 0 and Money(c) or "-")
end

local function Build(page)
    V.summary = UI.Text(page, "GameFontNormal", "LEFT", 668)
    V.summary:SetPoint("TOPLEFT", 16, -42)
    V.table = UI.Table(page, { top = -86, rows = 6, cols = COLS, onEnter = Tip })
    V.empty = UI.Muted(page, 16, -96, 660, true)
    V.empty:SetText(L.pNone)

    V.costHead = UI.Heading(page, 16, -222, L.pCosts)
    V.costs = UI.Table(page, { top = -260, rows = 6, cols = COST_COLS, onEnter = Tip })
    V.noCosts = UI.Muted(page, 16, -248, 660, true)
    V.noCosts:SetText(L.pNoCosts)
    V.note = UI.Muted(page, 16, -386, 660, true)
    V.craft = UI.Muted(page, 16, -420, 660)
end

local function Refresh()
    local res = UI.Get("prof")
    local total = 0
    for _, e in ipairs(res.list) do total = total + e.recent end
    local w = res.window
    local perHour = (total > 0 and w.t >= ns.AD.MIN_RATE_MS) and total / (w.t / U.HOUR) or nil
    V.summary:SetText(format(L.pSummary, ns.AD.WINDOW, total, Rate(perHour)))
    V.summary:SetShown(#res.list > 0)

    V.table:Fill(res.list, function(r, e)
        local c = r.cells
        c.name:SetText(e.name or tostring(e.id))
        if e.legacy then c.name:SetTextColor(unpack(UI.EFF)) end
        c.skill:SetText(e.mx and (e.r .. "/" .. e.mx) or tostring(e.r))
        if e.mx and e.mx > 0 then
            r.minis.prog:SetValue(e.r / e.mx)
            c.prog:SetText(U.Pct(e.r, e.mx) .. "%")
        else
            r.minis.prog:SetShown(false)
            c.prog:SetText("-")
        end
        c.recent:SetText(e.recent > 0 and tostring(e.recent) or "-")
        c.rate:SetText(Rate(e.rate.perHour))
        c.step:SetText(e.step and format("%d: %s", e.step, UI.EtaText(e.stepEta)) or "-")
        c.max:SetText((e.mx and e.mx > e.r) and UI.EtaText(e.maxEta) or L.done)
    end)
    V.empty:SetShown(#res.list == 0)
    V.table:SetShown(#res.list > 0)

    -- played time per step and gold, one row per profession that has either
    local rows = {}
    for _, e in ipairs(res.list) do
        if #e.costs > 0 or (e.gold and e.gold.total > 0) then rows[#rows + 1] = e end
    end
    V.costs:Fill(rows, function(r, e)
        local c = r.cells
        c.name:SetText(e.name or tostring(e.id))
        local parts = {}
        for _, x in ipairs(e.costs) do parts[#parts + 1] = format("%d-%d %s", x.from, x.to, U.FmtLong(x.ms)) end
        c.steps:SetText(#parts > 0 and table.concat(parts, "   ") or "-")
        local g = e.gold or { tr = 0, rc = 0, sp = 0 }
        GoldCell(c.tr, g.tr); GoldCell(c.rc, g.rc); GoldCell(c.sp, g.sp)
    end)
    local any = #res.list > 0
    V.costHead:SetShown(any)
    V.costs:SetShown(any and #rows > 0)
    V.noCosts:SetShown(any and #rows == 0)
    local note = res.goldSince and format(L.pGoldNote, UI.Date(res.goldSince)) or ""
    if res.shared > 0 then note = format(L.pShared, Money(res.shared)) .. " " .. note end
    V.note:SetText(any and note or "")
    V.note:SetPoint("TOPLEFT", 16, -270 - max(#rows, 1) * UI.ROW_H)
    V.craft:SetText(res.craft > 0 and format(L.pCraft, U.FmtLong(res.craft)) or "")
    V.craft:SetPoint("TOPLEFT", 16, -304 - max(#rows, 1) * UI.ROW_H)
end

UI.AddTab({
    key = "prof", topic = "prof", label = L.topicProf, Build = Build, Refresh = Refresh,
    OnWheel = function(_, delta) V.table:Wheel(delta); V.costs:Wheel(delta) end,
})
