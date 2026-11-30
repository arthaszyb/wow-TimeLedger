-- Zones tab: leveling route and a sortable table of zones
-- (time, effective share, XP per hour, deaths, level range).
local _, ns = ...
local U, UI, A, L = ns.U, ns.UI, ns.A, ns.L
local max, min = math.max, math.min
local format, sort = string.format, table.sort

local ROWS, ROW_H = 13, 20
local TOP = -140
local V = { rows = {}, heads = {} }
local sortKey, sortDesc, offset = "t", true, 0
local zones = {}

-- column layout: key, label, x, width, justify
local COLS = {
    { key = "name", x = 16, w = 196, j = "LEFT" },
    { key = "lv", x = 214, w = 70, j = "RIGHT" },
    { key = "t", x = 290, w = 80, j = "RIGHT" },
    { key = "eff", x = 376, w = 84, j = "RIGHT" },
    { key = "xph", x = 466, w = 96, j = "RIGHT" },
    { key = "d", x = 568, w = 110, j = "RIGHT" },
}

local function SortValue(e, key)
    if key == "name" then return UI.MapName(e.id) end
    if key == "lv" then return e.from end
    if key == "eff" then return e.effShare or -1 end
    if key == "xph" then return e.xph or -1 end
    return e[key] or 0
end

local function ZoneTip(row)
    local e = row.zone
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(UI.MapName(e.id))
    GameTooltip:AddDoubleLine(L.total, U.Fmt(e.t), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(L.zLevels, e.from == e.to and tostring(e.from) or (e.from .. "-" .. e.to), 1, 1, 1, 1, 1, 1)
    if e.detail > 0 then
        for _, st in ipairs(U.STATES) do
            local v = e.s[st] or 0
            if v > 0 then
                local c = UI.TipColor(st)
                GameTooltip:AddDoubleLine(L[st], format("%s  %d%%", U.Fmt(v), U.Pct(v, e.detail)), c[1], c[2], c[3], 1, 1, 1)
            end
        end
    else
        GameTooltip:AddLine(L.zNoDetail, 0.7, 0.7, 0.72, true)
    end
    if e.xph then GameTooltip:AddDoubleLine(L.xph, U.FmtNum(e.xph), 1, 1, 1, 1, 1, 1) end
    if e.d > 0 then GameTooltip:AddDoubleLine(L.deaths, tostring(e.d), 1, 1, 1, 1, 1, 1) end
    GameTooltip:Show()
end

local function Build(page)
    local h = UI.Text(page, "GameFontNormal"); h:SetPoint("TOPLEFT", 16, -42); h:SetText(L.zRoute)
    V.route = UI.Text(page, "GameFontHighlightSmall", "LEFT", 668, true)
    V.route:SetPoint("TOPLEFT", 16, -62)
    V.route:SetMaxLines(3)
    V.conc = UI.Text(page, "GameFontHighlightSmall", "LEFT", 668)
    V.conc:SetPoint("TOPLEFT", 16, -104)
    V.conc:SetTextColor(unpack(UI.MUTED))

    for _, col in ipairs(COLS) do
        local b = CreateFrame("Button", nil, page)
        b:SetSize(col.w, 18)
        b:SetPoint("TOPLEFT", col.x, TOP + 20)
        b.label = UI.Text(b, "GameFontNormalSmall", col.j, col.w)
        b.label:SetPoint(col.j, 0, 0)
        b.label:SetText(L["zCol_" .. col.key])
        b:SetScript("OnClick", function()
            if sortKey == col.key then sortDesc = not sortDesc
            else sortKey, sortDesc = col.key, col.key ~= "name" and col.key ~= "lv" end
            UI.Refresh()
        end)
        V.heads[col.key] = b
    end
    UI.Hline(page, 12, TOP, 676, 0.2)

    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, page)
        r:SetSize(676, ROW_H)
        r:SetPoint("TOPLEFT", 12, TOP - 2 - (i - 1) * ROW_H)
        r:SetHighlightTexture(UI.WHITE)
        r:GetHighlightTexture():SetVertexColor(UI.SHADE[1], UI.SHADE[2], UI.SHADE[3], 0.10)
        r:SetScript("OnEnter", ZoneTip)
        r:SetScript("OnLeave", UI.HideTip)
        r.cells = {}
        for _, col in ipairs(COLS) do
            local fs = UI.Text(r, "GameFontHighlightSmall", col.j, col.w)
            fs:SetPoint("LEFT", col.x - 12, 0)
            r.cells[col.key] = fs
        end
        r.bar = UI.Rect(r, UI.EFF[1], UI.EFF[2], UI.EFF[3], 0.14, "BACKGROUND")
        r.bar:SetPoint("LEFT", 0, 0)
        r.bar:SetHeight(ROW_H - 4)
        V.rows[i] = r
    end
    V.empty = UI.Text(page, "GameFontHighlightSmall", "LEFT", 660, true)
    V.empty:SetPoint("TOPLEFT", 16, TOP - 10)
    V.empty:SetTextColor(unpack(UI.MUTED))
    V.empty:SetText(L.noData)
    V.foot = UI.Text(page, "GameFontHighlightSmall", "LEFT", 668, true)
    V.foot:SetPoint("TOPLEFT", 16, TOP - 6 - ROWS * ROW_H)
    V.foot:SetTextColor(unpack(UI.MUTED))
    V.foot:SetText(L.zFoot)
