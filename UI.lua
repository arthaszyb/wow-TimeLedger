-- Main window: frame, two rows of tabs (topics, and the pages of the current topic),
-- shared widgets and the per-level tooltip.
-- Each page lives in its own file and registers itself with UI.AddTab.
local _, ns = ...
local U, A, L = ns.U, ns.A, ns.L
local UI = {}
ns.UI = UI

local floor, max, min = math.floor, math.max, math.min
local format = string.format

UI.WHITE = "Interface\\Buttons\\WHITE8X8"
-- pages are laid out in a 700x490 area; the padding keeps them clear of the dialog border.
-- SUBH is the row of page tabs under the topic tabs: pages start that much lower.
UI.PAD_X, UI.PAD_TOP, UI.PAD_BOTTOM, UI.SUBH = 14, 16, 14, 22
UI.FW, UI.FH = 700 + 2 * UI.PAD_X, 490 + UI.SUBH + UI.PAD_TOP + UI.PAD_BOTTOM
-- Parchment theme, like the quest frame: dark ink on paper, no text shadows.
-- Category colours are deep enough to read on parchment.
UI.COLOR = {
    combat = { 0.76, 0.18, 0.14 }, dungeon = { 0.08, 0.50, 0.44 }, travel = { 0.17, 0.43, 0.76 }, taxi = { 0.47, 0.33, 0.74 },
    idle = { 0.58, 0.52, 0.40 }, afk = { 0.38, 0.40, 0.46 }, dead = { 0.17, 0.17, 0.19 },
}
UI.INK = { 0.12, 0.08, 0.03 }      -- body text
UI.HEAD = { 0.42, 0.15, 0.03 }     -- headings and labels
UI.EFF = { 0.60, 0.36, 0.0 }       -- "effective" numbers, effective share
UI.CUR = { 0.05, 0.42, 0.08 }      -- current level
UI.MUTED = { 0.36, 0.28, 0.18 }    -- explanatory text
UI.SLOW = { 0.72, 0.16, 0.04 }
UI.FAST = { 0.05, 0.30, 0.62 }
UI.SHADE = { 0.24, 0.14, 0.04 }    -- overlays: row highlight, bar backgrounds, grid lines
UI.PRIOR_FILL, UI.PRIOR_EDGE = { 0.24, 0.14, 0.04, 0.06 }, { 0.24, 0.14, 0.04, 0.55 }
UI.PARCHMENT_ATLAS = { "QuestBG-Parchment", "QuestDetailsBackgrounds", "Quest-Parchment" }
UI.PARCHMENT_FILE = "Interface\\QuestFrame\\QuestBG"
UI.PARCHMENT_COLOR = { 0.86, 0.78, 0.60 }
UI.BORDER = "Interface\\DialogFrame\\UI-DialogBox-Border"

local W = { tabs = {}, pages = {}, topics = {} }
UI.W = W
local tabs, current = {}, nil
local topics, lastTab = {}, {}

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

-- Translucent dark-brown overlay (highlights, empty bar backgrounds, lines)
function UI.Shade(parent, a, layer)
    return UI.Rect(parent, UI.SHADE[1], UI.SHADE[2], UI.SHADE[3], a, layer)
end

-- The game's own fonts, coloured like quest text: "Normal" templates are headings,
-- everything else is body text. Text with a width is single-line (ellipsis when
-- too long) unless wrap is set.
function UI.Text(parent, template, justify, w, wrap)
    template = template or "GameFontHighlightSmall"
    local fs = parent:CreateFontString(nil, "OVERLAY", template)
    if w then
        fs:SetWidth(w)
        fs:SetWordWrap(wrap and true or false)
    end
    fs:SetJustifyH(justify or "LEFT")
    fs:SetShadowOffset(0, 0)
    if template:find("Normal") then fs:SetTextColor(unpack(UI.HEAD)) else fs:SetTextColor(unpack(UI.INK)) end
    return fs
end

