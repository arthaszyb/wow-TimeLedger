#!/bin/sh
# Self-test of tools/wowapi.lua and the render CLI using a throwaway fake addon (does not touch TimeLedger).
# Prints PASS/FAIL; exits non-zero on failure.
HERE=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
[ -z "$NODE_PATH" ] && NODE_PATH=$(npm root -g 2>/dev/null) && export NODE_PATH
mkdir -p "$TMP/fake/sub"

cat > "$TMP/fake/TimeLedger.toc" <<'EOF'
## Interface: 16001
## Version: 9.9
## SavedVariables: FakeDB
# comment line

core.lua
sub\ui.lua
EOF

cat > "$TMP/fake/core.lua" <<'EOF'
local addonName, ns = ...
ns.name = addonName
ns.fromCore = "core"
ns.events = {}
FakeDB = FakeDB or { logins = 0 }
local f = CreateFrame("Frame", "FakeEvents")
f:RegisterEvent("ADDON_LOADED"); f:RegisterEvent("PLAYER_LOGIN"); f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("PLAYER_LOGOUT"); f:RegisterEvent("CUSTOM_EVENT"); f:RegisterEvent("TIME_PLAYED_MSG"); f:RegisterEvent("BOOM")
f:SetScript("OnEvent", function(self, event, a, b)
    ns.events[#ns.events + 1] = event
    if event == "PLAYER_LOGIN" then
        FakeDB.logins = FakeDB.logins + 1
        ns.ticks = 0
        ns.ticker = C_Timer.NewTicker(3, function() ns.ticks = ns.ticks + 1 end)
        C_Timer.After(5, function() ns.after5 = true end)
        ns.order = {}
        C_Timer.After(2, function() ns.order[#ns.order + 1] = "two" end)
        C_Timer.After(1, function() ns.order[#ns.order + 1] = "one" end)
    elseif event == "CUSTOM_EVENT" then
        ns.custom = (ns.custom or 0) + a
        -- secret-safe read: never operate on a secret value
        local afk = UnitIsAFK("player")
        if issecretvalue(afk) then ns.sawSecret = true else ns.afk = afk end
    elseif event == "TIME_PLAYED_MSG" then
        ns.played, ns.playedLevel = a, b
    elseif event == "BOOM" then
        error("boom handler")
    end
end)
EOF

cat > "$TMP/fake/sub/ui.lua" <<'EOF'
local addonName, ns = ...
assert(ns.fromCore == "core", "ns is not shared between files")
local win = CreateFrame("Frame", "FakeWindow", UIParent, "BackdropTemplate")
win:SetSize(300, 200); win:SetPoint("CENTER")
win:SetBackdrop({ bgFile = "x", edgeSize = 1 }); win:SetBackdropColor(0, 0, 0, 0.9); win:SetBackdropBorderColor(1, 1, 1, 1)
win:SetClipsChildren(true)
win:Hide()
local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOP", 0, -10); title:SetText("Fake window")
local line = win:CreateLine()
line:SetColorTexture(1, 0.5, 0, 1); line:SetThickness(2)
line:SetStartPoint("TOPLEFT", win, 10, -40); line:SetEndPoint("BOTTOMRIGHT", win, -10, 10)
local btn = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
btn:SetSize(100, 24); btn:SetPoint("BOTTOM", 0, 10); btn:SetText("Toggle")
btn:SetScript("OnClick", function() ns.toggled = (ns.toggled or 0) + 1; title:SetText("Toggled " .. ns.toggled) end)
local bad = CreateFrame("Button", nil, win)
bad:SetSize(60, 20); bad:SetPoint("BOTTOMLEFT", 5, 10); bad:SetText("Bad")
bad:SetScript("OnClick", function() error("bad click") end)
ns.win = win
SLASH_TIMELEDGER1 = "/fake"
SlashCmdList.TIMELEDGER = function(msg)
    ns.lastSlash = msg
    win:Show()
end
EOF

cat > "$TMP/fake/data.lua" <<'EOF'
FakeDB = nil
WOW_STATE.level = 7
EOF

cat > "$TMP/test.lua" <<'EOF'
local dir = arg[1]
WOW_STATE = { locale = "enUS" }
dofile(arg[2] .. "/../wowapi.lua")
local fails = 0
local function check(cond, msg) if not cond then fails = fails + 1; io.stdout:write("  FAIL: ", msg, "\n") end end
local function eq(a, b, msg) check(a == b, msg .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

FakeDB = nil
WOW_STATE.name, WOW_STATE.realm = "Tester", "Some Realm"
WOW_STATE.epoch, WOW_STATE.mapNames = 1764500000, { [37] = "Elwynn Forest" }
local ns = WOW.login(dir .. "/TimeLedger.toc")
eq(#WOW.errors, 0, "no errors on login: " .. tostring(WOW.errors[1]))
eq(WOW.addonName, "TimeLedger", "addon name")
eq(ns.name, "TimeLedger", "ns shared / vararg name")
eq(GetAddOnMetadata("TimeLedger", "Version"), "9.9", "toc metadata")
eq(table.concat(ns.events, ","), "ADDON_LOADED,PLAYER_LOGIN,PLAYER_ENTERING_WORLD", "login event order")
eq(FakeDB.logins, 1, "saved variable written")

-- time
WOW.advance(10)
eq(ns.ticks, 3, "ticker fired at 3,6,9")
eq(ns.after5, true, "After(5) fired")
eq(table.concat(ns.order, ","), "one,two", "timers fire in time order")
ns.ticker:Cancel()
check(ns.ticker:IsCancelled(), "ticker cancelled")
WOW.advance(10)
eq(ns.ticks, 3, "cancelled ticker stays quiet")
eq(GetTime(), 1020, "GetTime advanced")
eq(time(), 1764500020, "time advanced")
eq(date("%Y-%m-%d"), "2025-11-30", "date() default epoch")
WOW.advance(86400, 3600)
eq(date("%Y-%m-%d", time()), "2025-12-01", "date() after a day")
eq(date("*t").hour, 10, "date *t hour (UTC)")

-- state-driven APIs
WOW_STATE.level, WOW_STATE.xp, WOW_STATE.xpMax, WOW_STATE.exhaustion = 12, 34, 560, nil
eq(UnitLevel("player"), 12, "UnitLevel"); eq(UnitXP("player"), 34, "UnitXP"); eq(UnitXPMax("player"), 560, "UnitXPMax")
eq(GetXPExhaustion(), nil, "no exhaustion")
local n, r = UnitName("player"); eq(n, "Tester", "UnitName"); eq(r, nil, "UnitName realm nil")
eq(GetNormalizedRealmName(), "SomeRealm", "normalized realm")
WOW_STATE.inInstance, WOW_STATE.instanceType = true, "party"
local inI, ty = IsInInstance(); eq(inI, true, "IsInInstance"); eq(ty, "party", "instance type")
WOW_STATE.mapID = 37
eq(C_Map.GetMapInfo(C_Map.GetBestMapForUnit("player")).name, "Elwynn Forest", "map name")
WOW_STATE.combat = true; eq(InCombatLockdown(), true, "combat lockdown")
WOW_STATE.combat = false
RequestTimePlayed()
WOW_STATE.played, WOW_STATE.playedLevel = 4000, 300
WOW.advance(1)
eq(ns.played, 4000, "TIME_PLAYED_MSG total"); eq(ns.playedLevel, 300, "TIME_PLAYED_MSG level")

-- events and secrets
WOW.fire("CUSTOM_EVENT", 2); WOW.fire("CUSTOM_EVENT", 3)
eq(ns.custom, 5, "custom event delivered"); eq(ns.afk, false, "afk read")
WOW_STATE.secret = { UnitIsAFK = true }
local v = UnitIsAFK("player")
check(issecretvalue(v), "secret returned"); check(not issecretvalue(false), "false is not secret")
for name, fn in pairs({
    add = function() return v + 1 end, lt = function() return v < 1 end, cat = function() return v .. "x" end,
    index = function() return v.x end, le = function() return v <= v end,
    tostr = function() return tostring(v) end,
}) do check(not pcall(fn), "secret " .. name .. " must error") end
WOW.fire("CUSTOM_EVENT", 1)
eq(ns.sawSecret, true, "addon guarded the secret value")
eq(#WOW.errors, 0, "addon never touched the secret: " .. tostring(WOW.errors[1]))
WOW_STATE.secret = {}

-- errors inside handlers are recorded, not thrown
WOW.fire("BOOM")
eq(#WOW.errors, 1, "handler error recorded"); check(tostring(WOW.errors[1]):find("boom handler"), "error text")
check(tostring(WOW.errors[1]):find("traceback"), "traceback present")
WOW.clearOutput()

-- UI
SlashCmdList.TIMELEDGER("overview")
eq(ns.lastSlash, "overview", "slash called"); check(FakeWindow:IsVisible(), "window opened")
local b = WOW.findButton("Toggle"); check(b, "findButton")
WOW.runScript(b, "OnClick"); eq(ns.toggled, 1, "button clicked")
b:Click(); eq(ns.toggled, 2, "Button:Click")
b:Disable(); b:Click(); eq(ns.toggled, 2, "disabled button ignores Click")
local tree = WOW.dump(FakeWindow)
local lines = 0
for _, d in pairs(tree.draw) do if d.kind == "line" then lines = lines + 1 end end
eq(lines, 1, "line in dump")
check(WOW.toJSON(tree):find('"kind":"Line"'), "line node in JSON")
print("hello", 42); eq(WOW.chat[#WOW.chat], "hello 42", "print captured")
DEFAULT_CHAT_FRAME:AddMessage("chat msg"); eq(WOW.chat[#WOW.chat], "chat msg", "AddMessage captured")

-- logout / reset / login again with the same saved data
local frames = #WOW.frames
WOW.logout()
eq(ns.events[#ns.events], "PLAYER_LOGOUT", "logout events")
WOW.reset()
check(#WOW.frames < frames, "frames dropped by reset"); eq(FakeWindow, nil, "addon globals cleared")
eq(SlashCmdList.TIMELEDGER, nil, "slash cleared"); check(FakeDB ~= nil, "SavedVariables kept")
local ns2 = WOW.login(dir .. "/TimeLedger.toc")
check(ns2 ~= ns, "fresh namespace"); eq(FakeDB.logins, 2, "second login sees saved data")
WOW.advance(3); eq(ns2.ticks, 1, "timers work after reset (old ones gone)")
eq(#WOW.errors, 0, "no errors after relogin")

io.stdout:write(fails == 0 and "lua tests ok\n" or ("lua tests: " .. fails .. " failure(s)\n"))
os.exit(fails == 0 and 0 or 1)
EOF

FAIL=0
fail() { echo "  FAIL: $1"; FAIL=1; }

echo "== library (WOW.login/advance/fire/logout/reset)"
lua5.1 "$TMP/test.lua" "$TMP/fake" "$HERE" || fail "library tests"

echo "== render CLI"
lua5.1 "$HERE/wowmock.lua" "$TMP/fake/TimeLedger.toc" "$TMP/fake/data.lua" enUS tab=overview click=Toggle > "$TMP/tree.json" 2> "$TMP/cli.log" \
  || { cat "$TMP/cli.log"; fail "CLI run"; }
grep -q '"kind":"line"' "$TMP/tree.json" || fail "CLI output has no line draw entry"
grep -q 'Toggled 1' "$TMP/tree.json" || fail "click=Toggle did not run OnClick"
if lua5.1 "$HERE/wowmock.lua" "$TMP/fake/TimeLedger.toc" "$TMP/fake/data.lua" enUS click=Bad > /dev/null 2> "$TMP/bad.log"; then
  fail "CLI must exit non-zero when a script errors"
else
  grep -q 'bad click' "$TMP/bad.log" || fail "error message missing on stderr"
  grep -q 'traceback' "$TMP/bad.log" || fail "traceback missing on stderr"
fi
if lua5.1 "$HERE/wowmock.lua" "$TMP/fake/TimeLedger.toc" "$TMP/fake/data.lua" enUS click=Nope > /dev/null 2>&1; then
  fail "CLI must exit non-zero when click target is missing"
fi
if command -v node >/dev/null 2>&1; then
  node "$HERE/render.js" "$TMP/tree.json" "$TMP/fake.png" --debug > "$TMP/render.log" 2>&1 || { cat "$TMP/render.log"; fail "render.js"; }
  [ -s "$TMP/fake.png" ] || fail "no PNG produced"
else
  echo "  (node not found, skipping PNG render)"
fi

echo "== quest-frame style (dialog border, parchment fallback chain, Quest fonts)"
mkdir -p "$TMP/style"
printf '## Interface: 16001\nstyle_test.lua\n' > "$TMP/style/TimeLedger.toc"
cp "$HERE/style_test.lua" "$TMP/style/"
echo 'WOW_STATE.level = 5' > "$TMP/style/data.lua"
for loc in enUS zhCN; do
  lua5.1 "$HERE/wowmock.lua" "$TMP/style/TimeLedger.toc" "$TMP/style/data.lua" $loc > "$TMP/style-$loc.json" 2> "$TMP/style.log" \
    || { cat "$TMP/style.log"; fail "style_test run ($loc)"; continue; }
  grep -q 'UI-DialogBox-Border' "$TMP/style-$loc.json" || fail "style: dialog border edgeFile not dumped ($loc)"
  grep -q 'Interface.*QuestFrame.*QuestBG' "$TMP/style-$loc.json" || fail "style: parchment texture path not dumped ($loc)"
  grep -qF '"shadow":{"color":[0,0,0,0],"x":0,"y":0}' "$TMP/style-$loc.json" || fail "style: zero shadow not dumped ($loc)"
  if command -v node >/dev/null 2>&1; then
    node "$HERE/render.js" "$TMP/style-$loc.json" "$TMP/style-$loc.png" --debug > "$TMP/style-render.log" 2>&1 || { cat "$TMP/style-render.log"; fail "style render.js ($loc)"; continue; }
    [ -s "$TMP/style-$loc.png" ] || fail "style: no PNG ($loc)"
  fi
done
if command -v node >/dev/null 2>&1; then
  # Parchment must really be drawn: sample the PNG near the frame centre (beige, not the dark canvas, not flat).
  node -e '
    const { chromium } = require("playwright"); const fs = require("fs");
    (async () => {
      const b = await chromium.launch(); const p = await b.newPage();
      const url = "data:image/png;base64," + fs.readFileSync(process.argv[1]).toString("base64");
      const r = await p.evaluate(async (u) => {
        const im = new Image(); im.src = u; await im.decode();
        const c = document.createElement("canvas"); c.width = im.width; c.height = im.height;
        const x = c.getContext("2d"); x.drawImage(im, 0, 0);
        const cx = im.width >> 1, cy = (im.height >> 1) + 90, vals = [];
        for (let dx = -20; dx < 20; dx += 4) { const d = x.getImageData(cx + dx, cy, 1, 1).data; vals.push([d[0], d[1], d[2]]); }
        return vals;
      }, url);
      await b.close();
      const avg = [0, 1, 2].map((k) => r.reduce((a, v) => a + v[k], 0) / r.length);
      const beige = avg[0] > 170 && avg[0] < 250 && avg[1] > 150 && avg[2] > 100 && avg[0] > avg[2] + 30;
      const varies = new Set(r.map((v) => v.join())).size > 3; // noise, not a flat box
      if (!beige || !varies) { console.log("  parchment sample " + avg.map(Math.round) + " varies=" + varies); process.exit(1); }
    })().catch((e) => { console.log(e); process.exit(1); });
  ' "$TMP/style-enUS.png" || fail "style: parchment pixel check"
fi

if [ "$FAIL" -eq 0 ]; then echo "PASS"; else echo "FAIL"; exit 1; fi
