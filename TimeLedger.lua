-- TimeLedger: per-level playtime ledger.
--   Effective leveling time : combat / travel / flight
--   Ineffective time (grey) : idle / AFK / dead
--   Pre-install time        : a historical fact (from the official /played); only counted in the total, never a category
-- 按等级记录游戏时长。战斗由事件精确计时，其余按采样快照归类；数据以整数毫秒存放在 TimeLedgerDB（每角色一份）。
-- 每级记录：t = 已记录并分类的时间；p = 安装前的历史时间（不属于任何类别）；s = 各状态时长；m = 各地图时长。

local ADDON = ...
local floor, ceil, abs, format, min, max = math.floor, math.ceil, math.abs, string.format, math.min, math.max
local sort, wipe, tinsert, unpack = table.sort, wipe, tinsert, unpack

local DB_VERSION = 2
local DEFAULT_INTERVAL = 60                -- 默认采样间隔（秒）
local MIN_INTERVAL, MAX_INTERVAL = 1, 600
local interval = DEFAULT_INTERVAL           -- 当前采样间隔（秒），可用 /tl interval 修改
local gapMax = DEFAULT_INTERVAL * 3         -- 单次间隔超过它视为卡死/休眠，丢弃不记

---------------------------------------------------------------------------
-- 本地化
---------------------------------------------------------------------------
local zh = GetLocale() == "zhCN"
local L = zh and {
    title = "时间账本", tabOverview = "概览", tabCharts = "图表",
    all = "全部等级", allShort = "全部", lv = "Lv ", current = "当前",
    colLevel = "等级", colBar = "时间构成", colEff = "有效", colTotal = "总计",
    total = "总计", effLabel = "有效", grpEff = "有效升级", grpInv = "无效",
    maps = "常去区域", unknown = "未知区域",
    combat = "战斗", travel = "跑路", taxi = "飞行", idle = "静止", afk = "暂离", dead = "死亡",
    legendEff = "有效升级：", legendInv = "无效：",
    priorLine = "含安装前的 %s（无分类明细）", priorTip = "安装前（无明细）",
    priorInfo = "这些等级在安装插件之前完成。\n游戏只提供总时长，没有分类和区域明细。",
    chart1 = "每级用时（有效 / 无效）", chart2 = "每级有效占比",
    noData = "暂无数据，玩一会儿再来看看",
    olderNote = "%s 在安装插件之前完成，游戏只提供这段时间的总时长（%s），所以不在图中按等级显示。",
    resetAsk = "将清空本角色的全部记录。确认请输入 /tl reset confirm",
    resetDone = "本角色的记录已清空",
    check = "游戏总时长 %s，本插件记录 %s，相差 %s（多为读条画面的时间，插件不计入）",
    intervalCur = "当前每 %d 秒记录一次（间隔越短越精确）。修改：/tl interval 秒数（%d-%d）",
    intervalSet = "已改为每 %d 秒记录一次",
    err = "时间账本出错，部分时间可能没有记下。请把这条信息反馈给作者：",
    help = {
        "/tl  打开或关闭窗口",
        "/tl charts  直接打开图表页",
        "/tl check  与游戏总时长（/played）对比",
        "/tl interval 秒数  记录间隔，默认 60",
        "/tl reset  清空本角色的记录",
    },
} or {
    title = "TimeLedger", tabOverview = "Overview", tabCharts = "Charts",
    all = "All levels", allShort = "All", lv = "Lv ", current = "current",
    colLevel = "Level", colBar = "Breakdown", colEff = "Effective", colTotal = "Total",
    total = "Total", effLabel = "Effective", grpEff = "Effective", grpInv = "Ineffective",
    maps = "Top zones", unknown = "Unknown zone",
    combat = "Combat", travel = "Travel", taxi = "Flight", idle = "Idle", afk = "AFK", dead = "Dead",
    legendEff = "Effective: ", legendInv = "Ineffective: ",
    priorLine = "incl. %s before install (no breakdown)", priorTip = "Before install (no breakdown)",
    priorInfo = "These levels were played before the addon was installed.\nThe game only reports their total time, without breakdown.",
    chart1 = "Time per level (effective / ineffective)", chart2 = "Effective share per level",
    noData = "No data yet. Play for a while and check back.",
    olderNote = "%s were played before the addon was installed. The game only reports their total (%s), so they are not shown per level.",
    resetAsk = "This deletes all records of this character. Type /tl reset confirm to proceed.",
    resetDone = "All records of this character were deleted",
    check = "Game total %s, recorded by TimeLedger %s, difference %s (mostly loading screens, which are not counted)",
    intervalCur = "Recording every %d s (shorter is more precise). Change it with /tl interval <seconds> (%d-%d)",
    intervalSet = "Now recording every %d s",
    err = "TimeLedger ran into a problem and may have missed some time. Please report this message: ",
    help = {
        "/tl  open or close the window",
        "/tl charts  open the Charts tab",
        "/tl check  compare with the game total (/played)",
        "/tl interval <seconds>  recording interval, default 60",
        "/tl reset  delete this character's records",
    },
}

-- 时间线顺序：有效升级时间在前，无效时间（灰色系）在后
local STATES = { "combat", "travel", "taxi", "idle", "afk", "dead" }
local EFF_LIST = { "combat", "travel", "taxi" }
local INV_LIST = { "idle", "afk", "dead" }
local COLOR = {
    combat = { 0.90, 0.30, 0.28 }, travel = { 0.30, 0.65, 0.95 }, taxi = { 0.60, 0.50, 0.92 },
    idle = { 0.72, 0.70, 0.64 }, afk = { 0.48, 0.50, 0.56 }, dead = { 0.30, 0.30, 0.34 },
}
local PRIOR_FILL, PRIOR_EDGE = { 1, 1, 1, 0.05 }, { 1, 1, 1, 0.35 }   -- 安装前时间：画成空心框占位，不是类别
local EFF_COLOR = { 1, 0.82, 0.3 }      -- “有效”数值与有效占比图
local CUR_COLOR = { 0.45, 1, 0.45 }     -- 当前等级

