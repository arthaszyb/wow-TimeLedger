-- Alts tab: every character with TimeLedger, average time per completed level in
-- 10-level bands (fastest character per band highlighted), and a head-to-head.
local _, ns = ...
local U, UI, A, L = ns.U, ns.UI, ns.A, ns.L
local floor, max, min = math.floor, math.max, math.min
local format = string.format

local ROWS, ROW_H = 14, 20
local TOP = -112
local MAX_BANDS = 8
local V = { rows = {}, bandHeads = {} }
local offset = 0
local NAME_X, NAME_W = 16, 128
local LV_X, LV_W = 146, 36
local PL_X, PL_W = 184, 70
local BAND_X = 262

local function Build(page)
    local h = UI.Text(page, "GameFontNormal"); h:SetPoint("TOPLEFT", 16, -42); h:SetText(L.aTitle)
    V.h2h = UI.Text(page, "GameFontHighlightSmall", "LEFT", 668, true)
    V.h2h:SetPoint("TOPLEFT", 16, -62)
    V.sub = UI.Text(page, "GameFontHighlightSmall", "LEFT", 668, true)
    V.sub:SetPoint("TOPLEFT", 16, -80)
    V.sub:SetTextColor(unpack(UI.MUTED))
    V.sub:SetText(L.aSub)

    local function Head(text, x, w, j)
        local fs = UI.Text(page, "GameFontNormalSmall", j, w)
        fs:SetPoint("TOPLEFT", x, TOP + 16)
        fs:SetText(text)
        return fs
    end
    Head(L.aChar, NAME_X, NAME_W, "LEFT")
    Head(L.colLevel, LV_X, LV_W, "RIGHT")
    Head(L.aPlayed, PL_X, PL_W, "RIGHT")
    for b = 0, MAX_BANDS - 1 do V.bandHeads[b] = Head("", BAND_X, 50, "RIGHT") end
    UI.Hline(page, 12, TOP, 676, 0.2)

    for i = 1, ROWS do
        local r = CreateFrame("Frame", nil, page)
        r:SetSize(676, ROW_H)
        r:SetPoint("TOPLEFT", 12, TOP - 2 - (i - 1) * ROW_H)
        r.sel = UI.Shade(r, 0.12, "BACKGROUND")
        r.sel:SetAllPoints(r)
        r.name = UI.Text(r, "GameFontHighlightSmall", "LEFT", NAME_W)
        r.name:SetPoint("LEFT", NAME_X - 12, 0)
        r.lv = UI.Text(r, "GameFontHighlightSmall", "RIGHT", LV_W)
        r.lv:SetPoint("LEFT", LV_X - 12, 0)
        r.played = UI.Text(r, "GameFontHighlightSmall", "RIGHT", PL_W)
        r.played:SetPoint("LEFT", PL_X - 12, 0)
        r.band = {}
        for b = 0, MAX_BANDS - 1 do
            r.band[b] = UI.Text(r, "GameFontHighlightSmall", "RIGHT", 50)
        end
        V.rows[i] = r
    end
    V.one = UI.Text(page, "GameFontHighlightSmall", "LEFT", 660, true)
    V.one:SetPoint("TOPLEFT", 16, TOP - 10 - ROW_H)
    V.one:SetTextColor(unpack(UI.MUTED))
    V.one:SetText(L.aOnlyOne)
end

local function ClassColor(file)
    local c = file and RAID_CLASS_COLORS and RAID_CLASS_COLORS[file]
    -- class colours are made for dark backgrounds: darken them for parchment
    if c then return c.r * 0.6, c.g * 0.6, c.b * 0.6 end
    return unpack(UI.INK)
end

local function Refresh()
    local c = UI.Ctx()
    local res = A.Alts(c)
    local bands = min(MAX_BANDS, res.bands)
    local bw = floor((676 - (BAND_X - 12)) / bands)
    for b = 0, MAX_BANDS - 1 do
        local hd = V.bandHeads[b]
        if b < bands then
            hd:ClearAllPoints()
            hd:SetPoint("TOPLEFT", BAND_X + b * bw, TOP + 16)
            hd:SetWidth(bw - 6)
            hd:SetText(b == 0 and "1-9" or format("%d-%d", b * 10, b * 10 + 9))
            hd:Show()
        else
            hd:Hide()
        end
    end
    -- fastest character per band
    local best = {}
    for _, row in ipairs(res.rows) do
        for b, v in pairs(row.band) do
            if not best[b] or v < best[b] then best[b] = v end
        end
    end
    local counted = {}
    for b in pairs(best) do
        local n = 0
        for _, row in ipairs(res.rows) do if row.band[b] then n = n + 1 end end
        counted[b] = n
    end
    offset = max(0, min(offset, max(0, #res.rows - ROWS)))
    for i = 1, ROWS do
        local r, row = V.rows[i], res.rows[offset + i]
        if row then
            r:Show()
            r.sel:SetShown(row.me)
            r.name:SetText(row.name .. (row.hc and " (HC)" or ""))
            r.name:SetTextColor(ClassColor(row.classFile))
            r.lv:SetText(tostring(row.level))
            r.played:SetText(U.FmtLong(row.played))
            for b = 0, MAX_BANDS - 1 do
                local fs = r.band[b]
                if b < bands then
                    fs:ClearAllPoints()
                    fs:SetPoint("LEFT", BAND_X - 12 + b * bw, 0)
                    fs:SetWidth(bw - 6)
                    local v = row.band[b]
                    fs:SetText(v and U.Fmt(v) or "-")
                    if v and v == best[b] and counted[b] > 1 then fs:SetTextColor(unpack(UI.CUR))
                    else fs:SetTextColor(unpack(UI.INK)) end
                    fs:Show()
                else
                    fs:Hide()
                end
            end
        else
            r:Hide()
        end
    end
    V.one:SetShown(#res.rows <= 1)
    if res.h2h then
        local h = res.h2h
        local key = h.ratio <= 0 and L.fAltFaster or L.fAltSlower
        V.h2h:SetText(format(key, h.other, h.n, U.Pct(math.abs(h.ratio), 1)))
    else
        V.h2h:SetText(L.aNoH2H)
    end
end

UI.AddTab({
    key = "alts", label = L.tabAlts, Build = Build, Refresh = Refresh,
    OnWheel = function(_, delta) offset = max(0, offset - delta) end,
})
