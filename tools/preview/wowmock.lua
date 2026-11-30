-- Minimal World of Warcraft UI mock. Usage:
--   lua5.1 wowmock.lua <addon.lua> <data.lua> <locale> [tab=overview|charts] [select=N] [hover=N] [scroll=N] > tree.json
local addonPath, dataPath, locale = arg[1], arg[2], arg[3] or "enUS"
local scen = {}
for i = 4, #arg do local k, v = arg[i]:match("^(%w+)=(.*)$"); if k then scen[k] = v end end

local function log(...) io.stderr:write(table.concat({ ... }, " "), "\n") end
print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end
    log(table.concat(t, "\t"))
end

---------------------------------------------------------------------------
-- object model
---------------------------------------------------------------------------
local ALL, FRAMES = {}, {}
local nextId = 0
local warned = {}
local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 5, FULLSCREEN_DIALOG = 6, TOOLTIP = 7 }
local LAYER = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 9 }

local FONTS = {
    GameFontNormal = { 12, { 1, 0.82, 0 } }, GameFontNormalSmall = { 10, { 1, 0.82, 0 } },
    GameFontHighlight = { 12, { 1, 1, 1 } }, GameFontHighlightSmall = { 10, { 1, 1, 1 } },
    GameFontNormalLarge = { 16, { 1, 0.82, 0 } },
    GameFontDisable = { 12, { 0.5, 0.5, 0.5 } }, GameFontDisableSmall = { 10, { 0.5, 0.5, 0.5 } },
}
local function fontFor(tpl)
    local f = FONTS[tpl or ""] or { 12, { 1, 1, 1 } }
    return f[1] + (locale == "zhCN" and 2 or 0), { f[2][1], f[2][2], f[2][3], 1 }
end

local M = { Region = {}, Frame = {}, Texture = {}, FontString = {} }
local function noop() end
local function mkmeta(kind)
    return {
        __index = function(t, k)
            local v = M[kind][k] or M.Region[k]
            if v ~= nil then return v end
            if type(k) == "string" and k:match("^[A-Z]") then
                if not warned[k] then warned[k] = true; log("[mock] unimplemented method: " .. k) end
                return noop
            end
            return nil
        end,
    }
end
local META = { Frame = mkmeta("Frame"), Texture = mkmeta("Texture"), FontString = mkmeta("FontString") }
M.Frame.__is = true
-- frame methods fall back to frame table, textures to Texture, plus Region (handled in mkmeta); Frame also gets Region.

