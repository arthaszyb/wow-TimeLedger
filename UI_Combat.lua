-- Endgame topic, two pages (both only cover max level):
--   This week  - time per activity (open world, cities, dungeons, raids, battlegrounds) and what it
--                was made of, the last weeks side by side, and where the time inside instances went.
--   Instances  - every dungeon and raid run at max level: runs, typical and fastest time, deaths,
--                boss kills; recent runs.
-- The same instance page, for runs below max level, is the Dungeons page of the Leveling topic.
local _, ns = ...
local U, UI, L = ns.U, ns.UI, ns.L
local floor, max = math.floor, math.max
local format = string.format

local WEEKS = 8
local CHART_X, CHART_TOP, CHART_W, CHART_H = 16, -222, 668, 70
local SPLIT = {
    { key = "boss", col = "combat" }, { key = "trash", col = "dungeon" }, { key = "travel", col = "travel" },
    { key = "wait", col = "idle" }, { key = "dead", col = "dead" },
}

---------------------------------------------------------------------------
-- This week
---------------------------------------------------------------------------
local W = { cols = {} }
local MIX_X, MIX_W = 216, 320

local ACT_COLS = {
    { key = "act", x = 18, w = 116, j = "LEFT", label = L.wCol_act },
    { key = "t", x = 138, w = 70, j = "RIGHT", label = L.wCol_t },
    { key = "mix", x = MIX_X, w = MIX_W, j = "LEFT", label = L.wCol_mix },
    { key = "combat", x = 544, w = 60, j = "RIGHT", label = L.wCol_combat },
    { key = "share", x = 610, w = 64, j = "RIGHT", label = L.wCol_share },
}

local function ActTip(row)
    local e = row.entry
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(UI.ActName(e.act))
    GameTooltip:AddDoubleLine(L.total, U.Fmt(e.t), 1, 1, 1, 1, 1, 1)
    for _, st in ipairs(U.STATES) do
        local v = e.s[st] or 0
        if v > 0 then
            local c = UI.TipColor(st)
            local name = st == "dungeon" and L.runCombat or L[st]   -- in the weekly mix it is combat inside
            GameTooltip:AddDoubleLine(name, format("%s  %d%%", U.Fmt(v), U.Pct(v, e.t)), c[1], c[2], c[3], 1, 1, 1)
        end
    end
    GameTooltip:Show()
end

local function WeekTip(btn)
    local wk = btn.week
    if not wk then return end
    GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
    GameTooltip:AddLine(UI.Date(wk.key))
    GameTooltip:AddDoubleLine(L.total, U.FmtLong(wk.t), 1, 1, 1, 1, 1, 1)
    for _, act in ipairs(ns.D.ACTS) do
        local a = wk.acts[act]
        if a and a.t > 0 then
            local c = UI.ACT_COLOR[act]
            GameTooltip:AddDoubleLine(UI.ActName(act), U.Fmt(a.t), c[1] * 0.6 + 0.4, c[2] * 0.6 + 0.4, c[3] * 0.6 + 0.4, 1, 1, 1)
        end
    end
    GameTooltip:Show()
end

