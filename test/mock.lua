-- mock.lua - tiny Roblox datamodel harness to run vbl_auto.lua under the Luau CLI.
-- Only the surface the script touches is modelled.

local MOCK = {}
MOCK.fs = {}
MOCK.jsonStore = {}
MOCK.remoteLog = {}
MOCK.uiSpinClicks = 0

-- ---------------------------------------------------------------- value types

UDim = { new = function(s, o) return { Scale = s or 0, Offset = o or 0 } end }

UDim2 = {
    new = function(xs, xo, ys, yo)
        return {
            X = { Scale = xs or 0, Offset = xo or 0 },
            Y = { Scale = ys or 0, Offset = yo or 0 },
        }
    end,
}

Vector2 = { new = function(x, y) return { X = x or 0, Y = y or 0 } end }
Vector3 = { new = function(x, y, z) return { X = x or 0, Y = y or 0, Z = z or 0 } end }

Color3 = {
    fromRGB = function(r, g, b) return { R = r / 255, G = g / 255, B = b / 255 } end,
    new = function(r, g, b) return { R = r or 0, G = g or 0, B = b or 0 } end,
}

local enumTypes = {}
local enumItemMt = {
    __tostring = function(self) return "Enum." .. self.EnumType .. "." .. self.Name end,
}
Enum = setmetatable({}, {
    __index = function(_, name)
        if not enumTypes[name] then
            local items = {}
            enumTypes[name] = setmetatable({}, {
                __index = function(_, item)
                    if not items[item] then
                        items[item] = setmetatable({ Name = item, EnumType = name, Value = 0 }, enumItemMt)
                    end
                    return items[item]
                end,
            })
        end
        return enumTypes[name]
    end,
})

-- ---------------------------------------------------------------- signals

