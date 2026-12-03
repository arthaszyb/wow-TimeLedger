-- Honor: PvP rank and the played time to the next rank and the next legacy rank,
-- honor and kills per hour, and battleground statistics.
local _, ns = ...
local U, UI, L = ns.U, ns.UI, ns.L
local format = string.format

local V = {}

local BG_COLS = {
    { key = "bg", x = 4, w = 180, j = "LEFT", label = L.hCol_bg },
    { key = "n", x = 188, w = 50, j = "RIGHT", label = L.hCol_n },
    { key = "win", x = 242, w = 70, j = "RIGHT", label = L.hCol_win },
    { key = "t", x = 316, w = 90, j = "RIGHT", label = L.hCol_t },
    { key = "q", x = 410, w = 90, j = "RIGHT", label = L.hCol_q },
    { key = "honH", x = 504, w = 90, j = "RIGHT", label = L.hCol_honH },
    { key = "hk", x = 598, w = 74, j = "RIGHT", label = L.hCol_hk },
}
local GAME_COLS = {
    { key = "date", x = 4, w = 70, j = "LEFT", label = L.hCol_date },
    { key = "bg", x = 78, w = 200, j = "LEFT", label = L.hCol_bg },
    { key = "result", x = 282, w = 60, j = "LEFT", label = L.hCol_result },
    { key = "t", x = 346, w = 80, j = "RIGHT", label = L.hCol_len },
    { key = "q", x = 430, w = 80, j = "RIGHT", label = L.hCol_wait },
    { key = "hon", x = 514, w = 80, j = "RIGHT", label = L.hCol_hon },
    { key = "hks", x = 598, w = 74, j = "RIGHT", label = L.hCol_hks },
}

local function Pair(page, x, y, label)
    local name = UI.Text(page, "GameFontHighlightSmall", "LEFT", 160)
    name:SetPoint("TOPLEFT", x, y)
    name:SetTextColor(unpack(UI.MUTED))
    name:SetText(label)
    local val = UI.Text(page, "GameFontHighlightSmall", "RIGHT", 164)
    val:SetPoint("TOPLEFT", x + 160, y)
    return val
end