local function BuildWeek(page)
    W.title = UI.Text(page, "GameFontNormal", "LEFT", 668)
    W.title:SetPoint("TOPLEFT", 16, -42)
    W.notMax = UI.Muted(page, 16, -42, 668, true)
    W.notMax:SetText(L.wNotMax)

    W.table = UI.Table(page, { top = -84, rows = 5, cols = ACT_COLS, onEnter = ActTip })
    for _, r in ipairs(W.table.rows) do
        r.swatch = UI.Rect(r, 1, 1, 1, 1)
        r.swatch:SetSize(9, 9)
        r.swatch:SetPoint("LEFT", 4, 0)
        r.stack = {}
        for _, st in ipairs(U.STATES) do
            local t = UI.Rect(r, unpack(UI.COLOR[st]))
            t:SetHeight(9)
            r.stack[st] = t
        end
    end

    W.weeksHead = UI.Heading(page, 16, -190, format(L.wWeeks, WEEKS))
    W.weekParts = { W.weeksHead }   -- hidden together below max level
    W.weekParts[#W.weekParts + 1] = UI.Hline(page, CHART_X, CHART_TOP - CHART_H, CHART_W, 0.2)
    local slot = CHART_W / WEEKS
    for i = 1, WEEKS do
        local col = { segs = {} }
        local x = CHART_X + (i - 1) * slot + (slot - 44) / 2
        for _, act in ipairs(ns.D.ACTS) do
            local t = UI.Rect(page, unpack(UI.ACT_COLOR[act]))
            t:SetWidth(44)
            col.segs[act] = t
        end
        col.x = x
        col.total = UI.Text(page, "GameFontHighlightSmall", "CENTER", slot)
        col.label = UI.Text(page, "GameFontHighlightSmall", "CENTER", slot)
        col.label:SetPoint("TOPLEFT", CHART_X + (i - 1) * slot, CHART_TOP - CHART_H - 4)
        col.label:SetTextColor(unpack(UI.MUTED))
        col.btn = CreateFrame("Button", nil, page)
        col.btn:SetSize(slot, CHART_H + 16)
        col.btn:SetPoint("TOPLEFT", CHART_X + (i - 1) * slot, CHART_TOP + 16)
        col.btn:SetScript("OnEnter", WeekTip)
        col.btn:SetScript("OnLeave", UI.HideTip)
        W.cols[i] = col
    end
    -- activity legend
    local lx = 16
    for _, act in ipairs(ns.D.ACTS) do
        local sw = UI.Rect(page, unpack(UI.ACT_COLOR[act]))
        W.weekParts[#W.weekParts + 1] = sw
        sw:SetSize(9, 9)
        sw:SetPoint("TOPLEFT", lx, -318)
        local fs = UI.Text(page, "GameFontHighlightSmall")
        fs:SetPoint("LEFT", sw, "RIGHT", 4, 0)
        fs:SetText(UI.ActName(act))
        W.weekParts[#W.weekParts + 1] = fs
        lx = lx + 13 + floor(fs:GetStringWidth()) + 18
    end
    W.noWeeks = UI.Muted(page, 16, -212, 668, true)
    W.noWeeks:SetText(L.noData)

    W.instHead = UI.Heading(page, 16, -340, L.wInst)
    W.inst = UI.Text(page, "GameFontHighlightSmall", "LEFT", 668, true)
    W.inst:SetPoint("TOPLEFT", 16, -360)
    W.split = {}
    for _, s in ipairs(SPLIT) do
        local t = UI.Rect(page, unpack(UI.COLOR[s.col]))
        t:SetHeight(10)
        W.split[s.key] = t
    end
    W.splitBg = UI.Shade(page, 0.10)
    W.splitBg:SetSize(668, 10)
    W.splitBg:SetPoint("TOPLEFT", 16, -394)
    W.instY = -340
end

local function HideInstSplit()
    for _, t in pairs(W.split) do t:Hide() end
    W.splitBg:Hide()
end

local function RefreshWeek()
    local c = UI.Ctx()
    local weeks = ns.AD.Weeks(c, WEEKS)
    local this = weeks.this
    -- below max level there is nothing here yet: dungeon runs while leveling belong to the Leveling topic
    local endgame = c.cur >= c.maxLevel or #weeks.list > 0
    W.title:SetText(format(L.wTitle, U.FmtLong(this.t)))
    W.title:SetShown(endgame)
    W.notMax:SetShown(not endgame)
    for _, part in ipairs(W.weekParts) do part:SetShown(endgame) end
    W.instHead:SetShown(endgame)
    W.inst:SetShown(endgame)
    if not endgame then
        W.table:SetShown(false)
        for _, col in ipairs(W.cols) do
            for _, seg in pairs(col.segs) do seg:Hide() end
            col.total:Hide(); col.label:Hide(); col.btn:Hide()
        end
        W.noWeeks:Hide()
        HideInstSplit()
        return
    end

    local rows = {}
    for _, act in ipairs(ns.D.ACTS) do
        local a = this.acts[act]
        if a and a.t > 0 then rows[#rows + 1] = { act = act, t = a.t, s = a.s } end
    end
    table.sort(rows, function(a, b) return a.t > b.t end)
    W.table:Fill(rows, function(r, e)
        local col = UI.ACT_COLOR[e.act]
        r.swatch:SetColorTexture(col[1], col[2], col[3], 1)
        r.cells.act:SetText(UI.ActName(e.act))
        r.cells.t:SetText(U.Fmt(e.t))
        r.cells.mix:SetText("")
        local x = MIX_X
        for _, st in ipairs(U.STATES) do
            local seg = r.stack[st]
            local wd = MIX_W * (e.s[st] or 0) / e.t
            if wd >= 0.5 then
                seg:ClearAllPoints()
                seg:SetPoint("LEFT", r, "LEFT", x, 0)
                seg:SetWidth(wd)
                seg:Show()
                x = x + wd
            else
                seg:Hide()
            end
        end
        r.cells.combat:SetText(U.Pct((e.s.combat or 0) + (e.s.dungeon or 0), e.t) .. "%")
        r.cells.share:SetText(U.Pct(e.t, this.t) .. "%")
    end)
    W.table:SetShown(#rows > 0)

    -- last weeks (the current one last)
    local list = weeks.list
    local top = 1
    for _, wk in ipairs(list) do top = max(top, wk.t) end
    for i = 1, WEEKS do
        local col, wk = W.cols[i], list[#list - WEEKS + i]
        col.btn.week = wk
        if wk then
            local y = CHART_TOP - CHART_H
            for _, act in ipairs(ns.D.ACTS) do
                local a = wk.acts[act]
                local h = a and CHART_H * a.t / top or 0
                local seg = col.segs[act]
                if h >= 0.5 then
                    seg:ClearAllPoints()
                    seg:SetPoint("BOTTOMLEFT", seg:GetParent(), "TOPLEFT", col.x, y)
                    seg:SetHeight(h)
                    seg:Show()
                    y = y + h
                else
                    seg:Hide()
                end
            end
            col.total:ClearAllPoints()
            col.total:SetPoint("BOTTOM", col.label, "TOP", 0, y - (CHART_TOP - CHART_H) + 8)
            col.total:SetText(wk.t > 0 and U.FmtLong(wk.t) or "")
            col.total:Show()
            col.label:SetText(UI.Date(wk.key))
            if wk.key == c.week then col.label:SetTextColor(unpack(UI.HEAD)) else col.label:SetTextColor(unpack(UI.MUTED)) end
            col.label:Show()
            col.btn:Show()
        else
            for _, seg in pairs(col.segs) do seg:Hide() end
            col.total:Hide()
            col.label:Hide()
            col.btn:Hide()
        end
    end
    W.noWeeks:SetShown(endgame and #list == 0)

    -- inside instances this week
    local s = ns.AD.InstanceSplit(c, c.week, c.week and c.week + 7 * 86400)
    if s.n > 0 then
        local wait = s.idle + s.afk
        W.inst:SetText(format(L.wInstFmt, s.n, U.FmtLong(s.t), U.Fmt(s.boss), U.Fmt(s.trash), U.Fmt(s.travel + s.taxi),
            U.Fmt(wait), U.Fmt(s.dead)))
        local parts = { boss = s.boss, trash = s.trash, travel = s.travel + s.taxi, wait = wait, dead = s.dead }
        local sum = 0
        for _, v in pairs(parts) do sum = sum + v end
        local x = 16
        for _, sp in ipairs(SPLIT) do
            local t = W.split[sp.key]
            local wd = sum > 0 and 668 * parts[sp.key] / sum or 0
            if wd >= 0.5 then
                t:ClearAllPoints()
                t:SetPoint("TOPLEFT", x, W.instY - 54)
                t:SetWidth(wd)
                t:Show()
                x = x + wd
            else
                t:Hide()
            end
        end
        W.splitBg:Show()
    else
        W.inst:SetText(L.wNoInst)
        HideInstSplit()
    end
end

UI.AddTab({ key = "week", topic = "combat", label = L.tabWeek, Build = BuildWeek, Refresh = RefreshWeek, legend = true })

---------------------------------------------------------------------------
-- Instances: one page per scope (runs at max level in this topic, runs while leveling in the
-- Leveling topic). Each page has its own widgets; the analysis is cached per scope (UI.Get).
---------------------------------------------------------------------------
local INST_COLS = {
    { key = "name", x = 4, w = 180, j = "LEFT", label = L.iCol_name },
    { key = "kind", x = 188, w = 70, j = "LEFT", label = L.iCol_kind },
    { key = "n", x = 262, w = 44, j = "RIGHT", label = L.iCol_n },
    { key = "t", x = 310, w = 76, j = "RIGHT", label = L.iCol_t },
    { key = "fast", x = 390, w = 76, j = "RIGHT", label = L.iCol_fast },
    { key = "d", x = 470, w = 70, j = "RIGHT", label = L.iCol_d },
    { key = "boss", x = 544, w = 70, j = "RIGHT", label = L.iCol_boss },
    { key = "last", x = 618, w = 56, j = "RIGHT", label = L.iCol_last },
}
local RUN_COLS = {
    { key = "date", x = 4, w = 56, j = "LEFT", label = L.iCol_date },
    { key = "name", x = 64, w = 190, j = "LEFT", label = L.iCol_name },
    { key = "kind", x = 258, w = 64, j = "LEFT", label = L.iCol_kind },
    { key = "lv", x = 326, w = 36, j = "RIGHT", label = L.iCol_lv },
    { key = "time", x = 366, w = 70, j = "RIGHT", label = L.iCol_time },
    { key = "bosses", x = 440, w = 80, j = "RIGHT", label = L.iCol_bosses },
    { key = "deaths", x = 524, w = 60, j = "RIGHT", label = L.iCol_deaths },
}

local function InstTip(row)
    local e = row.entry
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(e.name or tostring(e.id))
    GameTooltip:AddDoubleLine(L.iCol_n, tostring(e.n), 1, 1, 1, 1, 1, 1)
    if e.medT then GameTooltip:AddDoubleLine(L.iCol_t, U.Fmt(e.medT), 1, 1, 1, 1, 1, 1) end
    if e.fastest then GameTooltip:AddDoubleLine(L.iCol_fast, U.Fmt(e.fastest), 1, 1, 1, 1, 1, 1) end
    GameTooltip:AddDoubleLine(L.deaths, tostring(e.d), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(L.iCol_boss, e.kills .. " / " .. e.wipes, 1, 1, 1, 1, 1, 1)
    GameTooltip:Show()
end

local function RunTip(row)
    local r = row.entry
    if not r then return end
    local db = UI.Ctx().db
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(r.n or tostring(r.i))
    GameTooltip:AddDoubleLine(UI.Date(r.s), L.lv .. (r.lv or "?"), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(L.total, U.Fmt(r.t), 1, 1, 1, 1, 1, 1)
    for _, st in ipairs(U.STATES) do
        local v = (r.st or {})[st] or 0
        if v > 0 then
            local c = UI.TipColor(st)
            -- inside a run, "dungeon" is its fighting
            local name = st == "dungeon" and L.runCombat or L[st]
            GameTooltip:AddDoubleLine(name, format("%s  %d%%", U.Fmt(v), U.Pct(v, r.t)), c[1], c[2], c[3], 1, 1, 1)
        end
    end
    for _, b in ipairs(r.b or {}) do
        local name = (db.enc or {})[b[1]] or tostring(b[1])
        local ok = b[2] == 1
        GameTooltip:AddDoubleLine(name, U.FmtShort(b[3] or 0), ok and 0.5 or 1, ok and 1 or 0.5, 0.5, 1, 1, 1)
    end
    if (r.d or 0) > 0 then GameTooltip:AddDoubleLine(L.deaths, tostring(r.d), 1, 1, 1, 1, 1, 1) end
    GameTooltip:Show()
end

-- def = { key, topic, label, cache (UI.Get key), none (text when there are no runs), foot }
local function InstPage(def)
    local I = {}
    local function Build(page)
        I.summary = UI.Text(page, "GameFontNormal", "LEFT", 668)
        I.summary:SetPoint("TOPLEFT", 16, -42)
        I.table = UI.Table(page, { top = -80, rows = 9, cols = INST_COLS, onEnter = InstTip })
        I.recentHead = UI.Heading(page, 16, -270, L.iRecent)
        I.runs = UI.Table(page, { top = -302, rows = 7, cols = RUN_COLS, onEnter = RunTip })
        I.foot = UI.Muted(page, 16, -446, 668, true)
        I.foot:SetText(def.foot)
        I.empty = UI.Muted(page, 16, -66, 668, true)
        I.empty:SetText(def.none)
    end

    local function Refresh()
        local res = UI.Get(def.cache)
        I.summary:SetText(format(L.iSummary, res.n))
        local topN = 1
        for _, e in ipairs(res.list) do topN = max(topN, e.n) end
        I.table:Fill(res.list, function(r, e)
            local c = r.cells
            c.name:SetText(e.name or tostring(e.id))
            c.kind:SetText(UI.KindName(e.k))
            c.n:SetText(tostring(e.n))
            c.t:SetText(e.medT and U.Fmt(e.medT) or "-")
            c.fast:SetText(e.fastest and U.Fmt(e.fastest) or "-")
            c.d:SetText(format("%.1f", e.dPer))
            c.boss:SetText((e.kills + e.wipes) > 0 and (e.kills .. " / " .. e.wipes) or "-")
            c.last:SetText(UI.Date(e.last))
            r:SetBar(e.n / topN)
        end)
        I.runs:Fill(res.recent, function(r, run)
            local c = r.cells
            local k, wipes = ns.AD.Kills(run)
            c.date:SetText(UI.Date(run.s))
            c.name:SetText(run.n or tostring(run.i))
            c.kind:SetText(UI.KindName(run.k))
            c.lv:SetText(tostring(run.lv or "-"))
            c.time:SetText(U.Fmt(run.t))
            c.bosses:SetText((k + wipes) > 0 and (k .. " / " .. wipes) or "-")
            c.deaths:SetText(tostring(run.d or 0))
        end)
        local any = res.n > 0
        I.empty:SetShown(not any)
        I.summary:SetShown(any)
        I.table:SetShown(any)
        I.runs:SetShown(any)
        I.recentHead:SetShown(any)
        I.foot:SetShown(true)
    end

    UI.AddTab({
        key = def.key, topic = def.topic, label = def.label, Build = Build, Refresh = Refresh,
        OnWheel = function(_, delta) I.table:Wheel(delta) end,
    })
end

InstPage({ key = "inst", topic = "combat", label = L.tabInst, cache = "inst", none = L.iNone, foot = L.iFoot })
-- the Leveling topic's Dungeons page (this file loads after the other leveling pages, so it comes last)
InstPage({ key = "dungeons", topic = "level", label = L.tabDungeons, cache = "lvinst", none = L.iNoneLevel, foot = L.iFootLevel })
