--[[
    VBL Auto - Volleyball Legends (auto redeem codes + auto spin)
    Single-file Luau script. No key, no external dependencies.

    Use in Delta / Xeno / Wave / Solara and similar executors:
        loadstring(game:HttpGet("https://raw.githubusercontent.com/Zonteru/vbl-auto/main/vbl_auto.lua"))()

    Edit CONFIG below (on GitHub) when new codes drop.
    Auto redeem needs Level 15+ and a lobby (Codes tab lives inside Shop).
    Auto spin calls the game's Knit Roll remotes; if a remote is missing it
    clicks the game's own Spin buttons as a fallback.
]]

local CONFIG = {
    codes = {
        "UPDATE_100",   -- 5 Lucky Style Spins
        "TSH_IS_BACK",  -- 5 Lucky Style Spins
        "CLANS",        -- 5 Lucky Ability Spins
    },
    autoRedeemOnLoad = true,     -- run redeem automatically after injection
    defaultSpinDelay = 0.7,      -- seconds between spins
    defaultLuckySpin = true,     -- true = lucky spin, false = normal spin
    cacheFile = "vbl_auto_cache.json",
    maxErrorsInRow = 8,          -- stop auto spin after this many hard errors
    maxSoftRejectsInRow = 6,     -- stop after this many "false" roll results
}

local VERSION = "v5"

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer

if not LocalPlayer then
    warn("[VBL Auto] LocalPlayer not found - join Volleyball Legends first.")
    return
end

-- ---------------------------------------------------------------- environment

local env = _G
pcall(function()
    local g = getgenv()
    if type(g) == "table" then env = g end
end)

if type(env.__VBLAutoUnload) == "function" then
    pcall(env.__VBLAutoUnload)
end

local unload -- assigned at the end of the file

-- ---------------------------------------------------------------- small utils

local function log(...)
    print("[VBL Auto]", ...)
end

local function clean(text)
    if type(text) ~= "string" then
        return ""
    end
    local s = text:gsub("<[^>]->", "")
    s = s:gsub("%s+", " ")
    s = s:gsub("^%s+", "")
    s = s:gsub("%s+$", "")
    return s
end

local function parseTargets(raw)
    local out = {}
    if type(raw) ~= "string" then
        return out
    end
    for part in raw:gmatch("[^,]+") do
        local t = part:gsub("^%s+", ""):gsub("%s+$", ""):lower()
        if t ~= "" then
            table.insert(out, t)
        end
    end
    return out
end

local function matchesAny(current, targets)
    if type(current) ~= "string" or current == "" then
        return false
    end
    local c = clean(current):lower()
    if c == "" then
        return false
    end
    for _, t in ipairs(targets) do
        if c == t or c:find(t, 1, true) ~= nil then
            return true, t
        end
    end
    return false
end

-- ---------------------------------------------------------------- state

local state = {
    unloaded = false,
    autoRedeem = CONFIG.autoRedeemOnLoad == true,
    autoStyle = false,
    autoAbility = false,
    lucky = CONFIG.defaultLuckySpin == true,
    redeemRunning = false,
    lastRedeemResult = "",
}

local spinJobs = { style = 0, ability = 0 }
local conns = {}

-- ---------------------------------------------------------------- cache

local cache = {}
local cacheUserId = tostring(LocalPlayer.UserId or "0")

local function loadCache()
    local ok, raw = pcall(function()
        return readfile(CONFIG.cacheFile)
    end)
    if ok and type(raw) == "string" and raw ~= "" then
        local ok2, decoded = pcall(function()
            return HttpService:JSONDecode(raw)
        end)
        if ok2 and type(decoded) == "table" then
            cache = decoded
        end
    end
end

local function saveCache()
    local ok, encoded = pcall(function()
        return HttpService:JSONEncode(cache)
    end)
    if ok and type(encoded) == "string" then
        pcall(function()
            writefile(CONFIG.cacheFile, encoded)
        end)
    end
end

local function accountCache()
    if type(cache[cacheUserId]) ~= "table" then
        cache[cacheUserId] = {}
    end
    return cache[cacheUserId]
end

local function wasTried(code)
    return accountCache()[code] == true
end

local function markTried(code)
    accountCache()[code] = true
end

local function clearTried()
    cache[cacheUserId] = {}
    saveCache()
end

loadCache()

-- ---------------------------------------------------------------- UI: theme

local C = {
    bg = Color3.fromRGB(18, 20, 28),
    panel = Color3.fromRGB(27, 30, 42),
    panel2 = Color3.fromRGB(36, 40, 56),
    stroke = Color3.fromRGB(58, 64, 90),
    text = Color3.fromRGB(240, 242, 250),
    muted = Color3.fromRGB(154, 160, 186),
    orange = Color3.fromRGB(255, 138, 61),
    purple = Color3.fromRGB(158, 112, 255),
    gold = Color3.fromRGB(255, 196, 61),
    green = Color3.fromRGB(48, 168, 108),
    red = Color3.fromRGB(206, 64, 72),
    off = Color3.fromRGB(50, 54, 74),
    dark = Color3.fromRGB(18, 20, 28),
}

local FONT = Enum.Font.GothamMedium
local FONT_B = Enum.Font.GothamBold

local function make(className, props)
    local inst = Instance.new(className)
    for k, v in pairs(props or {}) do
        if k ~= "Parent" then
            inst[k] = v
        end
    end
    if props and props.Parent then
        inst.Parent = props.Parent
    end
    return inst
end

local function addCorner(inst, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 8)
    c.Parent = inst
    return c
end

local function addStroke(inst, color, thickness, transparency)
    local s = Instance.new("UIStroke")
    s.Color = color or C.stroke
    s.Thickness = thickness or 1
    s.Transparency = transparency or 0.4
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = inst
    return s
end

local function getViewport()
    local cam = workspace.CurrentCamera
    if cam and cam.ViewportSize then
        return cam.ViewportSize
    end
    return Vector2.new(1280, 720)
end

local function findGuiParent()
    if type(gethui) == "function" then
        local ok, h = pcall(gethui)
        if ok and h then
            return h
        end
    end
    local ok, cg = pcall(function()
        return game:GetService("CoreGui")
    end)
    if ok and cg then
        return cg
    end
    return LocalPlayer:FindFirstChild("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui")
end

local guiParent = findGuiParent()

-- remove any leftover GUI from an earlier injection
do
    local roots = { guiParent }
    local ok, cg = pcall(function()
        return game:GetService("CoreGui")
    end)
    if ok and cg and cg ~= guiParent then
        table.insert(roots, cg)
    end
    for _, root in ipairs(roots) do
        for _, ch in ipairs(root:GetChildren()) do
            if ch.Name == "VBLAutoGui" then
                pcall(function()
                    ch:Destroy()
                end)
            end
        end
    end
end

-- ---------------------------------------------------------------- UI: build

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "VBLAutoGui"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.DisplayOrder = 999

local WIN_W = 340
local vp = getViewport()
local startX = math.max(8, (vp.X or 1280) - WIN_W - 12)
local startY = math.max(8, math.min(60, (vp.Y or 720) - 520))

local window = Instance.new("Frame")
window.Name = "Window"
window.Size = UDim2.new(0, WIN_W, 0, 0)
window.Position = UDim2.new(0, startX, 0, startY)
window.BackgroundColor3 = C.bg
window.BorderSizePixel = 0
window.AutomaticSize = Enum.AutomaticSize.Y
window.Active = true
window.Parent = screenGui
addCorner(window, 14)
addStroke(window, C.stroke, 1, 0.2)

