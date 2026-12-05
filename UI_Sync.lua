-- Sync dialog: export this character's records as text and import the text exported on another
-- computer (Sync.lua does the work). Opened from the button next to the main window's close
-- button, or with /tl export, /tl import, /tl sync.
local _, ns = ...
local U, UI, L, S = ns.U, ns.UI, ns.L, ns.S
local max = math.max
local format = string.format

local FW, FH = 580, 470
local X, TW = 28, FW - 56            -- content left edge and width
local MAX_OTHERS = 4
local V = {}
local mode, exported

local function DB() return (ns.T.DB()) end

local function When(epoch)
    if not epoch or epoch <= 0 then return "-" end
    return U.Safe(date, "%m-%d %H:%M", epoch) or "-"
end

local function Levels(e)
    if not e.lo then return L.syncNoLevels end
    return e.lo == e.hi and (L.lv .. e.lo) or format("%s%d-%d", L.lv, e.lo, e.hi)
end

local function RefreshStatus()
    local lines = {}
    local list = S.Describe(DB())
    for i, e in ipairs(list) do
        if e.live then
            lines[#lines + 1] = format(L.syncThis, Levels(e), U.FmtLong(e.t))
        elseif i - 1 <= MAX_OTHERS then
            lines[#lines + 1] = format(L.syncOther, i - 1, When(e.at), Levels(e), U.FmtLong(e.t))
        end
    end
    if #list - 1 > MAX_OTHERS then lines[#lines + 1] = format(L.syncMore, #list - 1 - MAX_OTHERS) end
    V.status:SetText(table.concat(lines, "\n"))
end

local function Result(text, good)
    V.result:SetText(text or "")
    if good then V.result:SetTextColor(unpack(UI.CUR)) else V.result:SetTextColor(unpack(UI.SLOW)) end
end

local function SetMode(m)
    mode = m
    V.confirm:SetShown(m == "import")
end

function UI.SyncExport()
    local text = S.Export(DB(), ns.T.CharKey())
    exported = text
    SetMode("export")
    V.edit:SetText(text)
    V.edit:SetFocus()
    V.edit:HighlightText()
    V.hint:SetText(format(L.syncExportHint, U.FmtNum(#text)))
    Result("")
    return text
end

function UI.SyncImportMode()
    exported = nil
    SetMode("import")
    V.edit:SetText("")
    V.edit:SetFocus()
    V.hint:SetText(L.syncImportHint)
    Result("")
end

-- returns true when something was imported
function UI.SyncImport(text)
    text = text or V.edit:GetText() or ""
    if not text:find("%S") then Result(L.syncEmpty); return false end
    -- text that passes the checks but holds damaged records must not end in an error popup
    local ok, res, err, detail = pcall(S.Import, DB(), text, ns.T.CharKey())
    if not ok then res, err = nil, "broken" end
    if not res then
        local msg = L["syncErr_" .. (err or "broken")] or L.syncErr_broken
        if err == "char" then msg = format(msg, detail or "?", ns.T.CharKey() or "?") end
        Result(msg)
        return false
    end
    local msg = format(L.syncDone, res.added, res.updated, res.same)
    Result(msg, true)
    ns.Print(msg)
    V.edit:SetText("")
    ns.T.UpdateAccount()
    RefreshStatus()
    UI.Refresh()
    return res.added + res.updated > 0
end

local function Button(parent, label, w)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(label)
    return b
end

local function Build()
    local f = CreateFrame("Frame", "TimeLedgerSyncFrame", UIParent, "BackdropTemplate")
    V.f = f
    f:SetSize(FW, FH)
    f:SetPoint("CENTER", 0, 20)
    f:SetFrameStrata("DIALOG")
    f:SetBackdrop({ edgeFile = UI.BORDER, edgeSize = 32, insets = { left = 11, right = 11, top = 11, bottom = 11 } })
    UI.Parchment(f)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, "TimeLedgerSyncFrame")

    local title = UI.Text(f, "QuestTitleFont")
    title:SetTextColor(unpack(UI.INK))
    title:SetPoint("TOPLEFT", X, -26)
    title:SetText(L.syncTitle)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -5, -5)

    local intro = UI.Text(f, "GameFontHighlightSmall", "LEFT", TW, true)
    intro:SetPoint("TOPLEFT", X, -56)
    intro:SetText(L.syncIntro .. "\n" .. L.syncWorkflow)

    local h = UI.Text(f, "GameFontNormal")
    h:SetPoint("TOPLEFT", X, -136)
    h:SetText(L.syncCopies)
    V.status = UI.Text(f, "GameFontHighlightSmall", "LEFT", TW, true)
    V.status:SetPoint("TOPLEFT", X, -156)

    V.exportBtn = Button(f, L.syncExport, 120)
    V.exportBtn:SetPoint("TOPLEFT", X - 2, -232)
    V.exportBtn:SetScript("OnClick", function() UI.SyncExport() end)
    V.importBtn = Button(f, L.syncImport, 120)
    V.importBtn:SetPoint("LEFT", V.exportBtn, "RIGHT", 8, 0)
    V.importBtn:SetScript("OnClick", function() UI.SyncImportMode() end)

    -- the text box: light text on a dark panel, scrolls when the text is long
    local boxTop, boxH = -262, 112
    local panel = UI.Rect(f, 0.05, 0.03, 0.01, 0.82)
    panel:SetPoint("TOPLEFT", X - 4, boxTop + 4)
    panel:SetSize(TW + 8, boxH + 8)
    local scroll = CreateFrame("ScrollFrame", "TimeLedgerSyncScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", X, boxTop)
    scroll:SetSize(TW - 26, boxH)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject(ChatFontNormal or "ChatFontNormal")
    edit:SetWidth(TW - 30)
    edit:SetHeight(boxH)
    if edit.SetMaxLetters then edit:SetMaxLetters(0) end     -- no length limit: exports are long
    if edit.SetMaxBytes then edit:SetMaxBytes(0) end
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnTextChanged", function(self, userInput)
        -- the export stays as it was, so a stray key press cannot spoil what gets copied
        if userInput and mode == "export" and exported and self:GetText() ~= exported then
            self:SetText(exported)
            self:HighlightText()
        end
    end)
    scroll:SetScrollChild(edit)
    V.edit = edit
    -- a click anywhere on the panel puts the cursor in the box
    local catcher = CreateFrame("Button", nil, f)
    catcher:SetPoint("TOPLEFT", X - 4, boxTop + 4)
    catcher:SetSize(TW + 8, boxH + 8)
    catcher:SetFrameLevel(max(0, scroll:GetFrameLevel() - 1))
    catcher:SetScript("OnClick", function() edit:SetFocus() end)

    V.hint = UI.Text(f, "GameFontHighlightSmall", "LEFT", TW, true)
    V.hint:SetPoint("TOPLEFT", X, boxTop - boxH - 12)
    V.hint:SetTextColor(unpack(UI.MUTED))
    V.hint:SetText(L.syncStart)

    V.confirm = Button(f, L.syncConfirm, 120)
    V.confirm:SetPoint("BOTTOMRIGHT", -X + 2, 22)
    V.confirm:SetScript("OnClick", function() UI.SyncImport() end)
    V.result = UI.Text(f, "GameFontHighlightSmall", "LEFT", TW - 130, true)
    V.result:SetPoint("BOTTOMLEFT", X, 26)

    f:SetScript("OnShow", RefreshStatus)
    SetMode(nil)
end

-- what = "export" | "import" | nil (just open)
function UI.ShowSync(what)
    if not V.f then Build() end
    V.f:Show()
    RefreshStatus()
    if what == "export" then UI.SyncExport()
    elseif what == "import" then UI.SyncImportMode()
    elseif not mode then V.hint:SetText(L.syncStart) end
end

function UI.SyncFrame() return V.f, V end
