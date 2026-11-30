-- Main window: frame, tab bar, shared widgets and the per-level tooltip.
-- Each tab lives in its own file and registers itself with UI.AddTab.
local _, ns = ...
local U, A, L = ns.U, ns.A, ns.L
local UI = {}
ns.UI = UI

local max, min = math.max, math.min
local format = string.format

UI.WHITE = "Interface\\Buttons\\WHITE8X8"
UI.FW, UI.FH = 700, 490
UI.COLOR = {
    combat = { 0.90, 0.30, 0.28 }, travel = { 0.30, 0.65, 0.95 }, taxi = { 0.60, 0.50, 0.92 },
    idle = { 0.72, 0.70, 0.64 }, afk = { 0.48, 0.50, 0.56 }, dead = { 0.30, 0.30, 0.34 },
}
UI.EFF = { 1, 0.82, 0.3 }          -- "effective" numbers, effective share
UI.CUR = { 0.45, 1, 0.45 }         -- current level
UI.MUTED = { 0.75, 0.75, 0.78 }    -- explanatory text
UI.SLOW = { 1, 0.55, 0.35 }
UI.FAST = { 0.45, 0.85, 1 }
UI.PRIOR_FILL, UI.PRIOR_EDGE = { 1, 1, 1, 0.05 }, { 1, 1, 1, 0.35 }

local W = { tabs = {}, pages = {} }
UI.W = W
local tabs, current = {}, nil

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------
function UI.Bar(parent, layer)
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    t:SetTexture(UI.WHITE)
    return t
end

function UI.Rect(parent, r, g, b, a, layer)
    local t = UI.Bar(parent, layer)
    t:SetColorTexture(r, g, b, a or 1)
    return t
end

-- Text with a width is single-line (ellipsis when too long) unless wrap is set
function UI.Text(parent, template, justify, w, wrap)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    if w then
        fs:SetWidth(w)
        fs:SetWordWrap(wrap and true or false)
    end
    fs:SetJustifyH(justify or "LEFT")
    return fs
end

function UI.Hline(parent, x, y, w, a)
    local t = UI.Rect(parent, 1, 1, 1, a or 0.12)
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    t:SetSize(w, 1)
    return t
end

-- Placeholder for time played before install: faint fill with a thin outline,
-- so it never looks like one of the categories
function UI.PriorBox(parent)
    local b = CreateFrame("Frame", nil, parent)
    local fill = b:CreateTexture(nil, "ARTWORK")
    fill:SetAllPoints(b)
    fill:SetColorTexture(unpack(UI.PRIOR_FILL))
    local function Edge(p1, p2, horizontal)
        local e = b:CreateTexture(nil, "OVERLAY")
        e:SetColorTexture(unpack(UI.PRIOR_EDGE))
        e:SetPoint(p1, b, p1, 0, 0)
        e:SetPoint(p2, b, p2, 0, 0)
        if horizontal then e:SetHeight(1) else e:SetWidth(1) end
    end
    Edge("TOPLEFT", "TOPRIGHT", true); Edge("BOTTOMLEFT", "BOTTOMRIGHT", true)
    Edge("TOPLEFT", "BOTTOMLEFT"); Edge("TOPRIGHT", "BOTTOMRIGHT")
    return b
end

-- Small toggle button with an underline when selected
function UI.Toggle(parent, label, w, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, 18)
    b.label = UI.Text(b, "GameFontHighlightSmall", "CENTER", w)
    b.label:SetPoint("CENTER", 0, 1)
    b.label:SetText(label)
    b.bg = UI.Rect(b, 1, 1, 1, 0.06, "BACKGROUND")
    b.bg:SetAllPoints(b)
    b.ul = UI.Rect(b, 1, 0.5, 0.2, 1)
    b.ul:SetPoint("BOTTOMLEFT", 0, 0)
    b.ul:SetPoint("BOTTOMRIGHT", 0, 0)
    b.ul:SetHeight(1)
    b:SetScript("OnClick", onClick)
    function b:SetSelected(on)
        self.ul:SetShown(on)
        if on then self.label:SetTextColor(1, 0.82, 0) else self.label:SetTextColor(0.8, 0.8, 0.8) end
    end
    return b
end

-- Horizontal share bar (background + fill)
function UI.ShareBar(parent, w, h, r, g, b)
    local o = {}
    o.bg = UI.Rect(parent, 1, 1, 1, 0.06)
    o.bg:SetSize(w, h)
    o.fg = UI.Rect(parent, r, g, b, 1)
    o.fg:SetHeight(h)
    o.w = w
    function o:SetPoint(...)
        self.bg:SetPoint(...)
        self.fg:SetPoint(...)
    end
    function o:SetValue(v)
        v = max(0, min(1, v or 0))
        self.fg:SetWidth(max(0.01, self.w * v))
        self.fg:SetShown(v > 0 and self.bg:IsShown())
    end
    function o:SetShown(on)
        self.bg:SetShown(on)
        if not on then self.fg:Hide() end
    end
    return o