local titleBar = Instance.new("Frame")
titleBar.Name = "TitleBar"
titleBar.Size = UDim2.new(1, 0, 0, 44)
titleBar.BackgroundTransparency = 1
titleBar.Active = true
titleBar.Parent = window

local brandDot = make("Frame", {
    Name = "BrandDot",
    Size = UDim2.new(0, 10, 0, 10),
    Position = UDim2.new(0, 14, 0, 17),
    BackgroundColor3 = C.orange,
    BorderSizePixel = 0,
    Parent = titleBar,
})
addCorner(brandDot, 5)

local titleLabel = make("TextLabel", {
    Name = "Title",
    Size = UDim2.new(1, -108, 0, 20),
    Position = UDim2.new(0, 32, 0, 5),
    BackgroundTransparency = 1,
    Text = "VBL Auto",
    Font = FONT_B,
    TextSize = 16,
    TextColor3 = C.text,
    TextXAlignment = Enum.TextXAlignment.Left,
    Parent = titleBar,
})

local subtitleLabel = make("TextLabel", {
    Name = "Subtitle",
    Size = UDim2.new(1, -108, 0, 14),
    Position = UDim2.new(0, 32, 0, 23),
    BackgroundTransparency = 1,
    Text = "Redeem codes + auto spin - " .. VERSION,
    Font = FONT,
    TextSize = 11,
    TextColor3 = C.muted,
    TextXAlignment = Enum.TextXAlignment.Left,
    Parent = titleBar,
})

local minBtn = make("TextButton", {
    Name = "MinBtn",
    Size = UDim2.new(0, 28, 0, 28),
    Position = UDim2.new(1, -68, 0, 8),
    BackgroundColor3 = C.panel2,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Text = "-",
    Font = FONT_B,
    TextSize = 16,
    TextColor3 = C.text,
    Parent = titleBar,
})
addCorner(minBtn, 8)

local closeBtn = make("TextButton", {
    Name = "CloseBtn",
    Size = UDim2.new(0, 28, 0, 28),
    Position = UDim2.new(1, -36, 0, 8),
    BackgroundColor3 = C.panel2,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Text = "x",
    Font = FONT_B,
    TextSize = 13,
    TextColor3 = C.text,
    Parent = titleBar,
})
addCorner(closeBtn, 8)

local body = Instance.new("Frame")
body.Name = "Body"
body.Size = UDim2.new(1, 0, 0, 0)
body.Position = UDim2.new(0, 0, 0, 44)
body.BackgroundTransparency = 1
body.AutomaticSize = Enum.AutomaticSize.Y
body.Parent = window

local bodyPad = Instance.new("UIPadding")
bodyPad.PaddingLeft = UDim.new(0, 12)
bodyPad.PaddingRight = UDim.new(0, 12)
bodyPad.PaddingTop = UDim.new(0, 2)
bodyPad.PaddingBottom = UDim.new(0, 10)
bodyPad.Parent = body

local bodyList = Instance.new("UIListLayout")
bodyList.FillDirection = Enum.FillDirection.Vertical
bodyList.SortOrder = Enum.SortOrder.LayoutOrder
bodyList.Padding = UDim.new(0, 5)
bodyList.Parent = body

local order = 0
local function nextOrder()
    order = order + 1
    return order
end

local function addLabel(parent, props)
    local l = Instance.new("TextLabel")
    l.BackgroundTransparency = 1
    l.BorderSizePixel = 0
    l.Font = FONT
    l.TextSize = 14
    l.TextColor3 = C.text
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.TextYAlignment = Enum.TextYAlignment.Center
    for k, v in pairs(props or {}) do
        if k ~= "Parent" then
            l[k] = v
        end
    end
    l.Parent = parent
    return l
end

local function addRow(height)
    return make("Frame", {
        Size = UDim2.new(1, 0, 0, height or 30),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = nextOrder(),
        Parent = body,
    })
end

local function addButton(parent, props)
    local b = Instance.new("TextButton")
    b.BackgroundColor3 = C.panel2
    b.BorderSizePixel = 0
    b.AutoButtonColor = false
    b.Font = FONT_B
    b.TextSize = 13
    b.TextColor3 = C.text
    for k, v in pairs(props or {}) do
        if k ~= "Parent" then
            b[k] = v
        end
    end
    b.Parent = parent
    return b
end

local function addSection(text)
    return addLabel(body, {
        Size = UDim2.new(1, 0, 0, 16),
        Text = text,
        Font = FONT_B,
        TextSize = 11,
        TextColor3 = C.muted,
        LayoutOrder = nextOrder(),
    })
end

local toggleButtons = {}
local onToggle -- assigned after logic is defined

local function makeToggle(key, labelText, accent)
    local r = addRow(32)
    addLabel(r, {
        Size = UDim2.new(1, -68, 1, 0),
        Text = labelText,
        Font = FONT,
        TextSize = 14,
        TextColor3 = C.text,
    })
    local btn = addButton(r, {
        Name = "Toggle_" .. key,
        Size = UDim2.new(0, 52, 0, 28),
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, 0),
        BackgroundColor3 = C.off,
        Text = "OFF",
        Font = FONT_B,
        TextSize = 11,
        TextColor3 = C.muted,
    })
    addCorner(btn, 8)
    toggleButtons[key] = { button = btn, accent = accent or C.orange }
    btn.MouseButton1Click:Connect(function()
        if onToggle then
            onToggle(key)
        end
    end)
    return btn
end

local function refreshToggle(key)
    local t = toggleButtons[key]
    if not t then
        return
    end
    local on = state[key] == true
    t.button.Text = on and "ON" or "OFF"
    t.button.BackgroundColor3 = on and t.accent or C.off
    t.button.TextColor3 = on and C.dark or C.muted
end

-- section: codes
addSection("CODES")
makeToggle("autoRedeem", "Auto redeem on load", C.orange)

local redeemRow = addRow(30)
local redeemAllBtn = addButton(redeemRow, {
    Name = "RedeemAllBtn",
    Size = UDim2.new(1, -146, 0, 30),
    Position = UDim2.new(0, 0, 0, 0),
    BackgroundColor3 = C.orange,
    Text = "Redeem all now",
    TextColor3 = C.dark,
})
addCorner(redeemAllBtn, 8)

local infoBtn = addButton(redeemRow, {
    Name = "InfoBtn",
    Size = UDim2.new(0, 58, 0, 30),
    Position = UDim2.new(1, -140, 0, 0),
    BackgroundColor3 = C.panel2,
    Text = "Info",
    TextColor3 = C.text,
})
addCorner(infoBtn, 8)

local resetBtn = addButton(redeemRow, {
    Name = "ResetCodesBtn",
    Size = UDim2.new(0, 78, 0, 30),
    Position = UDim2.new(1, -78, 0, 0),
    BackgroundColor3 = C.panel2,
    Text = "Reset",
    TextColor3 = C.text,
})
addCorner(resetBtn, 8)

local divider = make("Frame", {
    Name = "Divider",
    Size = UDim2.new(1, 0, 0, 1),
    BackgroundColor3 = C.stroke,
    BackgroundTransparency = 0.4,
    BorderSizePixel = 0,
    LayoutOrder = nextOrder(),
    Parent = body,
})

-- section: auto spin
addSection("AUTO SPIN")
makeToggle("autoStyle", "Auto spin styles", C.purple)
makeToggle("autoAbility", "Auto spin abilities", C.purple)
makeToggle("lucky", "Use lucky spins", C.gold)

local delayRow = addRow(30)
addLabel(delayRow, {
    Size = UDim2.new(1, -86, 1, 0),
    Text = "Roll delay (seconds)",
    Font = FONT,
    TextSize = 14,
    TextColor3 = C.text,
})

