-- Charts tab.
--   Top: time per level, stacked (effective at the bottom, grey ineffective on top), with a
--        white tick at the time your own trend predicts; slow/fast outliers get coloured labels.
--   Bottom (switchable): mix of categories per level (3-level average) or XP per hour.
local _, ns = ...
local U, UI, A, L = ns.U, ns.UI, ns.A, ns.L
local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local format, sort, wipe = string.format, table.sort, wipe

local PX, PW = 56, 628       -- plot left / width
local H1, H2 = 170, 90       -- plot heights
local T1, T2 = 70, 296       -- plot tops
local MAXCOLS = 80
local V = { c1 = {}, c2 = {}, xl1 = {}, xl2 = {}, gl1 = {}, yl1 = {}, gl2 = {}, yl2 = {}, marks = {} }
local mode = "mix"           -- "mix" | "xp"
local clv = {}

local function NewCol1(page, i)
    local c = CreateFrame("Frame", nil, page)
    c:EnableMouse(true)
    c:SetScript("OnEnter", UI.LevelTip)
    c:SetScript("OnLeave", UI.HideTip)
    c.segs = {}
    for _, st in ipairs(U.STATES) do c.segs[st] = UI.Rect(c, unpack(UI.COLOR[st])) end
    c.pri = UI.PriorBox(c)
    c.exp = UI.Rect(c, UI.INK[1], UI.INK[2], UI.INK[3], 0.9, "OVERLAY")
    c.exp:SetHeight(2)
    c.tag = UI.Text(page, "GameFontHighlightSmall", "CENTER", 40)
    V.c1[i] = c
    return c
end

local function NewCol2(page, i)
    local c = CreateFrame("Frame", nil, page)
    c:EnableMouse(true)
    c:SetScript("OnEnter", UI.LevelTip)
    c:SetScript("OnLeave", UI.HideTip)
    c.bg = UI.Shade(c, 0.07)
    c.segs = {}
    for _, st in ipairs(U.STATES) do c.segs[st] = UI.Rect(c, unpack(UI.COLOR[st])) end
    c.xp = UI.Rect(c, UI.EFF[1], UI.EFF[2], UI.EFF[3], 0.9)
    V.c2[i] = c
    return c
end

local function Build(page)
    V.page = page
    local t1 = UI.Text(page, "GameFontNormal"); t1:SetPoint("TOPLEFT", 16, -42); t1:SetText(L.chart1)
    V.t2 = UI.Text(page, "GameFontNormal"); V.t2:SetPoint("TOPLEFT", 16, -T2 + 26)
    V.hint = UI.Text(page, "GameFontHighlightSmall", "RIGHT", 300)
    V.hint:SetPoint("TOPRIGHT", page, "TOPRIGHT", -16, -44)
    V.hint:SetTextColor(unpack(UI.MUTED))
    V.hint:SetText(L.chartTickHint)

    V.bMix = UI.Toggle(page, L.chartMix, 96, function() mode = "mix"; UI.Refresh() end)
    V.bMix:SetPoint("TOPRIGHT", page, "TOPRIGHT", -118, -T2 + 28)
    V.bXP = UI.Toggle(page, L.chartXP, 96, function() mode = "xp"; UI.Refresh() end)
    V.bXP:SetPoint("TOPRIGHT", page, "TOPRIGHT", -16, -T2 + 28)

    for g = 0, 5 do
        V.gl1[g] = UI.Hline(page, PX, -(T1 + H1), PW, g == 0 and 0.35 or 0.12)
        V.yl1[g] = UI.Text(page, "GameFontHighlightSmall", "RIGHT", 48)
        V.gl2[g] = UI.Hline(page, PX, -(T2 + H2), PW, g == 0 and 0.35 or 0.12)
        V.yl2[g] = UI.Text(page, "GameFontHighlightSmall", "RIGHT", 48)
    end

    V.empty = UI.Text(page, "GameFontHighlight", "CENTER", 400)
    V.empty:SetPoint("TOPLEFT", page, "TOPLEFT", PX + 114, -T1 - 70)
    V.empty:SetText(L.noData)
    V.empty2 = UI.Text(page, "GameFontHighlightSmall", "CENTER", 500, true)
    V.empty2:SetPoint("TOPLEFT", page, "TOPLEFT", PX + 64, -T2 - 40)
    V.empty2:SetTextColor(unpack(UI.MUTED))
    V.note = UI.Text(page, "GameFontHighlightSmall", "LEFT", 660, true)
    V.note:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -T2 - H2 - 22)
    V.note:SetTextColor(unpack(UI.MUTED))
