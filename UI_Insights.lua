-- Insights tab: pace and time to max level, personal records, milestones, findings in words.
local _, ns = ...
local U, UI, A, L = ns.U, ns.UI, ns.A, ns.L
local format = string.format

local V = { rec = {}, ms = {}, find = {} }
local MAX_FINDINGS = 9
local RECORDS = { "fastest", "slowest", "bestEff", "xph", "deaths", "session" }

local function Build(page)
    local XL, XR = 16, 364
    local h = UI.Text(page, "GameFontNormal"); h:SetPoint("TOPLEFT", XL, -42); h:SetText(L.insPace)
    V.eta = UI.Text(page, "GameFontNormalLarge", "LEFT", 330); V.eta:SetPoint("TOPLEFT", XL, -64)
    V.eta:SetTextColor(1, 1, 1)
    V.etaSub = UI.Text(page, "GameFontHighlightSmall", "LEFT", 330); V.etaSub:SetPoint("TOPLEFT", XL, -88)
    V.etaSub:SetTextColor(unpack(UI.MUTED))
    V.pace1 = UI.Text(page, "GameFontHighlightSmall", "LEFT", 330); V.pace1:SetPoint("TOPLEFT", XL, -112)
    V.pace2 = UI.Text(page, "GameFontHighlightSmall", "LEFT", 330); V.pace2:SetPoint("TOPLEFT", XL, -128)
    V.pace3 = UI.Text(page, "GameFontHighlightSmall", "LEFT", 330, true); V.pace3:SetPoint("TOPLEFT", XL, -144)
    V.pace3:SetTextColor(unpack(UI.MUTED))

    local div = UI.Rect(page, 1, 1, 1, 0.1)
    div:SetPoint("TOPLEFT", XR - 12, -40)
    div:SetSize(1, 200)

    local hr = UI.Text(page, "GameFontNormal"); hr:SetPoint("TOPLEFT", XR, -42); hr:SetText(L.insRecords)
    for i, key in ipairs(RECORDS) do
        local row = CreateFrame("Frame", nil, page)
        row:SetSize(320, 16)
        row:SetPoint("TOPLEFT", XR, -60 - (i - 1) * 16)
        row:EnableMouse(true)
        row:SetScript("OnEnter", UI.LevelTip)
        row:SetScript("OnLeave", UI.HideTip)
        row.name = UI.Text(row, "GameFontHighlightSmall", "LEFT", 150)
        row.name:SetPoint("LEFT", 0, 0)
        row.name:SetText(L["rec_" .. key])
        row.name:SetTextColor(unpack(UI.MUTED))
        row.val = UI.Text(row, "GameFontHighlightSmall", "RIGHT", 168)
        row.val:SetPoint("RIGHT", 0, 0)
        V.rec[key] = row
    end

    local hm = UI.Text(page, "GameFontNormal"); hm:SetPoint("TOPLEFT", XR, -162); hm:SetText(L.insMilestones)
    for i = 1, 4 do
        local y = -180 - (i - 1) * 16
        local m = {}
        m.name = UI.Text(page, "GameFontHighlightSmall", "LEFT", 150)
        m.name:SetPoint("TOPLEFT", XR, y)
        m.name:SetTextColor(unpack(UI.MUTED))
        m.bar = UI.ShareBar(page, 60, 8, unpack(UI.EFF))
        m.bar:SetPoint("TOPLEFT", XR + 154, y - 3)
        m.val = UI.Text(page, "GameFontHighlightSmall", "RIGHT", 100)
        m.val:SetPoint("TOPLEFT", XR + 220, y)
        V.ms[i] = m
    end

    UI.Hline(page, 14, -252, 672, 0.1)
    local hf = UI.Text(page, "GameFontNormal"); hf:SetPoint("TOPLEFT", XL, -262); hf:SetText(L.insFindings)
    local prev
    for i = 1, MAX_FINDINGS do
        local dot = UI.Rect(page, UI.EFF[1], UI.EFF[2], UI.EFF[3], 0.9)
        dot:SetSize(4, 4)
        local fs = UI.Text(page, "GameFontHighlightSmall", "LEFT", 654, true)
        if prev then fs:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -5)
        else fs:SetPoint("TOPLEFT", XL + 12, -282) end
        dot:SetPoint("TOPRIGHT", fs, "TOPLEFT", -6, -4)
        V.find[i] = { fs = fs, dot = dot }
        prev = fs
    end
    V.none = UI.Text(page, "GameFontHighlightSmall", "LEFT", 660, true)
    V.none:SetPoint("TOPLEFT", XL, -282)
    V.none:SetTextColor(unpack(UI.MUTED))
    V.none:SetText(L.noInsights)