local delayBox = make("TextBox", {
    Name = "DelayBox",
    Size = UDim2.new(0, 74, 0, 28),
    Position = UDim2.new(1, -74, 0.5, 0),
    AnchorPoint = Vector2.new(0, 0.5),
    BackgroundColor3 = C.panel,
    BorderSizePixel = 0,
    ClearTextOnFocus = false,
    Font = FONT,
    TextSize = 13,
    TextColor3 = C.text,
    PlaceholderColor3 = C.muted,
    PlaceholderText = "0.7",
    Text = tostring(CONFIG.defaultSpinDelay),
    TextXAlignment = Enum.TextXAlignment.Center,
    Parent = delayRow,
})
addCorner(delayBox, 8)
addStroke(delayBox, C.stroke, 1, 0.45)

local function addFieldLabel(text)
    return addLabel(body, {
        Size = UDim2.new(1, 0, 0, 15),
        Text = text,
        Font = FONT,
        TextSize = 11,
        TextColor3 = C.muted,
        LayoutOrder = nextOrder(),
    })
end

local function addTextBox(name, placeholder)
    local tb = Instance.new("TextBox")
    tb.Name = name
    tb.Size = UDim2.new(1, 0, 0, 30)
    tb.BackgroundColor3 = C.panel
    tb.BorderSizePixel = 0
    tb.ClearTextOnFocus = false
    tb.Font = FONT
    tb.TextSize = 13
    tb.TextColor3 = C.text
    tb.PlaceholderColor3 = C.muted
    tb.PlaceholderText = placeholder
    tb.Text = ""
    tb.TextXAlignment = Enum.TextXAlignment.Left
    tb.LayoutOrder = nextOrder()
    tb.Parent = body
    addCorner(tb, 8)
    addStroke(tb, C.stroke, 1, 0.45)
    return tb
end

addFieldLabel("Style target(s) - comma separated, blank = keep spinning")
local styleTargetBox = addTextBox("StyleTargetBox", "e.g. Oikawa, Hinata")

addFieldLabel("Ability target(s) - comma separated, blank = keep spinning")
local abilityTargetBox = addTextBox("AbilityTargetBox", "e.g. Left Spike, Jump Serve")

local statusLabel = addLabel(body, {
    Name = "StatusLabel",
    Size = UDim2.new(1, 0, 0, 0),
    AutomaticSize = Enum.AutomaticSize.Y,
    Text = "Ready.",
    Font = FONT,
    TextSize = 11,
    TextColor3 = C.muted,
    TextWrapped = true,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    LayoutOrder = nextOrder(),
})

-- toast (lives on the ScreenGui so it stays visible while the window is minimized)
local toast = make("Frame", {
    Name = "Toast",
    AnchorPoint = Vector2.new(0.5, 1),
    Position = UDim2.new(0.5, 0, 1, -58),
    Size = UDim2.new(0, 330, 0, 42),
    BackgroundColor3 = C.panel2,
    BorderSizePixel = 0,
    Visible = false,
    ZIndex = 50,
    Parent = screenGui,
})
addCorner(toast, 10)
addStroke(toast, C.stroke, 1, 0.15)

local toastLabel = make("TextLabel", {
    Name = "ToastLabel",
    Size = UDim2.new(1, -20, 1, 0),
    Position = UDim2.new(0, 10, 0, 0),
    BackgroundTransparency = 1,
    Text = "",
    Font = FONT,
    TextSize = 13,
    TextColor3 = C.text,
    TextWrapped = true,
    TextXAlignment = Enum.TextXAlignment.Center,
    TextYAlignment = Enum.TextYAlignment.Center,
    Parent = toast,
})

local toastSerial = 0

local function setStatus(text)
    if statusLabel and statusLabel.Parent then
        statusLabel.Text = tostring(text or "")
    end
end

local function notify(title, text, kind)
    if state.unloaded then
        return
    end
    toastSerial = toastSerial + 1
    local serial = toastSerial
    local msg = tostring(title or "VBL Auto")
    if type(text) == "string" and text ~= "" then
        msg = msg .. ": " .. text
    end
    toastLabel.Text = msg
    if kind == "error" then
        toast.BackgroundColor3 = C.red
    elseif kind == "success" then
        toast.BackgroundColor3 = C.green
    elseif kind == "warn" then
        toast.BackgroundColor3 = Color3.fromRGB(150, 104, 28)
    else
        toast.BackgroundColor3 = C.panel2
    end
    toast.Visible = true
    setStatus(msg)
    log(msg)
    task.delay(3.2, function()
        if serial == toastSerial and not state.unloaded and toast.Parent then
            toast.Visible = false
        end
    end)
end

-- initial toggle visuals
for key in pairs(toggleButtons) do
    refreshToggle(key)
end

-- minimize button
local minimized = false
minBtn.MouseButton1Click:Connect(function()
    minimized = not minimized
    body.Visible = not minimized
    minBtn.Text = minimized and "+" or "-"
end)

-- drag (title bar, excluding the two window buttons)
local dragging = false
local dragStartX, dragStartY = 0, 0
local dragBaseX, dragBaseY = 0, 0

titleBar.InputBegan:Connect(function(input)
    if input.UserInputType ~= Enum.UserInputType.MouseButton1
        and input.UserInputType ~= Enum.UserInputType.Touch then
        return
    end
    local absX = titleBar.AbsolutePosition and titleBar.AbsolutePosition.X or 0
    local width = titleBar.AbsoluteSize and titleBar.AbsoluteSize.X or WIN_W
    if input.Position.X - absX > width - 78 then
        return -- let the minimize / close buttons handle it
    end
    dragging = true
    dragStartX = input.Position.X
    dragStartY = input.Position.Y
    dragBaseX = window.Position.X.Offset
    dragBaseY = window.Position.Y.Offset
end)

titleBar.InputEnded:Connect(function()
    dragging = false
end)

table.insert(conns, UserInputService.InputChanged:Connect(function(input)
    if not dragging then
        return
    end
    if input.UserInputType ~= Enum.UserInputType.MouseMovement
        and input.UserInputType ~= Enum.UserInputType.Touch then
        return
    end
    local dx = input.Position.X - dragStartX
    local dy = input.Position.Y - dragStartY
    local cur = getViewport()
    local vx = cur.X or 1280
    local vy = cur.Y or 720
    local nx = math.clamp(dragBaseX + dx, -WIN_W + 80, vx - 80)
    local ny = math.clamp(dragBaseY + dy, 0, math.max(0, vy - 40))
    window.Position = UDim2.new(0, nx, 0, ny)
end))

table.insert(conns, UserInputService.InputEnded:Connect(function()
    dragging = false
end))

screenGui.Parent = guiParent

-- ---------------------------------------------------------------- executor signals / clicks

local function fireEvent(sig, ...)
    if sig == nil then
        return false
    end
    if type(firesignal) == "function" then
        local args = table.pack(...)
        local ok = pcall(function()
            firesignal(sig, table.unpack(args, 1, args.n))
        end)
        if ok then
            return true
        end
    end
    if type(getconnections) == "function" then
        local ok, list = pcall(getconnections, sig)
        if ok and type(list) == "table" then
            local args = table.pack(...)
            for _, conn in ipairs(list) do
                pcall(function()
                    if type(conn.Function) == "function" then
                        conn.Function(table.unpack(args, 1, args.n))
                    end
                end)
            end
            return #list > 0
        end
    end
    return false
end

local function countConnections(sig)
    if sig == nil or type(getconnections) ~= "function" then
        return nil
    end
    local ok, list = pcall(getconnections, sig)
    if ok and type(list) == "table" then
        return #list
    end
    return nil
end

