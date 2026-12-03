-- Professions: skill, recent skill-ups per hour played, played time to the next step
-- (75 / 150 / 225 / 300) and to the cap, and what each step actually cost.
local _, ns = ...
local U, UI, L = ns.U, ns.UI, ns.L
local max = math.max
local format = string.format

local V = { costs = {} }
local COST_LINES = 6

local COLS = {
    { key = "name", x = 4, w = 170, j = "LEFT", label = L.pCol_name },
    { key = "skill", x = 178, w = 70, j = "RIGHT", label = L.pCol_skill },
    { key = "prog", x = 256, w = 120, j = "RIGHT", bar = 80, label = L.pCol_prog },
    { key = "recent", x = 380, w = 60, j = "RIGHT", label = L.pCol_recent },
    { key = "rate", x = 444, w = 64, j = "RIGHT", label = L.pCol_rate },
    { key = "step", x = 512, w = 80, j = "RIGHT", label = L.pCol_step },
    { key = "max", x = 596, w = 78, j = "RIGHT", label = L.pCol_max },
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
    GameTooltip:Show()
end

local function Build(page)
    V.summary = UI.Text(page, "GameFontNormal", "LEFT", 668)
    V.summary:SetPoint("TOPLEFT", 16, -42)
    V.table = UI.Table(page, { top = -86, rows = 6, cols = COLS, onEnter = Tip })
    V.empty = UI.Muted(page, 16, -96, 660, true)
    V.empty:SetText(L.pNone)

    V.costHead = UI.Heading(page, 16, -222, L.pCosts)
    for i = 1, COST_LINES do
        local y = -244 - (i - 1) * 18
        local name = UI.Text(page, "GameFontHighlightSmall", "LEFT", 170)
        name:SetPoint("TOPLEFT", 16, y)
        local steps = UI.Text(page, "GameFontHighlightSmall", "LEFT", 490)
        steps:SetPoint("TOPLEFT", 190, y)
        V.costs[i] = { name = name, steps = steps }
    end
    V.noCosts = UI.Muted(page, 16, -244, 660, true)
    V.noCosts:SetText(L.pNoCosts)
    V.craft = UI.Muted(page, 16, -364, 660)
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

    -- step costs, one line per profession that has any
    local n = 0
    for _, e in ipairs(res.list) do
        if #e.costs > 0 and n < COST_LINES then
            n = n + 1
            local parts = {}
            for _, c in ipairs(e.costs) do parts[#parts + 1] = format("%d-%d  %s", c.from, c.to, U.FmtLong(c.ms)) end
            V.costs[n].name:SetText(e.name or tostring(e.id))
            V.costs[n].steps:SetText(table.concat(parts, "    "))
        end
    end
    for i = 1, COST_LINES do
        V.costs[i].name:SetShown(i <= n)
        V.costs[i].steps:SetShown(i <= n)
    end
    V.costHead:SetShown(#res.list > 0)
    V.noCosts:SetShown(#res.list > 0 and n == 0)
    V.craft:SetText(res.craft > 0 and format(L.pCraft, U.FmtLong(res.craft)) or "")
    V.craft:SetPoint("TOPLEFT", 16, -252 - max(n, 2) * 18)
end

UI.AddTab({
    key = "prof", topic = "prof", label = L.topicProf, Build = Build, Refresh = Refresh,
    OnWheel = function(_, delta) V.table:Wheel(delta) end,
})