function UI.Hline(parent, x, y, w, a)
    local t = UI.Shade(parent, (a or 0.12) * 1.8)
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
    b.bg = UI.Shade(b, 0.08, "BACKGROUND")
    b.bg:SetAllPoints(b)
    b.ul = UI.Rect(b, UI.HEAD[1], UI.HEAD[2], UI.HEAD[3], 1)
    b.ul:SetPoint("BOTTOMLEFT", 0, 0)
    b.ul:SetPoint("BOTTOMRIGHT", 0, 0)
    b.ul:SetHeight(1)
    b:SetScript("OnClick", onClick)
    function b:SetSelected(on)
        self.ul:SetShown(on)
        if on then self.label:SetTextColor(unpack(UI.HEAD)) else self.label:SetTextColor(unpack(UI.MUTED)) end
    end
    return b
end

-- Horizontal share bar (background + fill)
function UI.ShareBar(parent, w, h, r, g, b)
    local o = {}
    o.bg = UI.Shade(parent, 0.10)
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

-- category colours brightened for the dark game tooltip
function UI.TipColor(st)
    local c = UI.COLOR[st]
    return { min(1, c[1] * 0.6 + 0.4), min(1, c[2] * 0.6 + 0.4), min(1, c[3] * 0.6 + 0.4) }
end

