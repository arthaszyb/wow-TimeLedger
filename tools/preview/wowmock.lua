-- Render CLI on top of tools/wowapi.lua. Usage:
--   lua5.1 wowmock.lua <addon.toc> <data.lua> <locale> [tab=..] [select=N] [hover=N] [scroll=N] [click=<text>[|<text>...]] > tree.json
-- Loads the data file, logs in through the .toc, opens the tab with SlashCmdList.TIMELEDGER(tab), runs the
-- scenario and dumps the UI tree as JSON on stdout. Exits non-zero when any addon code errors.
local tocPath, dataPath, locale = arg[1], arg[2], arg[3] or "enUS"
if not tocPath or not dataPath then
    io.stderr:write("usage: lua5.1 wowmock.lua <addon.toc> <data.lua> <locale> [tab=..] [select=N] [hover=N] [scroll=N] [click=<text>]\n")
    os.exit(2)
end
local scen = {}
for i = 4, #arg do
    local k, v = arg[i]:match("^(%w+)=(.*)$")
    if k then scen[k] = v end
end

local here = (arg[0]:match("^(.*)/[^/]*$") or ".")
WOW_STATE = { locale = locale }
local WOW = dofile(here .. "/../wowapi.lua")
WOW.echo = true
dofile(dataPath)
WOW_STATE.locale = locale

WOW.login(tocPath)

local tab = scen.tab or "overview"
local slash = SlashCmdList.TIMELEDGER
if slash then WOW.call(slash, tab)
else WOW.errors[#WOW.errors + 1] = "SlashCmdList.TIMELEDGER is not registered"; io.stderr:write("[error] SlashCmdList.TIMELEDGER is not registered\n") end

local main = TimeLedgerFrame
if scen.scroll and main then
    local n = tonumber(scen.scroll) or 0
    for _ = 1, math.abs(n) do WOW.runScript(main, "OnMouseWheel", n > 0 and -1 or 1) end
end
if scen.select then
    local want = tonumber(scen.select)
    for _, f in ipairs(WOW.frames) do
        if f._type == "Button" and f.key == want and f._scripts.OnClick and f:IsVisible() then
            WOW.runScript(f, "OnClick", "LeftButton"); break
        end
    end
end
if scen.click then
    -- several clicks in order: click=<text>|<text>
    for text in scen.click:gmatch("[^|]+") do
        local b = WOW.findButton(text)
        if b then WOW.runScript(b, "OnClick", "LeftButton")
        else
            io.stderr:write("[error] click=" .. text .. ": no visible Button with that text\n")
            WOW.errors[#WOW.errors + 1] = "click target not found: " .. text
        end
    end
end
if scen.hover then
    local want = tonumber(scen.hover)
    for _, f in ipairs(WOW.frames) do
        if f.key == want and f._scripts.OnEnter and f:IsVisible() then WOW.runScript(f, "OnEnter"); break end
    end
end

if #WOW.errors > 0 then
    io.stderr:write(string.format("[wowmock] %d addon error(s)\n", #WOW.errors))
    os.exit(1)
end
io.write(WOW.toJSON(WOW.dump(main)), "\n")
