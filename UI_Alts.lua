-- Alts tab: every character with TimeLedger, in two views (toggle at the top right).
--   Level bands: average time per completed level in 10-level bands (fastest character per
--                band highlighted), and a head-to-head.
--   By level:    pick up to 6 characters and compare them level by level, 10 levels per page:
--                time per level, effective time per level, or the time it took to reach a level.
local _, ns = ...
local U, UI, A, L = ns.U, ns.UI, ns.A, ns.L
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local format = string.format

local ROWS, ROW_H = 14, 20
local TOP = -112
local MAX_BANDS = 8
local V = { rows = {}, bandHeads = {}, chips = {}, cl = {}, gl = {}, yl = {}, modes = {} }
local offset = 0
local NAME_X, NAME_W = 16, 128
local LV_X, LV_W = 146, 36
local PL_X, PL_W = 184, 70
local BAND_X = 262

-- level-by-level view
local view = "bands"          -- "bands" | "compare"
local mode = "total"          -- "total" | "eff" | "cum"
local MODES = { { "total", "aModeTotal" }, { "eff", "aModeEff" }, { "cum", "aModeCum" } }
local MAXSEL, PER_PAGE = 6, 10
local CHIP_Y, CHIP_H, CHIP_ROWS = -80, 20, 3
local MODE_Y = -146
local PX, PW = 56, 628        -- plot left / width
local CT, CH = 176, 186       -- plot top / height
-- one colour per selected character, deep enough for parchment
local PALETTE = {
    { 0.17, 0.43, 0.76 }, { 0.76, 0.18, 0.14 }, { 0.08, 0.50, 0.44 },
    { 0.60, 0.36, 0.00 }, { 0.47, 0.33, 0.74 }, { 0.22, 0.52, 0.10 },
}
local sel, seen = {}, {}      -- character key -> palette slot; keys offered once for the default pick
local page                    -- level page (1 = levels 1-10); nil = the page of the current level
local owners = {}             -- palette slot -> entry of A.AltList, rebuilt on refresh

local function ClassColor(file)
    local c = file and RAID_CLASS_COLORS and RAID_CLASS_COLORS[file]
    -- class colours are made for dark backgrounds: darken them for parchment
    if c then return c.r * 0.6, c.g * 0.6, c.b * 0.6 end
    return unpack(UI.INK)
end

-- toggle sized to its label
local function SizedToggle(parent, label, onClick)
    local b = UI.Toggle(parent, label, 120, onClick)
    local w = max(48, floor(b.label:GetStringWidth() + 18))
    b:SetSize(w, 18)
    b.label:SetWidth(w)
    return b, w
end

local function ClusterTip(self)
    local lv = self.key
    if not lv then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L.lv .. lv)
    for slot = 1, MAXSEL do
        local e = owners[slot]
        if e then
            local v, c = A.AltValue(e.c, lv, mode), PALETTE[slot]
            GameTooltip:AddDoubleLine(e.name, v and U.Fmt(v) or "-",
                c[1] * 0.6 + 0.4, c[2] * 0.6 + 0.4, c[3] * 0.6 + 0.4, 1, 1, 1)
        end
    end
    GameTooltip:Show()
end

local function BuildBands(pb)
    V.h2h = UI.Text(pb, "GameFontHighlightSmall", "LEFT", 668, true)
    V.h2h:SetPoint("TOPLEFT", 16, -62)
    V.sub = UI.Text(pb, "GameFontHighlightSmall", "LEFT", 668, true)
    V.sub:SetPoint("TOPLEFT", 16, -80)
    V.sub:SetTextColor(unpack(UI.MUTED))
    V.sub:SetText(L.aSub)

    local function Head(text, x, w, j)
        local fs = UI.Text(pb, "GameFontNormalSmall", j, w)
        fs:SetPoint("TOPLEFT", x, TOP + 16)
        fs:SetText(text)
        return fs
    end
    Head(L.aChar, NAME_X, NAME_W, "LEFT")
    Head(L.colLevel, LV_X, LV_W, "RIGHT")
    Head(L.aPlayed, PL_X, PL_W, "RIGHT")
    for b = 0, MAX_BANDS - 1 do V.bandHeads[b] = Head("", BAND_X, 50, "RIGHT") end
    UI.Hline(pb, 12, TOP, 676, 0.2)

    for i = 1, ROWS do
        local r = CreateFrame("Frame", nil, pb)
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
    V.one = UI.Text(pb, "GameFontHighlightSmall", "LEFT", 660, true)
    V.one:SetPoint("TOPLEFT", 16, TOP - 10 - ROW_H)
    V.one:SetTextColor(unpack(UI.MUTED))
    V.one:SetText(L.aOnlyOne)