end

local function Refresh()
    local c = UI.Ctx()
    -- route
    local segs = A.Route(c)
    local parts = {}
    for _, s in ipairs(segs) do
        local lv = s.from == s.to and tostring(s.from) or (s.from .. "-" .. s.to)
        parts[#parts + 1] = format("%s %s", lv, UI.MapName(s.map))
    end
    V.route:SetText(#parts > 0 and table.concat(parts, "  >  ") or L.noData)
    local share, n = A.Concentration(UI.Get("totals"), 3)
    V.conc:SetText(n > 3 and format(L.zConc, n, U.Pct(share, 1)) or "")

    -- table
    zones = UI.Get("zones")
    local list = {}
    for _, e in ipairs(zones) do if e.id ~= 0 or e.t > 0 then list[#list + 1] = e end end
    sort(list, function(a, b)
        local va, vb = SortValue(a, sortKey), SortValue(b, sortKey)
        if va == vb then return a.t > b.t end
        if sortDesc then return va > vb end
        return va < vb
    end)
    offset = max(0, min(offset, max(0, #list - ROWS)))
    local topT = 1
    for _, e in ipairs(list) do topT = max(topT, e.t) end
    for _, col in ipairs(COLS) do
        local b = V.heads[col.key]
        -- the sorted column is shown in dark ink
        if sortKey == col.key then b.label:SetTextColor(unpack(UI.INK)) else b.label:SetTextColor(unpack(UI.HEAD)) end
    end
    for i = 1, ROWS do
        local r, e = V.rows[i], list[offset + i]
        if e then
            r:Show()
            r.zone = e
            r.cells.name:SetText(UI.MapName(e.id))
            r.cells.lv:SetText(e.from == e.to and tostring(e.from) or (e.from .. "-" .. e.to))
            r.cells.t:SetText(U.Fmt(e.t))
            r.cells.eff:SetText(e.effShare and (U.Pct(e.effShare, 1) .. "%") or "-")
            r.cells.xph:SetText(e.xph and U.FmtNum(e.xph) or "-")
            r.cells.d:SetText(e.detail > 0 and tostring(e.d) or "-")
            r.bar:SetWidth(max(1, 676 * e.t / topT))
        else
            r:Hide()
        end
    end
    V.empty:SetShown(#list == 0)
    V.foot:SetShown(#list > 0)
end

UI.AddTab({
    key = "zones", label = L.tabZones, Build = Build, Refresh = Refresh,
    OnWheel = function(_, delta) offset = max(0, offset - delta * 2) end,
})
