-- Overview tab: level list with stacked bars on the left, details of the selected row on the right.
local _, ns = ...
local U, UI, L = ns.U, ns.UI, ns.L
local max, min = math.max, math.min
local format, sort, wipe = string.format, table.sort, wipe

local ROWS, ROW_H = 16, 22
local BAR_X, BAR_W = 58, 158
local selected, offset = 0, 0
local entries, list = {}, {}
local V = { rows = {}, drows = {}, mrows = {}, parts = {} }

local function Build(page)
    local hx = 10
    local h1 = UI.Text(page, "GameFontNormalSmall"); h1:SetPoint("TOPLEFT", hx + 4, -40); h1:SetText(L.colLevel)
    local h2 = UI.Text(page, "GameFontNormalSmall"); h2:SetPoint("TOPLEFT", hx + BAR_X, -40); h2:SetText(L.colBar)
    local h3 = UI.Text(page, "GameFontNormalSmall", "RIGHT", 66); h3:SetPoint("TOPLEFT", hx + 222, -40); h3:SetText(L.colEff)
    local h4 = UI.Text(page, "GameFontNormalSmall", "RIGHT", 80); h4:SetPoint("TOPLEFT", hx + 292, -40); h4:SetText(L.colTotal)

    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, page)
        r:SetSize(376, ROW_H)
        r:SetPoint("TOPLEFT", hx, -56 - (i - 1) * ROW_H)
        r:SetHighlightTexture(UI.WHITE)
        r:GetHighlightTexture():SetVertexColor(UI.SHADE[1], UI.SHADE[2], UI.SHADE[3], 0.10)
        r.sel = UI.Shade(r, 0.16, "BACKGROUND")
        r.sel:SetAllPoints()
        r.label = UI.Text(r, "GameFontNormalSmall", "LEFT", 56)
        r.label:SetPoint("LEFT", 4, 0)
        r.segs = {}
        for _, st in ipairs(U.STATES) do
            local t = UI.Rect(r, unpack(UI.COLOR[st]))
            t:SetHeight(ROW_H - 8)
            r.segs[st] = t
        end
        r.pri = UI.PriorBox(r)
        r.pri:SetHeight(ROW_H - 8)
        r.eff = UI.Text(r, "GameFontHighlightSmall", "RIGHT", 66)
        r.eff:SetPoint("RIGHT", -88, 0)
        r.eff:SetTextColor(unpack(UI.EFF))
        r.time = UI.Text(r, "GameFontHighlightSmall", "RIGHT", 80)
        r.time:SetPoint("RIGHT", -4, 0)
        r:SetScript("OnClick", function(self) selected = self.key; UI.Refresh() end)
        r:SetScript("OnEnter", UI.LevelTip)
        r:SetScript("OnLeave", UI.HideTip)
        V.rows[i] = r
    end
    UI.Hline(page, hx, -56 - ROW_H, 376, 0.12)   -- "All" stays on top, levels scroll below it

    local div = UI.Shade(page, 0.25)
    div:SetPoint("TOPLEFT", 396, -36)
    div:SetPoint("BOTTOMLEFT", 396, 60)
    div:SetWidth(1)

    -- detail columns: name | bar | time (right) | share (right)
    local X0 = 408
    local function ValCols(y, r, g, b)
        local v = UI.Text(page, "GameFontHighlightSmall", "RIGHT", 58)
        v:SetPoint("TOPLEFT", X0 + 164, y)
        local pc = UI.Text(page, "GameFontHighlightSmall", "RIGHT", 40)
        pc:SetPoint("TOPLEFT", X0 + 226, y)
        if r then v:SetTextColor(r, g, b); pc:SetTextColor(r, g, b) end
        return v, pc
    end
    local function Part(obj) V.parts[#V.parts + 1] = obj; return obj end

    V.title = UI.Text(page, "GameFontNormal", "LEFT", 270); V.title:SetPoint("TOPLEFT", X0, -40)
    V.sum = UI.Text(page, "GameFontHighlightSmall", "LEFT", 270); V.sum:SetPoint("TOPLEFT", X0, -60)
    V.prior = UI.Text(page, "GameFontHighlightSmall", "LEFT", 270); V.prior:SetPoint("TOPLEFT", X0, -76)
    V.prior:SetTextColor(unpack(UI.MUTED))
    V.info = UI.Text(page, "GameFontHighlightSmall", "LEFT", 270, true); V.info:SetPoint("TOPLEFT", X0, -100)
    V.info:SetTextColor(unpack(UI.MUTED))
    V.info:SetText(L.priorInfo)

    local function Header(y, text, r, g, b)
        local h = {}
        h.name = Part(UI.Text(page, "GameFontNormalSmall", "LEFT", 150))
        h.name:SetPoint("TOPLEFT", X0, y)
        h.name:SetText(text)
        h.name:SetTextColor(r, g, b)
        h.val, h.pct = ValCols(y, r, g, b)
        Part(h.val); Part(h.pct)
        return h
    end
    V.hEff = Header(-98, L.grpEff, unpack(UI.EFF))
    V.hInv = Header(-192, L.grpInv, unpack(UI.MUTED))

    local ys = { combat = -116, dungeon = -134, travel = -152, taxi = -170, idle = -210, afk = -228, dead = -246 }
    for _, st in ipairs(U.STATES) do
        local d, y = {}, ys[st]
        d.name = Part(UI.Text(page, "GameFontHighlightSmall", "LEFT", 70))
        d.name:SetPoint("TOPLEFT", X0, y)
        d.name:SetText(L[st])
        d.bar = UI.ShareBar(page, 86, 10, unpack(UI.COLOR[st]))
        d.bar:SetPoint("TOPLEFT", X0 + 74, y - 2)
        d.val, d.pct = ValCols(y)
        Part(d.val); Part(d.pct)
        V.drows[st] = d
    end

    V.mTitle = Part(UI.Text(page, "GameFontNormalSmall")); V.mTitle:SetPoint("TOPLEFT", X0, -272)
    V.mTitle:SetText(L.maps)
    for i = 1, 8 do
        local m, y = {}, -290 - (i - 1) * 16
        m.name = UI.Text(page, "GameFontHighlightSmall", "LEFT", 112)
        m.name:SetPoint("TOPLEFT", X0, y)
        m.bar = UI.ShareBar(page, 44, 10, unpack(UI.EFF))
        m.bar:SetPoint("TOPLEFT", X0 + 116, y - 2)
        m.val, m.pct = ValCols(y)
        V.mrows[i] = m
    end
end

local function Refresh()
    local c = UI.Ctx()
    local db, cur = c.db, c.cur
    local tot = UI.Get("totals")
    wipe(entries)
    for lv in pairs(db.lv) do entries[#entries + 1] = lv end
    sort(entries)
    offset = max(0, min(offset, max(0, #entries - (ROWS - 1))))

    local maxLv = 1
    for _, lv in ipairs(entries) do
        if lv > 0 then maxLv = max(maxLv, db.lv[lv].t + (db.lv[lv].p or 0)) end
    end

    for i = 1, ROWS do
        local r, key = V.rows[i], 0
        if i > 1 then key = entries[offset + i - 1] end
        if not key then
            r:Hide()
        else
            r:Show()
            r.key = key
            r.sel:SetShown(key == selected)
            local t, p, s
            if key == 0 then
                t, p, s = tot.t, tot.p, tot.s
                r.label:SetText(L.allShort)
            else
                local rec = db.lv[key]
                t, p, s = rec.t, rec.p or 0, rec.s
                r.label:SetText(UI.LevelLabel(key))
            end
            if key == cur then r.label:SetTextColor(unpack(UI.CUR)) else r.label:SetTextColor(unpack(UI.HEAD)) end
            local total = t + p
            r.time:SetText(U.Fmt(total))
            r.eff:SetText(t > 0 and U.Fmt(U.EffOf(s)) or "-")
            local Wd = BAR_W * ((key == 0) and 1 or min(1, total / maxLv))
            local x = BAR_X
            for _, st in ipairs(U.STATES) do
                local seg, w = r.segs[st], 0
                if total > 0 then w = Wd * (s[st] or 0) / total end
                if w >= 0.5 then
                    seg:ClearAllPoints()
                    seg:SetPoint("LEFT", r, "LEFT", x, 0)
                    seg:SetWidth(w)
                    seg:Show()
                    x = x + w
                else
                    seg:Hide()
                end
            end
            local pw = total > 0 and Wd * p / total or 0
            if pw >= 0.5 then
                r.pri:ClearAllPoints()
                r.pri:SetPoint("LEFT", r, "LEFT", x, 0)
                r.pri:SetWidth(pw)
                r.pri:Show()
            else
                r.pri:Hide()
            end
        end
    end

    -- details of the selected row
    local t, p, s, m
    if selected == 0 or not db.lv[selected] then
        selected = 0
        t, p, s, m = tot.t, tot.p, tot.s, tot.m
    else
        local rec = db.lv[selected]
        t, p, s, m = rec.t, rec.p or 0, rec.s, rec.m
    end
    local eff = U.EffOf(s)
    V.title:SetText(selected == 0 and L.all or UI.LevelTitle(selected))
    if t > 0 then
        V.sum:SetText(format("%s %s    %s %s  %d%%", L.total, U.Fmt(t + p), L.effLabel, U.Fmt(eff), U.Pct(eff, t)))
    else
        V.sum:SetText(format("%s %s", L.total, U.Fmt(t + p)))
    end
    V.prior:SetText((p > 0 and t > 0) and format(L.priorLine, U.Fmt(p)) or "")

    -- levels known only from the pre-install total have no breakdown: explain instead
    local detail = t > 0 or p == 0
    V.info:SetShown(not detail)
    for _, obj in ipairs(V.parts) do obj:SetShown(detail) end
    V.hEff.val:SetText(t > 0 and U.Fmt(eff) or "-")
    V.hEff.pct:SetText(t > 0 and (U.Pct(eff, t) .. "%") or "")
    V.hInv.val:SetText(t > 0 and U.Fmt(t - eff) or "-")
    V.hInv.pct:SetText(t > 0 and (U.Pct(t - eff, t) .. "%") or "")
    for _, st in ipairs(U.STATES) do
        local d, v = V.drows[st], s[st] or 0
        d.bar:SetShown(detail)
        d.bar:SetValue(t > 0 and v / t or 0)
        d.val:SetText(U.Fmt(v))
        d.pct:SetText(t > 0 and (U.Pct(v, t) .. "%") or "")
    end

    wipe(list)
    for id, v in pairs(m) do list[#list + 1] = { id = id, v = v } end
    sort(list, function(a, b) return a.v > b.v end)
    for i = 1, 8 do
        local row, e = V.mrows[i], list[i]
        if e and detail then
            row.name:SetText(UI.MapName(e.id))
            row.bar:SetShown(true)
            row.bar:SetValue(e.v / list[1].v)
            row.val:SetText(U.Fmt(e.v))
            row.pct:SetText(U.Pct(e.v, t) .. "%")
        else
            row.name:SetText(""); row.val:SetText(""); row.pct:SetText("")
            row.bar:SetShown(false)
        end
    end
end

UI.AddTab({
    key = "overview", label = L.tabOverview, legend = true,
    Build = Build, Refresh = Refresh,
    OnWheel = function(_, delta) offset = max(0, offset - delta * 2) end,
    OnOpen = function() offset = 9999 end,   -- start at the newest levels
})