end

local function NewChip(pc, i)
    local b = CreateFrame("Button", nil, pc)
    b:SetHeight(CHIP_H - 2)
    b:SetHighlightTexture(UI.WHITE)
    b:GetHighlightTexture():SetVertexColor(UI.SHADE[1], UI.SHADE[2], UI.SHADE[3], 0.10)
    b.bg = UI.Shade(b, 0.06, "BACKGROUND")
    b.bg:SetAllPoints(b)
    b.sw = UI.Rect(b, 1, 1, 1, 1)
    b.sw:SetSize(10, 10)
    b.sw:SetPoint("LEFT", 5, 0)
    b.label = UI.Text(b, "GameFontHighlightSmall", "LEFT", 140)
    b.label:SetPoint("LEFT", 19, 0)
    b:SetScript("OnClick", function(self)
        local key = self.charKey
        if not key then return end
        if sel[key] then
            sel[key] = nil
        else
            local used = {}
            for _, slot in pairs(sel) do used[slot] = true end
            for slot = 1, MAXSEL do
                if not used[slot] then sel[key] = slot; break end
            end
        end
        UI.Refresh()
    end)
    V.chips[i] = b
    return b
end

local function BuildCompare(pc)
    V.cSub = UI.Text(pc, "GameFontHighlightSmall", "LEFT", 668, true)
    V.cSub:SetPoint("TOPLEFT", 16, -62)
    V.cSub:SetTextColor(unpack(UI.MUTED))

    local x = 16
    for _, m in ipairs(MODES) do
        local key = m[1]
        local b, w = SizedToggle(pc, L[m[2]], function() mode = key; UI.Refresh() end)
        b:SetPoint("TOPLEFT", pc, "TOPLEFT", x, MODE_Y)
        V.modes[key] = b
        x = x + w + 6
    end
    V.next = SizedToggle(pc, ">", function() page = (page or 1) + 1; UI.Refresh() end)
    V.next:SetPoint("TOPRIGHT", pc, "TOPRIGHT", -16, MODE_Y)
    V.pageText = UI.Text(pc, "GameFontHighlightSmall", "CENTER", 76)
    V.pageText:SetPoint("RIGHT", V.next, "LEFT", -2, 1)
    V.prev = SizedToggle(pc, "<", function() page = (page or 1) - 1; UI.Refresh() end)
    V.prev:SetPoint("RIGHT", V.pageText, "LEFT", -2, -1)

    for g = 0, 5 do
        V.gl[g] = UI.Hline(pc, PX, -(CT + CH), PW, g == 0 and 0.35 or 0.12)
        V.yl[g] = UI.Text(pc, "GameFontHighlightSmall", "RIGHT", 48)
    end
    local cw = floor(PW / PER_PAGE)
    for i = 1, PER_PAGE do
        local c = CreateFrame("Frame", nil, pc)
        c:SetSize(cw, CH)
        c:SetPoint("TOPLEFT", pc, "TOPLEFT", PX + (i - 1) * cw, -CT)
        c:EnableMouse(true)
        c:SetScript("OnEnter", ClusterTip)
        c:SetScript("OnLeave", UI.HideTip)
        c.bars = {}
        for slot = 1, MAXSEL do c.bars[slot] = UI.Rect(c, unpack(PALETTE[slot])) end
        c.xl = UI.Text(pc, "GameFontHighlightSmall", "CENTER", cw)
        c.xl:SetPoint("TOPLEFT", pc, "TOPLEFT", PX + (i - 1) * cw, -(CT + CH + 4))
        V.cl[i] = c
    end
    V.cEmpty = UI.Text(pc, "GameFontHighlightSmall", "CENTER", 500, true)
    V.cEmpty:SetPoint("TOPLEFT", pc, "TOPLEFT", PX + 64, -CT - 80)
    V.cEmpty:SetTextColor(unpack(UI.MUTED))
    V.cEmpty:SetText(L.aPickNone)
    V.note = UI.Text(pc, "GameFontHighlightSmall", "LEFT", 660, true)
    V.note:SetPoint("TOPLEFT", pc, "TOPLEFT", 16, -(CT + CH + 24))
    V.note:SetTextColor(unpack(UI.MUTED))