local function clickButton(btn)
    if not btn or not btn.Parent then
        return false
    end
    local clickSig = btn.MouseButton1Click
    local clickCount = countConnections(clickSig)
    if clickCount == nil then
        return fireEvent(clickSig)
    end
    if clickCount > 0 then
        return fireEvent(clickSig)
    end
    local actSig = btn.Activated
    local actCount = countConnections(actSig)
    if actCount and actCount > 0 then
        return fireEvent(actSig)
    end
    return fireEvent(clickSig)
end

-- ---------------------------------------------------------------- game UI search

local function playerGuiRoot()
    return LocalPlayer:FindFirstChild("PlayerGui")
end

local function isOwnInstance(inst)
    local node = inst
    while node do
        if node == screenGui then
            return true
        end
        node = node.Parent
    end
    return false
end

local function isVisible(inst)
    local node = inst
    local depth = 0
    while node and depth < 80 do
        depth = depth + 1
        local okGui, isGui = pcall(function()
            return node:IsA("GuiObject")
        end)
        if okGui and isGui and node.Visible == false then
            return false
        end
        local okLayer, isLayer = pcall(function()
            return node:IsA("LayerCollector")
        end)
        if okLayer and isLayer and node.Enabled == false then
            return false
        end
        if node == screenGui or node == guiParent then
            break
        end
        node = node.Parent
    end
    return true
end

local function uiRoots()
    local roots = {}
    local okCg, coreGui = pcall(function()
        return game:GetService("CoreGui")
    end)
    local pg = playerGuiRoot()
    if pg then
        table.insert(roots, pg)
    end
    if okCg and coreGui and coreGui ~= pg then
        table.insert(roots, coreGui)
    end
    return roots
end

local function buttonText(btn)
    local parts = {}
    local okT, isText = pcall(function()
        return btn:IsA("TextButton")
    end)
    if okT and isText then
        table.insert(parts, tostring(btn.Text or ""))
    end
    local okD, desc = pcall(function()
        return btn:GetDescendants()
    end)
    if okD and desc then
        for _, d in ipairs(desc) do
            local okL, isLbl = pcall(function()
                return d:IsA("TextLabel")
            end)
            if okL and isLbl then
                table.insert(parts, tostring(d.Text or ""))
            end
        end
    end
    return clean(table.concat(parts, " ")):lower()
end

local function collectVisibleButtons()
    local out = {}
    for _, root in ipairs(uiRoots()) do
        local ok, desc = pcall(function()
            return root:GetDescendants()
        end)
        if ok and desc then
            for _, d in ipairs(desc) do
                local okB, isBtn = pcall(function()
                    return d:IsA("TextButton") or d:IsA("ImageButton")
                end)
                if okB and isBtn and not isOwnInstance(d) and isVisible(d) then
                    table.insert(out, d)
                end
            end
        end
    end
    return out
end

local function findShopButton()
    local best, bestScore = nil, 0
    for _, btn in ipairs(collectVisibleButtons()) do
        local name = string.lower(tostring(btn.Name or ""))
        local text = buttonText(btn)
        local score = 0
        if text == "shop" then
            score = 100
        elseif text:find("shop", 1, true) ~= nil then
            score = 65
        end
        if name == "shop" or name == "shopbutton" or name == "shopbtn" then
            score = math.max(score, 95)
        elseif name:find("shop", 1, true) ~= nil and score == 0 then
            score = 45
        end
        if score > bestScore then
            best, bestScore = btn, score
        end
    end
    return best
end

local function findCodesTabButton()
    local best, bestScore = nil, 0
    for _, btn in ipairs(collectVisibleButtons()) do
        local name = string.lower(tostring(btn.Name or ""))
        local text = buttonText(btn)
        local score = 0
        local useLike = text:find("use code", 1, true) ~= nil or text:find("redeem", 1, true) ~= nil
        if not useLike then
            if text == "codes" or text == "code" then
                score = 100
            elseif text:find("codes", 1, true) ~= nil then
                score = 70
            elseif text:find("code", 1, true) ~= nil then
                score = 45
            end
            if name == "codes" or name == "code" or name == "codestab" or name == "codestabbutton" or name == "codesbutton" then
                score = math.max(score, 90)
            elseif name:find("code", 1, true) ~= nil and not useLike then
                score = math.max(score, 40)
            end
        end
        if score > bestScore then
            best, bestScore = btn, score
        end
    end
    return best
end

local function findUseCodeButton()
    local best, bestScore = nil, 0
    for _, btn in ipairs(collectVisibleButtons()) do
        local name = string.lower(tostring(btn.Name or ""))
        local text = buttonText(btn)
        local score = 0
        if text:find("use code", 1, true) ~= nil or text:find("redeem code", 1, true) ~= nil then
            score = 100
        elseif text == "redeem" or text == "use" then
            score = 70
        elseif text:find("use", 1, true) ~= nil and text:find("code", 1, true) ~= nil then
            score = 60
        end
        if name:find("usecode", 1, true) ~= nil or name:find("redeemcode", 1, true) ~= nil
            or name == "redeem" or name == "redeembutton" then
            score = math.max(score, 95)
        end
        if score > bestScore then
            best, bestScore = btn, score
        end
    end
    return best
end

local function findCodeBox()
    local best, bestScore = nil, 0
    for _, root in ipairs(uiRoots()) do
        local ok, desc = pcall(function()
            return root:GetDescendants()
        end)
        if ok and desc then
            for _, d in ipairs(desc) do
                local okTb, isTb = pcall(function()
                    return d:IsA("TextBox")
                end)
                if okTb and isTb and not isOwnInstance(d) and isVisible(d) then
                    local ph = string.lower(clean(d.PlaceholderText or ""))
                    local name = string.lower(tostring(d.Name or ""))
                    local text = string.lower(clean(d.Text or ""))
                    local score = 0
                    if ph:find("type", 1, true) ~= nil and ph:find("code", 1, true) ~= nil then
                        score = 110
                    elseif ph:find("code", 1, true) ~= nil then
                        score = 100
                    elseif name:find("code", 1, true) ~= nil then
                        score = 80
                    end
                    if score == 0 then
                        local anc = d.Parent
                        local depth = 0
                        while anc and depth < 4 do
                            depth = depth + 1
                            if string.lower(tostring(anc.Name or "")):find("code", 1, true) ~= nil then
                                score = 60
                                break
                            end
                            anc = anc.Parent
                        end
                    end
                    if text:find("code", 1, true) ~= nil then
                        score = math.max(score, 30)
                    end
                    if score > bestScore then
                        best, bestScore = d, score
                    end
                end
            end
        end
    end
    return best
end

local function getPlayerLevel()
    local okA, attrs = pcall(function()
        return LocalPlayer:GetAttributes()
    end)
    if okA and type(attrs) == "table" then
        for k, v in pairs(attrs) do
            local lk = string.lower(tostring(k))
            if lk == "level" or lk == "lvl" or lk == "playerlevel" then
                local n = tonumber(v)
                if n then
                    return n
                end
            end
        end
    end
    local ls = LocalPlayer:FindFirstChild("leaderstats")
    if ls then
        for _, ch in ipairs(ls:GetChildren()) do
            local nm = string.lower(tostring(ch.Name or ""))
            if nm == "level" or nm == "lvl" then
                local ok, v = pcall(function()
                    return ch.Value
                end)
                if ok and tonumber(v) then
                    return tonumber(v)
                end
            end
        end
    end
    for _, ch in ipairs(LocalPlayer:GetChildren()) do
        local nm = string.lower(tostring(ch.Name or ""))
        if nm == "level" or nm == "lvl" then
            local ok, v = pcall(function()
                return ch.Value
            end)
            if ok and tonumber(v) then
                return tonumber(v)
            end
        end
    end
    return nil
