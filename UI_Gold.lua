-- Gold: balance and net income, where gold came from and went to, looted gold per hour
-- by activity and by zone, and the net of each of the last 14 days.
local _, ns = ...
local U, UI, L = ns.U, ns.UI, ns.L
local floor, max, abs = math.floor, math.max, math.abs
local format = string.format

local V = { inRows = {}, outRows = {}, actRows = {}, zoneRows = {}, days = {} }
local LIST_ROWS, LOOT_ROWS = 6, 5
local DAYS = 14
local CH_X, CH_TOP, CH_W, CH_H = 16, -394, 668, 66

local function Money(c) return U.FmtMoney(c, L) end

-- name, share bar and amount in one line
local function BarRow(page, x, y, nameW, barW, valW, col)
    local o = {}
    o.name = UI.Text(page, "GameFontHighlightSmall", "LEFT", nameW)
    o.name:SetPoint("TOPLEFT", x, y)
    o.bar = UI.ShareBar(page, barW, 8, col[1], col[2], col[3])
    o.bar:SetPoint("TOPLEFT", page, "TOPLEFT", x + nameW + 4, y - 2)
    o.val = UI.Text(page, "GameFontHighlightSmall", "RIGHT", valW)
    o.val:SetPoint("TOPLEFT", x + nameW + barW + 8, y)
    function o:Set(name, frac, val)
        local on = name ~= nil
        self.name:SetShown(on); self.val:SetShown(on); self.bar:SetShown(on)
        if not on then return end
        self.name:SetText(name)
        self.bar:SetValue(frac)
        self.val:SetText(val)
    end
    return o
end

local function DayTip(btn)
    local d = btn.day
    if not d then return end
    GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
    GameTooltip:AddLine(btn.dateText)
    GameTooltip:AddLine(d.has and Money(d.net) or L.noData, 1, 1, 1)
    GameTooltip:Show()
end

local function Build(page)
    local labels = { L.gBalance, L.gWeek, L.gPerHour, L.gAll }
    V.tiles = {}
    for i, label in ipairs(labels) do V.tiles[i] = UI.Tile(page, 16 + (i - 1) * 170, -42, 160, label) end

    V.inHead = UI.Heading(page, 16, -108, L.gIn)
    V.outHead = UI.Heading(page, 360, -108, L.gOut)
    for i = 1, LIST_ROWS do
        local y = -128 - (i - 1) * 17
        V.inRows[i] = BarRow(page, 16, y, 96, 140, 80, UI.CUR)
        V.outRows[i] = BarRow(page, 360, y, 96, 140, 80, UI.SLOW)
    end

    V.actHead = UI.Heading(page, 16, -240, L.gLootAct)
    V.zoneHead = UI.Heading(page, 360, -240, L.gLootZones)
    for i = 1, LOOT_ROWS do
        local y = -260 - (i - 1) * 17
        V.actRows[i] = BarRow(page, 16, y, 96, 140, 80, UI.EFF)
        V.zoneRows[i] = BarRow(page, 360, y, 136, 100, 80, UI.EFF)
    end

    V.dailyHead = UI.Heading(page, 16, -364, L.gDaily)
    V.zero = UI.Shade(page, 0.3)
    V.zero:SetSize(CH_W, 1)
    local slot = CH_W / DAYS
    for i = 1, DAYS do
        local d = {}
        d.bar = UI.Rect(page, 1, 1, 1, 1)
        d.bar:SetWidth(floor(slot * 0.6))
        d.x = CH_X + (i - 1) * slot + (slot - floor(slot * 0.6)) / 2
        d.label = UI.Text(page, "GameFontHighlightSmall", "CENTER", slot)
        d.label:SetPoint("TOPLEFT", CH_X + (i - 1) * slot, CH_TOP - CH_H - 4)
        d.label:SetTextColor(unpack(UI.MUTED))
        d.btn = CreateFrame("Button", nil, page)
        d.btn:SetSize(slot, CH_H)
        d.btn:SetPoint("TOPLEFT", CH_X + (i - 1) * slot, CH_TOP)
        d.btn:SetScript("OnEnter", DayTip)
        d.btn:SetScript("OnLeave", UI.HideTip)
        V.days[i] = d
    end
    V.empty = UI.Muted(page, 16, -108, 668, true)
    V.empty:SetText(L.gNone)
end