end

local function Build(pg)
    V.page = pg
    local h = UI.Text(pg, "GameFontNormal"); h:SetPoint("TOPLEFT", 16, -42); h:SetText(L.aTitle)
    V.bCompare = SizedToggle(pg, L.aViewCompare, function() view = "compare"; UI.Refresh() end)
    V.bCompare:SetPoint("TOPRIGHT", pg, "TOPRIGHT", -16, -40)
    V.bBands = SizedToggle(pg, L.aViewBands, function() view = "bands"; UI.Refresh() end)
    V.bBands:SetPoint("RIGHT", V.bCompare, "LEFT", -6, 0)

    V.pb = CreateFrame("Frame", nil, pg)
    V.pb:SetAllPoints(pg)
    BuildBands(V.pb)
    V.pc = CreateFrame("Frame", nil, pg)
    V.pc:SetAllPoints(pg)
    BuildCompare(V.pc)
end

local function RefreshBands()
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

-- gridlines and labels; returns the axis maximum
local function Axis(dmax)
    local step = U.NiceStep(dmax, 4)
    local ticks = max(1, min(5, ceil(dmax / step)))
    for g = 0, 5 do
        local line, lbl = V.gl[g], V.yl[g]
        if g <= ticks then
            local y = -(CT + CH * (1 - g / ticks))
            line:ClearAllPoints(); line:SetPoint("TOPLEFT", V.pc, "TOPLEFT", PX, y); line:Show()
            lbl:ClearAllPoints(); lbl:SetPoint("TOPLEFT", V.pc, "TOPLEFT", PX - 54, y + 6)
            lbl:SetText(g == 0 and "0" or U.FmtAxis(step * g)); lbl:Show()
        else
            line:Hide(); lbl:Hide()
        end
    end
    return step * ticks
end

