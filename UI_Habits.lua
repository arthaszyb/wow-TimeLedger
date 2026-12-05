-- Habits tab: when you play (weekday x hour heatmap), sessions, solo / group / instance,
-- mount, rested XP, XP sources and deaths.
local _, ns = ...
local U, UI, A, L = ns.U, ns.UI, ns.A, ns.L
local floor = math.floor
local format = string.format

local CW, CH, GAP = 20, 13, 1
local GX, GY = 56, -64
local V = { cells = {}, sess = {}, ctx = {}, other = {} }
-- display order Monday..Sunday; values are date("*t").wday - 1 (0 = Sunday)
local DAY_ORDER = { 1, 2, 3, 4, 5, 6, 0 }

local function CellTip(cell)
    if not cell.idx then return end
    local db = UI.Ctx().db
    local c = db.heat[cell.idx]
    local day = L.days[floor(cell.idx / 24) + 1]
    local hour = cell.idx % 24
    GameTooltip:SetOwner(cell, "ANCHOR_RIGHT")
    GameTooltip:AddLine(format("%s %02d:00-%02d:00", day, hour, (hour + 1) % 24))
    GameTooltip:AddDoubleLine(L.total, U.Fmt(c and c.t or 0), 1, 1, 1, 1, 1, 1)
    if c and (c.xp or 0) > 0 and (c.t or 0) >= A.MIN_RATE_MS then
        GameTooltip:AddDoubleLine(L.xph, U.FmtNum(c.xp / (c.t / U.HOUR)), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:Show()
end

local function Pair(page, x, y, labelW, valW)
    local name = UI.Text(page, "GameFontHighlightSmall", "LEFT", labelW)
    name:SetPoint("TOPLEFT", x, y)
    name:SetTextColor(unpack(UI.MUTED))
    local val = UI.Text(page, "GameFontHighlightSmall", "RIGHT", valW)
    val:SetPoint("TOPLEFT", x + labelW, y)
    return name, val
end

local function Build(page)
    local h = UI.Text(page, "GameFontNormal"); h:SetPoint("TOPLEFT", 16, -42); h:SetText(L.hWhen)
    for row, wd in ipairs(DAY_ORDER) do
        local y = GY - (row - 1) * (CH + GAP)
        local dl = UI.Text(page, "GameFontHighlightSmall", "RIGHT", 36)
        dl:SetPoint("TOPLEFT", GX - 42, y)
        dl:SetText(L.days[wd + 1])
        dl:SetTextColor(unpack(UI.MUTED))
        for hour = 0, 23 do
            local cell = CreateFrame("Frame", nil, page)
            cell:SetSize(CW, CH)
            cell:SetPoint("TOPLEFT", GX + hour * (CW + GAP), y)
            cell:EnableMouse(true)
            cell:SetScript("OnEnter", CellTip)
            cell:SetScript("OnLeave", UI.HideTip)
            cell.bg = UI.Shade(cell, 0.07)
            cell.bg:SetAllPoints(cell)
            cell.fg = UI.Rect(cell, UI.EFF[1], UI.EFF[2], UI.EFF[3], 1)
            cell.fg:SetAllPoints(cell)
            cell.idx = wd * 24 + hour
            V.cells[#V.cells + 1] = cell
        end
    end
    for hour = 0, 21, 3 do
        local hl = UI.Text(page, "GameFontHighlightSmall", "LEFT", 30)
        hl:SetPoint("TOPLEFT", GX + hour * (CW + GAP), GY - 7 * (CH + GAP) - 3)
        hl:SetText(format("%02d", hour))
        hl:SetTextColor(unpack(UI.MUTED))
    end
    local SX = GX + 24 * (CW + GAP) + 14
    local function Stat(y, label)
        local name, val = Pair(page, SX, y, 110, 0)
        val:ClearAllPoints(); val:SetPoint("TOPLEFT", SX, y - 15); val:SetWidth(110)
        val:SetJustifyH("LEFT")
        name:SetText(label)
        return name, val
    end
    V.dayName, V.day = Stat(-62, L.hPeakDay)
    V.peakName, V.peak = Stat(-96, L.hPeak)
    V.bestName, V.best = Stat(-130, L.hBest)
    V.empty = UI.Text(page, "GameFontHighlightSmall", "LEFT", 110, true)
    V.empty:SetPoint("TOPLEFT", SX, -64)
    V.empty:SetTextColor(unpack(UI.MUTED))
    V.empty:SetText(L.noData)

    UI.Hline(page, 14, -186, 672, 0.1)
    -- sessions
    local hs = UI.Text(page, "GameFontNormal"); hs:SetPoint("TOPLEFT", 16, -196); hs:SetText(L.hSessions)
    for i, key in ipairs({ "n", "avg", "perDay", "levelsPer" }) do
        local name, val = Pair(page, 16, -216 - (i - 1) * 17, 200, 110)
        name:SetText(L["hS_" .. key])
        V.sess[key] = val
        if key == "perDay" then V.perDayName = name end
    end
    -- solo / group / instance
    local hc = UI.Text(page, "GameFontNormal"); hc:SetPoint("TOPLEFT", 364, -196); hc:SetText(L.hContexts)
    local hx = UI.Text(page, "GameFontNormalSmall", "RIGHT", 90); hx:SetPoint("TOPLEFT", 594, -198); hx:SetText(L.xph)
    for i, key in ipairs(U.CONTEXTS) do
        local y = -216 - (i - 1) * 17
        local row = {}
        row.name = UI.Text(page, "GameFontHighlightSmall", "LEFT", 90)
        row.name:SetPoint("TOPLEFT", 364, y)
        row.name:SetText(L["ctx_" .. key])
        row.name:SetTextColor(unpack(UI.MUTED))
        row.bar = UI.ShareBar(page, 90, 9, unpack(UI.EFF))
        row.bar:SetPoint("TOPLEFT", 458, y - 2)
        row.pct = UI.Text(page, "GameFontHighlightSmall", "RIGHT", 40)
        row.pct:SetPoint("TOPLEFT", 550, y)
        row.xph = UI.Text(page, "GameFontHighlightSmall", "RIGHT", 90)
        row.xph:SetPoint("TOPLEFT", 594, y)
        V.ctx[key] = row
    end

    UI.Hline(page, 14, -292, 672, 0.1)
    local ho = UI.Text(page, "GameFontNormal"); ho:SetPoint("TOPLEFT", 16, -302); ho:SetText(L.hMore)
    for i, key in ipairs({ "sources", "rested", "mount", "deaths" }) do
        local name, val = Pair(page, 16, -322 - (i - 1) * 18, 150, 0)
        name:SetText(L["hO_" .. key])
        val:ClearAllPoints()
        val:SetPoint("TOPLEFT", 170, -322 - (i - 1) * 18)
        val:SetWidth(514)
        val:SetJustifyH("LEFT")
        V.other[key] = val
    end
    V.foot = UI.Text(page, "GameFontHighlightSmall", "LEFT", 668, true)
    V.foot:SetPoint("TOPLEFT", 16, -404)
    V.foot:SetTextColor(unpack(UI.MUTED))
    V.foot:SetText(L.hFoot)
end

local function BlockText(b) return format("%02d:00-%02d:00", b * 3, b * 3 + 3) end

local function Refresh()
    local c = UI.Ctx()
    local tot = UI.Get("totals")
    local heat = A.Heat(c)
    for _, cell in ipairs(V.cells) do
        local v = heat.grid[cell.idx] or 0
        if v > 0 and heat.max > 0 then
            cell.fg:SetAlpha(0.15 + 0.85 * v / heat.max)
            cell.fg:Show()
        else
            cell.fg:Hide()
        end
    end
    local hasHeat = heat.total > 0
    V.empty:SetShown(not hasHeat)
    for _, o in ipairs({ V.dayName, V.day, V.peakName, V.peak, V.bestName, V.best }) do o:SetShown(hasHeat) end
    V.day:SetText(heat.topDay and L.days[heat.topDay + 1] or "-")
    V.peak:SetText(heat.peakBlock and BlockText(heat.peakBlock) or "-")
    V.best:SetText(heat.bestBlock and format("%s  %s", BlockText(heat.bestBlock.block), U.FmtNum(heat.bestBlock.rate)) or "-")

    local s = A.Sessions(c)
    V.sess.n:SetText(tostring(s.n))
    V.sess.avg:SetText(s.avg and U.Fmt(s.avg) or "-")
    V.sess.perDay:SetText(s.perDay and U.Fmt(s.perDay) or "-")
    V.perDayName:SetText(format(L.hS_perDaySpan, s.span or A.PER_DAY_WINDOW))
    V.sess.levelsPer:SetText(s.levelsPer and format("%.1f", s.levelsPer) or "-")

    local ctxs = A.Contexts(tot)
    for _, key in ipairs(U.CONTEXTS) do
        local row = V.ctx[key]
        local e
        for _, x in ipairs(ctxs or {}) do if x.key == key then e = x end end
        row.bar:SetShown(true)
        row.bar:SetValue(e and e.share or 0)
        row.pct:SetText(e and (U.Pct(e.share, 1) .. "%") or "-")
        row.xph:SetText(e and e.xph and U.FmtNum(e.xph) or "-")
    end

    local src = A.XPSources(tot)
    V.other.sources:SetText(src and format(L.hO_sourcesFmt, U.Pct(src.quest, 1), U.Pct(src.other, 1)) or "-")
    V.other.rested:SetText(src and format(L.hO_restedFmt, U.Pct(src.rested, 1)) or "-")
    local m = A.Mount(c, UI.Get("levels"))
    if m then
        local txt = format(L.hO_mountFrom, m.lv)
        if m.before then txt = txt .. format(L.hO_mountShift, U.Pct(m.before, 1), U.Pct(m.after, 1)) end
        if m.mountedShare then txt = txt .. format(L.hO_mountShare, U.Pct(m.mountedShare, 1)) end
        V.other.mount:SetText(txt)
    else
        V.other.mount:SetText(L.hO_mountNone)
    end
    local d = A.Deaths(c, UI.Get("zones"))
    if d then
        local txt = format(L.hO_deathsFmt, d.n)
        if d.avgDead then txt = txt .. format(L.hO_deathsAvg, U.FmtShort(d.avgDead)) end
        if d.worst then txt = txt .. format(L.hO_deathsWorst, UI.MapName(d.worst.id), d.worst.d) end
        if c.db.hc then txt = txt .. L.hO_hardcore end
        V.other.deaths:SetText(txt)
    else
        V.other.deaths:SetText("-")
    end
end

UI.AddTab({ key = "habits", label = L.tabHabits, Build = Build, Refresh = Refresh })
