-- drive.lua - appended after vbl_auto.lua; asserts observable behaviour.

local pass, fail = 0, 0
local function check(cond, label, detail)
    if cond then
        pass = pass + 1
        print(string.format("  ok   %s", label))
    else
        fail = fail + 1
        print(string.format("  FAIL %s   %s", label, tostring(detail or "")))
    end
end

local function join(list, sep)
    local out = {}
    for i, v in ipairs(list) do
        out[i] = tostring(v)
    end
    return table.concat(out, sep or ",")
end

print("\n== load ==")
local gui = MOCK.find(MOCK.hui, "VBLAutoGui")
check(gui ~= nil, "VBL Auto GUI created under gethui")

local function ctl(name)
    return gui and MOCK.find(gui, name) or nil
end

local function click(name)
    local b = ctl(name)
    if not b then
        print("  !! missing control " .. name)
        fail = fail + 1
        return
    end
    b.MouseButton1Click:Fire()
end

local function toastText()
    local t = ctl("ToastLabel")
    return (t and t.Text) or ""
end

check(ctl("Toggle_autoRedeem") and ctl("Toggle_autoRedeem").Text == "ON", "auto redeem starts ON")
check(ctl("Toggle_autoStyle") and ctl("Toggle_autoStyle").Text == "OFF", "auto style starts OFF")
check(ctl("Toggle_autoAbility") and ctl("Toggle_autoAbility").Text == "OFF", "auto ability starts OFF")
check(ctl("Toggle_lucky") and ctl("Toggle_lucky").Text == "ON", "lucky spin starts ON")
check(type(MOCK.env.__VBLAutoUnload) == "function", "unload hook installed")

print("\n== auto redeem (fresh) ==")
MOCK.step(45)
local expected = { "UPDATE_100", "TSH_IS_BACK", "CLANS", "UPDATE_99", "SEASON_21", "LET_IT_SNOW" }
local function seqEq(list, exp, offset)
    offset = offset or 0
    for i, v in ipairs(exp) do
        if list[offset + i] ~= v then
            return false, i
        end
    end
    return true
end