local db
local lastTime, lastMap, loading, pendingLevel, curLevel, errShown, checking, ticker
local calibrating, quietChats
local combatStart, combatAccum = nil, 0   -- 战斗计时：进入战斗的时刻 / 自上次采样以来已结束的战斗秒数
local Refresh

---------------------------------------------------------------------------
-- 采样
---------------------------------------------------------------------------
-- 机密值（secret）在受限状态下不能做条件判断；UnitIsAFK 在聊天锁定时会返回机密值
local function IsAFK()
    local v = UnitIsAFK("player")
    if issecretvalue and issecretvalue(v) then return false end
    return v
end

-- 非战斗时间的状态快照。战斗时长不在这里判定，由 PLAYER_REGEN_* 事件精确计时。
-- 是否在安全区不区分：城里移动也算跑路。
local function CurrentState()
    if UnitIsDeadOrGhost("player") then return "dead" end
    if IsAFK() then return "afk" end
    if UnitOnTaxi("player") then return "taxi" end
    if IsPlayerMoving() then return "travel" end
    return "idle"
end

local function CurrentMap()
    local m = C_Map.GetBestMapForUnit("player")
    if m and not (issecretvalue and issecretvalue(m)) then
        lastMap = m
        if db.maps[m] == nil then
            local info = C_Map.GetMapInfo(m)
            db.maps[m] = (info and info.name) or false -- false：已查过，避免每秒重复查询
        end
    end
    return lastMap or 0
end

local function Record(ms, lvOverride, combatMs)
    local lv = lvOverride or UnitLevel("player")
    if not lv or lv < 1 then return end
    if pendingLevel and not lvOverride then -- PLAYER_LEVEL_UP 先于 UnitLevel 更新，避免升级后仍记到旧等级
        if pendingLevel > lv then lv = pendingLevel else pendingLevel = nil end
    end
    curLevel = lv
    local rec = db.lv[lv]
    if not rec then
        rec = { t = 0, p = 0, s = {}, m = {} }
        db.lv[lv] = rec
    end
    rec.t = rec.t + ms
    local map = CurrentMap()
    rec.m[map] = (rec.m[map] or 0) + ms
    -- 战斗部分按事件精确计时，其余部分按当前状态快照归类
    combatMs = min(combatMs or 0, ms)
    if combatMs > 0 then rec.s.combat = (rec.s.combat or 0) + combatMs end
    local rest = ms - combatMs
    if rest > 0 then
        local st = CurrentState()
        rec.s[st] = (rec.s[st] or 0) + rest
    end
end

local function Report(err)
    if not errShown then
        errShown = true
        print("|cff66ccff" .. L.title .. "|r " .. L.err .. tostring(err))
    end
end

local function SafeRecord(ms, lvOverride, combatMs)
    local ok, err = pcall(Record, ms, lvOverride, combatMs)
    if not ok then Report(err) end
end

-- 把上次采样到现在的时间归入当前状态；lvOverride 用于升级时把这段时间记给旧等级
local function Sample(lvOverride)
    local now = GetTime()
    local from = lastTime
    local dt = now - from
    lastTime = now
    if loading then          -- 读条期间不记录（读条不是任何类别）
        combatAccum = 0
        if combatStart then combatStart = now end
        return
    end
    -- 取出这一段内的战斗秒数并重置计时（仍在战斗中则从现在继续计）
    local combatSec = combatAccum
    if combatStart then
        combatSec = combatSec + (now - max(combatStart, from))
        combatStart = now
    end
    combatAccum = 0
    if dt > 0 and dt <= gapMax then
        SafeRecord(floor(dt * 1000 + 0.5), lvOverride, floor(combatSec * 1000 + 0.5))
    end
end

local function StartTicker()
    if ticker then ticker:Cancel() end
    gapMax = max(interval * 3, 5)
    ticker = C_Timer.NewTicker(interval, function()
        Sample()
        local ok, err = pcall(Refresh)
        if not ok then Report(err) end
    end)
end

---------------------------------------------------------------------------
-- 数据迁移：v1 -> v2
--   * 安装前时间从 s.prior 挪到 rec.p，并从 rec.t 中扣除（它不是类别）
--   * 已取消的 safe / load 类别并入 idle
---------------------------------------------------------------------------
local function Migrate()
    if (db.ver or 1) >= DB_VERSION then return end
    for _, rec in pairs(db.lv) do
        local s = rec.s
        local p = s.prior or 0
        if p > 0 then
            rec.p = (rec.p or 0) + p
            rec.t = max(0, rec.t - p)
            s.prior = nil
        end
        for _, old in ipairs({ "safe", "load" }) do
            if s[old] then s.idle = (s.idle or 0) + s[old]; s[old] = nil end
        end
        rec.p = rec.p or 0
    end
    db.ver = DB_VERSION
end

