-- Shared building blocks for the domain pages: scrolling tables, headings, number tiles
-- and the "how long at your recent pace" text.
local _, ns = ...
local U, UI, L = ns.U, ns.UI, ns.L
local floor, max, min = math.floor, math.max, math.min
local format = string.format

UI.ROW_H = 19
-- activity colours (charts of the endgame page), deep enough for parchment
UI.ACT_COLOR = {
    world = { 0.40, 0.48, 0.16 }, city = { 0.62, 0.46, 0.22 }, party = { 0.08, 0.50, 0.44 },
    raid = { 0.47, 0.25, 0.62 }, pvp = { 0.17, 0.38, 0.72 },
}

function UI.Heading(page, x, y, text)
    local h = UI.Text(page, "GameFontNormal")
    h:SetPoint("TOPLEFT", x, y)
    h:SetText(text or "")
    return h
end

function UI.Muted(page, x, y, w, wrap)
    local fs = UI.Text(page, "GameFontHighlightSmall", "LEFT", w, wrap)
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetTextColor(unpack(UI.MUTED))
    return fs
end

-- A small label over a big number
function UI.Tile(page, x, y, w, label)
    local t = {}
    t.label = UI.Text(page, "GameFontNormalSmall", "LEFT", w)
    t.label:SetPoint("TOPLEFT", x, y)
    t.label:SetText(label)
    t.value = UI.Text(page, "GameFontHighlightLarge", "LEFT", w)
    t.value:SetPoint("TOPLEFT", x, y - 16)
    t.sub = UI.Text(page, "GameFontHighlightSmall", "LEFT", w)
    t.sub:SetPoint("TOPLEFT", x, y - 38)
    t.sub:SetTextColor(unpack(UI.MUTED))
    return t
end

-- Played time to cover what is left, for a table cell: "12h", "Done" or "-"
function UI.EtaText(eta)
    if not eta then return "-" end
    if eta.done then return L.done end
    return U.FmtLong(eta.ms)
end

-- The same as a tooltip line
function UI.EtaTip(label, eta)
    if not eta then
        GameTooltip:AddDoubleLine(label, L.noRate, 1, 1, 1, 0.7, 0.7, 0.7)
    elseif eta.done then
        GameTooltip:AddDoubleLine(label, L.done, 1, 1, 1, 1, 1, 1)
    elseif eta.days then
        GameTooltip:AddDoubleLine(label, format(L.etaTip, U.FmtLong(eta.ms), max(1, floor(eta.days + 0.5))), 1, 1, 1, 1, 1, 1)
    else
        GameTooltip:AddDoubleLine(label, format(L.etaTipNoDays, U.FmtLong(eta.ms)), 1, 1, 1, 1, 1, 1)
    end
end

-- Date of an epoch for table cells
function UI.Date(epoch)
    if not epoch or epoch <= 0 then return "-" end
    return U.Safe(date, L.dateFmt, epoch) or "-"
end

---------------------------------------------------------------------------
-- Table: a header row and a fixed number of rows that scroll with the mouse wheel.
-- opts = { x, top, w, rows, rowH, cols = { { key, x, w, j, label } }, onEnter = fn(row) }
-- Cells are r.cells[key]; r.bar is a faint background bar (SetBar(fraction, colour)).
---------------------------------------------------------------------------
function UI.Table(page, opts)
    local tb = { rows = {}, heads = {}, offset = 0, n = 0, rowsN = opts.rows }
    local x, w, rowH = opts.x or 12, opts.w or 676, opts.rowH or UI.ROW_H
    for _, col in ipairs(opts.cols) do
        local h = UI.Text(page, "GameFontNormalSmall", col.j, col.w)
        h:SetPoint("TOPLEFT", x + col.x, opts.top + 16)
        h:SetText(col.label or "")
        tb.heads[col.key] = h
    end
    tb.line = UI.Hline(page, x, opts.top, w, 0.2)
    for i = 1, opts.rows do
        local r = CreateFrame("Button", nil, page)
        r:SetSize(w, rowH)
        r:SetPoint("TOPLEFT", x, opts.top - 2 - (i - 1) * rowH)
        r:SetHighlightTexture(UI.WHITE)
        r:GetHighlightTexture():SetVertexColor(UI.SHADE[1], UI.SHADE[2], UI.SHADE[3], 0.10)
        if opts.onEnter then
            r:SetScript("OnEnter", opts.onEnter)
            r:SetScript("OnLeave", UI.HideTip)
        end
        r.cells, r.minis = {}, {}
        for _, col in ipairs(opts.cols) do
            -- col.bar = width: a small progress bar at the left of the cell, the text after it
            local tx, tw = col.x, col.w
            if col.bar then
                local mb = UI.ShareBar(r, col.bar, 6, UI.EFF[1], UI.EFF[2], UI.EFF[3])
                mb:SetPoint("LEFT", r, "LEFT", col.x, 0)
                r.minis[col.key] = mb
                tx, tw = col.x + col.bar + 4, col.w - col.bar - 4
            end
            local fs = UI.Text(r, "GameFontHighlightSmall", col.j, tw)
            fs:SetPoint("LEFT", tx, 0)
            r.cells[col.key] = fs
        end
        r.bar = UI.Rect(r, UI.EFF[1], UI.EFF[2], UI.EFF[3], 0.14, "BACKGROUND")
        r.bar:SetPoint("LEFT", 0, 0)
        r.bar:SetHeight(rowH - 4)
        r.bar:Hide()
        function r:SetBar(frac, col)
            if not frac or frac <= 0 then self.bar:Hide() return end
            col = col or UI.EFF
            self.bar:SetColorTexture(col[1], col[2], col[3], 0.16)
            self.bar:SetWidth(max(1, w * min(1, frac)))
            self.bar:Show()
        end
        tb.rows[i] = r
    end
    -- fill(row, entry) sets the cells; rows past the list are hidden
    function tb:Fill(list, fill)
        self.n = #list
        self.offset = max(0, min(self.offset, max(0, #list - self.rowsN)))
        for i = 1, self.rowsN do
            local r, e = self.rows[i], list[self.offset + i]
            if e then
                r:Show()
                r.entry = e
                r.bar:Hide()
                for _, fs in pairs(r.cells) do fs:SetTextColor(unpack(UI.INK)) end
                for _, mb in pairs(r.minis) do mb:SetShown(true); mb:SetValue(0) end
                fill(r, e)
            else
                r:Hide()
                r.entry = nil
            end
        end
    end
    function tb:Wheel(delta)
        self.offset = max(0, self.offset - delta * 2)
    end
    function tb:SetShown(on)
        for _, h in pairs(self.heads) do h:SetShown(on) end
        self.line:SetShown(on)
        if not on then for _, r in ipairs(self.rows) do r:Hide() end end
    end
    return tb
end

-- name of an activity / gold source / instance kind
function UI.ActName(act) return L["act_" .. act] or act end
function UI.SrcName(src) return L["src_" .. src] or src end
function UI.KindName(k) return L["kind_" .. (k or "")] or "" end

-- the reaction name of a standing (game strings first)
function UI.Reaction(r)
    if not r then return "-" end
    local s = _G["FACTION_STANDING_LABEL" .. r]
    if type(s) == "string" and not U.IsSecret(s) then return s end
    return (L.reactions and L.reactions[r]) or tostring(r)
end
