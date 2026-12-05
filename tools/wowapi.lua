-- wowapi.lua: reusable offline mock of the World of Warcraft UI/Lua API (Lua 5.1).
--
-- Usage (from a CLI or a test):
--     WOW_STATE = { locale = "enUS" }          -- optional, before loading; defaults fill the rest
--     dofile("tools/wowapi.lua")               -- defines WOW and all WoW globals
--     dofile("data.lua")                       -- sets WOW_STATE fields and the SavedVariables globals
--     WOW.login("path/to/Addon.toc")           -- loads the addon, fires ADDON_LOADED/PLAYER_LOGIN/PLAYER_ENTERING_WORLD
--     SlashCmdList.FOO("")                     -- ...drive the addon...
--     WOW.advance(60)                          -- time passes, timers run
--     WOW.logout(); WOW.reset(); WOW.login(toc) -- "log in again" with the same saved data
--
-- ===========================================================================
-- WOW_STATE: the controllable game world (global table, all fields optional)
-- ===========================================================================
--   level, xp, xpMax, exhaustion(nil ok), maxLevel     UnitLevel/UnitXP/UnitXPMax/GetXPExhaustion/GetMaxPlayerLevel
--   dead, afk, taxi, moving, combat                    UnitIsDeadOrGhost/UnitIsAFK/UnitOnTaxi/IsPlayerMoving/
--                                                      UnitAffectingCombat + InCombatLockdown
--   mounted, resting, inGroup, inRaid, hardcore        IsMounted/IsResting/IsInGroup/IsInRaid/C_GameRules.IsHardcoreActive
--   inInstance, instanceType                           IsInInstance() -> bool, type ("none" when instanceType is nil)
--   mapID, mapNames = {[id]=name}                      C_Map.GetBestMapForUnit / C_Map.GetMapInfo(id).name / GetZoneText
--   name, realm, className, classFile, raceName        UnitName("player") -> name, nil; GetRealmName; GetNormalizedRealmName;
--                                                      UnitClass -> localized, file token, id; UnitRace -> localized, file, id
--   played, playedLevel                                RequestTimePlayed() fires TIME_PLAYED_MSG(played, playedLevel)
--                                                      on the next WOW.advance()
--   epoch, gameTime                                    time()/GetServerTime() and GetTime(); moved by WOW.advance
--   tzOffset (seconds, default 0)                      date()/time(table) work in UTC + tzOffset (deterministic)
--   locale                                             GetLocale()
--   factions = { { factionID, name, currentStanding, reaction, currentReactionThreshold, nextReactionThreshold,
--                  isHeader, isHeaderWithRep }, ... }   C_Reputation.GetNumFactions / GetFactionDataByIndex(i) /
--                                                      GetFactionDataByID(id) (also finds hidden ones, see below)
--   hiddenFactions = { same entries }                  known by ID but not in the list (collapsed headers)
--   watchedFaction = factionID                         C_Reputation.GetWatchedFactionData
--   skills = { { skillID, name, rank, maxRank, skillLineCategoryID, isHeader }, ... }
--                                                      C_SkillInfo.GetNumSkillLines / GetSkillLineInfo(i) / GetSkillLineInfoByID
--   currencies = { [currencyID] = quantity }           C_CurrencyInfo.GetCurrencyInfo(id).quantity
--   lifetimeHK                                         GetPVPLifetimeStats() -> hk
--   battlefields = { { status, waited = ms }, ... }    GetMaxBattlefieldID / GetBattlefieldStatus(i) / GetBattlefieldTimeWaited(i)
--   battlefieldWinner (0 Horde / 1 Alliance), factionGroup ("Alliance" default)   GetBattlefieldWinner / UnitFactionGroup
--   instance = { name, id, difficulty }                GetInstanceInfo() while inInstance (type from instanceType)
--   money (copper), weeklyReset (seconds)              GetMoney / C_DateAndTime.GetSecondsUntilWeeklyReset (nil: unknown)
--   merchant = { { id, price, stack }, ... }           C_MerchantFrame.GetItemInfo(i) / GetMerchantItemID(i); BuyMerchantItem
--                                                      takes the money (no event: fire PLAYER_MONEY) unless buyFails
--   trainer = { { line = skill line name, cost }, ... }  GetTrainerServiceSkillLine / GetTrainerServiceCost; BuyTrainerService
--   items = { [itemID] = { classID, subClassID } }     C_Item.GetItemInfoInstant (returns 7 values like the game)
--   FACTION_STANDING_LABEL1..8 are English, or Chinese when the locale is zhCN when the library loads.
--   WOW.calls[key] counts calls of every API wrapped with a secret key (resource checks in tests).
--   secret = { UnitIsAFK = true, ["C_Map.GetBestMapForUnit"] = true }
--       makes that API return the SECRET sentinel (see below). Keys are the API names; namespaced
--       APIs use "C_Map.GetBestMapForUnit", "C_Map.GetMapInfo", "C_GameRules.IsHardcoreActive".
--       Multi-value APIs (IsInInstance, UnitClass, UnitRace) return one SECRET per value.
--
-- SECRET sentinel: WOW.SECRET, a table whose metatable raises an error on arithmetic, comparison
-- (__lt/__le/__eq between secrets), concatenation, __len, __index/__newindex, __call and tostring.
-- issecretvalue(v) is true only for it. rawequal(v, WOW.SECRET) is the safe way to test it.
-- Lua 5.1 limits: __len is ignored for tables and __eq never runs for the very same object, so
-- #secret and secret == secret do not raise; every other operation does.
--
-- ===========================================================================
-- WOW API
-- ===========================================================================
--   WOW.login(tocPath) -> ns          load every file of the .toc (chunk("Name", ns), same ns), then fire
--                                     ADDON_LOADED(name), PLAYER_LOGIN, PLAYER_ENTERING_WORLD(true,false)
--   WOW.logout()                      fire PLAYER_LEAVING_WORLD, PLAYER_LOGOUT
--   WOW.reset()                       drop every frame, timer and global created since this library loaded
--                                     (SavedVariables globals and WOW_STATE are kept); WOW.chat/errors/warnings kept
--   WOW.fire(event, ...)              OnEvent on every frame registered for the event (or RegisterAllEvents)
--   WOW.advance(seconds, step)        move gameTime/epoch (default step 1 s); runs due timers in time order,
--                                     OnUpdate of visible frames, and the pending TIME_PLAYED_MSG
--   WOW.call(fn, ...) -> ok, ...      pcall with traceback; failures are appended to WOW.errors
--   WOW.runScript(frame, name, ...)   run a frame's script (+hooks) through WOW.call
--   WOW.findButton(text) -> button    visible Button whose FontString child (or .label) text equals text
--   WOW.typeText(editBox, text)       the player types or pastes text (OnTextChanged with userInput = true);
--                                     EditBox:SetText fires OnTextChanged(false); WOW.focus is the focused box
--   WOW.frames                        list of all frames (creation order)
--   WOW.dump(mainFrame) -> table      UI tree for render.js; WOW.toJSON(value) -> string; WOW.jsonArray(t)
--   WOW.chat / WOW.errors / WOW.warnings   lists of strings; WOW.clearOutput() empties them
--   WOW.echo (default false)          also print chat/errors/warnings to stderr
--   WOW.strict (default false)        WOW.call rethrows errors after recording them
--   WOW.ns, WOW.addonName, WOW.toc    namespace table / addon name / ## metadata of the last login
--   WOW.savedVariables                names kept by reset (TimeLedgerDB, TimeLedgerAccountDB, ## SavedVariables of the .toc)
--
-- Frames/regions are plain tables with a metatable; unimplemented CapitalizedMethods are no-ops that warn once.

local WOW = {
    echo = false, strict = false,
    chat = {}, errors = {}, warnings = {},
    savedVariables = { TimeLedgerDB = true, TimeLedgerAccountDB = true },
}
_G.WOW = WOW

---------------------------------------------------------------------------
-- state defaults
---------------------------------------------------------------------------
WOW_STATE = WOW_STATE or {}
do
    local defaults = {
        level = 1, xp = 0, xpMax = 400, maxLevel = 60,
        dead = false, afk = false, taxi = false, moving = false, combat = false,
        mounted = false, resting = false, inInstance = false, inGroup = false, inRaid = false, hardcore = false,
        mapID = 37, name = "Tester", realm = "Test Realm", className = "Warrior", classFile = "WARRIOR",
        raceName = "Human", played = 0, playedLevel = 0, epoch = 1764500000, gameTime = 1000,
        tzOffset = 0, locale = "enUS",
    }
    for k, v in pairs(defaults) do if WOW_STATE[k] == nil then WOW_STATE[k] = v end end
    WOW_STATE.mapNames = WOW_STATE.mapNames or {}
    WOW_STATE.secret = WOW_STATE.secret or {}
end

local function out(...)
    if WOW.echo then io.stderr:write(...) end
end

function WOW.clearOutput()
    for _, l in ipairs({ WOW.chat, WOW.errors, WOW.warnings }) do for i = #l, 1, -1 do l[i] = nil end end
end

local function pack(...) return { n = select("#", ...), ... } end

print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end
    local line = table.concat(t, " ")
    WOW.chat[#WOW.chat + 1] = line
    out(line, "\n")
end

local function traceback(msg)
    local ok, s = pcall(tostring, msg)
    return debug.traceback(ok and s or "(error object)", 2)
end

function WOW.call(fn, ...)
    local args = pack(...)
    local res = pack(xpcall(function() return fn(unpack(args, 1, args.n)) end, traceback))
    if res[1] then return unpack(res, 1, res.n) end
    WOW.errors[#WOW.errors + 1] = res[2]
    out("[error] ", res[2], "\n")
    if WOW.strict then error(res[2], 0) end
    return false, res[2]
end

---------------------------------------------------------------------------
-- object model
---------------------------------------------------------------------------
local ALL, FRAMES = {}, {}
WOW.frames = FRAMES
local nextId = 0
local warned = {}
local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 5, FULLSCREEN_DIALOG = 6, TOOLTIP = 7 }
local LAYER = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 9 }

local FONTS = {
    GameFontNormal = { 12, { 1, 0.82, 0 } }, GameFontNormalSmall = { 10, { 1, 0.82, 0 } },
    GameFontHighlight = { 12, { 1, 1, 1 } }, GameFontHighlightSmall = { 10, { 1, 1, 1 } },
    GameFontNormalLarge = { 16, { 1, 0.82, 0 } }, GameFontHighlightLarge = { 16, { 1, 1, 1 } },
    GameFontDisable = { 12, { 0.5, 0.5, 0.5 } }, GameFontDisableSmall = { 10, { 0.5, 0.5, 0.5 } },
    -- quest-frame fonts (dark brown on parchment, no shadow) and the dark GameFont variants
    QuestTitleFont = { 18, { 0.18, 0.12, 0.06 } }, QuestFont = { 13, { 0.18, 0.12, 0.06 } },
    QuestFontNormalSmall = { 12, { 0.18, 0.12, 0.06 } },
    GameFontBlack = { 12, { 0.18, 0.12, 0.06 } }, GameFontBlackSmall = { 10, { 0.18, 0.12, 0.06 } },
}
-- Default shadow offset (x, y): Quest* fonts have none, everything else the classic (1, -1) black shadow.
local function shadowFor(tpl)
    if type(tpl) == "string" and tpl:find("^Quest") then return { 0, 0 } end
    return { 1, -1 }
end
local function fontFor(tpl)
    local f = FONTS[tpl or ""] or { 12, { 1, 1, 1 } }
    return f[1] + (WOW_STATE.locale == "zhCN" and 2 or 0), { f[2][1], f[2][2], f[2][3], 1 }
end
for name in pairs(FONTS) do _G[name] = { _fontName = name } end
function CreateFont(name)
    local o = { _fontName = name }
    FONTS[name] = FONTS[name] or { 12, { 1, 1, 1 } }
    if name then _G[name] = o end
    return o
end

local M = { Region = {}, Frame = {}, Texture = {}, FontString = {}, Line = {} }
local function noop() end
local function mkmeta(kind)
    return {
        __index = function(t, k)
            local v = M[kind][k] or M.Region[k]
            if v ~= nil then return v end
            if type(k) == "string" and k:match("^[A-Z]") then
                if not warned[k] then
                    warned[k] = true
                    WOW.warnings[#WOW.warnings + 1] = "unimplemented method: " .. k
                    out("[mock] unimplemented method: ", k, "\n")
                end
                return noop
            end
            return nil
        end,
    }
end
local META = { Frame = mkmeta("Frame"), Texture = mkmeta("Texture"), FontString = mkmeta("FontString"), Line = mkmeta("Line") }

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
function R:GetNumPoints() return #self._points end
function R:GetPoint(i)
    local p = self._points[i or 1]
    if not p then return nil end
    return p.point, p.rel, p.relPoint, p.x, p.y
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
function R:GetEffectiveScale() return 1 end
function R:GetScale() return self._scale or 1 end
function R:SetScale(s) self._scale = s end
function R:IsObjectType(t) return t == self._kind or t == self._type end
function R:GetObjectType() return self._type or self._kind end

-- Run script + hooks through WOW.call so one failing handler never aborts the caller (as in the game).
local function fire(f, name, ...)
    local s = f._scripts and f._scripts[name]
    if s then WOW.call(s, f, ...) end
    if f._hooks and f._hooks[name] then for _, h in ipairs(f._hooks[name]) do WOW.call(h, f, ...) end end
end
function WOW.runScript(f, name, ...) fire(f, name, ...) end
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
    fs._shOff, fs._shColor = shadowFor(template), { 0, 0, 0, 1 }
    self._regions[#self._regions + 1] = fs
    if name then _G[name] = fs end
    return fs
end
function F:CreateLine(name, layer)
    local l = newObj("Line", self)
    l._name, l._layer, l._thickness = name, layer or "ARTWORK", 1
    self._regions[#self._regions + 1] = l
    if name then _G[name] = l end
    return l
end
function F:GetRegions() return unpack(self._regions) end
function F:SetScript(n, fn) self._scripts[n] = fn end
function F:GetScript(n) return self._scripts[n] end
function F:HasScript() return true end
function F:HookScript(n, fn) self._hooks[n] = self._hooks[n] or {}; table.insert(self._hooks[n], fn) end
function F:EnableMouse() end
function F:EnableMouseWheel() end
function F:RegisterEvent(e) self._events[e] = true end
function F:RegisterUnitEvent(e) self._events[e] = true end
function F:UnregisterEvent(e) self._events[e] = nil end
function F:UnregisterAllEvents() self._events = {}; self._allEvents = nil end
function F:RegisterAllEvents() self._allEvents = true end
function F:IsEventRegistered(e) return self._events[e] == true end
function F:SetFrameStrata(s) self._strata = s end
function F:GetFrameStrata() return self._strata or "MEDIUM" end
function F:SetFrameLevel(l) self._level = l end
function F:GetFrameLevel()
    local f, add = self, 0
    while f do
        if f._level then return f._level + add end
        f, add = f._parent, add + 1
    end
    return add
end
function F:SetToplevel() end
function F:SetClampedToScreen() end
function F:SetUserPlaced() end
function F:SetClipsChildren(v) self._clips = v and true or false end
function F:GetClipsChildren() return self._clips == true end
function F:IsMouseOver() return false end
function F:SetHitRectInsets() end
function F:SetID(i) self._idv = i end
function F:GetID() return self._idv or 0 end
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
function F:GetNumChildren() return #self._children end

-- Button API (valid on every frame; only Buttons use it)
function F:GetFontString()
    if not self._fs then
        local fs = self:CreateFontString(nil, "ARTWORK", self._normalFont or "GameFontNormal")
        fs._wrap = false
        fs:SetAllPoints(self)
        self._fs = fs
    end
    return self._fs
end
function F:SetText(t)
    if self._type == "EditBox" then
        self._editText = t == nil and "" or tostring(t)
        self._hlAll = false
        fire(self, "OnTextChanged", false)
        return
    end
    self:GetFontString():SetText(t)
end
function F:GetText()
    if self._type == "EditBox" then return self._editText or "" end
    return self._fs and self._fs._text or ""
end

-- EditBox and ScrollFrame API (valid on every frame; only those types use it). Text typed or pasted
-- by the player: WOW.typeText(editBox, text).
function F:SetMultiLine(v) self._multiLine = v and true or false end
function F:IsMultiLine() return self._multiLine == true end
function F:SetAutoFocus(v) self._autoFocus = v and true or false end
function F:SetFontObject(o) self._fontObject = o end
function F:SetMaxLetters(n) self._maxLetters = n end
function F:SetMaxBytes(n) self._maxBytes = n end
function F:SetTextInsets() end
function F:SetCursorPosition(n) self._cursor = n end
function F:HighlightText() self._hlAll = true end
function F:SetFocus() WOW.focus = self end
function F:ClearFocus() if WOW.focus == self then WOW.focus = nil end end
function F:HasFocus() return WOW.focus == self end
function F:SetScrollChild(c) self._scrollChild = c end
function F:GetScrollChild() return self._scrollChild end
function F:SetVerticalScroll(v) self._vscroll = v end
function F:GetVerticalScroll() return self._vscroll or 0 end
function F:UpdateScrollChildRect() end
function F:SetNormalFontObject(o)
    self._normalFont = type(o) == "table" and o._fontName or o
    if self._fs and self._normalFont then self._fs._size, self._fs._color = fontFor(self._normalFont) end
end
function F:SetHighlightFontObject(o) self._hlFont = type(o) == "table" and o._fontName or o end
function F:Enable() self._enabled = true end
function F:Disable() self._enabled = false end
function F:IsEnabled() return self._enabled ~= false end
function F:SetEnabled(v) self._enabled = v and true or false end
function F:Click(button)
    if self._enabled == false then return end
    fire(self, "OnClick", button or "LeftButton", false)
end
function F:SetChecked(v) self._checked = v and true or false end
function F:GetChecked() return self._checked == true end

-- Texture
local T = M.Texture
-- Returns true (texture "loaded") unless WOW_STATE.missingTextures[path] is set.
function T:SetTexture(p, ...)
    if type(p) == "number" then self._color = { p, ... }; return true end
    self._tex, self._atlas = p, nil
    if p ~= nil and WOW_STATE.missingTextures and WOW_STATE.missingTextures[p] then return false end
    return true
end
function T:GetTexture() return self._tex end
function T:SetAtlas(name) self._atlas, self._tex = name, nil end
function T:GetAtlas() return self._atlas end
function T:SetTexCoord(...) self._tc = { ... } end
function T:GetTexCoord() local t = self._tc or { 0, 0, 0, 1, 1, 0, 1, 1 }; return unpack(t) end
function T:SetColorTexture(r, g, b, a) self._color = { r, g, b, a or 1 } end
function T:SetVertexColor(r, g, b, a) self._vc = { r, g, b, a or 1 } end
function T:SetDrawLayer(l) self._layer = l end

-- Line
local L = M.Line
local function anchorSpec(self, point, rel, x, y)
    if type(rel) == "number" then x, y, rel = rel, x, nil end
    if type(rel) == "string" then rel = _G[rel] end
    return { point = point, rel = rel or self._parent, relPoint = point, x = x or 0, y = y or 0 }
end
function L:SetStartPoint(point, rel, x, y) self._start = anchorSpec(self, point, rel, x, y) end
function L:SetEndPoint(point, rel, x, y) self._end = anchorSpec(self, point, rel, x, y) end
function L:SetThickness(t) self._thickness = t end
function L:GetThickness() return self._thickness end
function L:SetColorTexture(r, g, b, a) self._color = { r, g, b, a or 1 } end
function L:SetVertexColor(r, g, b, a) self._vc = { r, g, b, a or 1 } end
function L:SetDrawLayer(l) self._layer = l end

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
    if name then self._size, self._color = fontFor(name); self._shOff = shadowFor(name) end
end
function S:SetShadowOffset(x, y) self._shOff = { x or 0, y or 0 } end
function S:GetShadowOffset() return self._shOff[1], self._shOff[2] end
function S:SetShadowColor(r, g, b, a) self._shColor = { r, g, b, a or 1 } end
function S:GetShadowColor() local c = self._shColor; return c[1], c[2], c[3], c[4] end
function S:SetFont(_, size) if size then self._size = size end end
local function isWide(cp)
    return (cp >= 0x2E80 and cp <= 0x9FFF) or (cp >= 0xAC00 and cp <= 0xD7AF) or (cp >= 0xF900 and cp <= 0xFAFF)
        or (cp >= 0xFE30 and cp <= 0xFE4F) or (cp >= 0xFF00 and cp <= 0xFFEF) or (cp >= 0x3000 and cp <= 0x303F)
end
local function utf8codes(s)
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
-- Remove |cAARRGGBB, |r, |T..|t, |A..|a escapes; "||" becomes "|".
local function plain(s)
    s = s:gsub("||", "\1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
    return (s:gsub("\1", "|"))
end
function S:GetStringWidth()
    local w = 0
    for _, cp in utf8codes(plain(self._text)) do w = w + self._size * (isWide(cp) and 1.0 or 0.56) end
    return w
end
function S:GetStringHeight() return self._size * 1.15 end
function S:GetFont() return "Fonts\\FRIZQT__.TTF", self._size, "" end

---------------------------------------------------------------------------
-- frames, tooltip, chat
---------------------------------------------------------------------------
function CreateFrame(ftype, name, parent, template)
    if parent == nil and name ~= "UIParent" and UIParent then parent = UIParent end
    local f = newObj("Frame", parent)
    f._type, f._name, f._template = ftype, name, template
    f._children, f._regions, f._scripts, f._hooks, f._events = {}, {}, {}, {}, {}
    FRAMES[#FRAMES + 1] = f
    if parent then parent._children[#parent._children + 1] = f end
    if name then _G[name] = f end
    if template and tostring(template):find("UIPanelCloseButton") then f._w, f._h = 32, 32 end
    return f
end

UIParent = CreateFrame("Frame", "UIParent", nil)
UIParent._w, UIParent._h = 1600, 1000
UIParent._points = { { point = "BOTTOMLEFT", rel = nil, relPoint = "BOTTOMLEFT", x = 0, y = 0 } }
function GetScreenWidth() return UIParent._w end
function GetScreenHeight() return UIParent._h end

GameTooltip = CreateFrame("GameTooltip", "GameTooltip", UIParent)
GameTooltip._lines = {}
GameTooltip._shown = false
function GameTooltip:SetOwner(o, anchor) self._owner, self._anchor = o, anchor; self._lines = {} end
function GameTooltip:GetOwner() return self._owner end
function GameTooltip:IsOwned(o) return self._owner == o end
function GameTooltip:SetText(t, r, g, b)
    self._lines = { { l = t, lr = r or 1, lg = g or 0.82, lb = b or 0 } }
end
function GameTooltip:AddLine(t, r, g, b) self._lines[#self._lines + 1] = { l = t, lr = r or 1, lg = g or 1, lb = b or 1 } end
function GameTooltip:AddDoubleLine(l, r, lr, lg, lb, rr, rg, rb)
    self._lines[#self._lines + 1] = { l = l, r = r, lr = lr or 1, lg = lg or 1, lb = lb or 1, rr = rr or 1, rg = rg or 1, rb = rb or 1 }
end
function GameTooltip:NumLines() return #self._lines end
function GameTooltip:ClearLines() self._lines = {} end
function GameTooltip:Show() self._shown = true end
function GameTooltip:Hide() self._shown = false end

NUM_CHAT_WINDOWS = 1
for i = 1, NUM_CHAT_WINDOWS do
    local cf = CreateFrame("Frame", "ChatFrame" .. i, UIParent)
    cf._shown = false
    function cf:AddMessage(text) WOW.chat[#WOW.chat + 1] = tostring(text); out(tostring(text), "\n") end
end
DEFAULT_CHAT_FRAME = ChatFrame1

---------------------------------------------------------------------------
-- secret values
---------------------------------------------------------------------------
local function secretErr(what)
    return function() error("attempt to " .. what .. " a secret value", 2) end
end
local SECRET = setmetatable({}, {
    __add = secretErr("perform arithmetic on"), __sub = secretErr("perform arithmetic on"),
    __mul = secretErr("perform arithmetic on"), __div = secretErr("perform arithmetic on"),
    __mod = secretErr("perform arithmetic on"), __pow = secretErr("perform arithmetic on"),
    __unm = secretErr("perform arithmetic on"), __concat = secretErr("concatenate"),
    __lt = secretErr("compare"), __le = secretErr("compare"), __eq = secretErr("compare"),
    __len = secretErr("get length of"), __index = secretErr("index"), __newindex = secretErr("index"),
    __call = secretErr("call"), __tostring = secretErr("convert to string"),
})
WOW.SECRET = SECRET
function issecretvalue(v) return rawequal(v, SECRET) end
function canaccessvalue(v) return not rawequal(v, SECRET) end

-- Wrap an API so WOW_STATE.secret[key] makes it return SECRET (nret times).
WOW.calls = {}
local function api(key, nret, fn)
    return function(...)
        WOW.calls[key] = (WOW.calls[key] or 0) + 1
        local sec = WOW_STATE.secret
        if sec and sec[key] then
            if nret == 3 then return SECRET, SECRET, SECRET elseif nret == 2 then return SECRET, SECRET end
            return SECRET
        end
        return fn(...)
    end
end
local function isPlayer(u) return u == nil or u == "player" end
local function bool(v) return v and true or false end

---------------------------------------------------------------------------
-- game world APIs driven by WOW_STATE
---------------------------------------------------------------------------
function GetLocale() return WOW_STATE.locale end
LOCALE = WOW_STATE.locale

UnitLevel = api("UnitLevel", 1, function(u) if isPlayer(u) then return WOW_STATE.level end end)
UnitXP = api("UnitXP", 1, function(u) if isPlayer(u) then return WOW_STATE.xp end end)
UnitXPMax = api("UnitXPMax", 1, function(u) if isPlayer(u) then return WOW_STATE.xpMax end end)
GetXPExhaustion = api("GetXPExhaustion", 1, function() return WOW_STATE.exhaustion end)
GetMaxPlayerLevel = api("GetMaxPlayerLevel", 1, function() return WOW_STATE.maxLevel end)
GetMaxLevelForPlayerExpansion = GetMaxPlayerLevel
UnitIsDeadOrGhost = api("UnitIsDeadOrGhost", 1, function(u) return isPlayer(u) and bool(WOW_STATE.dead) end)
UnitIsAFK = api("UnitIsAFK", 1, function(u) return isPlayer(u) and bool(WOW_STATE.afk) end)
UnitOnTaxi = api("UnitOnTaxi", 1, function(u) return isPlayer(u) and bool(WOW_STATE.taxi) end)
IsPlayerMoving = api("IsPlayerMoving", 1, function() return bool(WOW_STATE.moving) end)
UnitAffectingCombat = api("UnitAffectingCombat", 1, function(u) return isPlayer(u) and bool(WOW_STATE.combat) end)
InCombatLockdown = api("InCombatLockdown", 1, function() return bool(WOW_STATE.combat) end)
IsMounted = api("IsMounted", 1, function() return bool(WOW_STATE.mounted) end)
IsResting = api("IsResting", 1, function() return bool(WOW_STATE.resting) end)
IsInInstance = api("IsInInstance", 2, function()
    return bool(WOW_STATE.inInstance), WOW_STATE.instanceType or "none"
end)
IsInGroup = api("IsInGroup", 1, function() return bool(WOW_STATE.inGroup) end)
IsInRaid = api("IsInRaid", 1, function() return bool(WOW_STATE.inRaid) end)
C_GameRules = { IsHardcoreActive = api("C_GameRules.IsHardcoreActive", 1, function() return bool(WOW_STATE.hardcore) end) }
C_Map = {
    GetBestMapForUnit = api("C_Map.GetBestMapForUnit", 1, function(u) if isPlayer(u) then return WOW_STATE.mapID end end),
    GetMapInfo = api("C_Map.GetMapInfo", 1, function(id)
        local n = (WOW_STATE.mapNames or {})[id]
        if n then return { name = n, mapID = id } end
    end),
}
GetZoneText = api("GetZoneText", 1, function() return (WOW_STATE.mapNames or {})[WOW_STATE.mapID] or "" end)

-- reputation, skills, currencies, PvP, battlegrounds, instances, money
local function copy(t)
    if type(t) ~= "table" then return nil end
    local c = {}
    for k, v in pairs(t) do c[k] = v end
    return c
end
local function findBy(list, field, id)
    for _, e in ipairs(list or {}) do if e[field] == id then return e end end
end
C_Reputation = {
    GetNumFactions = api("C_Reputation.GetNumFactions", 1, function() return #(WOW_STATE.factions or {}) end),
    GetFactionDataByIndex = api("C_Reputation.GetFactionDataByIndex", 1, function(i) return copy((WOW_STATE.factions or {})[i]) end),
    GetFactionDataByID = api("C_Reputation.GetFactionDataByID", 1, function(id)
        return copy(findBy(WOW_STATE.factions, "factionID", id) or findBy(WOW_STATE.hiddenFactions, "factionID", id))
    end),
    GetWatchedFactionData = api("C_Reputation.GetWatchedFactionData", 1, function()
        local id = WOW_STATE.watchedFaction
        return id and copy(findBy(WOW_STATE.factions, "factionID", id) or findBy(WOW_STATE.hiddenFactions, "factionID", id))
    end),
}
C_SkillInfo = {
    GetNumSkillLines = api("C_SkillInfo.GetNumSkillLines", 1, function() return #(WOW_STATE.skills or {}) end),
    GetSkillLineInfo = api("C_SkillInfo.GetSkillLineInfo", 1, function(i) return copy((WOW_STATE.skills or {})[i]) end),
    GetSkillLineInfoByID = api("C_SkillInfo.GetSkillLineInfoByID", 1, function(id) return copy(findBy(WOW_STATE.skills, "skillID", id)) end),
}
C_CurrencyInfo = {
    GetCurrencyInfo = api("C_CurrencyInfo.GetCurrencyInfo", 1, function(id)
        local q = (WOW_STATE.currencies or {})[id]
        if q then return { currencyID = id, quantity = q } end
    end),
}
C_DateAndTime = {
    GetSecondsUntilWeeklyReset = api("C_DateAndTime.GetSecondsUntilWeeklyReset", 1, function() return WOW_STATE.weeklyReset end),
}
GetPVPLifetimeStats = api("GetPVPLifetimeStats", 1, function() return WOW_STATE.lifetimeHK end)
GetMaxBattlefieldID = api("GetMaxBattlefieldID", 1, function() return math.max(1, #(WOW_STATE.battlefields or {})) end)
GetBattlefieldStatus = api("GetBattlefieldStatus", 1, function(i)
    local b = (WOW_STATE.battlefields or {})[i]
    return b and b.status or "none"
end)
GetBattlefieldTimeWaited = api("GetBattlefieldTimeWaited", 1, function(i)
    local b = (WOW_STATE.battlefields or {})[i]
    return b and b.waited or 0
end)
GetBattlefieldWinner = api("GetBattlefieldWinner", 1, function() return WOW_STATE.battlefieldWinner end)
UnitFactionGroup = api("UnitFactionGroup", 2, function(u)
    if isPlayer(u) then local g = WOW_STATE.factionGroup or "Alliance"; return g, g end
end)
GetInstanceInfo = function()
    if WOW_STATE.secret and WOW_STATE.secret.GetInstanceInfo then
        return SECRET, SECRET, SECRET, SECRET, SECRET, SECRET, SECRET, SECRET
    end
    WOW.calls.GetInstanceInfo = (WOW.calls.GetInstanceInfo or 0) + 1
    local i = WOW_STATE.inInstance and WOW_STATE.instance
    if not i then
        return (WOW_STATE.mapNames or {})[WOW_STATE.mapID] or "", "none", 0, "", 0, 0, false, WOW_STATE.mapID or 0
    end
    return i.name, WOW_STATE.instanceType or "party", i.difficulty or 1, "", 5, 0, false, i.id
end
GetMoney = api("GetMoney", 1, function() return WOW_STATE.money end)
local function merchantItem(i) return (WOW_STATE.merchant or {})[i] end
local function trainerService(i) return (WOW_STATE.trainer or {})[i] end
local function pay(cost)
    if WOW_STATE.buyFails or not cost or (WOW_STATE.money or 0) < cost then return end
    WOW_STATE.money = WOW_STATE.money - cost
end
C_MerchantFrame = {
    GetItemInfo = api("C_MerchantFrame.GetItemInfo", 1, function(i)
        local m = merchantItem(i)
        if m then return { name = "item" .. m.id, price = m.price, stackCount = m.stack or 1, numAvailable = -1, isPurchasable = true } end
    end),
}
GetMerchantItemID = api("GetMerchantItemID", 1, function(i) local m = merchantItem(i); return m and m.id end)
function BuyMerchantItem(i, quantity)
    local m = merchantItem(i)
    if not m then return end
    local stack = m.stack or 1
    pay(math.floor(m.price * (quantity or stack) / stack + 0.5))
end
GetTrainerServiceSkillLine = api("GetTrainerServiceSkillLine", 1, function(i) local t = trainerService(i); return t and t.line end)
GetTrainerServiceCost = api("GetTrainerServiceCost", 1, function(i) local t = trainerService(i); return t and t.cost end)
function BuyTrainerService(i)
    local t = trainerService(i)
    if t then pay(t.cost) end
end
C_Item = {
    GetItemInfoInstant = function(id)
        local it = (WOW_STATE.items or {})[id]
        if not it then return nil end
        return id, "", "", "", 0, it[1], it[2]
    end,
}
do
    local en = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
    local zh = { "仇恨", "敌对", "冷淡", "中立", "友善", "尊敬", "崇敬", "崇拜" }
    local labels = WOW_STATE.locale == "zhCN" and zh or en
    for i = 1, 8 do _G["FACTION_STANDING_LABEL" .. i] = labels[i] end
end
GetRealZoneText = GetZoneText
UnitName = api("UnitName", 2, function(u) if isPlayer(u) then return WOW_STATE.name, nil end end)
GetRealmName = api("GetRealmName", 1, function() return WOW_STATE.realm end)
GetNormalizedRealmName = api("GetNormalizedRealmName", 1, function() return (WOW_STATE.realm:gsub("[%s%-']", "")) end)
UnitClass = api("UnitClass", 3, function(u) if isPlayer(u) then return WOW_STATE.className, WOW_STATE.classFile, 1 end end)
UnitRace = api("UnitRace", 3, function(u)
    if isPlayer(u) then return WOW_STATE.raceName, (WOW_STATE.raceName:gsub("%s", "")), 1 end
end)

local playedPending = false
function RequestTimePlayed() playedPending = true end

function GetTime() return WOW_STATE.gameTime end
GetTimePreciseSec = GetTime
function GetServerTime() return math.floor(WOW_STATE.epoch) end

-- Days since 1970-01-01 for a civil date (proleptic Gregorian).
local function daysFromCivil(y, m, d)
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local doy = math.floor((153 * (m + (m > 2 and -3 or 9)) + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end
function time(t)
    if t == nil then return math.floor(WOW_STATE.epoch) end
    local y, mo = t.year, (t.month or 1) - 1
    y = y + math.floor(mo / 12); mo = mo % 12
    local days = daysFromCivil(y, mo + 1, 1) + (t.day or 1) - 1
    return days * 86400 + (t.hour or 12) * 3600 + (t.min or 0) * 60 + (t.sec or 0) - (WOW_STATE.tzOffset or 0)
end
function date(fmt, t)
    fmt = fmt or "%c"
    if fmt:sub(1, 1) == "!" then fmt = fmt:sub(2) end
    return os.date("!" .. fmt, math.floor(t or WOW_STATE.epoch) + (WOW_STATE.tzOffset or 0))
end

---------------------------------------------------------------------------
-- timers
---------------------------------------------------------------------------
local timers, timerSeq = {}, 0
local TimerMT = { __index = {
    Cancel = function(self) self._cancelled = true end,
    IsCancelled = function(self) return self._cancelled == true end,
} }
local function addTimer(sec, fn, iterations, passSelf)
    timerSeq = timerSeq + 1
    local t = setmetatable({ _due = WOW_STATE.gameTime + (sec or 0), _seq = timerSeq, _interval = math.max(sec or 0, 0.001),
        _fn = fn, _left = iterations, _pass = passSelf }, TimerMT)
    timers[#timers + 1] = t
    return t
end
C_Timer = {
    After = function(sec, fn) addTimer(sec, fn, 1, false) end,
    NewTimer = function(sec, fn) return addTimer(sec, fn, 1, true) end,
    NewTicker = function(sec, fn, iterations) return addTimer(sec, fn, iterations, true) end,
}

local function runTimers(target)
    local guard = 0
    while true do
        local best
        for _, t in ipairs(timers) do
            if not t._cancelled and t._due <= target + 1e-9 and (not best or t._due < best._due or (t._due == best._due and t._seq < best._seq)) then
                best = t
            end
        end
        if not best then break end
        guard = guard + 1
        if guard > 1000000 then error("runaway timers in WOW.advance") end
        if best._due > WOW_STATE.gameTime then
            WOW_STATE.epoch = WOW_STATE.epoch + (best._due - WOW_STATE.gameTime)
            WOW_STATE.gameTime = best._due
        end
        if best._left then
            best._left = best._left - 1
            if best._left <= 0 then best._cancelled = true end
        end
        if not best._cancelled then best._due = best._due + best._interval end
        if best._pass then WOW.call(best._fn, best) else WOW.call(best._fn) end
    end
    for i = #timers, 1, -1 do if timers[i]._cancelled then table.remove(timers, i) end end
end

function WOW.advance(seconds, step)
    step = step or 1
    local remaining = seconds or 0
    local first = true
    while first or remaining > 1e-9 do
        first = false
        local dt = math.min(step, remaining)
        if dt < 0 then dt = 0 end
        remaining = remaining - dt
        local g1, e1 = WOW_STATE.gameTime + dt, WOW_STATE.epoch + dt
        runTimers(g1)
        WOW_STATE.gameTime, WOW_STATE.epoch = g1, e1
        for _, f in ipairs({ unpack(FRAMES) }) do
            if f._scripts.OnUpdate and f:IsVisible() then fire(f, "OnUpdate", dt) end
        end
        if playedPending then
            playedPending = false
            WOW.fire("TIME_PLAYED_MSG", WOW_STATE.played, WOW_STATE.playedLevel)
        end
    end
end

---------------------------------------------------------------------------
-- events, login/logout/reset
---------------------------------------------------------------------------
function WOW.fire(event, ...)
    local list = {}
    for _, f in ipairs(FRAMES) do
        if f._events[event] or f._allEvents then list[#list + 1] = f end
    end
    for _, f in ipairs(list) do fire(f, "OnEvent", event, ...) end
end

-- the player types or pastes text into an edit box (replaces its text, like select all + paste)
function WOW.typeText(edit, text)
    edit._editText = text
    fire(edit, "OnTextChanged", true)
end

function WOW.findButton(text)
    for _, f in ipairs(FRAMES) do
        if (f._type == "Button" or f._type == "CheckButton") and f:IsVisible() then
            local hit = false
            for _, r in ipairs(f._regions) do
                if r._kind == "FontString" and (r._text == text or plain(r._text) == text) then hit = true end
            end
            local lab = rawget(f, "label")
            if type(lab) == "table" and lab._kind == "FontString" and (lab._text == text or plain(lab._text) == text) then hit = true end
            if hit then return f end
        end
    end
end

local function readFile(path)
    local fh = io.open(path, "rb")
    if not fh then return nil end
    local s = fh:read("*a"); fh:close()
    if s:sub(1, 3) == "\239\187\191" then s = s:sub(4) end
    return s
end

function WOW.login(tocPath)
    local dir = tocPath:match("^(.*)/[^/]*$") or "."
    local name = tocPath:match("([^/]*)%.toc$") or "Addon"
    local src = readFile(tocPath)
    if not src then error("cannot read .toc: " .. tostring(tocPath), 2) end
    local files, meta = {}, {}
    for line in (src .. "\n"):gmatch("(.-)\r?\n") do
        line = line:gsub("^%s+", ""):gsub("%s+$", "")
        local k, v = line:match("^##%s*([%w%-_]+)%s*:%s*(.-)%s*$")
        if k then
            meta[k] = v
            if k == "SavedVariables" or k == "SavedVariablesPerCharacter" then
                for var in v:gmatch("[^,%s]+") do WOW.savedVariables[var] = true end
            end
        elseif line ~= "" and line:sub(1, 1) ~= "#" then
            files[#files + 1] = line:gsub("\\", "/")
        end
    end
    WOW.toc, WOW.addonName = meta, name
    local ns = {}
    WOW.ns = ns
    for _, rel in ipairs(files) do
        local path = dir .. "/" .. rel
        local s = readFile(path)
        local chunk, err
        if s then chunk, err = loadstring(s, "@" .. path) else err = "cannot open " .. path end
        if chunk then WOW.call(chunk, name, ns)
        else
            WOW.errors[#WOW.errors + 1] = tostring(err)
            out("[error] ", tostring(err), "\n")
        end
    end
    WOW.loggedIn = true
    WOW.fire("ADDON_LOADED", name)
    WOW.fire("PLAYER_LOGIN")
    WOW.fire("PLAYER_ENTERING_WORLD", true, false)
    return ns
end

function WOW.logout()
    WOW.fire("PLAYER_LEAVING_WORLD")
    WOW.fire("PLAYER_LOGOUT")
    WOW.loggedIn = false
end

function IsLoggedIn() return WOW.loggedIn == true end
function GetAddOnMetadata(_, field) return WOW.toc and WOW.toc[field] end
-- Atlases never exist unless the test registers them: WOW_STATE.atlases[name] = {width=, height=} (or true).
C_Texture = {
    GetAtlasInfo = function(name)
        local a = WOW_STATE.atlases and WOW_STATE.atlases[name]
        if not a then return nil end
        if type(a) == "table" then return a end
        return { width = 64, height = 64 }
    end,
}
C_AddOns = { GetAddOnMetadata = GetAddOnMetadata, IsAddOnLoaded = function() return false end }

function hooksecurefunc(a, b, c)
    local tbl, key, fn
    if type(a) == "string" then tbl, key, fn = _G, a, b else tbl, key, fn = a, b, c end
    local orig = tbl[key]
    if type(orig) ~= "function" then error("hooksecurefunc: " .. tostring(key) .. " is not a function", 2) end
    WOW._hooked = WOW._hooked or {}
    WOW._hooked[#WOW._hooked + 1] = { tbl, key, orig }
    tbl[key] = function(...)
        local res = pack(orig(...))
        WOW.call(fn, ...)
        return unpack(res, 1, res.n)
    end
end

---------------------------------------------------------------------------
-- misc harmless globals
---------------------------------------------------------------------------
UISpecialFrames = {}
SlashCmdList = {}
StaticPopupDialogs = {}
StaticPopup_Show = noop
PlaySound = noop
SOUNDKIT = {}
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
function geterrorhandler() return function(m) WOW.errors[#WOW.errors + 1] = tostring(m) end end
seterrorhandler = noop

format = string.format
tinsert, tremove = table.insert, table.remove
strlower, strupper, strlen, strsub, strfind, strmatch, strbyte, strchar, strrep, strrev, gsub, gmatch =
    string.lower, string.upper, string.len, string.sub, string.find, string.match, string.byte, string.char,
    string.rep, string.reverse, string.gsub, string.gmatch
floor, ceil, abs, max, min, sqrt, mod, random, sort = math.floor, math.ceil, math.abs, math.max, math.min, math.sqrt, math.fmod, math.random, table.sort
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function Mixin(obj, ...)
    for i = 1, select("#", ...) do for k, v in pairs((select(i, ...))) do obj[k] = v end end
    return obj
end
function CopyTable(t)
    local c = {}
    for k, v in pairs(t) do c[k] = type(v) == "table" and CopyTable(v) or v end
    return c
end
function strtrim(s, chars)
    if chars then
        local set = "[" .. chars:gsub("%W", "%%%0") .. "]"
        return (s:gsub("^" .. set .. "+", ""):gsub(set .. "+$", ""))
    end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end
function strsplit(delim, s, pieces)
    if delim == "" then return s end
    local pat, res, pos = "[" .. delim:gsub("%W", "%%%0") .. "]", {}, 1
    while not (pieces and #res >= pieces - 1) do
        local i = s:find(pat, pos)
        if not i then break end
        res[#res + 1] = s:sub(pos, i - 1)
        pos = i + 1
    end
    res[#res + 1] = s:sub(pos)
    return unpack(res)
end
function strjoin(delim, ...)
    local t = {}
    for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end
    return table.concat(t, delim)
end

local ColorMT = { __index = {
    GetRGB = function(c) return c.r, c.g, c.b end,
    GetRGBA = function(c) return c.r, c.g, c.b, c.a end,
    SetRGBA = function(c, r, g, b, a) c.r, c.g, c.b, c.a = r, g, b, a or 1 end,
    GenerateHexColor = function(c)
        return string.format("ff%02x%02x%02x", math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5))
    end,
    WrapTextInColorCode = function(c, text) return "|c" .. c:GenerateHexColor() .. text .. "|r" end,
} }
function CreateColor(r, g, b, a) return setmetatable({ r = r, g = g, b = b, a = a or 1 }, ColorMT) end
RAID_CLASS_COLORS = {}
for cls, hex in pairs({
    WARRIOR = "c79c6e", PALADIN = "f58cba", HUNTER = "abd473", ROGUE = "fff569", PRIEST = "ffffff", DEATHKNIGHT = "c41f3b",
    SHAMAN = "0070de", MAGE = "40c7eb", WARLOCK = "8788ee", MONK = "00ff96", DRUID = "ff7d0a", DEMONHUNTER = "a330c9", EVOKER = "33937f",
}) do
    local c = CreateColor(tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255)
    c.colorStr = "ff" .. hex
    RAID_CLASS_COLORS[cls] = c
end

---------------------------------------------------------------------------
-- reset: snapshot of the pristine world
---------------------------------------------------------------------------
local BASE_G = {}
for k, v in pairs(_G) do BASE_G[k] = v end
local BASE_FRAMES, BASE_ALL, BASE_STATE = #FRAMES, #ALL, {}
for i, f in ipairs(FRAMES) do
    BASE_STATE[i] = { children = { unpack(f._children) }, regions = { unpack(f._regions) } }
end

function WOW.reset()
    for i = #timers, 1, -1 do timers[i] = nil end
    playedPending = false
    WOW.focus = nil
    for i = #FRAMES, BASE_FRAMES + 1, -1 do FRAMES[i] = nil end
    for i = #ALL, BASE_ALL + 1, -1 do ALL[i] = nil end
    for i = 1, BASE_FRAMES do
        local f, b = FRAMES[i], BASE_STATE[i]
        f._children, f._regions = { unpack(b.children) }, { unpack(b.regions) }
        f._scripts, f._hooks, f._events, f._allEvents = {}, {}, {}, nil
    end
    GameTooltip._shown, GameTooltip._lines, GameTooltip._owner = false, {}, nil
    for _, h in ipairs(WOW._hooked or {}) do h[1][h[2]] = h[3] end
    WOW._hooked = nil
    wipe(SlashCmdList); wipe(UISpecialFrames)
    local keys = {}
    for k in pairs(_G) do keys[#keys + 1] = k end
    for _, k in ipairs(keys) do
        if BASE_G[k] == nil and not WOW.savedVariables[k] and k ~= "WOW_STATE" then _G[k] = nil end
    end
    for k, v in pairs(BASE_G) do
        if _G[k] ~= v and k ~= "WOW_STATE" and not WOW.savedVariables[k] then _G[k] = v end
    end
    WOW.ns, WOW.addonName, WOW.toc, WOW.loggedIn = nil, nil, nil, false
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
WOW.jsonArray = arr
local function enc(v, o)
    local ty = type(v)
    if ty == "nil" then o[#o + 1] = "null"
    elseif ty == "boolean" then o[#o + 1] = tostring(v)
    elseif ty == "number" then
        if v ~= v or v == math.huge or v == -math.huge then o[#o + 1] = "null"
        elseif v == math.floor(v) and math.abs(v) < 1e15 then o[#o + 1] = string.format("%d", v)
        else o[#o + 1] = string.format("%.6g", v) end
    elseif ty == "string" then o[#o + 1] = jstr(v)
    elseif ty == "table" then
        if getmetatable(v) == ARR or v[1] ~= nil then
            o[#o + 1] = "["
            for i, x in ipairs(v) do if i > 1 then o[#o + 1] = "," end enc(x, o) end
            o[#o + 1] = "]"
        else
            local keys = {}
            for k in pairs(v) do keys[#keys + 1] = k end
            table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
            o[#o + 1] = "{"
            local first = true
            for _, k in ipairs(keys) do
                if v[k] ~= nil then
                    if not first then o[#o + 1] = "," end
                    first = false
                    o[#o + 1] = jstr(tostring(k)) .. ":"
                    enc(v[k], o)
                end
            end
            o[#o + 1] = "}"
        end
    else o[#o + 1] = "null" end
end
function WOW.toJSON(v)
    local o = {}
    enc(v, o)
    return table.concat(o)
end

---------------------------------------------------------------------------
-- tree dump for render.js
---------------------------------------------------------------------------
local function effAlpha(o)
    local a = 1
    while o do a = a * (o._alpha or 1); o = o._parent end
    return a
end
local function effStrata(f)
    while f do if f._strata then return f._strata end f = f._parent end
    return "MEDIUM"
end
local function effLevel(f)
    return f == UIParent and 0 or f:GetFrameLevel()
end

local function spec(a)
    if not a then return nil end
    return { point = a.point, rel = a.rel and a.rel._id, relPoint = a.relPoint, x = a.x, y = a.y }
end

local function nodeOf(o)
    local n = { id = o._id, kind = o._kind, name = o._name, parent = o._parent and o._parent._id, w = o._w, h = o._h }
    n.anchors = arr()
    for _, a in ipairs(o._points) do
        n.anchors[#n.anchors + 1] = { point = a.point, rel = a.rel and a.rel._id, relPoint = a.relPoint, x = a.x, y = a.y }
    end
    if o._kind == "Frame" then
        n.type, n.template, n.key = o._type, o._template, (type(rawget(o, "key")) == "number" and o.key or nil)
        n.clips = o._clips or nil
    elseif o._kind == "FontString" then
        local text, color = plain(o._text), o._color
        local cr, cg, cb = o._text:match("^|c%x%x(%x%x)(%x%x)(%x%x)")
        if cr then color = { tonumber(cr, 16) / 255, tonumber(cg, 16) / 255, tonumber(cb, 16) / 255, color[4] } end
        n.text, n.size, n.color = text, o._size, color
        n.shadow = { x = o._shOff[1], y = o._shOff[2], color = o._shColor }
        n.justifyH, n.justifyV, n.wordWrap, n.maxLines = o._jh, o._jv, o._wrap, o._maxLines
    elseif o._kind == "Line" then
        n.start, n["end"], n.thickness = spec(o._start), spec(o._end), o._thickness
    end
    return n
end

local function texColor(t)
    if t._color then return t._color end
    local p = t._tex
    if type(p) == "string" and p:lower():find("white8x8") then return t._vc or { 1, 1, 1, 1 } end
    return nil
end

function WOW.dump(main)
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
        local la, lb = effLevel(a), effLevel(b)
        if la ~= lb then return la < lb end
        return idx[a] < idx[b]
    end)

    local draw = arr()
    for _, f in ipairs(list) do
        if f:IsVisible() then
            local ea = effAlpha(f)
            if f._backdrop and f._bdBg then
                local bg = { f._bdBg[1], f._bdBg[2], f._bdBg[3], f._bdBg[4] * ea }
                local bd = f._bdBorder and { f._bdBorder[1], f._bdBorder[2], f._bdBorder[3], f._bdBorder[4] * ea } or nil
                draw[#draw + 1] = { kind = "backdrop", id = f._id, bg = bg, border = bd, edge = f._backdrop.edgeSize or 1,
                    edgeFile = f._backdrop.edgeFile, insets = f._backdrop.insets }
            elseif f._backdrop and f._backdrop.edgeFile then
                local bd = f._bdBorder and { f._bdBorder[1], f._bdBorder[2], f._bdBorder[3], f._bdBorder[4] * ea } or { 1, 1, 1, ea }
                draw[#draw + 1] = { kind = "backdrop", id = f._id, bg = nil, border = bd, edge = f._backdrop.edgeSize or 1,
                    edgeFile = f._backdrop.edgeFile, insets = f._backdrop.insets }
            end
            if f._template and tostring(f._template):find("UIPanelCloseButton") then draw[#draw + 1] = { kind = "close", id = f._id } end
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
                    if c then draw[#draw + 1] = { kind = "texture", id = r._id, color = { c[1], c[2], c[3], c[4] * a } }
                    elseif r._tex or r._atlas then
                        local vc = r._vc or { 1, 1, 1, 1 }
                        draw[#draw + 1] = { kind = "texture", id = r._id, path = r._tex, atlas = r._atlas, texCoord = r._tc and arr({ unpack(r._tc) }) or nil,
                            color = { vc[1], vc[2], vc[3], vc[4] * a } }
                    end
                elseif r._kind == "Line" then
                    local c = texColor(r) or { 1, 1, 1, 1 }
                    if r._start and r._end then
                        draw[#draw + 1] = { kind = "line", id = r._id, color = { c[1], c[2], c[3], c[4] * a }, thickness = r._thickness }
                    end
                elseif r._text ~= "" then
                    draw[#draw + 1] = { kind = "text", id = r._id, color = { r._color[1], r._color[2], r._color[3], r._color[4] * a } }
                end
            end
        end
    end

    local nodes = {}
    for _, o in ipairs(ALL) do nodes[tostring(o._id)] = nodeOf(o) end
    -- text draw colors follow the (possibly |c-overridden) node color
    for _, d in ipairs(draw) do
        if d.kind == "text" then
            local n = nodes[tostring(d.id)]
            local a = d.color[4]
            d.color = { n.color[1], n.color[2], n.color[3], a }
        end
    end

    local tip = nil
    if GameTooltip._shown and GameTooltip._owner then
        tip = { owner = GameTooltip._owner._id, anchor = GameTooltip._anchor, lines = arr() }
        for _, l in ipairs(GameTooltip._lines) do tip.lines[#tip.lines + 1] = l end
    end
    return {
        locale = WOW_STATE.locale, screen = { w = UIParent._w, h = UIParent._h },
        mainFrame = main and main._id, nodes = nodes, draw = draw, tooltip = tip,
    }
end

return WOW