---------------------------------------------------------------------------
-- 安装前时间校准：首次运行时用官方 /played 补上插件看不到的历史
-- 总时长精确；只有“当前等级”的安装前时间能确定属于哪一级，更早的合并为 db.lv[-1]（Lv1 ~ preLv-1）。
-- 这部分只计入总计（rec.p），不属于任何类别。
---------------------------------------------------------------------------
local function QuietPlayed()      -- 暂时不让聊天窗口显示 /played 的两行输出
    quietChats = {}
    for i = 1, (NUM_CHAT_WINDOWS or 0) do
        local cf = _G["ChatFrame" .. i]
        if cf and cf:IsEventRegistered("TIME_PLAYED_MSG") then
            cf:UnregisterEvent("TIME_PLAYED_MSG")
            quietChats[#quietChats + 1] = cf
        end
    end
end

local function RestorePlayed()
    if quietChats then
        for _, cf in ipairs(quietChats) do cf:RegisterEvent("TIME_PLAYED_MSG") end
        quietChats = nil
    end
end

local function Calibrate()
    if db.baselined or calibrating then return end
    calibrating = true
    QuietPlayed()
    C_Timer.After(5, RestorePlayed)   -- 保险：无论是否收到回复，5 秒后恢复聊天窗口
    RequestTimePlayed()
end

local function ApplyBaseline(totalSec, levelSec)
    Sample()                                   -- 先把记录结算到当前时刻，减小误差
    local lv = UnitLevel("player")
    local totalMs, levelMs = floor((totalSec or 0) * 1000 + 0.5), floor((levelSec or 0) * 1000 + 0.5)
    local recordedAll = 0
    for _, r in pairs(db.lv) do recordedAll = recordedAll + r.t + (r.p or 0) end
    local rec = db.lv[lv]
    local levelPre = max(0, levelMs - (rec and (rec.t + (rec.p or 0)) or 0))
    local olderPre = max(0, totalMs - recordedAll - levelPre)
    if levelPre > 0 then
        if not rec then rec = { t = 0, p = 0, s = {}, m = {} }; db.lv[lv] = rec end
        rec.p = (rec.p or 0) + levelPre
    end
    if olderPre > 0 and lv > 1 then
        db.lv[-1] = { t = 0, p = olderPre, s = {}, m = {} }
    end
    db.preLv = lv
    db.baselined = true
end

---------------------------------------------------------------------------
-- 汇总与格式化
---------------------------------------------------------------------------
local allS, allM = {}, {}

-- 返回：已记录时间 t、安装前时间 p（总计 = t + p）
local function Aggregate(s, m)
    wipe(s); wipe(m)
    local t, p = 0, 0
    for _, rec in pairs(db.lv) do
        t = t + rec.t
        p = p + (rec.p or 0)
        for k, v in pairs(rec.s) do s[k] = (s[k] or 0) + v end
        for k, v in pairs(rec.m) do m[k] = (m[k] or 0) + v end
    end
    return t, p
end

-- 有效升级时间 = 战斗 + 跑路 + 飞行
local function EffOf(s)
    return (s.combat or 0) + (s.travel or 0) + (s.taxi or 0)
end

-- 分钟级显示：1h23m / 5m；不足半分钟但非零显示 <1m
local function Fmt(ms)
    ms = ms or 0
    local mins = floor(ms / 60000 + 0.5)
    if mins >= 60 then return format("%dh%02dm", floor(mins / 60), mins % 60) end
    if mins == 0 and ms > 0 then return "<1m" end
    return mins .. "m"
end

-- 坐标轴刻度：整点显示 2h，其余同 Fmt
local function FmtAxis(ms)
    local mins = floor(ms / 60000 + 0.5)
    if mins >= 60 and mins % 60 == 0 then return (mins / 60) .. "h" end
    return Fmt(ms)
end

-- 纵轴取“好看”的刻度步长（分钟），使刻度数不超过 maxTicks
local NICE_MIN = { 1, 2, 5, 10, 15, 20, 30, 60, 120, 180, 240, 300, 360, 480, 600, 720, 1200, 1800, 3000, 6000 }
local function NiceStep(maxMs, maxTicks)
    for _, m in ipairs(NICE_MIN) do
        if maxMs <= m * 60000 * maxTicks then return m * 60000 end
    end
    return ceil(maxMs / maxTicks / 6000000) * 6000000
end

local function Prefix(msg)
    print("|cff66ccff" .. L.title .. "|r " .. msg)
end

-- 占比的分母是已记录时间 t（安装前时间不属于任何类别，不参与占比）
local function Pct(v, t)
    return t > 0 and floor(v / t * 100 + 0.5) or 0
end

local function LevelLabel(key)
    if key == -1 then return L.lv .. "1-" .. ((db.preLv or 2) - 1) end
    return L.lv .. key
end

-- 标题用：当前等级加“（当前）”
local function LevelTitle(key)
    if key ~= UnitLevel("player") then return LevelLabel(key) end
    return LevelLabel(key) .. (zh and ("（" .. L.current .. "）") or (" (" .. L.current .. ")"))
end

---------------------------------------------------------------------------
-- UI
---------------------------------------------------------------------------
local WHITE = "Interface\\Buttons\\WHITE8X8"
local ROWS, ROW_H = 16, 22
local BAR_X, BAR_W = 58, 158
local FW, FH = 700, 490
local PX, PW = 56, 628            -- 图表绘图区左边距 / 宽度
local H1, H2 = 170, 100           -- 图 1 / 图 2 绘图区高度
local T1, T2 = 70, 292            -- 图 1 / 图 2 绘图区顶部偏移
local MAXCOLS = 80
local W = { rows = {}, drows = {}, mrows = {}, tabs = {}, c1 = {}, c2 = {}, xl1 = {}, xl2 = {}, yl1 = {}, yl2 = {} }
local selected, offset, tab = 0, 0, "overview"
local entries, lvs, list, clv = {}, {}, {}, {}

local function ByTimeDesc(a, b) return a.v > b.v end

local function Bar(parent)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture(WHITE)
    return t
end

-- 给了宽度的文字默认单行（超长显示省略号），需要换行的地方再单独打开
local function Text(parent, template, justify, w, wrap)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    if w then
        fs:SetWidth(w)
        fs:SetWordWrap(wrap and true or false)
    end
    fs:SetJustifyH(justify or "LEFT")
    return fs
end

local function Hline(parent, x, y, w, r, g, b, a)
    local t = Bar(parent)
    t:SetColorTexture(r, g, b, a)
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    t:SetSize(w, 1)
    return t
end

-- 悬停提示：某一级的完整构成
local function ColTip(self)
    local rec = self.key and db.lv[self.key]
    if not rec then return end
    local p = rec.p or 0
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(LevelTitle(self.key))
    GameTooltip:AddDoubleLine(L.total, Fmt(rec.t + p), 1, 1, 1, 1, 1, 1)
    if rec.t > 0 then
        local eff = EffOf(rec.s)
        local r, g, b = unpack(EFF_COLOR)
        GameTooltip:AddDoubleLine(L.effLabel, format("%s  %d%%", Fmt(eff), Pct(eff, rec.t)), r, g, b, r, g, b)
    end
    for _, st in ipairs(STATES) do
        local v = rec.s[st] or 0
        if v > 0 then
            local c = COLOR[st]
            GameTooltip:AddDoubleLine(L[st], format("%s  %d%%", Fmt(v), Pct(v, rec.t)), c[1], c[2], c[3], 1, 1, 1)
        end
    end
    if p > 0 then GameTooltip:AddDoubleLine(L.priorTip, Fmt(p), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7) end
    GameTooltip:Show()
end

local function HideTip() GameTooltip:Hide() end

-- 安装前时间的占位框：极淡的底色加一圈细边，和任何类别的颜色都区分开
local function PriorBox(parent)
    local b = CreateFrame("Frame", nil, parent)
    local fill = b:CreateTexture(nil, "ARTWORK")
    fill:SetAllPoints(b)
    fill:SetColorTexture(unpack(PRIOR_FILL))
    local function Edge(p1, p2, horizontal)
        local e = b:CreateTexture(nil, "OVERLAY")
        e:SetColorTexture(unpack(PRIOR_EDGE))
        e:SetPoint(p1, b, p1, 0, 0)
        e:SetPoint(p2, b, p2, 0, 0)
        if horizontal then e:SetHeight(1) else e:SetWidth(1) end
    end
    Edge("TOPLEFT", "TOPRIGHT", true); Edge("BOTTOMLEFT", "BOTTOMRIGHT", true)
    Edge("TOPLEFT", "BOTTOMLEFT"); Edge("TOPRIGHT", "BOTTOMRIGHT")
    return b
end

local function NewCol1(i)
    local c = CreateFrame("Frame", nil, W.ch)
    c:EnableMouse(true)
    c:SetScript("OnEnter", ColTip)
    c:SetScript("OnLeave", HideTip)
    c.segs = {}
    for _, st in ipairs(STATES) do
        local t = Bar(c)
        t:SetColorTexture(unpack(COLOR[st]))
        c.segs[st] = t
    end
    c.pri = PriorBox(c)
    W.c1[i] = c
    return c
end

local function NewCol2(i)
    local c = CreateFrame("Frame", nil, W.ch)
    c:EnableMouse(true)
    c:SetScript("OnEnter", ColTip)
    c:SetScript("OnLeave", HideTip)
    c.bg = Bar(c); c.bg:SetColorTexture(1, 1, 1, 0.07)
    c.fg = Bar(c); c.fg:SetColorTexture(EFF_COLOR[1], EFF_COLOR[2], EFF_COLOR[3], 0.85)
    W.c2[i] = c
    return c
end

local SetTab
local function MakeTab(key, label, x)
    local b = CreateFrame("Button", nil, W.f)
    b:SetSize(72, 24)
    b:SetPoint("TOPLEFT", x, -6)
    b.text = Text(b, "GameFontNormal", "CENTER")
    b.text:SetPoint("CENTER", 0, 0)
    b.text:SetText(label)
    b.ul = Bar(b)
    b.ul:SetColorTexture(1, 0.5, 0.2, 1)
    b.ul:SetPoint("BOTTOMLEFT", 6, 0)
    b.ul:SetPoint("BOTTOMRIGHT", -6, 0)
    b.ul:SetHeight(2)
    b:SetScript("OnClick", function() SetTab(key) end)
    W.tabs[key] = b
end

local function BuildOverview(f)
    local ov = CreateFrame("Frame", nil, f)
    ov:SetAllPoints(f)
    W.ov = ov

    -- 左：表头 + 等级列表（堆叠条：有效在前，无效灰色在后）
    local hx = 10
    local h1 = Text(ov, "GameFontNormalSmall"); h1:SetPoint("TOPLEFT", hx + 4, -40); h1:SetText(L.colLevel)
    local h2 = Text(ov, "GameFontNormalSmall"); h2:SetPoint("TOPLEFT", hx + BAR_X, -40); h2:SetText(L.colBar)
    local h3 = Text(ov, "GameFontNormalSmall", "RIGHT", 66); h3:SetPoint("TOPLEFT", hx + 222, -40); h3:SetText(L.colEff)
    local h4 = Text(ov, "GameFontNormalSmall", "RIGHT", 80); h4:SetPoint("TOPLEFT", hx + 292, -40); h4:SetText(L.colTotal)

    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, ov)
        r:SetSize(376, ROW_H)
        r:SetPoint("TOPLEFT", hx, -56 - (i - 1) * ROW_H)
        r:SetHighlightTexture(WHITE)
        r:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
        r.sel = r:CreateTexture(nil, "BACKGROUND")
        r.sel:SetAllPoints()
        r.sel:SetColorTexture(1, 1, 1, 0.13)
        r.label = Text(r, "GameFontNormalSmall", "LEFT", 56)
        r.label:SetPoint("LEFT", 4, 0)
        r.segs = {}
        for _, st in ipairs(STATES) do
            local t = Bar(r)
            t:SetColorTexture(unpack(COLOR[st]))
            t:SetHeight(ROW_H - 8)
            r.segs[st] = t
        end
        r.pri = PriorBox(r)
        r.pri:SetHeight(ROW_H - 8)
        r.eff = Text(r, "GameFontHighlightSmall", "RIGHT", 66)
        r.eff:SetPoint("RIGHT", -88, 0)
        r.eff:SetTextColor(1, 0.82, 0.3)
        r.time = Text(r, "GameFontHighlightSmall", "RIGHT", 80)
        r.time:SetPoint("RIGHT", -4, 0)
        r:SetScript("OnClick", function(self)
            selected = self.key
            Refresh()
        end)
        r:SetScript("OnEnter", ColTip)
        r:SetScript("OnLeave", HideTip)
        W.rows[i] = r
    end
    Hline(ov, hx, -56 - ROW_H, 376, 1, 1, 1, 0.12)   -- “全部”与各等级之间的分隔线

    -- 右：详情
    local div = Bar(ov)
    div:SetColorTexture(1, 1, 1, 0.1)
    div:SetPoint("TOPLEFT", 396, -36)
    div:SetPoint("BOTTOMLEFT", 396, 60)
    div:SetWidth(1)

    -- 右侧详情各列：名称 | 比例条 | 时长（右对齐）| 占比（右对齐）
    local X0 = 408
    local NAME_W, BAR_DX, DBAR_W = 56, 60, 100
    local VAL_DX, VAL_W, PCT_DX, PCT_W = 164, 58, 226, 40
    local function ValCols(y, r, g, b)
        local v = Text(ov, "GameFontHighlightSmall", "RIGHT", VAL_W)
        v:SetPoint("TOPLEFT", X0 + VAL_DX, y)
        local pc = Text(ov, "GameFontHighlightSmall", "RIGHT", PCT_W)
        pc:SetPoint("TOPLEFT", X0 + PCT_DX, y)
        if r then v:SetTextColor(r, g, b); pc:SetTextColor(r, g, b) end
        return v, pc
    end

    W.dTitle = Text(ov, "GameFontNormal", "LEFT", 270); W.dTitle:SetPoint("TOPLEFT", X0, -40)
    W.dSum = Text(ov, "GameFontHighlightSmall", "LEFT", 270); W.dSum:SetPoint("TOPLEFT", X0, -60)
    W.dPrior = Text(ov, "GameFontHighlightSmall", "LEFT", 270); W.dPrior:SetPoint("TOPLEFT", X0, -76)
    W.dPrior:SetTextColor(0.7, 0.7, 0.72)
    -- 只有安装前总时长的等级（Lv1-N）没有明细，显示说明文字代替
    W.dInfo = Text(ov, "GameFontHighlightSmall", "LEFT", 270, true); W.dInfo:SetPoint("TOPLEFT", X0, -100)
    W.dInfo:SetTextColor(0.75, 0.75, 0.78)
    W.dInfo:SetText(L.priorInfo)
    W.dParts = {}   -- 有明细时才显示的控件

    local function Part(obj) W.dParts[#W.dParts + 1] = obj; return obj end

    -- 分组：有效升级 / 无效
    local function Header(y, text, r, g, b)
        local h = {}
        h.name = Part(Text(ov, "GameFontNormalSmall", "LEFT", 150))
        h.name:SetPoint("TOPLEFT", X0, y)
        h.name:SetText(text)
        h.name:SetTextColor(r, g, b)
        h.val, h.pct = ValCols(y, r, g, b)
        Part(h.val); Part(h.pct)
        return h
    end
    W.hEff = Header(-98, L.grpEff, unpack(EFF_COLOR))
    W.hInv = Header(-174, L.grpInv, 0.72, 0.72, 0.74)

    local ys = { combat = -116, travel = -134, taxi = -152, idle = -192, afk = -210, dead = -228 }
    for _, st in ipairs(STATES) do
        local d, y = {}, ys[st]
        d.name = Part(Text(ov, "GameFontHighlightSmall", "LEFT", NAME_W))
        d.name:SetPoint("TOPLEFT", X0, y)
        d.name:SetText(L[st])
        d.bg = Part(Bar(ov)); d.bg:SetColorTexture(1, 1, 1, 0.06)
        d.bg:SetSize(DBAR_W, 10); d.bg:SetPoint("TOPLEFT", X0 + BAR_DX, y - 2)
        d.fg = Bar(ov); d.fg:SetColorTexture(unpack(COLOR[st]))
        d.fg:SetHeight(10); d.fg:SetPoint("TOPLEFT", X0 + BAR_DX, y - 2)
        d.val, d.pct = ValCols(y)
        Part(d.val); Part(d.pct)
        W.drows[st] = d
    end

    W.mTitle = Part(Text(ov, "GameFontNormalSmall")); W.mTitle:SetPoint("TOPLEFT", X0, -256)
    W.mTitle:SetText(L.maps)
    for i = 1, 8 do
        local m, y = {}, -274 - (i - 1) * 16
        m.name = Text(ov, "GameFontHighlightSmall", "LEFT", 112)
        m.name:SetPoint("TOPLEFT", X0, y)
        m.bg = Bar(ov); m.bg:SetColorTexture(1, 1, 1, 0.06)
        m.bg:SetSize(44, 10); m.bg:SetPoint("TOPLEFT", X0 + 116, y - 2)
        m.fg = Bar(ov); m.fg:SetColorTexture(0.9, 0.7, 0.25)
        m.fg:SetHeight(10); m.fg:SetPoint("TOPLEFT", X0 + 116, y - 2)
        m.val, m.pct = ValCols(y)
        W.mrows[i] = m
    end
end

local function BuildCharts(f)
    local ch = CreateFrame("Frame", nil, f)
    ch:SetAllPoints(f)
    ch:Hide()
    W.ch = ch

    local t1 = Text(ch, "GameFontNormal"); t1:SetPoint("TOPLEFT", 16, -46); t1:SetText(L.chart1)
    local t2 = Text(ch, "GameFontNormal"); t2:SetPoint("TOPLEFT", 16, -T2 + 22); t2:SetText(L.chart2)

    -- 图 1 的刻度线按数据取整点步长，位置在刷新时确定；图 2 固定 0 / 50% / 100%
    W.gl1 = {}
    for g = 0, 5 do
        W.gl1[g] = Hline(ch, PX, -(T1 + H1), PW, 1, 1, 1, g == 0 and 0.35 or 0.12)
        W.yl1[g] = Text(ch, "GameFontHighlightSmall", "RIGHT", 48)
    end
    for g = 0, 2 do
        local y2 = -(T2 + H2 * (1 - g / 2))
        Hline(ch, PX, y2, PW, 1, 1, 1, g == 0 and 0.35 or 0.12)
        local l2 = Text(ch, "GameFontHighlightSmall", "RIGHT", 48)
        l2:SetPoint("TOPLEFT", ch, "TOPLEFT", PX - 54, y2 + 6)
        l2:SetText(format("%d%%", g * 50))
        W.yl2[g] = l2
    end

    W.empty = Text(ch, "GameFontHighlight", "CENTER", 400)
    W.empty:SetPoint("TOPLEFT", ch, "TOPLEFT", PX + 114, -T1 - 70)
    W.empty:SetText(L.noData)
    W.note = Text(ch, "GameFontHighlightSmall", "LEFT", 660, true)
    W.note:SetPoint("TOPLEFT", ch, "TOPLEFT", 16, -T2 - H2 - 22)
    W.note:SetTextColor(0.75, 0.75, 0.78)
end

local function BuildUI()
    local f = CreateFrame("Frame", "TimeLedgerFrame", UIParent, "BackdropTemplate")
    W.f = f
    f:SetSize(FW, FH)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    f:SetBackdropColor(0.07, 0.07, 0.09, 0.95)
    f:SetBackdropBorderColor(0.3, 0.3, 0.36, 1)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, "TimeLedgerFrame")

    local title = Text(f, "GameFontNormal")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText(L.title)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    MakeTab("overview", L.tabOverview, 130)
    MakeTab("charts", L.tabCharts, 206)
    BuildOverview(f)
    BuildCharts(f)

    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        if tab ~= "overview" then return end
        offset = max(0, min(max(0, #entries - (ROWS - 1)), offset - delta * 2))
        Refresh()
    end)

    -- 图例（两行：有效 / 无效，无效为灰色系）
    -- 两行的色块按同一列对齐：起点取两个标签中较宽的，每项占同样的宽度
    local lblEff, lblInv = Text(f, "GameFontNormalSmall"), Text(f, "GameFontNormalSmall")
    lblEff:SetText(L.legendEff); lblInv:SetText(L.legendInv)
    local x0 = 14 + max(lblEff:GetStringWidth(), lblInv:GetStringWidth()) + 6
    local items = {}
    local slot = 0
    for _, st in ipairs(STATES) do
        local fs = Text(f, "GameFontHighlightSmall")
        fs:SetText(L[st])
        items[st] = fs
        slot = max(slot, 13 + fs:GetStringWidth() + 14)
    end
    local function Legend(lbl, states, ly)
        lbl:SetPoint("BOTTOMLEFT", 14, ly)
        for i, st in ipairs(states) do
            local sw = Bar(f)
            sw:SetColorTexture(unpack(COLOR[st]))
            sw:SetSize(10, 10)
            sw:SetPoint("BOTTOMLEFT", x0 + (i - 1) * slot, ly + 1)
            items[st]:SetPoint("LEFT", sw, "RIGHT", 3, 0)
        end
    end
    Legend(lblEff, EFF_LIST, 36)
    Legend(lblInv, INV_LIST, 16)
    local pb = PriorBox(f)
    pb:SetSize(10, 10)
    pb:SetPoint("BOTTOMLEFT", x0 + 3 * slot + 16, 17)
    local pl = Text(f, "GameFontHighlightSmall")
    pl:SetPoint("LEFT", pb, "RIGHT", 3, 0)
    pl:SetText(L.priorTip)
    pl:SetTextColor(0.75, 0.75, 0.78)

    f:SetScript("OnShow", function()
        offset = 9999 -- 默认滚到最新等级（“全部”一行固定在最上面）
        Refresh()
    end)
end

---------------------------------------------------------------------------
-- 概览页刷新
---------------------------------------------------------------------------
local function RefreshOverview(cur)
    local allT, allP = Aggregate(allS, allM)
    wipe(lvs); wipe(entries)
    for lv in pairs(db.lv) do lvs[#lvs + 1] = lv end
    sort(lvs)
    -- 第一行固定为“全部”，其余行显示各等级并可滚动
    for _, lv in ipairs(lvs) do entries[#entries + 1] = lv end
    offset = max(0, min(offset, max(0, #entries - (ROWS - 1))))

    local maxLv = 1
    for _, lv in ipairs(lvs) do
        if lv > 0 then maxLv = max(maxLv, db.lv[lv].t + (db.lv[lv].p or 0)) end
    end

    for i = 1, ROWS do
        local r, key = W.rows[i], 0
        if i > 1 then key = entries[offset + i - 1] end
        if not key then
            r:Hide()
        else
            r:Show()
            r.key = key
            r.sel:SetShown(key == selected)
            local t, p, s
            if key == 0 then
                t, p, s = allT, allP, allS
                r.label:SetText(L.allShort)
            else
                local rec = db.lv[key]
                t, p, s = rec.t, rec.p or 0, rec.s
                r.label:SetText(LevelLabel(key))
            end
            if key == cur then r.label:SetTextColor(unpack(CUR_COLOR)) else r.label:SetTextColor(1, 0.82, 0) end
            local total = t + p
            r.time:SetText(Fmt(total))
            r.eff:SetText(t > 0 and Fmt(EffOf(s)) or "-")
            -- 条形：各类别按占总计的比例画；安装前部分画一段淡色占位，不属于任何类别
            local Wd = BAR_W * ((key == 0) and 1 or min(1, total / maxLv))
            local x = BAR_X
            for _, st in ipairs(STATES) do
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

    -- 详情
    local t, p, s, m
    if selected == 0 or not db.lv[selected] then
        selected = 0
        t, p, s, m = allT, allP, allS, allM
    else
        local rec = db.lv[selected]
        t, p, s, m = rec.t, rec.p or 0, rec.s, rec.m
    end
    local eff = EffOf(s)
    W.dTitle:SetText(selected == 0 and L.all or LevelTitle(selected))
    if t > 0 then
        W.dSum:SetText(format("%s %s    %s %s  %d%%", L.total, Fmt(t + p), L.effLabel, Fmt(eff), Pct(eff, t)))
    else
        W.dSum:SetText(format("%s %s", L.total, Fmt(t + p)))
    end
    W.dPrior:SetText((p > 0 and t > 0) and format(L.priorLine, Fmt(p)) or "")

    -- 只有安装前总时长、没有任何明细的等级：显示说明，隐藏明细
    local detail = t > 0 or p == 0
    W.dInfo:SetShown(not detail)
    for _, obj in ipairs(W.dParts) do obj:SetShown(detail) end

    W.hEff.val:SetText(t > 0 and Fmt(eff) or "-")
    W.hEff.pct:SetText(t > 0 and (Pct(eff, t) .. "%") or "")
    W.hInv.val:SetText(t > 0 and Fmt(t - eff) or "-")
    W.hInv.pct:SetText(t > 0 and (Pct(t - eff, t) .. "%") or "")
    for _, st in ipairs(STATES) do
        local d, v = W.drows[st], s[st] or 0
        d.fg:SetWidth(max(0.01, 100 * (t > 0 and v / t or 0)))
        d.fg:SetShown(detail and v > 0)
        d.val:SetText(Fmt(v))
        d.pct:SetText(t > 0 and (Pct(v, t) .. "%") or "")
    end

    wipe(list)
    for id, v in pairs(m) do list[#list + 1] = { id = id, v = v } end -- 至多数十项
    sort(list, ByTimeDesc)
    for i = 1, 8 do
        local row, e = W.mrows[i], list[i]
        if e and detail then
            row.name:SetText(db.maps[e.id] or L.unknown)
            row.fg:SetWidth(max(0.01, 44 * e.v / list[1].v))
            row.fg:Show(); row.bg:Show()
            row.val:SetText(Fmt(e.v))
            row.pct:SetText(Pct(e.v, t) .. "%")
        else
            row.name:SetText(""); row.val:SetText(""); row.pct:SetText("")
            row.fg:Hide(); row.bg:Hide()
        end
    end
end

---------------------------------------------------------------------------
-- 图表页刷新：图 1 每级用时堆叠柱（有效在下、灰色无效在上）；图 2 每级有效占比
---------------------------------------------------------------------------
local function RefreshCharts()
    local ch = W.ch
    wipe(clv)
    for lv, rec in pairs(db.lv) do
        if lv > 0 and rec.t + (rec.p or 0) > 0 then clv[#clv + 1] = lv end
    end
    sort(clv)
    local N = #clv
    local first = max(1, N - MAXCOLS + 1)
    local n = N - first + 1

    local dmax = 1
    for i = first, N do
        local rec = db.lv[clv[i]]
        dmax = max(dmax, rec.t + (rec.p or 0))
    end
    -- 纵轴：整点刻度（如 0 / 1h / 2h / 3h），顶端留出最高柱
    local ystep = NiceStep(dmax, 4)
    local ticks = max(1, min(5, ceil(dmax / ystep)))
    local ymax = ystep * ticks
    for g = 0, 5 do
        local line, lbl = W.gl1[g], W.yl1[g]
        if g <= ticks then
            local y = -(T1 + H1 * (1 - g / ticks))
            line:ClearAllPoints(); line:SetPoint("TOPLEFT", ch, "TOPLEFT", PX, y); line:Show()
            lbl:ClearAllPoints(); lbl:SetPoint("TOPLEFT", ch, "TOPLEFT", PX - 54, y + 6)
            lbl:SetText(g == 0 and "0" or FmtAxis(ystep * g)); lbl:Show()
        else
            line:Hide(); lbl:Hide()
        end
    end

    local cw = n > 0 and max(4, min(28, floor(PW / n))) or 28
    -- 横轴：每隔 1 / 2 / 5 / 10 级标一个整数等级，最多约 16 个
    local step = 20
    for _, s in ipairs({ 1, 2, 5, 10 }) do
        if n / s <= 16 then step = s; break end
    end
    local curLv = UnitLevel("player")
    local curCharted = false
    for i = first, N do if clv[i] == curLv then curCharted = true end end
    for i = 1, n do
        local lv = clv[first + i - 1]
        local rec = db.lv[lv]
        local p = rec.p or 0
        local x = PX + (i - 1) * cw

        -- 图 1：堆叠柱（STATES 顺序 = 有效在下，无效灰色在上；安装前的淡色占位在最上）
        local c = W.c1[i] or NewCol1(i)
        c.key = lv
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", ch, "TOPLEFT", x, -T1)
        c:SetSize(cw, H1)
        c:Show()
        local off = 0
        for _, st in ipairs(STATES) do
            local seg, h = c.segs[st], (rec.s[st] or 0) / ymax * H1
            if h >= 0.5 then
                seg:ClearAllPoints()
                seg:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 1, off)
                seg:SetSize(cw - 2, h)
                seg:Show()
                off = off + h
            else
                seg:Hide()
            end
        end
        local ph = p / ymax * H1
        if ph >= 0.5 then
            c.pri:ClearAllPoints()
            c.pri:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 1, off)
            c.pri:SetSize(cw - 2, ph)
            c.pri:Show()
        else
            c.pri:Hide()
        end

        -- 图 2：有效占比（相对已记录时间）
        local c2 = W.c2[i] or NewCol2(i)
        c2.key = lv
        c2:ClearAllPoints()
        c2:SetPoint("TOPLEFT", ch, "TOPLEFT", x, -T2)
        c2:SetSize(cw, H2)
        c2:Show()
        c2.bg:ClearAllPoints(); c2.bg:SetPoint("BOTTOMLEFT", c2, "BOTTOMLEFT", 1, 0); c2.bg:SetSize(cw - 2, H2)
        if rec.t > 0 then
            c2.fg:ClearAllPoints()
            c2.fg:SetPoint("BOTTOMLEFT", c2, "BOTTOMLEFT", 1, 0)
            c2.fg:SetSize(cw - 2, max(0.5, EffOf(rec.s) / rec.t * H2))
            c2.fg:Show()
        else
            c2.fg:Hide()
        end

        -- 横轴等级标签
        local a, b = W.xl1[i], W.xl2[i]
        if not a then
            a = Text(ch, "GameFontHighlightSmall", "CENTER", 30)
            b = Text(ch, "GameFontHighlightSmall", "CENTER", 30)
            W.xl1[i], W.xl2[i] = a, b
        end
        local nearCur = curCharted and lv ~= curLv and abs(lv - curLv) < step / 2   -- 让位给当前等级的标签
        if (lv % step == 0 and not nearCur) or lv == curLv or n == 1 then
            local r, g, bl = 1, 1, 1
            if lv == curLv then r, g, bl = unpack(CUR_COLOR) end
            a:ClearAllPoints(); a:SetPoint("TOPLEFT", ch, "TOPLEFT", x + cw / 2 - 15, -(T1 + H1 + 4)); a:SetText(tostring(lv)); a:SetTextColor(r, g, bl); a:Show()
            b:ClearAllPoints(); b:SetPoint("TOPLEFT", ch, "TOPLEFT", x + cw / 2 - 15, -(T2 + H2 + 4)); b:SetText(tostring(lv)); b:SetTextColor(r, g, bl); b:Show()
        else
            a:Hide(); b:Hide()
        end
    end
    for i = n + 1, #W.c1 do
        W.c1[i]:Hide(); W.c2[i]:Hide()
        if W.xl1[i] then W.xl1[i]:Hide(); W.xl2[i]:Hide() end
    end
    W.empty:SetShown(n == 0)
    W.note:SetText(db.lv[-1] and format(L.olderNote, LevelLabel(-1), Fmt(db.lv[-1].p or 0)) or "")
end

SetTab = function(key)
    tab = key
    W.ov:SetShown(key == "overview")
    W.ch:SetShown(key == "charts")
    for k, b in pairs(W.tabs) do b.ul:SetShown(k == key) end
    Refresh()
end

Refresh = function()
    if not W.f or not W.f:IsShown() then return end
    if tab == "charts" then RefreshCharts() else RefreshOverview(UnitLevel("player")) end
end

---------------------------------------------------------------------------
-- 事件 / 命令
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "PLAYER_LOGIN" then
        TimeLedgerDB = TimeLedgerDB or {}
        db = TimeLedgerDB
        db.lv = db.lv or {}
        db.maps = db.maps or {}
        if next(db.lv) == nil and not db.ver then db.ver = DB_VERSION end   -- 全新数据直接用新版本
        Migrate()
        db.ver = DB_VERSION
        interval = max(MIN_INTERVAL, min(MAX_INTERVAL, tonumber(db.interval) or DEFAULT_INTERVAL))
        BuildUI()
        SetTab("overview")
        lastTime = GetTime()
        ev:RegisterEvent("PLAYER_ENTERING_WORLD")
        ev:RegisterEvent("PLAYER_LEAVING_WORLD")
        ev:RegisterEvent("PLAYER_LOGOUT")
        ev:RegisterEvent("PLAYER_LEVEL_UP")
        ev:RegisterEvent("PLAYER_REGEN_DISABLED")
        ev:RegisterEvent("PLAYER_REGEN_ENABLED")
        ev:RegisterEvent("TIME_PLAYED_MSG")
        combatStart = UnitAffectingCombat("player") and lastTime or nil
        StartTicker()
        C_Timer.After(3, Calibrate)
    elseif event == "PLAYER_REGEN_DISABLED" then
        if not combatStart then combatStart = GetTime() end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if combatStart then
            combatAccum = combatAccum + (GetTime() - max(combatStart, lastTime))
            combatStart = nil
        end
    elseif event == "PLAYER_LEAVING_WORLD" then
        Sample()               -- 把读条前的零头结算掉
        loading = true         -- 读条期间不记录
    elseif event == "PLAYER_ENTERING_WORLD" then
        local now = GetTime()
        loading = false
        lastTime = now
        combatAccum = 0        -- 读条后按真实状态重新同步战斗计时
        combatStart = UnitAffectingCombat("player") and now or nil
    elseif event == "PLAYER_LOGOUT" then
        Sample()
    elseif event == "PLAYER_LEVEL_UP" then
        -- 先把升级前的这段时间结算给旧等级（1 分钟采样下这段可能长达近 1 分钟）
        local oldLv = (a1 and a1 > 1) and (a1 - 1) or curLevel
        if oldLv then Sample(oldLv) else lastTime = GetTime() end
        pendingLevel = a1
    elseif event == "TIME_PLAYED_MSG" then
        if calibrating then
            calibrating = false
            RestorePlayed()
            local ok, err = pcall(ApplyBaseline, a1, a2)
            if not ok then Report(err) end
            Refresh()
        end
        if checking then
            checking = false
            local t, p = Aggregate(allS, allM)
            local official = (a1 or 0) * 1000
            Prefix(format(L.check, Fmt(official), Fmt(t + p), Fmt(official - t - p)))
        end
    end
end)

SLASH_TIMELEDGER1 = "/tl"
SLASH_TIMELEDGER2 = "/timeledger"
SlashCmdList["TIMELEDGER"] = function(msg)
    msg = strtrim(strlower(msg or ""))
    if msg == "reset confirm" then
        wipe(db.lv); wipe(db.maps)
        db.baselined, db.preLv = nil, nil      -- 重置后重新向官方校准
        selected, offset = 0, 0
        Calibrate()
        Prefix(L.resetDone)
        Refresh()
    elseif msg == "reset" then
        Prefix(L.resetAsk)
    elseif msg == "check" then
        checking = true
        RequestTimePlayed()
    elseif msg == "charts" or msg == "chart" then
        W.f:Show()
        SetTab("charts")
    elseif msg:match("^interval") then
        local n = tonumber(msg:match("^interval%s+(%d+)"))
        if n then
            interval = max(MIN_INTERVAL, min(MAX_INTERVAL, n))
            db.interval = interval
            Sample()                 -- 先结算当前这一段，再换间隔
            StartTicker()
            Prefix(format(L.intervalSet, interval))
        else
            Prefix(format(L.intervalCur, interval, MIN_INTERVAL, MAX_INTERVAL))
        end
    elseif msg == "" then
        if W.f then W.f:SetShown(not W.f:IsShown()) end
    else
        for _, line in ipairs(L.help) do Prefix(line) end
    end
end
