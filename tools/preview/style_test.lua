-- Fake addon window built exactly per the "quest frame" styling contract (see tools/preview/README.md).
-- Loaded through the toc written by selftest.sh; opened with /styletest.
local addonName, ns = ...
local f = CreateFrame("Frame", "TimeLedgerFrame", UIParent, "BackdropTemplate")
f:SetSize(420, 300); f:SetPoint("CENTER")
f:SetBackdrop({ edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 32,
    insets = { left = 11, right = 11, top = 11, bottom = 11 } })
f:SetBackdropBorderColor(1, 1, 1, 1)
f:Hide()

local bg = f:CreateTexture(nil, "BACKGROUND")
bg:SetPoint("TOPLEFT", 11, -11); bg:SetPoint("BOTTOMRIGHT", -11, 11)
local used
for _, name in ipairs({ "QuestBG-Parchment", "UI-Frame-QuestBG", "questlog-parchment" }) do
    if C_Texture and C_Texture.GetAtlasInfo(name) then bg:SetAtlas(name); used = "atlas:" .. name; break end
end
if not used then
    if bg:SetTexture("Interface\\QuestFrame\\QuestBG") then
        bg:SetTexCoord(0, 0.58, 0, 0.65)
        used = "texture"
    else
        bg:SetColorTexture(0.86, 0.78, 0.60); used = "color"
    end
end
ns.bgPath = used

local dark = { 0.18, 0.12, 0.06 }
local function fs(template, text, point, x, y)
    local s = f:CreateFontString(nil, "OVERLAY", template)
    s:SetPoint(point, x, y); s:SetText(text)
    s:SetTextColor(dark[1], dark[2], dark[3]); s:SetShadowOffset(0, 0); s:SetShadowColor(0, 0, 0, 0)
    return s
end
fs("QuestTitleFont", "Time Ledger", "TOP", 0, -26)
fs("QuestFontNormalSmall", "Played this level: 3h 12m", "TOPLEFT", 28, -64):SetJustifyH("LEFT")
fs("QuestFont", "Average per level: 2h 41m", "TOPLEFT", 28, -90):SetJustifyH("LEFT")
fs("GameFontBlack", "Level 37 -> 38 in about 1h 55m", "TOPLEFT", 28, -118):SetJustifyH("LEFT")
fs("GameFontBlackSmall", "Estimated from your last 10 levels", "TOPLEFT", 28, -140):SetJustifyH("LEFT")
fs("GameFontNormal", "Gold title", "TOPLEFT", 28, -170):SetJustifyH("LEFT")
fs("QuestFont", "Quest-style body text with several words that should wrap onto a second line inside the parchment.", "TOPLEFT", 28, -196)
local body = select(-1, f:GetRegions())
body:SetWidth(360); body:SetJustifyH("LEFT"); body:SetJustifyV("TOP")

SLASH_TIMELEDGER1 = "/styletest"
SlashCmdList.TIMELEDGER = function() f:Show() end