end

function UI.HideTip() GameTooltip:Hide() end

---------------------------------------------------------------------------
-- Analysis context, rebuilt once per refresh; expensive results are memoized
---------------------------------------------------------------------------
local ctx
function UI.Ctx()
    if ctx then return ctx end
    local db, adb = ns.T.DB()
    ctx = {
        db = db, adb = adb, cur = ns.T.CurLevel(), maxLevel = ns.T.MaxLevel(),
        now = U.SafeNum(time) or 0, key = ns.T.CharKey(), xp = U.SafeNum(UnitXP, "player"),
    }
    return ctx
end

function UI.Get(key)
    local c = UI.Ctx()
    if c[key] == nil then
        if key == "levels" then c.levels = A.Levels(c)
        elseif key == "trend" then c.trend = A.Trend(UI.Get("levels")) or false
        elseif key == "totals" then c.totals = A.Totals(c)
        elseif key == "zones" then c.zones = A.Zones(c)
        end
    end
    return c[key] or nil
end

function UI.MapName(id)
    local db = ns.T.DB()
    return (db.maps[id]) or L.unknown
end

function UI.LevelLabel(key)
    if key == -1 then
        local db = ns.T.DB()
        return L.lv .. "1-" .. ((db.preLv or 2) - 1)
    end
    return L.lv .. key
end

function UI.LevelTitle(key)
    if key ~= UI.Ctx().cur then return UI.LevelLabel(key) end
    return UI.LevelLabel(key) .. format(L.currentFmt, L.current)
end