local function newSignal(name)
    local s = { name = name, handlers = {} }
    function s:Connect(fn)
        local entry = { Function = fn, Connected = true }
        self.handlers[#self.handlers + 1] = entry
        local conn = { Function = fn, Connected = true }
        function conn:Disconnect()
            self.Connected = false
            for i, e in ipairs(s.handlers) do
                if e == entry then
                    table.remove(s.handlers, i)
                    break
                end
            end
        end
        entry.conn = conn
        return conn
    end
    function s:Fire(...)
        local snapshot = {}
        for _, e in ipairs(self.handlers) do
            snapshot[#snapshot + 1] = e
        end
        for _, e in ipairs(snapshot) do
            local ok, err = pcall(e.Function, ...)
            if not ok then
                print("[mock] handler error: " .. tostring(err))
            end
        end
    end
    function s:Count()
        return #self.handlers
    end
    return s
end

MOCK.newSignal = newSignal

function firesignal(sig, ...)
    if sig and sig.Fire then
        sig:Fire(...)
        return true
    end
    return false
end

function getconnections(sig)
    if sig and sig.handlers then
        local out = {}
        for _, e in ipairs(sig.handlers) do
            out[#out + 1] = e.conn or { Function = e.Function }
        end
        return out
    end
    return {}
end

-- ---------------------------------------------------------------- instances

local CLASS_PARENT = {
    Frame = "GuiObject",
    TextLabel = "GuiObject",
    TextButton = "GuiObject",
    ImageButton = "GuiObject",
    TextBox = "GuiObject",
    GuiObject = "Instance",
    ScreenGui = "LayerCollector",
    LayerCollector = "Instance",
    StringValue = "ValueBase",
    IntValue = "ValueBase",
    NumberValue = "ValueBase",
    ValueBase = "Instance",
    RemoteFunction = "Instance",
    RemoteEvent = "Instance",
    Folder = "Instance",
    PlayerGui = "Instance",
    Player = "Instance",
}

local SIGNAL_NAMES = {
    MouseButton1Click = true,
    MouseButton2Click = true,
    Activated = true,
    InputBegan = true,
    InputEnded = true,
    InputChanged = true,
    FocusLost = true,
    TextChanged = true,
    Changed = true,
    CharacterAdded = true,
}

local function newInstance(className)
    local t = {
        ClassName = className,
        Name = className,
        _children = {},
        _parent = nil,
        _signals = {},
        _destroyed = false,
        _attributes = {},
    }

    rawset(t, "IsA", function(self, wanted)
        if wanted == "Instance" then
            return true
        end
        local cur = self.ClassName
        local guard = 0
        while cur and guard < 20 do
            if cur == wanted then
                return true
            end
            cur = CLASS_PARENT[cur]
            guard = guard + 1
        end
        return false
    end)

    rawset(t, "GetChildren", function(self)
        return rawget(self, "_children")
    end)

    rawset(t, "GetDescendants", function(self)
        local out = {}
        local function walk(node)
            for _, c in ipairs(rawget(node, "_children")) do
                out[#out + 1] = c
                walk(c)
            end
        end
        walk(self)
        return out
    end)

    rawset(t, "FindFirstChild", function(self, name, recursive)
        for _, c in ipairs(rawget(self, "_children")) do
            if rawget(c, "Name") == name then
                return c
            end
            if recursive then
                local hit = c:FindFirstChild(name, true)
                if hit then
                    return hit
                end
            end
        end
        return nil
    end)

    rawset(t, "WaitForChild", function(self, name, timeout)
        local hit = self:FindFirstChild(name, true)
        if hit then
            return hit
        end
        error("WaitForChild not found: " .. tostring(name))
    end)

    rawset(t, "GetFullName", function(self)
        local parts = {}
        local node = self
        while node do
            table.insert(parts, 1, tostring(rawget(node, "Name")))
            node = rawget(node, "_parent")
        end
        return table.concat(parts, ".")
    end)

    rawset(t, "GetAttributes", function(self)
        return rawget(self, "_attributes")
    end)

    rawset(t, "GetPropertyChangedSignal", function(self, prop)
        local sigs = rawget(self, "_signals")
        local key = "prop:" .. tostring(prop)
        if not sigs[key] then
            sigs[key] = newSignal(key)
        end
        return sigs[key]
    end)

    rawset(t, "Destroy", function(self)
        if rawget(self, "_destroyed") then
            return
        end
        for _, c in ipairs(rawget(self, "_children")) do
            if c.Destroy then
                c:Destroy()
            end
        end
        local p = rawget(self, "_parent")
        if p then
            local kids = rawget(p, "_children")
            for i, c in ipairs(kids) do
                if c == self then
                    table.remove(kids, i)
                    break
                end
            end
        end
        rawset(self, "_parent", nil)
        rawset(self, "_destroyed", true)
    end)

    rawset(t, "GetService", function(self, name)
        error("GetService is only on game")
    end)

    return setmetatable(t, {
        __index = function(self, k)
            if k == "Parent" then
                return rawget(self, "_parent")
            end
            if SIGNAL_NAMES[k] then
                local sigs = rawget(self, "_signals")
                if not sigs[k] then
                    sigs[k] = newSignal(k)
                end
                return sigs[k]
            end
            return nil
        end,
        __newindex = function(self, k, v)
            if k == "Parent" then
                local old = rawget(self, "_parent")
                if old then
                    local kids = rawget(old, "_children")
                    for i, c in ipairs(kids) do
                        if c == self then
                            table.remove(kids, i)
                            break
                        end
                    end
                end
                rawset(self, "_parent", v)
                if v then
                    local kids = rawget(v, "_children")
                    kids[#kids + 1] = self
                end
                return
            end
            rawset(self, k, v)
        end,
    })
end

MOCK.new = newInstance

Instance = { new = newInstance }

-- ---------------------------------------------------------------- services / world

local services = {}
local gameObj = {}
gameObj.GetService = function(self, name)
    if not services[name] then
        local s = newInstance(name)
        rawset(s, "Name", name)
        services[name] = s
    end
    return services[name]
end
game = gameObj
MOCK.game = gameObj

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local CoreGui = game:GetService("CoreGui")
rawset(CoreGui, "Name", "CoreGui")

local lp = newInstance("Player")
rawset(lp, "Name", "LocalPlayer")
rawset(lp, "UserId", 1)
local pg = newInstance("PlayerGui")
rawset(pg, "Name", "PlayerGui")
pg.Parent = lp
rawset(lp, "WaitForChild", function(self, name)
    local hit = self:FindFirstChild(name)
    if hit then
        return hit
    end
    error("WaitForChild not found on player: " .. tostring(name))
end)
Players.LocalPlayer = lp
MOCK.lp = lp
MOCK.playerGui = pg
MOCK.Players = Players
MOCK.ReplicatedStorage = ReplicatedStorage
MOCK.UIS = UserInputService

workspace = newInstance("Workspace")
rawset(workspace, "Name", "Workspace")
workspace.CurrentCamera = { ViewportSize = Vector2.new(1280, 720), CFrame = {} }
MOCK.workspace = workspace

-- gethui / getgenv / file system / executor globals
local hui = newInstance("Folder")
rawset(hui, "Name", "gethui")
MOCK.hui = hui
function gethui()
    return hui
end

MOCK.env = {}
function getgenv()
    return MOCK.env
end

function writefile(name, content)
    MOCK.fs[name] = content
end

function readfile(name)
    if MOCK.fs[name] == nil then
        error("file not found: " .. tostring(name))
    end
    return MOCK.fs[name]
end

function isfile(name)
    return MOCK.fs[name] ~= nil
end

-- HttpService JSON (store-backed; good enough to exercise the cache code)
local function serialize(v)
    local tv = type(v)
    if tv == "table" then
        local parts = {}
        local keys = {}
        for k in pairs(v) do
            keys[#keys + 1] = k
        end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        for _, k in ipairs(keys) do
            parts[#parts + 1] = tostring(k) .. "=" .. serialize(v[k])
        end
        return "{" .. table.concat(parts, ",") .. "}"
    elseif tv == "string" then
        return string.format("%q", v)
    else
        return tostring(v)
    end
end

rawset(HttpService, "JSONEncode", function(self, value)
    local text = serialize(value)
    MOCK.jsonStore[text] = value
    return text
end)

rawset(HttpService, "JSONDecode", function(self, text)
    if MOCK.jsonStore[text] ~= nil then
        return MOCK.jsonStore[text]
    end
    error("JSONDecode: unknown payload")
end)

-- ---------------------------------------------------------------- scheduler

local sched = {}

local function spawnTask(fn, ...)
    local args = table.pack(...)
    local co = coroutine.create(function()
        fn(table.unpack(args, 1, args.n))
    end)
    sched[#sched + 1] = co
    return co
end

task = {
    spawn = spawnTask,
    wait = function(_)
        coroutine.yield()
    end,
    delay = function(_, fn, ...)
        return spawnTask(fn, ...)
    end,
    defer = function(fn, ...)
        return spawnTask(fn, ...)
    end,
}

function MOCK.step(n)
    for _ = 1, (n or 1) do
        local snapshot = {}
        for _, c in ipairs(sched) do
            snapshot[#snapshot + 1] = c
        end
        for _, c in ipairs(snapshot) do
            if coroutine.status(c) == "suspended" then
                local ok, err = coroutine.resume(c)
                if not ok then
                    print("[mock] coroutine error: " .. tostring(err))
                end
            end
        end
        local alive = {}
        for _, c in ipairs(sched) do
            if coroutine.status(c) ~= "dead" then
                alive[#alive + 1] = c
            end
        end
        sched = alive
    end
end

function MOCK.pending()
    return #sched
end

function warn(...)
    print("[warn]", ...)
end

-- helpers for tests
function MOCK.find(root, name)
    if root.Name == name then
        return root
    end
    for _, c in ipairs(root:GetChildren()) do
        local hit = MOCK.find(c, name)
        if hit then
            return hit
        end
    end
    return nil
end

function MOCK.findAll(root, name, out)
    out = out or {}
    if root.Name == name then
        out[#out + 1] = root
    end
    for _, c in ipairs(root:GetChildren()) do
        MOCK.findAll(c, name, out)
    end
    return out
end