local function RefreshCompare()
    local c = UI.Ctx()
    local list = A.AltList(c)
    -- forget characters that are gone; offer new ones while there is room (own character first)
    local present = {}
    for _, e in ipairs(list) do present[e.key] = e end
    for key in pairs(sel) do if not present[key] then sel[key] = nil end end
    local used = {}
    for _, slot in pairs(sel) do used[slot] = true end
    for _, e in ipairs(list) do
        if not seen[e.key] then
            seen[e.key] = true
            for slot = 1, MAXSEL do
                if not used[slot] then sel[e.key] = slot; used[slot] = true; break end
            end
        end
    end
    V.cSub:SetText(#list <= 1 and L.aOnlyOne or format(L.aPick, MAXSEL))

    -- character chips, wrapped over up to CHIP_ROWS rows
    local x, row = 16, 0
    for i = 1, max(#list, #V.chips) do
        local e = list[i]
        local b = V.chips[i] or (e and NewChip(V.pc, i))
        if b then
            local slot = e and sel[e.key]
            local w = 0
            if e then
                b.label:SetWidth(140)
                b.label:SetText(e.name .. (e.hc and " (HC)" or ""))
                w = min(162, floor(b.label:GetStringWidth() + 28))
                b.label:SetWidth(w - 22)
                if x + w > 684 then x, row = 16, row + 1 end
            end
            if e and row < CHIP_ROWS then
                b.charKey = e.key
                b:SetWidth(w)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", V.pc, "TOPLEFT", x, CHIP_Y - row * CHIP_H)
                if slot then
                    b.sw:SetColorTexture(unpack(PALETTE[slot]))
                    b.label:SetTextColor(ClassColor(e.classFile))
                    b.bg:SetAlpha(1)
                else
                    b.sw:SetColorTexture(UI.SHADE[1], UI.SHADE[2], UI.SHADE[3], 0.18)
                    b.label:SetTextColor(unpack(UI.MUTED))
                    b.bg:SetAlpha(0.4)
                end
                b:Show()
                x = x + w + 6
            else
                b.charKey = nil
                b:Hide()
            end
        end
    end

    for key, b in pairs(V.modes) do b:SetSelected(key == mode) end

    wipe(owners)
    local nsel, top = 0, max(1, c.cur or 1)
    for _, e in ipairs(list) do
        top = max(top, e.level)
        local slot = sel[e.key]
        if slot then owners[slot] = e; nsel = nsel + 1 end
    end
    local pages = max(1, ceil(top / PER_PAGE))
    page = max(1, min(pages, page or ceil(max(1, c.cur or 1) / PER_PAGE)))
    local lo = (page - 1) * PER_PAGE
    V.pageText:SetText(format(L.aPage, lo + 1, lo + PER_PAGE))
    V.prev:SetShown(page > 1)
    V.next:SetShown(page < pages)

    local vals, dmax = {}, 1
    for i = 1, PER_PAGE do
        vals[i] = {}
        for slot, e in pairs(owners) do
            local v = A.AltValue(e.c, lo + i, mode)
            vals[i][slot] = v
            if v and v > dmax then dmax = v end
        end
    end
    local ymax = Axis(dmax)
    local cw = floor(PW / PER_PAGE)
    local bw = nsel > 0 and max(3, min(14, floor((cw - 10) / nsel))) or 0
    for i = 1, PER_PAGE do
        local cl, lv = V.cl[i], lo + i
        cl.key = lv
        cl.xl:SetText(tostring(lv))
        if lv == c.cur then cl.xl:SetTextColor(unpack(UI.CUR)) else cl.xl:SetTextColor(unpack(UI.INK)) end
        local bx = floor((cw - bw * nsel) / 2)
        for slot = 1, MAXSEL do
            local bar, e, v = cl.bars[slot], owners[slot], vals[i][slot]
            if e then
                if v and v > 0 then
                    bar:ClearAllPoints()
                    bar:SetPoint("BOTTOMLEFT", cl, "BOTTOMLEFT", bx, 0)
                    bar:SetSize(max(1, bw - 1), max(1, v / ymax * CH))
                    -- the level a character is on is not finished yet
                    bar:SetAlpha((mode ~= "cum" and lv >= e.level) and 0.45 or 1)
                    bar:Show()
                else
                    bar:Hide()
                end
                bx = bx + bw
            else
                bar:Hide()
            end
        end
    end
    V.cEmpty:SetShown(nsel == 0)
    V.note:SetText(mode == "eff" and L.aNoteEff or (mode == "cum" and L.aNoteCum or L.aNoteTotal))
end

local function Refresh()
    V.bBands:SetSelected(view == "bands")
    V.bCompare:SetSelected(view == "compare")
    V.pb:SetShown(view == "bands")
    V.pc:SetShown(view == "compare")
    if view == "compare" then RefreshCompare() else RefreshBands() end
end

UI.AddTab({
    key = "alts", label = L.tabAlts, Build = Build, Refresh = Refresh,
    OnWheel = function(_, delta)
        if view == "compare" then page = (page or 1) - delta else offset = max(0, offset - delta) end
    end,
    OnOpen = function() page = nil end,
})