---------------------------------------------------------------------------
-- Tooltip for one level, used by the list, the charts and the insights
---------------------------------------------------------------------------
function UI.LevelTip(owner)
    local db = ns.T.DB()
    local lv = owner.key
    local rec = lv and db.lv[lv]
    if not rec then return end
    local p = rec.p or 0
    local c = UI.Ctx()
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(UI.LevelTitle(lv))
    GameTooltip:AddDoubleLine(L.total, U.Fmt(rec.t + p), 1, 1, 1, 1, 1, 1)
    if lv > 0 and lv < c.cur then
        local e, dev = A.Expected(UI.Get("trend"), lv, rec.t + p)
        if e then
            local col = dev > 0.15 and UI.SLOW or (dev < -0.15 and UI.FAST or UI.MUTED)
            GameTooltip:AddDoubleLine(L.expected, format("%s  (%s)", U.Fmt(e), U.FmtChange(dev)),
                UI.MUTED[1], UI.MUTED[2], UI.MUTED[3], col[1], col[2], col[3])
        end
    end
    if rec.t > 0 then
        local eff = U.EffOf(rec.s)
        local r, g, b = unpack(UI.EFF)
        GameTooltip:AddDoubleLine(L.effLabel, format("%s  %d%%", U.Fmt(eff), U.Pct(eff, rec.t)), r, g, b, r, g, b)
        for _, st in ipairs(U.STATES) do
            local v = rec.s[st] or 0
            if v > 0 then
                local col = UI.COLOR[st]
                GameTooltip:AddDoubleLine(L[st], format("%s  %d%%", U.Fmt(v), U.Pct(v, rec.t)), col[1], col[2], col[3], 1, 1, 1)
            end
        end
    end
    if p > 0 then GameTooltip:AddDoubleLine(L.priorTip, U.Fmt(p), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7) end
    if (rec.xp or 0) > 0 and rec.t >= A.MIN_RATE_MS then
        GameTooltip:AddDoubleLine(L.xph, U.FmtNum(rec.xp / (rec.t / U.HOUR)), 1, 1, 1, 1, 1, 1)
        if rec.xq then
            GameTooltip:AddDoubleLine(L.questShare, U.Pct(min(rec.xq, rec.xp), rec.xp) .. "%", 1, 1, 1, 1, 1, 1)
        end
    end
    if rec.d then GameTooltip:AddDoubleLine(L.deaths, tostring(rec.d), 1, 1, 1, 1, 1, 1) end
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Window and tabs
---------------------------------------------------------------------------
-- def = { key, label, Build(page), Refresh(page), OnWheel(page, delta), legend = bool }
function UI.AddTab(def)
    tabs[#tabs + 1] = def
end

local function MakeTabButton(def, x)
    local b = CreateFrame("Button", nil, W.f)
    b:SetSize(72, 24)
    b:SetPoint("TOPLEFT", x, -6)
    b.label = UI.Text(b, "GameFontNormal", "CENTER", 72)
    b.label:SetPoint("CENTER", 0, 0)
    b.label:SetText(def.label)
    b.ul = UI.Rect(b, 1, 0.5, 0.2, 1)
    b.ul:SetPoint("BOTTOMLEFT", 6, 0)
    b.ul:SetPoint("BOTTOMRIGHT", -6, 0)
    b.ul:SetHeight(2)
    b:SetScript("OnClick", function() UI.SetTab(def.key) end)
    W.tabs[def.key] = b
end

local function BuildLegend(f)
    local lg = CreateFrame("Frame", nil, f)
    lg:SetAllPoints(f)
    W.legend = lg
    -- both rows share the same columns
    local lblEff, lblInv = UI.Text(lg, "GameFontNormalSmall"), UI.Text(lg, "GameFontNormalSmall")
    lblEff:SetText(L.legendEff); lblInv:SetText(L.legendInv)
    local x0 = 14 + max(lblEff:GetStringWidth(), lblInv:GetStringWidth()) + 6
    local items, slot = {}, 0
    for _, st in ipairs(U.STATES) do
        local fs = UI.Text(lg, "GameFontHighlightSmall")
        fs:SetText(L[st])
        items[st] = fs
        slot = max(slot, 13 + fs:GetStringWidth() + 14)
    end
    local function Row(lbl, states, ly)
        lbl:SetPoint("BOTTOMLEFT", 14, ly)
        for i, st in ipairs(states) do
            local sw = UI.Rect(lg, unpack(UI.COLOR[st]))
            sw:SetSize(10, 10)
            sw:SetPoint("BOTTOMLEFT", x0 + (i - 1) * slot, ly + 1)
            items[st]:SetPoint("LEFT", sw, "RIGHT", 3, 0)
        end
    end
    Row(lblEff, U.EFF_LIST, 36)
    Row(lblInv, U.INV_LIST, 16)
    local pb = UI.PriorBox(lg)
    pb:SetSize(10, 10)
    pb:SetPoint("BOTTOMLEFT", x0 + 3 * slot + 16, 17)
    local pl = UI.Text(lg, "GameFontHighlightSmall")
    pl:SetPoint("LEFT", pb, "RIGHT", 3, 0)
    pl:SetText(L.priorTip)
    pl:SetTextColor(unpack(UI.MUTED))
end

function UI.Build()
    local f = CreateFrame("Frame", "TimeLedgerFrame", UIParent, "BackdropTemplate")
    W.f = f
    f:SetSize(UI.FW, UI.FH)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetBackdrop({ bgFile = UI.WHITE, edgeFile = UI.WHITE, edgeSize = 1 })
    f:SetBackdropColor(0.07, 0.07, 0.09, 0.95)
    f:SetBackdropBorderColor(0.3, 0.3, 0.36, 1)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, "TimeLedgerFrame")

    local title = UI.Text(f, "GameFontNormal")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText(L.title)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    for i, def in ipairs(tabs) do
        MakeTabButton(def, 104 + (i - 1) * 74)
        local page = CreateFrame("Frame", nil, f)
        page:SetAllPoints(f)
        page:Hide()
        W.pages[def.key] = page
        def.Build(page)
    end
    BuildLegend(f)

    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        local def = UI.TabDef(current)
        if def and def.OnWheel then
            def.OnWheel(W.pages[current], delta)
            UI.Refresh()
        end
    end)
    f:SetScript("OnShow", function()
        ns.T.UpdateAccount()
        for _, def in ipairs(tabs) do if def.OnOpen then def.OnOpen(W.pages[def.key]) end end
        UI.Refresh()
    end)
    UI.SetTab(tabs[1].key)
end

function UI.TabDef(key)
    for _, def in ipairs(tabs) do if def.key == key then return def end end
end

function UI.SetTab(key)
    if not UI.TabDef(key) then key = tabs[1].key end
    current = key
    for _, def in ipairs(tabs) do
        W.pages[def.key]:SetShown(def.key == key)
        W.tabs[def.key].ul:SetShown(def.key == key)
    end
    W.legend:SetShown(UI.TabDef(key).legend and true or false)
    UI.Refresh()
end

function UI.Refresh()
    if not W.f or not W.f:IsShown() then return end
    ctx = nil
    local def = UI.TabDef(current)
    def.Refresh(W.pages[current])
end

function UI.Show(key)
    W.f:Show()
    if key then UI.SetTab(key) end
end

function UI.ToggleWindow()
    W.f:SetShown(not W.f:IsShown())
end
