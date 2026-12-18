-- setup.lua - fake Volleyball Legends lobby UI + Knit remotes for the mock harness.

local function inst(cls, props)
    local o = MOCK.new(cls)
    for k, v in pairs(props or {}) do
        o[k] = v
    end
    return o
end

local pg = MOCK.playerGui
local lp = MOCK.lp

-- level
local ls = inst("Folder", { Name = "leaderstats", Parent = lp })
local lvl = inst("IntValue", { Name = "Level", Value = 15, Parent = ls })
MOCK.level = lvl

-- character + JerseyBack.StyleName
local char = inst("Folder", { Name = "LocalPlayer", Parent = workspace })
local jersey = inst("Folder", { Name = "JerseyBack", Parent = char })
local styleVal = inst("StringValue", { Name = "StyleName", Value = "Kageyama", Parent = jersey })
lp.Character = char
MOCK.styleVal = styleVal

-- Interface tree
local iface = inst("Folder", { Name = "Interface", Parent = pg })
local lobby = inst("Folder", { Name = "Lobby", Parent = iface })
local styles = inst("Folder", { Name = "Styles", Parent = lobby })
local topPanel = inst("Frame", { Name = "TopPanel", Parent = styles })
local display = inst("TextLabel", { Name = "DisplayName", Text = "Kageyama", Parent = topPanel })
MOCK.styleDisplay = display

local abilities = inst("Folder", { Name = "Abilities", Parent = lobby })
local card = inst("Frame", { Name = "Card", Parent = abilities })
inst("TextLabel", { Name = "Subheader", Text = "EQUIPPED", Parent = card })
local abTitle = inst("TextLabel", { Name = "Title", Text = "Serve", Parent = card })
MOCK.abilityTitle = abTitle

-- bottom bar + shop UI
local bottom = inst("Frame", { Name = "BottomBar", Parent = lobby })
local shopPanel = inst("Frame", { Name = "ShopPanel", Visible = false, Parent = lobby })
local codesPage = inst("Frame", { Name = "CodesPage", Visible = false, Parent = shopPanel })

local shopBtn = inst("TextButton", { Name = "ShopButton", Text = "Shop", Parent = bottom })
shopBtn.MouseButton1Click:Connect(function()
    shopPanel.Visible = not shopPanel.Visible
    MOCK.shopClicks = (MOCK.shopClicks or 0) + 1
end)

local codesTab = inst("TextButton", { Name = "CodesTab", Text = "Codes", Parent = shopPanel })
codesTab.MouseButton1Click:Connect(function()
    codesPage.Visible = true
    MOCK.tabClicks = (MOCK.tabClicks or 0) + 1
end)

local codeBox = inst("TextBox", {
    Name = "CodeBox",
    PlaceholderText = "Type code here",
    Text = "",
    Parent = codesPage,
})
local useBtn = inst("TextButton", { Name = "UseCodeButton", Text = "USE CODE!", Parent = codesPage })
useBtn.MouseButton1Click:Connect(function()
    MOCK.redeemed = MOCK.redeemed or {}
    MOCK.redeemed[#MOCK.redeemed + 1] = codeBox.Text
end)

-- decoy buttons (must never be clicked by the code redeemer)
inst("TextButton", { Name = "PlayButton", Text = "Play", Parent = bottom })
inst("TextButton", { Name = "ScrollDownButton", Text = "Scroll Down", Parent = bottom })

MOCK.shopPanel = shopPanel
MOCK.codesPage = codesPage
MOCK.codeBox = codeBox
MOCK.useBtn = useBtn
MOCK.shopBtn = shopBtn
MOCK.codesTab = codesTab

-- Knit services
local packages = inst("Folder", { Name = "Packages", Parent = MOCK.ReplicatedStorage })
local index = inst("Folder", { Name = "_Index", Parent = packages })
local pkg = inst("Folder", { Name = "sleitnick_knit@1.7.0", Parent = index })
local knit = inst("Folder", { Name = "knit", Parent = pkg })
local services = inst("Folder", { Name = "Services", Parent = knit })
MOCK.knitServices = services

local function addService(name)
    local svc = inst("Folder", { Name = name, Parent = services })
    local rf = inst("Folder", { Name = "RF", Parent = svc })
    return svc, rf
end

local styleSvc, styleRf = addService("StyleService")
-- decoys that should be ignored
inst("RemoteFunction", { Name = "BuyStyle", Parent = styleRf })
inst("RemoteFunction", { Name = "RollAnimation", Parent = styleSvc })

MOCK.styleCalls = {}
MOCK.styleQueue = { "Kageyama", "Oikawa", "Kageyama", "Hinata", "Bokuto" }
MOCK.styleIndex = 0
MOCK.styleMode = "ok" -- ok | error | false

local styleRoll = inst("RemoteFunction", { Name = "Roll", Parent = styleRf })
rawset(styleRoll, "InvokeServer", function(self, arg)
    MOCK.styleCalls[#MOCK.styleCalls + 1] = arg
    local mode = MOCK.styleMode
    if mode == "error" then
        error("style roll failed (simulated)")
    elseif mode == "false" then
        return false
    end
    MOCK.styleIndex = MOCK.styleIndex + 1
    local result = MOCK.styleQueue[((MOCK.styleIndex - 1) % #MOCK.styleQueue) + 1]
    display.Text = result
    styleVal.Value = result
    return true
end)
MOCK.styleRoll = styleRoll

local abSvc, abRf = addService("AbilityService")
MOCK.abilityCalls = {}
MOCK.abilityQueue = { "Left Spike", "Jump Serve", "Serve", "Block" }
MOCK.abilityIndex = 0
MOCK.abilityMode = "ok"

local abilityRoll = inst("RemoteFunction", { Name = "Roll", Parent = abRf })
rawset(abilityRoll, "InvokeServer", function(self, arg)
    MOCK.abilityCalls[#MOCK.abilityCalls + 1] = arg
    if MOCK.abilityMode == "error" then
        error("ability roll failed (simulated)")
    end
    MOCK.abilityIndex = MOCK.abilityIndex + 1
    local result = MOCK.abilityQueue[((MOCK.abilityIndex - 1) % #MOCK.abilityQueue) + 1]
    abTitle.Text = result
    return true
end)
MOCK.abilityRoll = abilityRoll

-- UI fallback spin buttons (only used in fallback tests)
local stylesPanel = inst("Frame", { Name = "StylesSpinPanel", Visible = false, Parent = lobby })
local luckySpinBtn = inst("TextButton", { Name = "LuckySpinButton", Text = "Lucky Spin", Parent = stylesPanel })
luckySpinBtn.MouseButton1Click:Connect(function()
    MOCK.uiSpinClicks = MOCK.uiSpinClicks + 1
end)

local fallbackStylesBtn = inst("TextButton", { Name = "StylesMenuButton", Text = "Styles", Parent = bottom })
fallbackStylesBtn.MouseButton1Click:Connect(function()
    stylesPanel.Visible = true
end)

MOCK.fallbackPanel = stylesPanel
MOCK.fallbackMenuBtn = fallbackStylesBtn
MOCK.fallbackSpinBtn = luckySpinBtn