---------------------------------------------------------------------------
-- Analysis context, rebuilt once per refresh; expensive results are memoized
---------------------------------------------------------------------------
local ctx
function UI.Ctx()
    if ctx then return ctx end
    local db, adb = ns.T.DB()
    ctx = {
        -- this computer's records merged with those imported from other computers (Sync.lua)
        db = ns.S.View(db), adb = adb, cur = ns.T.CurLevel(), maxLevel = ns.T.MaxLevel(),
        now = U.SafeNum(time) or 0, key = ns.T.CharKey(), xp = U.SafeNum(UnitXP, "player"),
        today = ns.D.DayKey(), week = ns.D.WeekKey(),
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
        elseif key == "rep" then c.rep = ns.AD.Reputation(c)
        elseif key == "honor" then c.honor = ns.AD.Honor(c)
        elseif key == "prof" then c.prof = ns.AD.Professions(c)
        elseif key == "inst" then c.inst = ns.AD.Instances(c, "endgame")
        elseif key == "lvinst" then c.lvinst = ns.AD.Instances(c, "level")
        elseif key == "gold" then c.gold = ns.AD.Gold(c)
        end
    end
    return c[key] or nil
end

function UI.MapName(id)
    return (UI.Ctx().db.maps[id]) or L.unknown
end

function UI.LevelLabel(key)
    if key == -1 then
        return L.lv .. "1-" .. ((UI.Ctx().db.preLv or 2) - 1)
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
    local db = UI.Ctx().db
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
            -- the tooltip keeps the game's dark style, so it uses light colours
            local col = dev > 0.15 and { 1, 0.55, 0.35 } or (dev < -0.15 and { 0.45, 0.85, 1 } or { 0.8, 0.8, 0.8 })
            GameTooltip:AddDoubleLine(L.expected, format("%s  (%s)", U.Fmt(e), U.FmtChange(dev)),
                0.8, 0.8, 0.8, col[1], col[2], col[3])
        end
    end
    if rec.t > 0 then
        local eff = U.EffOf(rec.s)
        GameTooltip:AddDoubleLine(L.effLabel, format("%s  %d%%", U.Fmt(eff), U.Pct(eff, rec.t)), 1, 0.82, 0.3, 1, 0.82, 0.3)
        for _, st in ipairs(U.STATES) do
            local v = rec.s[st] or 0
            if v > 0 then
                local col = UI.TipColor(st)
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
-- Topics, in tab order: { key, label, desc } (desc is shown under the topic tabs when it has one page)
function UI.AddTopic(def)
    topics[#topics + 1] = def
end

-- def = { key, label, topic (default "level"), Build(page), Refresh(page), OnWheel(page, delta), legend = bool }
function UI.AddTab(def)
    def.topic = def.topic or "level"
    tabs[#tabs + 1] = def
end

local function TopicTabs(topic)
    local out = {}
    for _, def in ipairs(tabs) do if def.topic == topic then out[#out + 1] = def end end
    return out
end
UI.TopicTabs = TopicTabs

local function TopicDef(key)
    for _, t in ipairs(topics) do if t.key == key then return t end end
end

-- Topic tab: heading font, sized to its label
local function MakeTopicButton(def, x)
    local b = CreateFrame("Button", nil, W.f)
    b.label = UI.Text(b, "GameFontNormal", "CENTER")
    b.label:SetText(def.label)
    local w = max(64, floor(b.label:GetStringWidth() + 20))
    b:SetSize(w, 24)
    b.label:SetWidth(w)
    b:SetPoint("TOPLEFT", x + UI.PAD_X, -6 - UI.PAD_TOP)
    b.label:SetPoint("CENTER", 0, 0)
    b.ul = UI.Rect(b, UI.HEAD[1], UI.HEAD[2], UI.HEAD[3], 1)
    b.ul:SetPoint("BOTTOMLEFT", 6, 0)
    b.ul:SetPoint("BOTTOMRIGHT", -6, 0)
    b.ul:SetHeight(2)
    b:SetScript("OnClick", function() UI.ShowTopic(def.key) end)
    W.topics[def.key] = b
    return w
end

-- Page tab in the second row: small text, muted unless selected
local function MakeTabButton(def, x)
    local b = CreateFrame("Button", nil, W.f)
    b.label = UI.Text(b, "GameFontNormalSmall", "CENTER")
    b.label:SetText(def.label)
    local w = max(48, floor(b.label:GetStringWidth() + 16))
    b:SetSize(w, 18)
    b.label:SetWidth(w)
    b:SetPoint("TOPLEFT", x + UI.PAD_X, -33 - UI.PAD_TOP)
    b.label:SetPoint("CENTER", 0, 1)
    b.ul = UI.Rect(b, UI.HEAD[1], UI.HEAD[2], UI.HEAD[3], 1)
    b.ul:SetPoint("BOTTOMLEFT", 4, 0)
    b.ul:SetPoint("BOTTOMRIGHT", -4, 0)
    b.ul:SetHeight(1)
    b:SetScript("OnClick", function() UI.SetTab(def.key) end)
    W.tabs[def.key] = b
    return w
end

local function BuildLegend(f)
    local lg = CreateFrame("Frame", nil, f)
    lg:SetPoint("TOPLEFT", UI.PAD_X, -UI.PAD_TOP)
    lg:SetPoint("BOTTOMRIGHT", -UI.PAD_X, UI.PAD_BOTTOM)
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
    pb:SetPoint("BOTTOMLEFT", x0 + #U.INV_LIST * slot + 16, 17)
    local pl = UI.Text(lg, "GameFontHighlightSmall")
    pl:SetPoint("LEFT", pb, "RIGHT", 3, 0)
    pl:SetText(L.priorTip)
    pl:SetTextColor(unpack(UI.MUTED))
end

-- Parchment page: the quest frame's atlas if the client has one, else the classic
-- quest background file, else a plain parchment colour
function UI.Parchment(f)
    local bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetPoint("TOPLEFT", 11, -11)
    bg:SetPoint("BOTTOMRIGHT", -11, 11)
    for _, atlas in ipairs(UI.PARCHMENT_ATLAS) do
        if C_Texture and C_Texture.GetAtlasInfo and U.Safe(C_Texture.GetAtlasInfo, atlas) then
            bg:SetAtlas(atlas)
            return bg
        end
    end
    if bg:SetTexture(UI.PARCHMENT_FILE) then return bg end
    bg:SetColorTexture(UI.PARCHMENT_COLOR[1], UI.PARCHMENT_COLOR[2], UI.PARCHMENT_COLOR[3], 1)
    return bg
end

function UI.Build()
    local f = CreateFrame("Frame", "TimeLedgerFrame", UIParent, "BackdropTemplate")
    W.f = f
    f:SetSize(UI.FW, UI.FH)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    -- the classic dialog border around a parchment page, like the quest frame
    f:SetBackdrop({ edgeFile = UI.BORDER, edgeSize = 32, insets = { left = 11, right = 11, top = 11, bottom = 11 } })
    UI.Parchment(f)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, "TimeLedgerFrame")

    local title = UI.Text(f, "QuestTitleFont")
    title:SetTextColor(unpack(UI.INK))
    title:SetPoint("TOPLEFT", 14 + UI.PAD_X, -12 - UI.PAD_TOP)
    title:SetText(L.title)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -5, -5)
    -- export / import between computers, left of the close button
    local sync = CreateFrame("Button", nil, f)
    sync.label = UI.Text(sync, "GameFontNormalSmall", "CENTER")
    sync.label:SetText(L.syncButton)
    local sw = max(56, floor(sync.label:GetStringWidth() + 16))
    sync:SetSize(sw, 18)
    sync.label:SetWidth(sw)
    sync.label:SetPoint("CENTER", 0, 1)
    sync:SetPoint("TOPRIGHT", -40, -10 - UI.PAD_TOP)
    sync.bg = UI.Shade(sync, 0.08, "BACKGROUND")
    sync.bg:SetAllPoints(sync)
    sync:SetHighlightTexture(UI.WHITE)
    sync:GetHighlightTexture():SetVertexColor(UI.SHADE[1], UI.SHADE[2], UI.SHADE[3], 0.12)
    sync:SetScript("OnClick", function() UI.ShowSync() end)
    W.sync = sync

    local x = max(104, floor(title:GetStringWidth() + 26))   -- topic tabs start after the title
    for _, t in ipairs(topics) do
        x = x + MakeTopicButton(t, x) + 2
        -- the topic's pages in the second row, aligned with the title
        local px = 10
        for _, def in ipairs(TopicTabs(t.key)) do
            px = px + MakeTabButton(def, px) + 4
            local page = CreateFrame("Frame", nil, f)
            page:SetPoint("TOPLEFT", UI.PAD_X, -UI.PAD_TOP - UI.SUBH)
            page:SetPoint("BOTTOMRIGHT", -UI.PAD_X, UI.PAD_BOTTOM)
            page:Hide()
            W.pages[def.key] = page
            def.Build(page)
        end
    end
    -- one-line description in place of the page tabs for topics with a single page
    W.topicDesc = UI.Text(f, "GameFontHighlightSmall", "LEFT", 680)
    W.topicDesc:SetPoint("TOPLEFT", 14 + UI.PAD_X, -36 - UI.PAD_TOP)
    W.topicDesc:SetTextColor(unpack(UI.MUTED))
    BuildLegend(f)

    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        local def = UI.TabDef(current)
        if def and def.OnWheel then
            def.OnWheel(W.pages[current], delta)
            UI.Refresh()
        end
    end)
    f:SetScript("OnHide", function() U.ClearUnpacked() end)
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
    local topic = UI.TabDef(key).topic
    lastTab[topic] = key
    local siblings = TopicTabs(topic)
    for _, def in ipairs(tabs) do
        local on = def.key == key
        W.pages[def.key]:SetShown(on)
        local b = W.tabs[def.key]
        b:SetShown(def.topic == topic and #siblings > 1)
        b.ul:SetShown(on)
        if on then b.label:SetTextColor(unpack(UI.HEAD)) else b.label:SetTextColor(unpack(UI.MUTED)) end
    end
    for _, t in ipairs(topics) do W.topics[t.key].ul:SetShown(t.key == topic) end
    local td = TopicDef(topic)
    W.topicDesc:SetShown(#siblings <= 1 and td and td.desc ~= nil)
    W.topicDesc:SetText(td and td.desc or "")
    W.legend:SetShown(UI.TabDef(key).legend and true or false)
    UI.Refresh()
end

-- Open a topic on the page that was last shown in it
function UI.ShowTopic(topic)
    local key = lastTab[topic]
    if not key then
        local list = TopicTabs(topic)
        key = list[1] and list[1].key
    end
    if key then UI.SetTab(key) end
end

function UI.IsTopic(key) return TopicDef(key) ~= nil end

function UI.Refresh()
    if not W.f or not W.f:IsShown() then return end
    ctx = nil
    local def = UI.TabDef(current)
    def.Refresh(W.pages[current])
end

function UI.Show(key)
    W.f:Show()
    if key and UI.IsTopic(key) then UI.ShowTopic(key) elseif key then UI.SetTab(key) end
end

UI.AddTopic({ key = "level", label = L.topicLevel })
UI.AddTopic({ key = "rep", label = L.topicRep, desc = L.descRep })
UI.AddTopic({ key = "honor", label = L.topicHonor, desc = L.descHonor })
UI.AddTopic({ key = "prof", label = L.topicProf, desc = L.descProf })
UI.AddTopic({ key = "combat", label = L.topicCombat })
UI.AddTopic({ key = "gold", label = L.topicGold, desc = L.descGold })

function UI.ToggleWindow()
    W.f:SetShown(not W.f:IsShown())
end