end

-- ---------------------------------------------------------------- remote discovery

local function findKnitServices()
    local okAll, result = pcall(function()
        local packages = ReplicatedStorage:FindFirstChild("Packages")
        if not packages then
            return nil
        end
        local idx = packages:FindFirstChild("_Index")
        if idx then
            for _, pkg in ipairs(idx:GetChildren()) do
                local ln = string.lower(tostring(pkg.Name or ""))
                if ln:find("knit", 1, true) ~= nil then
                    local knit = pkg:FindFirstChild("knit")
                    local services = knit and knit:FindFirstChild("Services")
                    if services then
                        return services
                    end
                end
            end
        end
        local queue = { packages }
        local head = 1
        local visited = 0
        while head <= #queue and visited < 600 do
            local node = queue[head]
            head = head + 1
            visited = visited + 1
            if node.Name == "Services" and node.Parent and node.Parent.Name == "knit" then
                return node
            end
            for _, ch in ipairs(node:GetChildren()) do
                queue[#queue + 1] = ch
            end
        end
        return nil
    end)
    if okAll then
        return result
    end
    return nil
end

local function remoteScore(remote, kind, lowerPath)
    local name = string.lower(tostring(remote.Name or ""))
    local score = 0
    if name == "roll" or name == "spin" or name == "reroll" then
        score = 70
    elseif name:find("roll", 1, true) ~= nil or name:find("spin", 1, true) ~= nil then
        score = 45
    elseif name:find("gacha", 1, true) ~= nil or name:find("draw", 1, true) ~= nil then
        score = 20
    end
    if score == 0 then
        return 0
    end
    if name:find("anim", 1, true) ~= nil or name:find("emote", 1, true) ~= nil
        or name:find("skin", 1, true) ~= nil or name:find("ball", 1, true) ~= nil then
        return 0
    end
    if kind == "style" then
        if lowerPath:find("style", 1, true) == nil then
            return 0
        end
        score = score + 45
    else
        if lowerPath:find("abilit", 1, true) ~= nil then
            score = score + 50
        elseif lowerPath:find("trait", 1, true) ~= nil or lowerPath:find("perk", 1, true) ~= nil
            or lowerPath:find("talent", 1, true) ~= nil or lowerPath:find("passive", 1, true) ~= nil then
            score = score + 30
        else
            return 0
        end
    end
    local okRf, isRf = pcall(function()
        return remote:IsA("RemoteFunction")
    end)
    if okRf and isRf then
        score = score + 15
    end
    if remote.Parent and remote.Parent.Name == "RF" then
        score = score + 10
    end
    return score
end

local function scanRemotes(kind)
    local candidates = {}
    local seen = {}

    local function consider(remote)
        if seen[remote] then
            return
        end
        seen[remote] = true
        local okRf, isRf = pcall(function()
            return remote:IsA("RemoteFunction")
        end)
        local okRe, isRe = pcall(function()
            return remote:IsA("RemoteEvent")
        end)
        if not ((okRf and isRf) or (okRe and isRe)) then
            return
        end
        local okPath, path = pcall(function()
            return remote:GetFullName()
        end)
        if not okPath or type(path) ~= "string" then
            return
        end
        local score = remoteScore(remote, kind, string.lower(path))
        if score > 0 then
            candidates[#candidates + 1] = { remote = remote, score = score, path = path }
        end
    end

    local services = findKnitServices()
    if services then
        local ok, desc = pcall(function()
            return services:GetDescendants()
        end)
        if ok and desc then
            for _, d in ipairs(desc) do
                consider(d)
            end
        end
    end

    if #candidates == 0 then
        local ok, desc = pcall(function()
            return ReplicatedStorage:GetDescendants()
        end)
        if ok and desc then
            for _, d in ipairs(desc) do
                consider(d)
            end
        end
    end

    table.sort(candidates, function(a, b)
        if a.score ~= b.score then
            return a.score > b.score
        end
        return a.path < b.path
    end)
    return candidates
end

local remoteCache = {
    style = { list = {}, at = -1000 },
    ability = { list = {}, at = -1000 },
}
local REMOTE_RETRY_INTERVAL = 5

local function resolveRemotes(kind, force)
    local c = remoteCache[kind]
    local now = os.clock()
    local alive = #c.list > 0
    if alive then
        for _, item in ipairs(c.list) do
            if not item.remote.Parent then
                alive = false
                break
            end
        end
    end
    if not force then
        if alive then
            return c.list
        end
        if #c.list == 0 and (now - c.at) < REMOTE_RETRY_INTERVAL then
            return c.list
        end
        if not alive and #c.list > 0 and (now - c.at) < 1 then
            return c.list
        end
    end
    c.at = now
    c.list = scanRemotes(kind)
    if #c.list > 0 then
        log("spin remote (" .. kind .. "): " .. c.list[1].path)
    end
    return c.list
end

-- ---------------------------------------------------------------- auto spin: execute

local function invokeRemote(cand, arg)
    local remote = cand.remote
    local okRf, isRf = pcall(function()
        return remote:IsA("RemoteFunction")
    end)
    if okRf and isRf then
        local ok, res = pcall(function()
            return remote:InvokeServer(arg)
        end)
        if ok then
            return true, res
        end
        return false, tostring(res)
    end
    local ok, err = pcall(function()
        remote:FireServer(arg)
    end)
    if ok then
        return true, nil
    end
    return false, tostring(err)
end

local function hasRollWord(hay)
    if hay:find("scroll", 1, true) ~= nil or hay:find("control", 1, true) ~= nil
        or hay:find("enroll", 1, true) ~= nil or hay:find("troll", 1, true) ~= nil then
        return false
    end
    return hay:find("roll", 1, true) ~= nil
end

local function findPanelButton(kind)
    local best, bestScore = nil, 0
    for _, btn in ipairs(collectVisibleButtons()) do
        local text = buttonText(btn)
        local name = string.lower(tostring(btn.Name or ""))
        local score = 0
        if text:find("spin", 1, true) == nil and not hasRollWord(text) then
            if kind == "style" then
                if text == "styles" or text == "style" then
                    score = 100
                elseif text:find("styles", 1, true) ~= nil then
                    score = 70
                elseif text:find("style", 1, true) ~= nil then
                    score = 50
                elseif name == "styles" or name == "stylebutton" or name == "stylesbutton" then
                    score = 80
                end
            else
                if text == "abilities" or text == "ability" then
                    score = 100
                elseif text:find("abilities", 1, true) ~= nil then
                    score = 70
                elseif text:find("ability", 1, true) ~= nil then
                    score = 50
                elseif name == "abilities" or name == "abilitybutton" or name == "abilitiesbutton" then
                    score = 80
                end
            end
        end
        if score > bestScore then
            best, bestScore = btn, score
        end
    end
    return best
end

local function findSpinButton(kind, lucky)
    local best, bestScore = nil, 0
    for _, btn in ipairs(collectVisibleButtons()) do
        local text = buttonText(btn)
        local name = string.lower(tostring(btn.Name or ""))
        local hay = text .. " " .. name
        local isSpin = hay:find("spin", 1, true) ~= nil
            or hasRollWord(hay)
            or hay:find("summon", 1, true) ~= nil
        if isSpin and hay:find("auto", 1, true) == nil then
            local score = 50
            local isLucky = hay:find("lucky", 1, true) ~= nil
            local isNormal = hay:find("normal", 1, true) ~= nil or hay:find("basic", 1, true) ~= nil
            if isLucky then
                if lucky then
                    score = score + 40
                else
                    score = 0
                end
            elseif isNormal then
                score = score + 20
                if lucky then
                    score = score - 10
                end
            end
            if score > 0 then
                if text:find("spin", 1, true) ~= nil or hasRollWord(text) then
                    score = score + 20
                end
                if score > bestScore then
                    best, bestScore = btn, score
                end
            end
        end
    end
    return best
end

local uiSpinCache = {}

local function uiSpin(kind, lucky)
    local cached = uiSpinCache[kind]
    local btn = nil
    if cached and cached.lucky == lucky and cached.btn and cached.btn.Parent
        and isVisible(cached.btn) and (os.clock() - cached.at) < 1.2 then
        btn = cached.btn
    end
    if not btn then
        btn = findSpinButton(kind, lucky)
    end
    if not btn then
        local menu = findPanelButton(kind)
        if menu then
            clickButton(menu)
            task.wait(0.45)
            btn = findSpinButton(kind, lucky)
        end
    end
    if not btn then
        return false, "no spin button found"
    end
    clickButton(btn)
    uiSpinCache[kind] = { btn = btn, lucky = lucky, at = os.clock() }
    return true, "clicked " .. tostring(btn.Name)
end

local function doSpin(kind)
    local lucky = state.lucky == true
    local tried = {}
    local lastErr = ""
    local anyAttempted = false
    for pass = 1, 2 do
        if pass == 2 and not anyAttempted then
            break
        end
        local list = resolveRemotes(kind, pass == 2)
        for _, cand in ipairs(list) do
            local remote = cand.remote
            if not tried[remote] and remote.Parent then
                tried[remote] = true
                anyAttempted = true
                local ok, res = invokeRemote(cand, lucky)
                if ok then
                    return true, "remote", res, nil
                end
                lastErr = tostring(res)
            end
        end
    end
    local clicked, uiDetail = uiSpin(kind, lucky)
    if clicked then
        return true, "ui", nil, uiDetail
    end
    local detail = lastErr
    if uiDetail and uiDetail ~= "" then
        if detail ~= "" then
            detail = detail .. "; " .. uiDetail
        else
            detail = uiDetail
        end
    end
    if detail == "" then
        detail = "no spin remote or spin button found"
    end
    return false, nil, nil, detail
end

-- ---------------------------------------------------------------- auto spin: targets

local function readTextObject(obj)
    if not obj then
        return nil
    end
    local okV, v = pcall(function()
        return obj.Value
    end)
    if okV and type(v) == "string" and v ~= "" then
        return clean(v)
    end
    local okT, t = pcall(function()
        return obj.Text
    end)
    if okT and type(t) == "string" and t ~= "" then
        return clean(t)
    end
    return nil
end

local function getCurrentStyleName()
    local pg = playerGuiRoot()
    local iface = pg and pg:FindFirstChild("Interface")
    local lobby = iface and iface:FindFirstChild("Lobby")
    local styles = lobby and lobby:FindFirstChild("Styles")
    local top = styles and styles:FindFirstChild("TopPanel")
    local dn = top and top:FindFirstChild("DisplayName")
    local name = readTextObject(dn)
    if name and name ~= "" then
        return name
    end
    local char = LocalPlayer.Character
    local jb = char and char:FindFirstChild("JerseyBack")
    local sn = jb and jb:FindFirstChild("StyleName")
    name = readTextObject(sn)
    if name and name ~= "" then
        return name
    end
    if styles then
        local ok, desc = pcall(function()
            return styles:GetDescendants()
        end)
        if ok and desc then
            for _, d in ipairs(desc) do
                if d.Name == "DisplayName" then
                    name = readTextObject(d)
                    if name and name ~= "" then
                        return name
                    end
                end
            end
        end
    end
    return nil
end

local function getCurrentAbilityName()
    local pg = playerGuiRoot()
    local iface = pg and pg:FindFirstChild("Interface")
    local lobby = iface and iface:FindFirstChild("Lobby")
    local abilities = lobby and lobby:FindFirstChild("Abilities")
    if not abilities then
        return nil
    end
    local ok, desc = pcall(function()
        return abilities:GetDescendants()
    end)
    if not ok or not desc then
        return nil
    end
    for _, v in ipairs(desc) do
        local okL, isL = pcall(function()
            return v:IsA("TextLabel")
        end)
        if okL and isL and v.Name == "Subheader" then
            local txt = clean(v.Text):upper()
            if txt:find("EQUIPPED", 1, true) ~= nil then
                local parent = v.Parent
                if parent then
                    for _, sib in ipairs(parent:GetChildren()) do
                        local okL2, isL2 = pcall(function()
                            return sib:IsA("TextLabel")
                        end)
                        if okL2 and isL2 and sib.Name == "Title" then
                            local nm = clean(sib.Text)
                            if nm ~= "" and string.upper(nm) ~= "LOCKED" then
                                return nm
                            end
                        end
                    end
                end
            end
        end
    end
    for _, v in ipairs(desc) do
        local okL, isL = pcall(function()
            return v:IsA("TextLabel")
        end)
        if okL and isL then
            local txt = clean(v.Text)
            if txt:find("Current Ability", 1, true) ~= nil then
                local parent = v.Parent
                if parent then
                    for _, sib in ipairs(parent:GetChildren()) do
                        if sib.Name == "DisplayName" then
                            local nm = readTextObject(sib)
                            if nm and nm ~= "" then
                                return nm
                            end
                        end
                    end
                end
            end
        end
    end
    return nil
end

local function getDelay()
    local n = tonumber(clean(delayBox.Text or ""))
    if not n then
        return CONFIG.defaultSpinDelay
    end
    return math.clamp(n, 0.15, 60)
end

-- ---------------------------------------------------------------- auto spin: loop

local applyToggle -- assigned after all logic is defined

local function getTargetBox(kind)
    if kind == "style" then
        return styleTargetBox
    end
    return abilityTargetBox
end

local MAX_CONSECUTIVE_ERRORS = CONFIG.maxErrorsInRow or 8
local MAX_SOFT_REJECTS = CONFIG.maxSoftRejectsInRow or 6

local function spinLoop(kind, token)
    local key = kind == "style" and "autoStyle" or "autoAbility"
    local label = kind == "style" and "Style" or "Ability"
    local errors = 0
    local rejects = 0

    local function stillActive()
        return not state.unloaded and state[key] == true and spinJobs[kind] == token
    end

    local function stop(reason, level)
        if spinJobs[kind] == token then
            applyToggle(key, false)
            notify(label .. " spin stopped", reason, level or "info")
        end
    end

    while stillActive() do
        local targets = parseTargets(getTargetBox(kind).Text or "")
        if #targets > 0 then
            local cur = kind == "style" and getCurrentStyleName() or getCurrentAbilityName()
            local hit, matched = matchesAny(cur, targets)
            if hit then
                stop("got " .. tostring(cur) .. " (matched: " .. tostring(matched) .. ")", "success")
                return
            end
        end

        local ok, source, result, detail = doSpin(kind)
        if not stillActive() then
            return
        end
        if ok then
            errors = 0
            if source == "remote" and result == false then
                rejects = rejects + 1
                setStatus(label .. " spin rejected (" .. rejects .. "/" .. MAX_SOFT_REJECTS .. ")")
                if rejects >= MAX_SOFT_REJECTS then
                    stop("no spins left or roll rejected - try turning Lucky off", "warn")
                    return
                end
            else
                rejects = 0
                setStatus(label .. " spinning" .. (source == "ui" and " (UI fallback)" or "") .. " ...")
            end
        else
            errors = errors + 1
            setStatus(label .. " spin error (" .. errors .. "/" .. MAX_CONSECUTIVE_ERRORS .. "): " .. tostring(detail))
            if errors >= MAX_CONSECUTIVE_ERRORS then
                stop("spin failed: " .. tostring(detail), "error")
                return
            end
        end

        task.wait(getDelay())
    end
end

-- ---------------------------------------------------------------- code redeem remotes
-- Some UIs ignore firesignal clicks (mobile builds), so talk to the game's own
-- code Redeem remote directly when one can be found. UI clicking stays as fallback.

local codeRemoteCache = { list = {}, at = -1000 }
local CODE_REMOTE_RETRY = 10

local function codeRemoteScore(remote, lowerPath)
    local name = string.lower(tostring(remote.Name or ""))
    local score = 0
    if name:find("redeem", 1, true) ~= nil then
        score = 85
    elseif name:find("claim", 1, true) ~= nil then
        score = 60
    elseif name:find("submit", 1, true) ~= nil then
        score = 55
    elseif name:find("activate", 1, true) ~= nil then
        score = 50
    elseif name:find("enter", 1, true) ~= nil then
        score = 50
    elseif name:find("apply", 1, true) ~= nil then
        score = 45
    elseif name == "use" or name:find("usecode", 1, true) ~= nil
        or name:find("use_code", 1, true) ~= nil or name:find("use-code", 1, true) ~= nil then
        score = 65
    else
        return 0
    end
    if name:find("check", 1, true) ~= nil or name:find("valid", 1, true) ~= nil
        or name:find("verify", 1, true) ~= nil or name:find("fetch", 1, true) ~= nil
        or name:find("list", 1, true) ~= nil or name:find("get", 1, true) ~= nil then
        return 0
    end
    local topic = lowerPath:find("code", 1, true) ~= nil
        or lowerPath:find("promo", 1, true) ~= nil
        or lowerPath:find("coupon", 1, true) ~= nil
        or lowerPath:find("gift", 1, true) ~= nil
    if not topic then
        return 0
    end
    if lowerPath:find("discord", 1, true) ~= nil or lowerPath:find("social", 1, true) ~= nil
        or lowerPath:find("twitter", 1, true) ~= nil or lowerPath:find("youtube", 1, true) ~= nil then
        return 0
    end
    local okRf, isRf = pcall(function()
        return remote:IsA("RemoteFunction")
    end)
    if okRf and isRf then
        score = score + 10
    end
    return score
end

local function scanCodeRemotes()
    local candidates, seen = {}, {}

    local function consider(remote)
        if seen[remote] then
            return
        end
        seen[remote] = true
        local okRf, isRf = pcall(function()
            return remote:IsA("RemoteFunction")
        end)
        local okRe, isRe = pcall(function()
            return remote:IsA("RemoteEvent")
        end)
        if not ((okRf and isRf) or (okRe and isRe)) then
            return
        end
        local okPath, path = pcall(function()
            return remote:GetFullName()
        end)
        if not okPath or type(path) ~= "string" then
            return
        end
        local score = codeRemoteScore(remote, string.lower(path))
        if score > 0 then
            candidates[#candidates + 1] = {
                remote = remote,
                score = score,
                path = path,
                isFunction = okRf and isRf,
            }
        end
    end

    local services = findKnitServices()
    if services then
        local ok, desc = pcall(function()
            return services:GetDescendants()
        end)
        if ok and desc then
            for _, d in ipairs(desc) do
                consider(d)
            end
        end
    end
    if #candidates == 0 then
        local ok, desc = pcall(function()
            return ReplicatedStorage:GetDescendants()
        end)
        if ok and desc then
            for _, d in ipairs(desc) do
                consider(d)
            end
        end
    end

    table.sort(candidates, function(a, b)
        if a.score ~= b.score then
            return a.score > b.score
        end
        return a.path < b.path
    end)
    return candidates
end

local function getCodeRemotes(force)
    local c = codeRemoteCache
    local now = os.clock()
    local alive = #c.list > 0
    if alive then
        for _, item in ipairs(c.list) do
            if not item.remote.Parent then
                alive = false
                break
            end
        end
    end
    if not force then
        if alive then
            return c.list
        end
        if #c.list == 0 and (now - c.at) < CODE_REMOTE_RETRY then
            return c.list
        end
    end
    c.at = now
    c.list = scanCodeRemotes()
    if #c.list > 0 then
        log("code remote: " .. c.list[1].path)
    end
    return c.list
end

local function redeemViaRemote(code)
    local list = getCodeRemotes(false)
    if #list == 0 then
        list = getCodeRemotes(true)
    end
    local errs = {}
    for i, cand in ipairs(list) do
        if i > 3 then
            break
        end
        local remote = cand.remote
        if remote.Parent then
            if cand.isFunction then
                local ok, res = pcall(function()
                    return remote:InvokeServer(code)
                end)
                if ok then
                    if res == false then
                        errs[#errs + 1] = tostring(remote.Name) .. "=false"
                    elseif res == nil then
                        return true, "sent (" .. tostring(remote.Name) .. ")"
                    else
                        return true, tostring(res)
                    end
                else
                    errs[#errs + 1] = tostring(res)
                end
            else
                local ok, err = pcall(function()
                    remote:FireServer(code)
                end)
                if ok then
                    return true, "sent (" .. tostring(remote.Name) .. ")"
                end
                errs[#errs + 1] = tostring(err)
            end
        end
    end
    return false, table.concat(errs, "; ")
end

-- ---------------------------------------------------------------- auto redeem

local function tryRedeemAttempt(tb, useBtn, text)
    if not tb or not tb.Parent or not useBtn or not useBtn.Parent then
        return false
    end
    -- Setting Text is enough: Roblox fires GetPropertyChangedSignal("Text") and
    -- Changed by itself. TextBox has no TextChanged event (that is what broke v1).
    tb.Text = text
    task.wait(0.05)
    if state.unloaded then
        return false
    end
    if not useBtn.Parent then
        useBtn = findUseCodeButton()
    end
    if not useBtn then
        return false
    end
    clickButton(useBtn)
    return true
end

-- returns textbox, useButton, clickedShop
local function tryPrepareCodesUI(clickedShop)
    local tb = findCodeBox()
    local use = findUseCodeButton()
    if tb and use then
        return tb, use, clickedShop
    end

    local tab = findCodesTabButton()
    if tab then
        clickButton(tab)
        task.wait(0.5)
        tb = findCodeBox() or tb
        use = findUseCodeButton() or use
        if tb and use then
            return tb, use, clickedShop
        end
        return nil, nil, clickedShop
    end

    if not clickedShop then
        local shop = findShopButton()
        if shop then
            clickButton(shop)
            task.wait(0.75)
            local tab2 = findCodesTabButton()
            if tab2 then
                clickButton(tab2)
                task.wait(0.5)
            end
            tb = findCodeBox() or tb
            use = findUseCodeButton() or use
            if tb and use then
                return tb, use, true
            end
            return nil, nil, true
        end
    end
    return nil, nil, clickedShop
end

local function runRedeem(force, fromAuto)
    if state.unloaded then
        return
    end
    if state.redeemRunning then
        notify("Codes", "redeem is already running", "info")
        return
    end
    state.redeemRunning = true

    local ok, err = pcall(function()
        local lvl = getPlayerLevel()
        if lvl and lvl < 15 then
            notify("Codes", "Level 15+ required (your level is " .. tostring(lvl) .. ")", "error")
            return
        end

        local pending = {}
        for _, code in ipairs(CONFIG.codes) do
            if force or not wasTried(code) then
                table.insert(pending, code)
            end
        end
        if #pending == 0 then
            notify("Codes", "all codes were already tried on this account (Reset to retry)", "info")
            return
        end

        local function cancelled()
            return state.unloaded or (fromAuto and state.autoRedeem ~= true)
        end

        local function redeemThroughUI()
            setStatus("Codes: locating Shop > Codes ...")
            local tb, use, clickedShop = nil, nil, false
            for _ = 1, 5 do
                if cancelled() then
                    return 0
                end
                local newTb, newUse, flag = tryPrepareCodesUI(clickedShop)
                clickedShop = flag == true
                tb = newTb or tb
                use = newUse or use
                if tb and use then
                    break
                end
                task.wait(0.6)
            end
            if cancelled() then
                return 0
            end
            if not (tb and use) then
                notify("Codes", "couldn't find the code box / Use Code button - open Shop > Codes (Level 15+)", "error")
                return 0
            end

            local count = 0
            for _, code in ipairs(pending) do
                if cancelled() then
                    setStatus("Codes: stopped at " .. tostring(code))
                    return count
                end
                if not tb.Parent then
                    tb = findCodeBox()
                end
                if not use.Parent then
                    use = findUseCodeButton()
                end
                if not (tb and use) then
                    notify("Codes", "code UI disappeared after " .. count .. " code(s)", "warn")
                    break
                end
                setStatus("Codes (UI): " .. code .. " (" .. (count + 1) .. "/" .. #pending .. ")")
                if tryRedeemAttempt(tb, use, code) then
                    count = count + 1
                    markTried(code)
                    saveCache()
                end
                task.wait(0.6)
            end
            return count
        end

        local remotes = getCodeRemotes(true)
        if #remotes == 0 then
            local done = redeemThroughUI()
            if done > 0 then
                notify("Codes", "submitted " .. done .. " code(s) via UI - check your spins", "success")
            elseif not cancelled() then
                notify("Codes", "no code was submitted", "error")
            end
            return
        end

        log("redeeming via " .. remotes[1].path)
        local done = 0
        local lastDetail = ""
        local failures = {}
        for _, code in ipairs(pending) do
            if cancelled() then
                setStatus("Codes: stopped at " .. tostring(code))
                return
            end
            setStatus("Codes: " .. code .. " (" .. (done + 1) .. "/" .. #pending .. ")")
            local okRedeem, detail = redeemViaRemote(code)
            if okRedeem then
                done = done + 1
                lastDetail = tostring(detail or "")
                state.lastRedeemResult = code .. " -> " .. lastDetail
                markTried(code)
                saveCache()
                setStatus("Codes: " .. code .. " -> " .. lastDetail)
            else
                table.insert(failures, code)
                state.lastRedeemResult = code .. " failed: " .. tostring(detail)
                setStatus("Codes: " .. code .. " remote failed: " .. tostring(detail))
            end
            task.wait(0.8)
        end

        if #failures > 0 and not cancelled() then
            pending = failures
            done = done + redeemThroughUI()
        end

        if done > 0 then
            local msg = "submitted " .. done .. " code(s) - check your spins"
            if lastDetail ~= "" and lastDetail ~= "sent" then
                msg = msg .. " (" .. lastDetail .. ")"
            end
            notify("Codes", msg, "success")
        elseif not cancelled() then
            notify("Codes", "no code was submitted", "error")
        end
    end)

    state.redeemRunning = false
    if not ok and not state.unloaded then
        notify("Codes", "unexpected error: " .. tostring(err), "error")
    end
end

-- ---------------------------------------------------------------- toggles / wiring

applyToggle = function(key, value)
    if state.unloaded then
        return
    end
    value = value == true
    if key == "autoRedeem" then
        state.autoRedeem = value
        refreshToggle(key)
        if value then
            task.spawn(function()
                task.wait(0.2)
                if not state.unloaded and state.autoRedeem then
                    runRedeem(false, true)
                end
            end)
        end
        return
    end
    if key == "lucky" then
        state.lucky = value
        refreshToggle(key)
        return
    end
    if key == "autoStyle" or key == "autoAbility" then
        local kind = key == "autoStyle" and "style" or "ability"
        state[key] = value
        refreshToggle(key)
        spinJobs[kind] = spinJobs[kind] + 1
        local token = spinJobs[kind]
        if value then
            task.spawn(function()
                spinLoop(kind, token)
            end)
        end
    end
end

onToggle = function(key)
    if applyToggle then
        applyToggle(key, not state[key])
    end
end

redeemAllBtn.MouseButton1Click:Connect(function()
    task.spawn(function()
        runRedeem(true, false)
    end)
end)

resetBtn.MouseButton1Click:Connect(function()
    if state.redeemRunning then
        notify("Codes", "wait for the current redeem run to finish", "info")
        return
    end
    clearTried()
    notify("Codes", "code cache cleared - Redeem all now will retry every code", "success")
end)

local function signalCount(sig)
    if sig == nil or type(getconnections) ~= "function" then
        return -1
    end
    local ok, list = pcall(getconnections, sig)
    if ok and type(list) == "table" then
        return #list
    end
    return -1
end

local function collectDebugInfo()
    local parts = {}
    parts[#parts + 1] = "build " .. VERSION
    parts[#parts + 1] = "firesignal=" .. (type(firesignal) == "function" and "yes" or "no")
    parts[#parts + 1] = "getconnections=" .. (type(getconnections) == "function" and "yes" or "no")
    local use = findUseCodeButton()
    if use then
        parts[#parts + 1] = string.format(
            "useBtn=%s(%s) click=%d act=%d down=%d up=%d",
            tostring(use.Name),
            tostring(use.ClassName),
            signalCount(use.MouseButton1Click),
            signalCount(use.Activated),
            signalCount(use.MouseButton1Down),
            signalCount(use.MouseButton1Up)
        )
    else
        parts[#parts + 1] = "useBtn=none"
    end
    local remotes = getCodeRemotes(true)
    parts[#parts + 1] = "codeRemotes=" .. tostring(#remotes)
    for i = 1, math.min(3, #remotes) do
        parts[#parts + 1] = tostring(remotes[i].path) .. "(" .. tostring(remotes[i].score) .. ")"
    end
    if state.lastRedeemResult and state.lastRedeemResult ~= "" then
        parts[#parts + 1] = "last=" .. state.lastRedeemResult
    end
    return table.concat(parts, " | ")
end

infoBtn.MouseButton1Click:Connect(function()
    local info = collectDebugInfo()
    log(info)
    notify("Info", info, "info")
end)

delayBox.FocusLost:Connect(function()
    delayBox.Text = tostring(getDelay())
end)

-- ---------------------------------------------------------------- unload

unload = function()
    if state.unloaded then
        return
    end
    state.unloaded = true
    state.autoStyle = false
    state.autoAbility = false
    state.autoRedeem = false
    spinJobs.style = spinJobs.style + 1
    spinJobs.ability = spinJobs.ability + 1
    for _, c in ipairs(conns) do
        pcall(function()
            c:Disconnect()
        end)
    end
    conns = {}
    if screenGui then
        pcall(function()
            screenGui:Destroy()
        end)
    end
    if env.__VBLAutoUnload == unload then
        env.__VBLAutoUnload = nil
    end
    log("unloaded")
end

env.__VBLAutoUnload = unload

closeBtn.MouseButton1Click:Connect(function()
    unload()
end)

-- ---------------------------------------------------------------- start

if state.autoRedeem then
    setStatus("Auto redeem is about to run. Be in the lobby, Level 15+.")
    task.spawn(function()
        task.wait(1.2)
        if not state.unloaded and state.autoRedeem then
            runRedeem(false, true)
        end
    end)
else
    setStatus("Ready.")
end

log("loaded " .. VERSION .. " - use the VBL Auto window to toggle Auto spin styles / abilities")