end

local function Refresh()
    local c = UI.Ctx()
    local levels = UI.Get("levels")
    local trend = UI.Get("trend")
    local tot = UI.Get("totals")

    -- pace
    local eta = A.ETA(c, levels)
    if eta and eta.reached then
        local total = 0
        for lv, rec in pairs(c.db.lv) do if lv < c.maxLevel then total = total + rec.t + (rec.p or 0) end end
        V.eta:SetText(format(L.etaReached, c.maxLevel))
        V.etaSub:SetText(format(L.etaReachedSub, U.FmtLong(total)))
    elseif eta then
        local lo, hi = U.FmtLong(eta.low), U.FmtLong(eta.high)
        V.eta:SetText(format(L.etaRange, lo == hi and lo or (lo .. " - " .. hi), eta.target))
        V.etaSub:SetText(eta.days and format(L.etaDays, math.ceil(eta.days), U.FmtLong(eta.perDay)) or L.etaNoDays)
    else
        V.eta:SetText(L.etaUnknown)
        V.etaSub:SetText(format(L.etaNeed, A.MIN_TREND_LEVELS))
    end
    if eta and eta.recentAvg then
        V.pace1:SetText(format(L.paceRecent, U.Fmt(eta.recentAvg), eta.recentN))
    else
        V.pace1:SetText("")
    end
    V.pace2:SetText(trend and format(trend.growth >= 0 and L.paceGrowthUp or L.paceGrowthDown, U.Pct(math.abs(trend.growth), 1)) or "")
    V.pace3:SetText((eta and not eta.reached) and L.paceNote or "")

    -- records
    local r = A.Records(c, levels)
    local function set(key, text, lv)
        local row = V.rec[key]
        row.val:SetText(text or "-")
        row.key = lv
    end
    set("fastest", r.fastest and format("%s  %s", UI.LevelLabel(r.fastest.lv), U.Fmt(r.fastest.v)), r.fastest and r.fastest.lv)
    set("slowest", r.slowest and format("%s  %s", UI.LevelLabel(r.slowest.lv), U.Fmt(r.slowest.v)), r.slowest and r.slowest.lv)
    set("bestEff", r.bestEff and format("%s  %d%%", UI.LevelLabel(r.bestEff.lv), U.Pct(r.bestEff.v, 1)), r.bestEff and r.bestEff.lv)
    set("xph", r.xph and format("%s  %s", UI.LevelLabel(r.xph.lv), U.FmtNum(r.xph.v)), r.xph and r.xph.lv)
    set("deaths", r.deaths and format("%s  %d", UI.LevelLabel(r.deaths.lv), r.deaths.v), r.deaths and r.deaths.lv)
    set("session", r.session and U.Fmt(r.session.v), nil)

    -- milestones
    for i, m in ipairs(A.Milestones(c, tot)) do
        local row = V.ms[i]
        row.name:SetText(L["ms_" .. m.key])
        local unit = m.key == "deaths" and "" or "h"
        local cur = m.key == "deaths" and tostring(m.value) or format("%.1fh", m.value)
        if m.next then
            row.val:SetText(format("%s / %d%s", cur, m.next, unit))
            row.bar:SetShown(true)
            row.bar:SetValue(m.progress)
        else
            row.val:SetText(cur)
            row.bar:SetShown(true)
            row.bar:SetValue(1)
        end
    end

    -- findings
    local list = A.Findings(c, L, c.db.maps)
    for i = 1, MAX_FINDINGS do
        local f = V.find[i]
        local s = list[i]
        f.fs:SetText(s or "")
        f.fs:SetShown(s ~= nil)
        f.dot:SetShown(s ~= nil)
    end
    V.none:SetShown(#list == 0)
end

UI.AddTab({ key = "insights", label = L.tabInsights, Build = Build, Refresh = Refresh })