local function FillShares(rows, list, total, name)
    for i = 1, #rows do
        local e = list[i]
        if e then rows[i]:Set(name(e.key), e.v / max(1, list[1].v), Money(e.v)) else rows[i]:Set(nil) end
    end
    return total
end

local function Refresh()
    local c = UI.Ctx()
    local g = UI.Get("gold")
    local t = V.tiles
    t[1].value:SetText(g.balance and Money(g.balance) or "-")
    t[1].sub:SetText("")
    t[2].value:SetText(Money(g.in7 - g.out7))
    t[2].sub:SetText(format("+%s  -%s", Money(g.in7), Money(g.out7)))
    t[3].value:SetText(g.perHour and Money(g.perHour) or "-")
    t[3].sub:SetText("")
    t[4].value:SetText(Money(g.net))
    t[4].sub:SetText(format("+%s  -%s", Money(g.inTotal), Money(g.outTotal)))
    for i = 2, 4 do
        local v = (i == 2 and g.in7 - g.out7) or (i == 3 and g.perHour) or g.net
        if v and v < 0 then t[i].value:SetTextColor(unpack(UI.SLOW)) else t[i].value:SetTextColor(unpack(UI.INK)) end
    end

    local any = (g.inTotal + g.outTotal) > 0
    V.inHead:SetText(any and format("%s  %s", L.gIn, Money(g.inTotal)) or L.gIn)
    V.outHead:SetText(any and format("%s  %s", L.gOut, Money(g.outTotal)) or L.gOut)
    FillShares(V.inRows, g.income, g.inTotal, UI.SrcName)
    FillShares(V.outRows, g.expense, g.outTotal, UI.SrcName)

    local topAct, topZone = 1, 1
    for _, e in ipairs(g.lootAct) do topAct = max(topAct, e.perHour) end
    for _, e in ipairs(g.lootZones) do topZone = max(topZone, e.perHour) end
    for i = 1, LOOT_ROWS do
        local a, z = g.lootAct[i], g.lootZones[i]
        if a then V.actRows[i]:Set(UI.ActName(a.key), a.perHour / topAct, Money(a.perHour)) else V.actRows[i]:Set(nil) end
        if z then V.zoneRows[i]:Set(UI.MapName(z.map), z.perHour / topZone, Money(z.perHour)) else V.zoneRows[i]:Set(nil) end
    end
    V.actHead:SetShown(#g.lootAct > 0)
    V.zoneHead:SetShown(#g.lootZones > 0)

    -- daily net: gains up from the zero line, losses down
    local has = any or g.balance ~= nil
    local pos, neg = 0, 0
    for _, d in ipairs(g.daily) do
        if d.net > 0 then pos = max(pos, d.net) else neg = max(neg, -d.net) end
    end
    local span = pos + neg
    local zeroY = CH_TOP - (span > 0 and CH_H * pos / span or CH_H)
    V.zero:ClearAllPoints()
    V.zero:SetPoint("TOPLEFT", CH_X, zeroY)
    for i = 1, DAYS do
        local d, day = V.days[i], g.daily[i]
        d.btn.day = day
        if day and has then
            local ep = c.now - day.age * 86400
            d.btn.dateText = UI.Date(ep)
            d.label:SetText(day.age == 0 and L.gToday or UI.Date(ep))
            d.label:Show()
            local h = span > 0 and CH_H * abs(day.net) / span or 0
            if h >= 0.5 then
                local col = day.net >= 0 and UI.CUR or UI.SLOW
                d.bar:SetColorTexture(col[1], col[2], col[3], 0.85)
                d.bar:ClearAllPoints()
                if day.net >= 0 then d.bar:SetPoint("BOTTOMLEFT", d.bar:GetParent(), "TOPLEFT", d.x, zeroY)
                else d.bar:SetPoint("TOPLEFT", d.x, zeroY) end
                d.bar:SetHeight(h)
                d.bar:Show()
            else
                d.bar:Hide()
            end
            d.btn:Show()
        else
            d.bar:Hide(); d.label:Hide(); d.btn:Hide()
        end
    end

    V.empty:SetShown(not any)
    V.inHead:SetShown(any); V.outHead:SetShown(any)
    if not any then
        for i = 1, LIST_ROWS do V.inRows[i]:Set(nil); V.outRows[i]:Set(nil) end
    end
    V.dailyHead:SetShown(has)
    V.zero:SetShown(has)
end

UI.AddTab({ key = "gold", topic = "gold", label = L.topicGold, Build = Build, Refresh = Refresh })