local function newObj(kind, parent)
    nextId = nextId + 1
    local o = setmetatable({ _id = nextId, _kind = kind, _parent = parent, _points = {}, _shown = true, _alpha = 1 }, META[kind])
    ALL[#ALL + 1] = o
    return o
end

local R = M.Region
function R:SetSize(w, h) self._w, self._h = w, h end
function R:SetWidth(w) self._w = w end
function R:SetHeight(h) self._h = h end
function R:GetWidth() return self._w or (self._kind == "FontString" and self:GetStringWidth()) or 0 end
function R:GetHeight() return self._h or 0 end
function R:GetName() return self._name end
function R:GetParent() return self._parent end
function R:SetParent(p)
    local old = self._parent
    if old and old._children and self._kind == "Frame" then
        for i, c in ipairs(old._children) do if c == self then table.remove(old._children, i) break end end
    end
    self._parent = p
    if p and self._kind == "Frame" then p._children[#p._children + 1] = self end
end
function R:SetPoint(point, a, b, c, d)
    local rel, relPoint, x, y
    if type(a) == "number" then x, y = a, b
    else
        rel = a
        if type(rel) == "string" then rel = _G[rel] end
        if type(b) == "string" then relPoint, x, y = b, c, d
        elseif type(b) == "number" then x, y = b, c end
    end
    local an = { point = point, rel = rel or self._parent, relPoint = relPoint or point, x = x or 0, y = y or 0 }
    for i, p in ipairs(self._points) do if p.point == point then self._points[i] = an; return end end
    self._points[#self._points + 1] = an
end
function R:ClearAllPoints() self._points = {} end
function R:SetAllPoints(rel)
    if rel == nil or rel == true then rel = self._parent end
    self._points = {
        { point = "TOPLEFT", rel = rel, relPoint = "TOPLEFT", x = 0, y = 0 },
        { point = "BOTTOMRIGHT", rel = rel, relPoint = "BOTTOMRIGHT", x = 0, y = 0 },
    }
end
function R:IsShown() return self._shown end
function R:IsVisible()
    local o = self
    while o do
        if not o._shown then return false end
        o = o._parent
    end
    return true
end
local function fire(f, name, ...)
    local s = f._scripts and f._scripts[name]
    if s then s(f, ...) end
    if f._hooks and f._hooks[name] then for _, h in ipairs(f._hooks[name]) do h(f, ...) end end
end
local function cascade(f, name)
    fire(f, name)
    for _, c in ipairs(f._children or {}) do if c._shown then cascade(c, name) end end
end
function R:Show()
    if self._shown then return end
    self._shown = true
    if self._kind == "Frame" and (not self._parent or self._parent:IsVisible()) then cascade(self, "OnShow") end
end
function R:Hide()
    if not self._shown then return end
    local vis = self:IsVisible()
    self._shown = false
    if self._kind == "Frame" and vis then cascade(self, "OnHide") end
end
function R:SetShown(v) if v then self:Show() else self:Hide() end end
function R:SetAlpha(a) self._alpha = a end
function R:GetAlpha() return self._alpha end

-- Frame
local F = M.Frame
function F:CreateTexture(name, layer)
    local t = newObj("Texture", self)
    t._name, t._layer = name, layer or "ARTWORK"
    self._regions[#self._regions + 1] = t
    if name then _G[name] = t end
    return t
end
function F:CreateFontString(name, layer, template)
    local fs = newObj("FontString", self)
    fs._name, fs._layer = name, layer or "OVERLAY"
    fs._text, fs._wrap, fs._jh, fs._jv = "", true, "CENTER", "MIDDLE"
    fs._size, fs._color = fontFor(template)
    self._regions[#self._regions + 1] = fs
    if name then _G[name] = fs end
    return fs
end
function F:SetScript(n, fn) self._scripts[n] = fn end
function F:GetScript(n) return self._scripts[n] end
function F:HookScript(n, fn) self._hooks[n] = self._hooks[n] or {}; table.insert(self._hooks[n], fn) end
function F:EnableMouse() end
function F:EnableMouseWheel() end
function F:RegisterEvent(e) self._events[e] = true end
function F:UnregisterEvent(e) self._events[e] = nil end
function F:IsEventRegistered(e) return self._events[e] == true end
function F:SetFrameStrata(s) self._strata = s end
function F:GetFrameStrata() return self._strata or "MEDIUM" end
function F:SetBackdrop(b) self._backdrop = b end
function F:SetBackdropColor(r, g, b, a) self._bdBg = { r, g, b, a or 1 } end
function F:SetBackdropBorderColor(r, g, b, a) self._bdBorder = { r, g, b, a or 1 } end
function F:SetHighlightTexture(path)
    local t = self:CreateTexture(nil, "HIGHLIGHT")
    t._tex = path
    self._hl = t
    return t
end
function F:GetHighlightTexture() return self._hl end
function F:SetNormalTexture(path)
    local t = self._nt or self:CreateTexture(nil, "ARTWORK")
    t._tex = path; self._nt = t
    return t
end
function F:GetNormalTexture() return self._nt end
function F:SetMovable() end
function F:RegisterForDrag() end
function F:StartMoving() end
function F:StopMovingOrSizing() end
function F:GetChildren() return unpack(self._children) end

-- Texture
local T = M.Texture
function T:SetTexture(p, ...) if type(p) == "number" then self._color = { p, ... } else self._tex = p end end
function T:SetColorTexture(r, g, b, a) self._color = { r, g, b, a or 1 } end
function T:SetVertexColor(r, g, b, a) self._vc = { r, g, b, a or 1 } end
function T:SetDrawLayer(l) self._layer = l end

-- FontString
local S = M.FontString
function S:SetText(t) self._text = t == nil and "" or tostring(t) end
function S:GetText() return self._text end
function S:SetFormattedText(f, ...) self._text = string.format(f, ...) end
function S:SetTextColor(r, g, b, a) self._color = { r, g, b, a or 1 } end
function S:SetJustifyH(j) self._jh = j end
function S:SetJustifyV(j) self._jv = j end
function S:SetWordWrap(v) self._wrap = v and true or false end
function S:SetNonSpaceWrap() end
function S:SetMaxLines(n) self._maxLines = n end
function S:SetFontObject(o)
    local name = type(o) == "string" and o or (type(o) == "table" and o._fontName)
    if name then self._size, self._color = fontFor(name) end
end
function S:SetFont(_, size) if size then self._size = size end end
local function isWide(cp)
    return (cp >= 0x2E80 and cp <= 0x9FFF) or (cp >= 0xAC00 and cp <= 0xD7AF) or (cp >= 0xF900 and cp <= 0xFAFF)
        or (cp >= 0xFE30 and cp <= 0xFE4F) or (cp >= 0xFF00 and cp <= 0xFFEF) or (cp >= 0x3000 and cp <= 0x303F)
end
function S:GetStringWidth()
    local w = 0
    for _, cp in utf8codes(self._text) do w = w + self._size * (isWide(cp) and 1.0 or 0.56) end
    return w
end
function S:GetStringHeight() return self._size * 1.15 end
function S:GetFont() return "Fonts\\FRIZQT__.TTF", self._size, "" end

function utf8codes(s)
    local i, n = 1, #s
    return function()
        if i > n then return nil end
        local c = s:byte(i)
        local len, cp = 1, c
        if c >= 0xF0 then len, cp = 4, c % 8 elseif c >= 0xE0 then len, cp = 3, c % 16 elseif c >= 0xC0 then len, cp = 2, c % 32 end
        for k = 1, len - 1 do cp = cp * 64 + ((s:byte(i + k) or 0) % 64) end
        local at = i; i = i + len
        return at, cp
    end
end

---------------------------------------------------------------------------
-- globals
---------------------------------------------------------------------------
function CreateFrame(ftype, name, parent, template)
    local f = newObj("Frame", parent)
    f._type, f._name, f._template = ftype, name, template
    f._children, f._regions, f._scripts, f._hooks, f._events = {}, {}, {}, {}, {}
    FRAMES[#FRAMES + 1] = f
    if parent then parent._children[#parent._children + 1] = f end
    if name then _G[name] = f end
    if template == "UIPanelCloseButton" then f._w, f._h = 32, 32 end
    return f
end

UIParent = CreateFrame("Frame", "UIParent", nil)
UIParent._w, UIParent._h = 1600, 1000
UIParent._points = { { point = "BOTTOMLEFT", rel = nil, relPoint = "BOTTOMLEFT", x = 0, y = 0 } }

GameTooltip = CreateFrame("GameTooltip", "GameTooltip", UIParent)
GameTooltip._lines = {}
GameTooltip._shown = false
function GameTooltip:SetOwner(o, anchor) self._owner, self._anchor = o, anchor; self._lines = {} end
function GameTooltip:AddLine(t, r, g, b) self._lines[#self._lines + 1] = { l = t, lr = r or 1, lg = g or 1, lb = b or 1 } end
function GameTooltip:AddDoubleLine(l, r, lr, lg, lb, rr, rg, rb)
    self._lines[#self._lines + 1] = { l = l, r = r, lr = lr or 1, lg = lg or 1, lb = lb or 1, rr = rr or 1, rg = rg or 1, rb = rb or 1 }
end
function GameTooltip:ClearLines() self._lines = {} end
function GameTooltip:Show() self._shown = true end
function GameTooltip:Hide() self._shown = false end

function GetLocale() return locale end
C_Timer = { After = function() end, NewTicker = function() return { Cancel = noop } end }
C_Map = { GetBestMapForUnit = function() return 37 end, GetMapInfo = function(id) return { name = "Map" .. tostring(id) } end }
function UnitLevel() return DEMO_LEVEL or 38 end
UnitIsDeadOrGhost, UnitIsAFK, UnitOnTaxi, IsPlayerMoving, UnitAffectingCombat = noop, noop, noop, noop, noop
function GetTime() return 1000 end
RequestTimePlayed = noop
UISpecialFrames = {}
NUM_CHAT_WINDOWS = 0
tinsert = table.insert
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
strlower = string.lower
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function issecretvalue() return false end
SlashCmdList = {}
LOCALE = locale

---------------------------------------------------------------------------
-- load addon, login, scenario
---------------------------------------------------------------------------
dofile(dataPath)
if TimeLedgerDB then TimeLedgerDB.baselined = true end
local chunk = assert(loadfile(addonPath))
chunk("TimeLedger")
for _, f in ipairs(FRAMES) do
    if f._events.PLAYER_LOGIN and f._scripts.OnEvent then f._scripts.OnEvent(f, "PLAYER_LOGIN") end
end

local tab = scen.tab or "overview"
SlashCmdList.TIMELEDGER(tab == "charts" and "charts" or "")

local main = TimeLedgerFrame
if scen.scroll then
    local n = tonumber(scen.scroll) or 0
    for _ = 1, math.abs(n) do main._scripts.OnMouseWheel(main, n > 0 and -1 or 1) end
end
if scen.select then
    local want = tonumber(scen.select)
    for _, f in ipairs(FRAMES) do
        if f._type == "Button" and f.key == want and f._scripts.OnClick and f:IsVisible() then
            f._scripts.OnClick(f, "LeftButton"); break
        end
    end
end
if scen.hover then
    local want = tonumber(scen.hover)
    for _, f in ipairs(FRAMES) do
        if f.key == want and f._scripts.OnEnter and f:IsVisible() then f._scripts.OnEnter(f); break end
    end
end

---------------------------------------------------------------------------
-- JSON
---------------------------------------------------------------------------
local ESC = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local function jstr(s)
    return '"' .. s:gsub('[%c"\\]', function(c) return ESC[c] or string.format("\\u%04x", c:byte()) end) .. '"'
end
local ARR = {}
local function arr(t) return setmetatable(t or {}, ARR) end
local function enc(v, out)
    local ty = type(v)
    if ty == "nil" then out[#out + 1] = "null"
    elseif ty == "boolean" then out[#out + 1] = tostring(v)
    elseif ty == "number" then
        if v ~= v or v == math.huge or v == -math.huge then out[#out + 1] = "null"
        elseif v == math.floor(v) and math.abs(v) < 1e15 then out[#out + 1] = string.format("%d", v)
        else out[#out + 1] = string.format("%.6g", v) end
    elseif ty == "string" then out[#out + 1] = jstr(v)
    elseif ty == "table" then
        if getmetatable(v) == ARR or v[1] ~= nil then
            out[#out + 1] = "["
            for i, x in ipairs(v) do if i > 1 then out[#out + 1] = "," end enc(x, out) end
            out[#out + 1] = "]"
        else
            local keys = {}
            for k in pairs(v) do keys[#keys + 1] = k end
            table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
            out[#out + 1] = "{"
            local first = true
            for _, k in ipairs(keys) do
                if v[k] ~= nil then
                    if not first then out[#out + 1] = "," end
                    first = false
                    out[#out + 1] = jstr(tostring(k)) .. ":"
                    enc(v[k], out)
                end
            end
            out[#out + 1] = "}"
        end
    else out[#out + 1] = "null" end
end

local function effAlpha(o)
    local a = 1
    while o do a = a * (o._alpha or 1); o = o._parent end
    return a
end
local function effStrata(f)
    while f do if f._strata then return f._strata end f = f._parent end
    return "MEDIUM"
end

local function nodeOf(o)
    local n = { id = o._id, kind = o._kind, name = o._name, parent = o._parent and o._parent._id, w = o._w, h = o._h }
    n.anchors = arr()
    for _, a in ipairs(o._points) do
        n.anchors[#n.anchors + 1] = { point = a.point, rel = a.rel and a.rel._id, relPoint = a.relPoint, x = a.x, y = a.y }
    end
    if o._kind == "Frame" then
        n.type, n.template, n.key = o._type, o._template, (type(o.key) == "number" and o.key or nil)
    elseif o._kind == "FontString" then
        n.text, n.size, n.color = o._text, o._size, o._color
        n.justifyH, n.justifyV, n.wordWrap, n.maxLines = o._jh, o._jv, o._wrap, o._maxLines
    end
    return n
end

local function texColor(t)
    if t._color then return t._color end
    local p = t._tex
    if type(p) == "string" and p:lower():find("white8x8") then return t._vc or { 1, 1, 1, 1 } end
    return nil
end

-- frames in DFS order
local order = {}
local function dfs(f) order[#order + 1] = f; for _, c in ipairs(f._children) do dfs(c) end end
dfs(UIParent)
local idx = {}
for i, f in ipairs(order) do idx[f] = i end
local list = {}
for _, f in ipairs(order) do if f ~= GameTooltip then list[#list + 1] = f end end
table.sort(list, function(a, b)
    local sa, sb = STRATA[effStrata(a)] or 3, STRATA[effStrata(b)] or 3
    if sa ~= sb then return sa < sb end
    return idx[a] < idx[b]
end)

local draw = arr()
for _, f in ipairs(list) do
    if f:IsVisible() then
        local ea = effAlpha(f)
        if f._backdrop and f._bdBg then
            local bg = { f._bdBg[1], f._bdBg[2], f._bdBg[3], f._bdBg[4] * ea }
            local bd = f._bdBorder and { f._bdBorder[1], f._bdBorder[2], f._bdBorder[3], f._bdBorder[4] * ea } or nil
            draw[#draw + 1] = { kind = "backdrop", id = f._id, bg = bg, border = bd, edge = f._backdrop.edgeSize or 1 }
        end
        if f._template == "UIPanelCloseButton" then draw[#draw + 1] = { kind = "close", id = f._id } end
        local regs = {}
        for i, r in ipairs(f._regions) do
            if r._layer ~= "HIGHLIGHT" and r:IsVisible() then regs[#regs + 1] = { r = r, i = i } end
        end
        table.sort(regs, function(a, b)
            local la, lb = LAYER[a.r._layer] or 3, LAYER[b.r._layer] or 3
            if la ~= lb then return la < lb end
            return a.i < b.i
        end)
        for _, e in ipairs(regs) do
            local r, a = e.r, effAlpha(e.r)
            if r._kind == "Texture" then
                local c = texColor(r)
                if c then draw[#draw + 1] = { kind = "texture", id = r._id, color = { c[1], c[2], c[3], c[4] * a } } end
            elseif r._text ~= "" then
                draw[#draw + 1] = { kind = "text", id = r._id, color = { r._color[1], r._color[2], r._color[3], r._color[4] * a } }
            end
        end
    end
end

local nodes = {}
for _, o in ipairs(ALL) do nodes[tostring(o._id)] = nodeOf(o) end

local tip = nil
if GameTooltip._shown and GameTooltip._owner then
    tip = { owner = GameTooltip._owner._id, anchor = GameTooltip._anchor, lines = arr() }
    for _, l in ipairs(GameTooltip._lines) do tip.lines[#tip.lines + 1] = l end
end

local out = {}
enc({
    locale = locale, screen = { w = UIParent._w, h = UIParent._h },
    mainFrame = main and main._id, nodes = nodes, draw = draw, tooltip = tip,
}, out)
io.write(table.concat(out), "\n")