local function BgTip(row)
    local e = row.entry
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(e.name or tostring(e.id))
    GameTooltip:AddDoubleLine(L.hCol_n, format("%d  (%d / %d)", e.n, e.w, e.l), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(L.total, U.Fmt(e.t), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(L.hCol_hon, U.FmtNum(e.hon), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(L.hCol_hks, U.FmtNum(e.hk), 1, 1, 1, 1, 1, 1)
    GameTooltip:Show()
end

local function Build(page)
    -- rank, left
    UI.Heading(page, 16, -42, L.hRank)
    V.rank = UI.Text(page, "GameFontNormalLarge", "LEFT", 320)
    V.rank:SetPoint("TOPLEFT", 16, -62)
    V.bar = UI.ShareBar(page, 300, 8, UI.EFF[1], UI.EFF[2], UI.EFF[3])
    V.bar:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -88)
    V.pts = UI.Text(page, "GameFontHighlightSmall", "LEFT", 320)
    V.pts:SetPoint("TOPLEFT", 16, -102)
    V.nextRank = UI.Text(page, "GameFontHighlightSmall", "LEFT", 320)
    V.nextRank:SetPoint("TOPLEFT", 16, -118)
    V.legacy = UI.Text(page, "GameFontHighlightSmall", "LEFT", 320)
    V.legacy:SetPoint("TOPLEFT", 16, -134)
    V.legacy:SetTextColor(unpack(UI.EFF))

    -- honor, right
    local X = 360
    UI.Heading(page, X, -42, L.hHonor)
    V.honor = Pair(page, X, -62, L.hHonorNow)
    V.recent = Pair(page, X, -78, L.hHonorRecent)
    V.honH = Pair(page, X, -94, L.hHonH)
    V.bgHonH = Pair(page, X, -110, L.hBgHonH)
    V.rpH = Pair(page, X, -126, L.hRpH)
    V.hk = Pair(page, X, -142, L.hHK)

    UI.Heading(page, 16, -166, L.hBG)
    V.bg = UI.Table(page, { top = -198, rows = 4, cols = BG_COLS, onEnter = BgTip })
    V.gamesHead = UI.Heading(page, 16, -292, L.hRecentGames)
    V.games = UI.Table(page, { top = -324, rows = 7, cols = GAME_COLS })
    V.empty = UI.Muted(page, 16, -188, 660, true)
    V.empty:SetText(L.hNoBG)
end

local function Refresh()
    local h = UI.Get("honor")
    local rk = h.rank
    if rk then
        V.rank:SetText(rk.n > 0 and format(L.hRankFmt, rk.n) or L.hRankNone)
        V.bar:SetShown(rk.hi ~= nil)
        if rk.hi then
            V.bar:SetValue(rk.prog)
            V.pts:SetText(format(L.hRankPts, U.FmtNum(rk.pts), U.FmtNum(rk.hi)))
            V.nextRank:SetText(format(L.hRankNext, UI.EtaText(rk["next"])))
        else
            V.pts:SetText(format(L.hRankPtsMax, U.FmtNum(rk.pts)))
            V.nextRank:SetText(L.hRankMax)
        end
        V.legacy:SetText(rk.legacy and format(L.hRankLegacy, rk.legacy.n, UI.EtaText(rk.legacy.eta)) or "")
    else
        V.rank:SetText(L.hRankNone)
        V.bar:SetShown(false)
        V.pts:SetText(""); V.nextRank:SetText(""); V.legacy:SetText("")
    end

    V.honor:SetText(h.honor and U.FmtNum(h.honor) or "-")
    V.recent:SetText(U.FmtNum(h.recent.hon))
    V.honH:SetText(h.honRate.perHour and U.FmtNum(h.honRate.perHour) or "-")
    V.bgHonH:SetText(h.bgHonH and U.FmtNum(h.bgHonH) or "-")
    V.rpH:SetText(h.rpRate.perHour and U.FmtNum(h.rpRate.perHour) or "-")
    V.hk:SetText(h.lifetimeHK and format(L.hHKFmt, U.FmtNum(h.lifetimeHK), U.FmtNum(h.recent.hk)) or U.FmtNum(h.recent.hk))

    local topN = 1
    for _, e in ipairs(h.bg) do topN = math.max(topN, e.n) end
    V.bg:Fill(h.bg, function(r, e)
        local c = r.cells
        c.bg:SetText(e.name or tostring(e.id))
        c.n:SetText(tostring(e.n))
        c.win:SetText(e.winRate and (U.Pct(e.winRate, 1) .. "%") or "-")
        c.t:SetText(e.medT and U.Fmt(e.medT) or "-")
        c.q:SetText(e.medQ and U.FmtShort(e.medQ) or "-")
        c.honH:SetText(e.honH and U.FmtNum(e.honH) or "-")
        c.hk:SetText(format("%.1f", e.hkPer))
        r:SetBar(e.n / topN)
    end)
    V.games:Fill(h.matches, function(r, m)
        local c = r.cells
        c.date:SetText(UI.Date(m.s))
        c.bg:SetText(m.n or tostring(m.i))
        if m.w == 1 then
            c.result:SetText(L.hWin); c.result:SetTextColor(unpack(UI.CUR))
        elseif m.w == 0 then
            c.result:SetText(L.hLoss); c.result:SetTextColor(unpack(UI.SLOW))
        else
            c.result:SetText("-")
        end
        c.t:SetText(U.Fmt(m.t))
        c.q:SetText(m.q and U.FmtShort(m.q * 1000) or "-")
        c.hon:SetText(U.FmtNum(m.hon or 0))
        c.hks:SetText(tostring(m.hk or 0))
    end)
    local any = h.nMatches > 0
    V.empty:SetShown(not any)
    V.bg:SetShown(any)
    V.games:SetShown(any)
    V.gamesHead:SetShown(any)
end

UI.AddTab({
    key = "honor", topic = "honor", label = L.topicHonor, Build = Build, Refresh = Refresh,
    OnWheel = function(_, delta) V.bg:Wheel(delta) end,
})