local redeemed = MOCK.redeemed or {}
check(#redeemed == 6, "6 codes submitted", #redeemed .. " -> " .. join(redeemed))
check(seqEq(redeemed, expected), "codes submitted in order", join(redeemed))
check(MOCK.shopClicks == 1, "Shop clicked once", MOCK.shopClicks)
check(MOCK.tabClicks == 1, "Codes tab clicked once", MOCK.tabClicks)
check((MOCK.fs["vbl_auto_cache.json"] or ""):find("UPDATE_100", 1, true) ~= nil, "cache file saved")
check(toastText():lower():find("submitted 6", 1, true) ~= nil, "success toast shown", toastText())

print("\n== cache skip on re-run ==")
click("Toggle_autoRedeem")
check(ctl("Toggle_autoRedeem").Text == "OFF", "toggle off")
click("Toggle_autoRedeem")
check(ctl("Toggle_autoRedeem").Text == "ON", "toggle on again")
MOCK.step(10)
check(#(MOCK.redeemed or {}) == 6, "no duplicate submits when cache has all codes", #(MOCK.redeemed or {}))
check(toastText():lower():find("already tried", 1, true) ~= nil, "already-tried toast", toastText())

print("\n== level gate + reset + force ==")
MOCK.level.Value = 10
click("ResetCodesBtn")
check(toastText():lower():find("cache cleared", 1, true) ~= nil, "reset clears cache", toastText())
check((MOCK.fs["vbl_auto_cache.json"] or ""):find("UPDATE_100", 1, true) == nil, "cache file cleared")
click("RedeemAllBtn")
MOCK.step(4)
check(#(MOCK.redeemed or {}) == 6, "no code submitted below level 15", #(MOCK.redeemed or {}))
check(toastText():find("Level 15", 1, true) ~= nil, "level 15 toast", toastText())
MOCK.level.Value = 15
click("RedeemAllBtn")
MOCK.step(40)
redeemed = MOCK.redeemed or {}
check(#redeemed == 12, "force redeem submits all 6 again", #redeemed)
check(seqEq(redeemed, expected, 6), "second batch in order", join(redeemed))
check(toastText():lower():find("submitted 6", 1, true) ~= nil, "force redeem success toast", toastText())

print("\n== auto spin styles (target stop) ==")
MOCK.styleIndex = 0
MOCK.styleMode = "ok"
MOCK.styleDisplay.Text = "Kageyama"
MOCK.styleVal.Value = "Kageyama"
MOCK.styleCalls = {}
ctl("StyleTargetBox").Text = "Oikawa"
click("Toggle_autoStyle")
check(ctl("Toggle_autoStyle").Text == "ON", "style toggle ON")
MOCK.step(5)
check(ctl("Toggle_autoStyle").Text == "OFF", "style toggle auto-stopped on target")
check(#MOCK.styleCalls == 2, "two style rolls before stop", #MOCK.styleCalls)
check(MOCK.styleCalls[1] == true and MOCK.styleCalls[2] == true, "lucky=true passed to Roll", join(MOCK.styleCalls))
check(MOCK.styleDisplay.Text == "Oikawa", "display updated to Oikawa", MOCK.styleDisplay.Text)
check(toastText():find("Oikawa", 1, true) ~= nil, "stop toast mentions Oikawa", toastText())
check(#MOCK.abilityCalls == 0, "ability remote untouched", #MOCK.abilityCalls)

print("\n== auto spin abilities (normal spin, target stop) ==")
click("Toggle_lucky")
check(ctl("Toggle_lucky").Text == "OFF", "lucky toggle OFF")
MOCK.abilityTitle.Text = "Serve"
MOCK.abilityIndex = 0
MOCK.abilityQueue = { "Left Spike", "Jump Serve", "Serve", "Block" }
MOCK.abilityCalls = {}
ctl("AbilityTargetBox").Text = "Jump Serve"
click("Toggle_autoAbility")
MOCK.step(5)
check(ctl("Toggle_autoAbility").Text == "OFF", "ability toggle auto-stopped on target")
check(#MOCK.abilityCalls == 2, "two ability rolls before stop", #MOCK.abilityCalls)
check(MOCK.abilityCalls[1] == false and MOCK.abilityCalls[2] == false, "lucky=false passed", join(MOCK.abilityCalls))
check(MOCK.abilityTitle.Text == "Jump Serve", "ability title updated", MOCK.abilityTitle.Text)
check(toastText():find("Jump Serve", 1, true) ~= nil, "stop toast mentions Jump Serve", toastText())
check(#MOCK.styleCalls == 2, "style remote not touched by ability spin", #MOCK.styleCalls)

print("\n== free spin toggle ==")
ctl("StyleTargetBox").Text = ""
MOCK.styleCalls = {}
click("Toggle_autoStyle")
MOCK.step(3)
check(ctl("Toggle_autoStyle").Text == "ON", "style toggle stays ON without target")
check(#MOCK.styleCalls == 3, "three free rolls in three ticks", #MOCK.styleCalls)
click("Toggle_autoStyle")
local frozen = #MOCK.styleCalls
MOCK.step(4)
check(ctl("Toggle_autoStyle").Text == "OFF", "style toggle OFF after second click")
check(#MOCK.styleCalls == frozen, "no rolls after toggle OFF", tostring(#MOCK.styleCalls) .. " vs " .. tostring(frozen))

print("\n== soft rejects stop ==")
MOCK.styleMode = "false"
MOCK.styleCalls = {}
click("Toggle_autoStyle")
MOCK.step(10)
check(ctl("Toggle_autoStyle").Text == "OFF", "toggle off after repeated false results")
check(#MOCK.styleCalls == 6, "stopped after 6 false rolls", #MOCK.styleCalls)
check(toastText():lower():find("no spins left", 1, true) ~= nil, "soft reject toast", toastText())
MOCK.styleMode = "ok"

print("\n== UI fallback when style remote missing ==")
MOCK.styleRoll.Parent = nil
MOCK.fallbackPanel.Visible = false
MOCK.fallbackMenuBtn.Visible = true
MOCK.fallbackSpinBtn.Visible = true
MOCK.uiSpinClicks = 0
click("Toggle_lucky")
check(ctl("Toggle_lucky").Text == "ON", "lucky toggle back ON")
click("Toggle_autoStyle")
check(ctl("Toggle_autoStyle").Text == "ON", "style toggle ON for fallback")
MOCK.step(8)
check(ctl("Toggle_autoStyle").Text == "ON", "UI fallback keeps spinning")
check(MOCK.uiSpinClicks >= 2, "UI spin button clicked at least twice", MOCK.uiSpinClicks)
check(MOCK.fallbackPanel.Visible == true, "styles panel opened by fallback")
click("Toggle_autoStyle")
local uiFrozen = MOCK.uiSpinClicks
MOCK.step(4)
check(MOCK.uiSpinClicks == uiFrozen, "UI fallback stops after toggle OFF", tostring(MOCK.uiSpinClicks) .. " vs " .. tostring(uiFrozen))

print("\n== no remote + no UI stops with error ==")
MOCK.fallbackPanel.Visible = false
MOCK.fallbackMenuBtn.Visible = false
MOCK.fallbackSpinBtn.Visible = false
click("Toggle_autoStyle")
check(ctl("Toggle_autoStyle").Text == "ON", "toggle ON before failure run")
MOCK.step(14)
check(ctl("Toggle_autoStyle").Text == "OFF", "toggle auto-stopped after repeated errors")
local tt = toastText():lower()
check(tt:find("spin failed", 1, true) ~= nil or tt:find("spin stopped", 1, true) ~= nil, "failure toast", toastText())
check(tt:find("no spin remote", 1, true) ~= nil or tt:find("no spin button", 1, true) ~= nil, "error mentions missing remote/button", toastText())

print("\n== code redeem remote path ==")
local codeSvc = MOCK.new("Folder")
codeSvc.Name = "CodeService"
codeSvc.Parent = MOCK.knitServices
local codeRf = MOCK.new("Folder")
codeRf.Name = "RF"
codeRf.Parent = codeSvc
local redeemRemote = MOCK.new("RemoteFunction")
redeemRemote.Name = "Redeem"
redeemRemote.Parent = codeRf
MOCK.codeRemoteCalls = {}
rawset(redeemRemote, "InvokeServer", function(self, code)
    MOCK.codeRemoteCalls[#MOCK.codeRemoteCalls + 1] = code
    return "redeemed " .. tostring(code)
end)
local redeemedBefore = #(MOCK.redeemed or {})
click("ResetCodesBtn")
click("RedeemAllBtn")
MOCK.step(40)
check(#MOCK.codeRemoteCalls == 6, "remote redeem called for 6 codes", #MOCK.codeRemoteCalls)
check(MOCK.codeRemoteCalls[1] == "UPDATE_100", "remote got code string", tostring(MOCK.codeRemoteCalls[1]))
check(#(MOCK.redeemed or {}) == redeemedBefore, "UI not used when remote works", #(MOCK.redeemed or {}))
check(toastText():lower():find("submitted 6", 1, true) ~= nil, "remote success toast", toastText())
check(toastText():find("redeemed LET_IT_SNOW", 1, true) ~= nil, "remote result shown", toastText())

print("\n== drag + minimize ==")
local window = ctl("Window")
local titleBar = ctl("TitleBar")
local x0 = window.Position.X.Offset
local y0 = window.Position.Y.Offset
titleBar.AbsolutePosition = Vector2.new(x0, y0)
titleBar.AbsoluteSize = Vector2.new(340, 44)
titleBar.InputBegan:Fire({
    UserInputType = Enum.UserInputType.Touch,
    Position = Vector3.new(x0 + 60, y0 + 20, 0),
})
MOCK.UIS.InputChanged:Fire({
    UserInputType = Enum.UserInputType.Touch,
    Position = Vector3.new(x0 + 60 - 30, y0 + 20 + 25, 0),
})
check(window.Position.X.Offset == x0 - 30 and window.Position.Y.Offset == y0 + 25,
    "drag moves window by delta",
    tostring(window.Position.X.Offset) .. "," .. tostring(window.Position.Y.Offset))
MOCK.UIS.InputEnded:Fire({ UserInputType = Enum.UserInputType.Touch, Position = Vector3.new(0, 0, 0) })
local body = ctl("Body")
click("MinBtn")
check(body.Visible == false, "minimize hides body")
click("MinBtn")
check(body.Visible == true, "restore shows body")

print("\n== unload ==")
click("CloseBtn")
MOCK.step(2)
check(gui.Parent == nil, "ScreenGui removed")
check(MOCK.find(MOCK.hui, "VBLAutoGui") == nil, "gui gone from gethui")
check(MOCK.env.__VBLAutoUnload == nil, "unload hook cleared")

print(string.format("\n%d passed, %d failed", pass, fail))
if fail > 0 then
    error("test failures")
end