end

-- gridlines and labels for a plot; returns the axis maximum
local function Axis(gl, yl, top, h, dmax, step, fmt)
    local ticks = max(1, min(5, ceil(dmax / step)))
    for g = 0, 5 do
        local line, lbl = gl[g], yl[g]
        if g <= ticks then
            local y = -(top + h * (1 - g / ticks))
            line:ClearAllPoints(); line:SetPoint("TOPLEFT", V.page, "TOPLEFT", PX, y); line:Show()
            lbl:ClearAllPoints(); lbl:SetPoint("TOPLEFT", V.page, "TOPLEFT", PX - 54, y + 6)
            lbl:SetText(g == 0 and "0" or fmt(step * g)); lbl:Show()
        else
            line:Hide(); lbl:Hide()
        end
    end
    return step * ticks
end

local function Refresh()
    local page = V.page
    local c = UI.Ctx()
    local db, cur = c.db, c.cur
    wipe(clv)
    for lv, rec in pairs(db.lv) do
        if lv > 0 and rec.t + (rec.p or 0) > 0 then clv[#clv + 1] = lv end
    end
    sort(clv)
    local N = #clv
    local first = max(1, N - MAXCOLS + 1)
    local n = N - first + 1

    local trend = UI.Get("trend")
    local outl = {}
    for _, o in ipairs(A.Outliers(UI.Get("levels"), trend)) do outl[o.lv] = o end

    local dmax = 1
    for i = first, N do
        local rec = db.lv[clv[i]]
        dmax = max(dmax, rec.t + (rec.p or 0))
    end
    local ymax = Axis(V.gl1, V.yl1, T1, H1, dmax, U.NiceStep(dmax, 4), U.FmtAxis)

    -- bottom chart data
    V.bMix:SetSelected(mode == "mix")
    V.bXP:SetSelected(mode == "xp")
    local mix, xpByLv, xmax = {}, {}, 0
    if mode == "mix" then
        V.t2:SetText(L.chart2Mix)
        for _, e in ipairs(A.Composition(c, 1)) do mix[e.lv] = e.shares end
        for g = 0, 5 do
            if g <= 2 then
                local y = -(T2 + H2 * (1 - g / 2))
                V.gl2[g]:ClearAllPoints(); V.gl2[g]:SetPoint("TOPLEFT", page, "TOPLEFT", PX, y); V.gl2[g]:Show()
                V.yl2[g]:ClearAllPoints(); V.yl2[g]:SetPoint("TOPLEFT", page, "TOPLEFT", PX - 54, y + 6)
                V.yl2[g]:SetText(format("%d%%", g * 50)); V.yl2[g]:Show()
            else
                V.gl2[g]:Hide(); V.yl2[g]:Hide()
            end
        end
    else
        V.t2:SetText(L.chart2XP)
        for _, e in ipairs(A.XPRates(c)) do xpByLv[e.lv] = e.rate; xmax = max(xmax, e.rate) end
        xmax = Axis(V.gl2, V.yl2, T2, H2, max(1, xmax), U.NiceNumStep(max(1, xmax), 4), U.FmtNum)
    end
    local any2 = mode == "mix" and next(mix) ~= nil or next(xpByLv) ~= nil
    V.empty2:SetShown(n > 0 and not any2)
    V.empty2:SetText(mode == "xp" and L.noXPData or L.noData)

    local cw = n > 0 and max(4, min(28, floor(PW / n))) or 28
    local step = 20
    for _, s in ipairs({ 1, 2, 5, 10 }) do
        if n / s <= 16 then step = s; break end
    end
    local curCharted = false
    for i = first, N do if clv[i] == cur then curCharted = true end end

    for i = 1, n do
        local lv = clv[first + i - 1]
        local rec = db.lv[lv]
        local p = rec.p or 0
        local x = PX + (i - 1) * cw

        local col = V.c1[i] or NewCol1(page, i)
        col.key = lv
        col:ClearAllPoints()
        col:SetPoint("TOPLEFT", page, "TOPLEFT", x, -T1)
        col:SetSize(cw, H1)
        col:Show()
        local off = 0
        for _, st in ipairs(U.STATES) do
            local seg, h = col.segs[st], (rec.s[st] or 0) / ymax * H1
            if h >= 0.5 then
                seg:ClearAllPoints()
                seg:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 1, off)
                seg:SetSize(cw - 2, h)
                seg:Show()
                off = off + h
            else
                seg:Hide()
            end
        end
        local ph = p / ymax * H1
        if ph >= 0.5 then
            col.pri:ClearAllPoints()
            col.pri:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 1, off)
            col.pri:SetSize(cw - 2, ph)
            col.pri:Show()
            off = off + ph
        else
            col.pri:Hide()
        end
        -- expected time from the trend (completed levels only)
        local e = (lv < cur) and A.Expected(trend, lv) or nil
        if e and e < ymax then
            col.exp:ClearAllPoints()
            col.exp:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 0, e / ymax * H1 - 1)
            col.exp:SetWidth(cw)
            col.exp:Show()
        else
            col.exp:Hide()
        end
        local o = outl[lv]
        if o and cw >= 14 then
            local clr = o.ratio > 0 and UI.SLOW or UI.FAST
            col.tag:ClearAllPoints()
            col.tag:SetPoint("BOTTOM", col, "BOTTOMLEFT", cw / 2, max(off, e and e / ymax * H1 or 0) + 2)
            col.tag:SetText(U.FmtChange(o.ratio))
            col.tag:SetTextColor(clr[1], clr[2], clr[3])
            col.tag:Show()
        else
            col.tag:Hide()
        end

        local c2 = V.c2[i] or NewCol2(page, i)
        c2.key = lv
        c2:ClearAllPoints()
        c2:SetPoint("TOPLEFT", page, "TOPLEFT", x, -T2)
        c2:SetSize(cw, H2)
        c2:Show()
        c2.bg:ClearAllPoints(); c2.bg:SetPoint("BOTTOMLEFT", c2, "BOTTOMLEFT", 1, 0); c2.bg:SetSize(cw - 2, H2)
        local sh = mix[lv]
        local off2 = 0
        for _, st in ipairs(U.STATES) do
            local seg = c2.segs[st]
            local h = (mode == "mix" and sh) and sh[st] * H2 or 0
            if h >= 0.5 then
                seg:ClearAllPoints()
                seg:SetPoint("BOTTOMLEFT", c2, "BOTTOMLEFT", 1, off2)
                seg:SetSize(cw - 2, h)
                seg:Show()
                off2 = off2 + h
            else
                seg:Hide()
            end
        end
        local rate = mode == "xp" and xpByLv[lv]
        if rate then
            c2.xp:ClearAllPoints()
            c2.xp:SetPoint("BOTTOMLEFT", c2, "BOTTOMLEFT", 1, 0)
            c2.xp:SetSize(cw - 2, max(0.5, rate / xmax * H2))
            c2.xp:SetAlpha(lv >= cur and 0.45 or 1)   -- the running level is not final
            c2.xp:Show()
        else
            c2.xp:Hide()
        end

        local a, b = V.xl1[i], V.xl2[i]
        if not a then
            a = UI.Text(page, "GameFontHighlightSmall", "CENTER", 30)
            b = UI.Text(page, "GameFontHighlightSmall", "CENTER", 30)
            V.xl1[i], V.xl2[i] = a, b
        end
        local nearCur = curCharted and lv ~= cur and abs(lv - cur) < step / 2
        if (lv % step == 0 and not nearCur) or lv == cur or n == 1 then
            local r, g, bl = unpack(UI.INK)
            if lv == cur then r, g, bl = unpack(UI.CUR) end
            a:ClearAllPoints(); a:SetPoint("TOPLEFT", page, "TOPLEFT", x + cw / 2 - 15, -(T1 + H1 + 4)); a:SetText(tostring(lv)); a:SetTextColor(r, g, bl); a:Show()
            b:ClearAllPoints(); b:SetPoint("TOPLEFT", page, "TOPLEFT", x + cw / 2 - 15, -(T2 + H2 + 4)); b:SetText(tostring(lv)); b:SetTextColor(r, g, bl); b:Show()
        else
            a:Hide(); b:Hide()
        end
    end
    for i = n + 1, #V.c1 do
        V.c1[i]:Hide(); V.c1[i].tag:Hide(); V.c2[i]:Hide()
        if V.xl1[i] then V.xl1[i]:Hide(); V.xl2[i]:Hide() end
    end
    V.empty:SetShown(n == 0)
    V.hint:SetShown(trend and true or false)
    local notes = {}
    if db.lv[-1] then notes[#notes + 1] = format(L.olderNote, UI.LevelLabel(-1), U.Fmt(db.lv[-1].p or 0)) end
    V.note:SetText(table.concat(notes, " "))
end

UI.AddTab({ key = "charts", label = L.tabCharts, legend = true, Build = Build, Refresh = Refresh })
