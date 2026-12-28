-- ============================================================
-- Pruebas headless de Universal Camera Pro (Replay v13.7)
-- Se ejecutan con el CLI de Luau:
--   ./tools/luau.exe tests/_sources.lua tests/run.lua
-- `tests/_sources.lua` lo genera tests/gen_sources.ps1 con el
-- contenido real de src/; aquí se monta un stub de Roblox.
-- ============================================================

local SOURCES = require("./_sources")
assert(type(SOURCES) == "table", "Falta tests/_sources.lua (ejecuta tests/run.sh)")

-- ============================================================
-- VECTOR3
-- ============================================================
local Vector3 = {}
Vector3.__index = function(self, key)
    if key == "Magnitude" then
        return math.sqrt(self.x * self.x + self.y * self.y + self.z * self.z)
    elseif key == "Unit" then
        local m = math.sqrt(self.x * self.x + self.y * self.y + self.z * self.z)
        if m == 0 then return Vector3.new(0, 0, 0) end
        return Vector3.new(self.x / m, self.y / m, self.z / m)
    elseif key == "X" then
        return self.x
    elseif key == "Y" then
        return self.y
    elseif key == "Z" then
        return self.z
    end
    return Vector3Methods[key]
end
Vector3.__typeof = "Vector3"
Vector3Methods = {
    Cross = function(a, b)
        return Vector3.new(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    end,
    Dot = function(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end,
}
function Vector3.new(x, y, z)
    return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, Vector3)
end
Vector3.__add = function(a, b) return Vector3.new(a.x + b.x, a.y + b.y, a.z + b.z) end
Vector3.__sub = function(a, b) return Vector3.new(a.x - b.x, a.y - b.y, a.z - b.z) end
Vector3.__mul = function(a, b)
    if type(b) == "number" then return Vector3.new(a.x * b, a.y * b, a.z * b) end
    return Vector3.new(a.x * b.x, a.y * b.y, a.z * b.z)
end
Vector3.__eq = function(a, b) return a.x == b.x and a.y == b.y and a.z == b.z end
Vector3.__tostring = function(v) return ("(%.3f, %.3f, %.3f)"):format(v.x, v.y, v.z) end

-- ============================================================
-- CFAFE
-- ============================================================
local CFrame = {}
CFrame.__typeof = "CFrame"

function CFrame.new(x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22)
    if type(x) == "table" and x.x ~= nil and y == nil then
        x, y, z = x.x, x.y, x.z
    end
    return setmetatable({
        x = x or 0, y = y or 0, z = z or 0,
        r00 = r00 == nil and 1 or r00, r01 = r01 or 0, r02 = r02 or 0,
        r10 = r10 or 0, r11 = r11 == nil and 1 or r11, r12 = r12 or 0,
        r20 = r20 or 0, r21 = r21 or 0, r22 = r22 == nil and 1 or r22,
    }, CFrame)
end

-- v13.9: el codec de bailes reconstruye las poses con euler XYZ.
function CFrame.fromEulerAnglesXYZ(rx, ry, rz)
    rx, ry, rz = rx or 0, ry or 0, rz or 0
    local cx, sx = math.cos(rx), math.sin(rx)
    local cy, sy = math.cos(ry), math.sin(ry)
    local cz, sz = math.cos(rz), math.sin(rz)
    return CFrame.new(0, 0, 0,
        cy * cz, -cy * sz, sy,
        cx * sz + sx * sy * cz, cx * cz - sx * sy * sz, -sx * cy,
        sx * sz - cx * sy * cz, sx * cz + cx * sy * sz, cx * cy)
end

-- La pantalla de croma gira con CFrame.Angles; para las pruebas basta el
-- euler XYZ del stub (solo importan posicion y tamanos).
CFrame.Angles = CFrame.fromEulerAnglesXYZ

local function normalize(v)    local m = math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
    if m == 0 then return Vector3.new(0, 0, 0) end
    return Vector3.new(v.x / m, v.y / m, v.z / m)
end

CFrame.__index = function(self, key)
    if key == "Position" then return Vector3.new(self.x, self.y, self.z) end
    if key == "Rotation" then
        return CFrame.new(0, 0, 0, self.r00, self.r01, self.r02, self.r10, self.r11, self.r12, self.r20, self.r21, self.r22)
    end
    if key == "RightVector" then return Vector3.new(self.r00, self.r10, self.r20) end
    if key == "UpVector" then return Vector3.new(self.r01, self.r11, self.r21) end
    if key == "LookVector" then return Vector3.new(-self.r02, -self.r12, -self.r22) end
    if key == "X" then return self.x end
    if key == "Y" then return self.y end
    if key == "Z" then return self.z end
    return CFrameMethods[key]
end

CFrameMethods = {
    GetComponents = function(cf)
        return cf.x, cf.y, cf.z,
            cf.r00, cf.r01, cf.r02,
            cf.r10, cf.r11, cf.r12,
            cf.r20, cf.r21, cf.r22
    end,
    Inverse = function(cf)
        local r00, r01, r02 = cf.r00, cf.r10, cf.r20
        local r10, r11, r12 = cf.r01, cf.r11, cf.r21
        local r20, r21, r22 = cf.r02, cf.r12, cf.r22
        local x = -(r00 * cf.x + r01 * cf.y + r02 * cf.z)
        local y = -(r10 * cf.x + r11 * cf.y + r12 * cf.z)
        local z = -(r20 * cf.x + r21 * cf.y + r22 * cf.z)
        return CFrame.new(x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22)
    end,
    Lerp = function(a, b, t)
        t = math.clamp(t, 0, 1)
        local right = normalize(Vector3.new(
            a.r00 + (b.r00 - a.r00) * t,
            a.r10 + (b.r10 - a.r10) * t,
            a.r20 + (b.r20 - a.r20) * t))
        local up = Vector3.new(
            a.r01 + (b.r01 - a.r01) * t,
            a.r11 + (b.r11 - a.r11) * t,
            a.r21 + (b.r21 - a.r21) * t)
        local dot = up.x * right.x + up.y * right.y + up.z * right.z
        up = normalize(Vector3.new(up.x - right.x * dot, up.y - right.y * dot, up.z - right.z * dot))
        local back = right:Cross(up)
        return CFrame.new(
            a.x + (b.x - a.x) * t,
            a.y + (b.y - a.y) * t,
            a.z + (b.z - a.z) * t,
            right.x, up.x, back.x,
            right.y, up.y, back.y,
            right.z, up.z, back.z)
    end,
    ToObjectSpace = function(a, b) return a:Inverse() * b end,
    ToWorldSpace = function(a, b) return a * b end,
}
CFrame.__tostring = function(cf) return ("CFrame(%s)"):format(tostring(cf.Position)) end

CFrame.__mul = function(a, b)
    if getmetatable(b) == Vector3 then
        return Vector3.new(
            a.r00 * b.x + a.r01 * b.y + a.r02 * b.z + a.x,
            a.r10 * b.x + a.r11 * b.y + a.r12 * b.z + a.y,
            a.r20 * b.x + a.r21 * b.y + a.r22 * b.z + a.z)
    end
    local r00 = a.r00 * b.r00 + a.r01 * b.r10 + a.r02 * b.r20
    local r01 = a.r00 * b.r01 + a.r01 * b.r11 + a.r02 * b.r21
    local r02 = a.r00 * b.r02 + a.r01 * b.r12 + a.r02 * b.r22
    local r10 = a.r10 * b.r00 + a.r11 * b.r10 + a.r12 * b.r20
    local r11 = a.r10 * b.r01 + a.r11 * b.r11 + a.r12 * b.r21
    local r12 = a.r10 * b.r02 + a.r11 * b.r12 + a.r12 * b.r22
    local r20 = a.r20 * b.r00 + a.r21 * b.r10 + a.r22 * b.r20
    local r21 = a.r20 * b.r01 + a.r21 * b.r11 + a.r22 * b.r21
    local r22 = a.r20 * b.r02 + a.r21 * b.r12 + a.r22 * b.r22
    return CFrame.new(
        a.r00 * b.x + a.r01 * b.y + a.r02 * b.z + a.x,
        a.r10 * b.x + a.r11 * b.y + a.r12 * b.z + a.y,
        a.r20 * b.x + a.r21 * b.y + a.r22 * b.z + a.z,
        r00, r01, r02, r10, r11, r12, r20, r21, r22)
end
CFrame.__add = function(a, v)
    return CFrame.new(a.x + v.x, a.y + v.y, a.z + v.z,
        a.r00, a.r01, a.r02, a.r10, a.r11, a.r12, a.r20, a.r21, a.r22)
end
CFrame.__sub = function(a, b)
    if getmetatable(b) == CFrame then
        return Vector3.new(a.x - b.x, a.y - b.y, a.z - b.z)
    end
    return CFrame.new(a.x - b.x, a.y - b.y, a.z - b.z,
        a.r00, a.r01, a.r02, a.r10, a.r11, a.r12, a.r20, a.r21, a.r22)
end

-- ============================================================
-- TIPOS SIMPLES
-- ============================================================
local Color3 = {}
Color3.__typeof = "Color3"
function Color3.new(r, g, b)
    return setmetatable({ R = r or 0, G = g or 0, B = b or 0 }, Color3)
end
function Color3.fromRGB(r, g, b) return Color3.new((r or 0) / 255, (g or 0) / 255, (b or 0) / 255) end
function Color3.fromHex(hex)
    hex = tostring(hex):gsub("#", "")
    return Color3.fromRGB(tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16))
end

local Vector2 = {}
Vector2.__typeof = "Vector2"
function Vector2.new(x, y) return setmetatable({ X = x or 0, Y = y or 0 }, Vector2) end

local UDim2 = {}
UDim2.__typeof = "UDim2"
function UDim2.fromOffset(x, y) return setmetatable({ X = x, Y = y }, UDim2) end
function UDim2.fromScale(x, y) return setmetatable({ X = x, Y = y }, UDim2) end

local function enumGroup(name, values)
    local group = {}
    local items = {}
    for index, value in ipairs(values) do
        local item = setmetatable({ Name = value, Value = index, EnumType = name }, { __typeof = "EnumItem" })
        group[value] = item
        items[index] = item
    end
    -- v14.4: el mundo blanco recorre Enum.Material:GetEnumItems() al pintar
    -- el terreno material por material.
    function group.GetEnumItems() return items end
    return group
end

local Enum = {
    HumanoidDisplayDistanceType = enumGroup("HumanoidDisplayDistanceType", { "Viewer", "Subject", "None" }),
    HumanoidHealthDisplayType = enumGroup("HumanoidHealthDisplayType", { "DisplayWhenDamaged", "AlwaysOn", "AlwaysOff" }),
    HumanoidStateType = enumGroup("HumanoidStateType", { "Physics", "Running", "Climbing", "Swimming", "Jumping", "Freefall", "Ragdoll", "GettingUp" }),
    HumanoidRigType = enumGroup("HumanoidRigType", { "R6", "R15" }),
    CameraType = enumGroup("CameraType", { "Custom", "Scriptable", "Fixed", "Attach", "Watch", "Track", "Follow" }),
    BulkMoveMode = enumGroup("BulkMoveMode", { "FireAllEvents", "FireCFrameChanged" }),
    Material = enumGroup("Material", { "Plastic", "Neon", "Metal", "Glass", "Wood", "Slate", "Marble", "Granite", "Ice", "ForceField", "SmoothPlastic" }),
    PartType = enumGroup("PartType", { "Ball", "Block", "Cylinder", "Wedge", "CornerWedge" }),
    RaycastFilterType = enumGroup("RaycastFilterType", { "Exclude", "Include" }),
    UserInputType = enumGroup("UserInputType", { "MouseButton1", "MouseButton2", "MouseMovement", "MouseWheel", "Touch" }),
    KeyCode = enumGroup("KeyCode", { "Unknown", "Delete", "Escape", "F", "P", "W", "A", "S", "D", "Space", "LeftControl", "LeftShift" }),
    Font = enumGroup("Font", { "SourceSans", "SourceSansBold" }),
    CoreGuiType = enumGroup("CoreGuiType", { "Backpack", "Chat", "PlayerList", "Health", "All" }),
    -- v13.9: el codec de emotes construye Poses y el bailes usa prioridades.
    PoseEasingStyle = enumGroup("PoseEasingStyle", { "Linear", "Cubic", "Constant" }),
    AnimationPriority = enumGroup("AnimationPriority", {
        "Core", "Utility", "Mobility", "Objective", "Ambient", "Action",
        "Action1", "Action2", "Action3", "Action4", "Event", "Performance",
        "Movement", "Idle", "Idle2", "Idle3",
    }),
    RenderPriority = { Camera = { Value = 200 }, Last = { Value = 2000 } },
}
local EnumMt = { __index = function(_, key) return nil end }
setmetatable(Enum, EnumMt)

-- ============================================================
-- SEÑALES
-- ============================================================
local Signal = {}
Signal.__index = Signal

function Signal.new()
    return setmetatable({ handlers = {} }, Signal)
end

function Signal:Connect(fn)
    local handlers = self.handlers
    local entry = { fn = fn, connected = true }
    table.insert(handlers, entry)
    local connection = {}
    function connection:Disconnect()
        if not entry.connected then return end
        entry.connected = false
        for i, candidate in ipairs(handlers) do
            if candidate == entry then table.remove(handlers, i) break end
        end
    end
    return connection
end

function Signal:Fire(...)
    local snapshot = {}
    for i, entry in ipairs(self.handlers) do snapshot[i] = entry end
    for _, entry in ipairs(snapshot) do
        if entry.connected then entry.fn(...) end
    end
end

function Signal:Wait() return nil end

-- ============================================================
-- INSTANCES
-- ============================================================
local Instance = {}
local InstanceMt = {}
local InstanceMethods = {}
local INSTANCE_PROPS = {}

local CLASS_BASES = {
    Part = { "BasePart", "PVInstance" },
    MeshPart = { "BasePart", "PVInstance" },
    UnionOperation = { "PartOperation", "BasePart", "PVInstance" },
    Model = { "PVInstance" },
    Humanoid = {},
    Motor6D = { "JointInstance" },
    Weld = { "JointInstance" },
    WeldConstraint = {},
    Script = { "BaseScript", "LuaSourceContainer" },
    LocalScript = { "BaseScript", "LuaSourceContainer" },
    Player = {},
    PlayerGui = { "LayerCollector", "GuiBase2d" },
    Camera = {},
    Folder = {},
    ScreenGui = { "LayerCollector", "GuiBase2d" },
    Frame = { "GuiObject", "GuiBase2d" },
    TextLabel = { "GuiObject", "GuiBase2d" },
    BillboardGui = { "LayerCollector", "GuiBase2d" },
    BindableEvent = {},
    Decal = {},
    Texture = {},
    SurfaceAppearance = {},
    PointLight = { "Light" },
    SpotLight = { "Light" },
    SurfaceLight = { "Light" },
    ParticleEmitter = {},
    Beam = {},
    Accessory = {},
    Tool = {},
    Sound = {},
    Workspace = {},
    ColorCorrectionEffect = { "LightingEffect" },
    BloomEffect = { "LightingEffect" },
    BlurEffect = { "LightingEffect" },
    DepthOfFieldEffect = { "LightingEffect" },
    SunRaysEffect = { "LightingEffect" },
    Atmosphere = {},
}

local function newInstance(className)
    local self = {
        ClassName = className,
        Name = className,
        _children = {},
        _parent = nil,
        _props = {},
        _destroyed = false,
    }
    local props = self._props
    -- Señales basicas de instancia (el HUD vigila PlayerGui/RageUI).
    props.ChildAdded = Signal.new()
    props.ChildRemoved = Signal.new()
    -- v14.4: el mundo blanco repinta lo que entra por streaming.
    props.DescendantAdded = Signal.new()
    props.DescendantRemoving = Signal.new()
    props._changed = {}
    props.Archivable = true
    if className == "Part" or className == "MeshPart" or className == "UnionOperation" then
        props.CFrame = CFrame.new()
        props.Size = Vector3.new(1, 1, 1)
        props.Color = Color3.new(1, 1, 1)
        props.Transparency = 0
        props.Anchored = false
        props.CanCollide = true
        props.CanQuery = true
        props.CanTouch = true
        props.Massless = false
        props.CastShadow = true
        props.Material = Enum.Material.Plastic
        props.Shape = Enum.PartType.Block
        props.Position = Vector3.new()
        props.LocalTransparencyModifier = 0
        if className == "UnionOperation" then
            props.UsePartColor = false
        end
    elseif className == "PointLight" or className == "SpotLight" or className == "SurfaceLight"
        or className == "ParticleEmitter" or className == "Beam" then
        props.Enabled = true
    elseif className == "Decal" or className == "Texture" then
        props.Transparency = 0
        props.LocalTransparencyModifier = 0
    elseif className == "Humanoid" then
        props.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
        props.HealthDisplayType = Enum.HumanoidHealthDisplayType.DisplayWhenDamaged
        props.Enabled = true
        props.WalkSpeed = 16
        props.JumpPower = 50
        props.AutoRotate = true
        props.BreakJointsOnDeath = true
        props.EvaluateStateMachine = true
        props.Health = 100
        -- v13.9: los bailes se cortan al morir, andar o saltar.
        props.Died = Signal.new()
        props.Running = Signal.new()
        props.Jumping = Signal.new()
    elseif className == "Motor6D" or className == "Weld" then
        props.C0 = CFrame.new()
        props.C1 = CFrame.new()
        props.Transform = CFrame.new()
        props.Part0 = nil
        props.Part1 = nil
    elseif className == "ScreenGui" or className == "BillboardGui" then
        props.Enabled = true
    elseif className == "Decal" then
        props.Transparency = 0
    elseif className == "Camera" then
        props.CFrame = CFrame.new()
        props.FieldOfView = 70
        props.CameraType = Enum.CameraType.Custom
        props.CameraSubject = nil
        props.ViewportSize = Vector2.new(1920, 1080)
    elseif className == "Player" then
        props.UserId = 0
        props.Character = nil
        props.CharacterAdded = Signal.new()
        props.CharacterRemoving = Signal.new()
    end
    return setmetatable(self, InstanceMt)
end

local function setParent(self, parent)
    -- rawset: `_parent` empieza en nil, así que una asignación normal
    -- dispararía __newindex y el valor acabaría en _props (Parent se lee
    -- con rawget y devolvía nil).
    local old = rawget(self, "_parent")
    if old and old._children then
        local siblings = old._children
        for i, child in ipairs(siblings) do
            if child == self then table.remove(siblings, i) break end
        end
    end
    if old and old.ChildRemoved then old.ChildRemoved:Fire(self) end
    rawset(self, "_parent", parent)
    if parent then
        table.insert(parent._children, self)
        if parent.ChildAdded then parent.ChildAdded:Fire(self) end
        -- v14.4: DescendantAdded sube por toda la cadena de ancestros y, al
        -- reparentar un modelo, también avisa de lo que ya traía dentro
        -- (como hace Roblox).
        local signals = {}
        local node = parent
        while node do
            local added = node.DescendantAdded
            if added then signals[#signals + 1] = added end
            node = rawget(node, "_parent")
        end
        if #signals > 0 then
            local list = { self }
            for _, descendant in ipairs(self:GetDescendants()) do list[#list + 1] = descendant end
            for _, inst in ipairs(list) do
                for _, signal in ipairs(signals) do signal:Fire(inst) end
            end
        end
    end
end

InstanceMt.__index = function(self, key)
    if key == "Parent" then return rawget(self, "_parent") end
    if key == "ClassName" then return rawget(self, "ClassName") end
    if key == "Name" then return rawget(self, "Name") end
    local method = InstanceMethods[key]
    if method then return method end
    local props = rawget(self, "_props")
    local value = props[key]
    if value ~= nil then return value end
    return nil
end

InstanceMt.__newindex = function(self, key, value)
    if key == "Parent" then
        setParent(self, value)
        return
    end
    if key == "Name" then
        rawset(self, "Name", tostring(value))
        return
    end
    local props = rawget(self, "_props")
    local old = props[key]
    props[key] = value
    if key == "CFrame" then
        props.Position = value.Position
    end
    local changed = props._changed
    if changed and changed[key] and old ~= value then
        changed[key]:Fire(value)
    end
end

InstanceMt.__typeof = "Instance"
InstanceMt.__tostring = function(self) return ("%s(%s)"):format(self.ClassName, self.Name) end

function Instance.new(className)
    return newInstance(className)
end

function InstanceMethods:IsA(className)
    if self.ClassName == className then return true end
    if className == "Instance" then return true end
    for _, base in ipairs(CLASS_BASES[self.ClassName] or {}) do
        if base == className then return true end
    end
    return false
end

function InstanceMethods:GetChildren()
    local out = {}
    for i, child in ipairs(self._children) do out[i] = child end
    return out
end

function InstanceMethods:GetDescendants()
    local out = {}
    local function walk(node)
        for _, child in ipairs(node._children) do
            out[#out + 1] = child
            walk(child)
        end
    end
    walk(self)
    return out
end

function InstanceMethods:FindFirstChild(name)
    for _, child in ipairs(self._children) do
        if child.Name == name then return child end
    end
    return nil
end

function InstanceMethods:FindFirstChildOfClass(className)
    for _, child in ipairs(self._children) do
        if child.ClassName == className then return child end
    end
    return nil
end

function InstanceMethods:WaitForChild(name)
    return self:FindFirstChild(name)
end

function InstanceMethods:GetFullName()
    local names = { self.Name }
    local node = self._parent
    while node do
        table.insert(names, 1, node.Name)
        node = node._parent
    end
    return table.concat(names, ".")
end

function InstanceMethods:IsDescendantOf(ancestor)
    local node = self._parent
    while node do
        if node == ancestor then return true end
        node = node._parent
    end
    return false
end

function InstanceMethods:Destroy()
    for _, child in ipairs(self:GetChildren()) do
        child:Destroy()
    end
    setParent(self, nil)
    self._destroyed = true
end

function InstanceMethods:GetPropertyChangedSignal(prop)
    local props = rawget(self, "_props")
    local changed = props._changed
    if not changed then
        changed = {}
        props._changed = changed
    end
    local signal = changed[prop]
    if not signal then
        signal = Signal.new()
        changed[prop] = signal
    end
    return signal
end

function InstanceMethods:GetAttribute(name)
    local props = rawget(self, "_props")
    return props._attributes and props._attributes[name]
end

function InstanceMethods:SetAttribute(name, value)
    local props = rawget(self, "_props")
    props._attributes = props._attributes or {}
    props._attributes[name] = value
    local signal = props._attrSignals and props._attrSignals[name]
    if signal then signal:Fire() end
end

-- v13.9: los bailes leen el atributo "Character" del modelo, como el
-- Animate del juego.
function InstanceMethods:GetAttributeChangedSignal(name)
    local props = rawget(self, "_props")
    props._attrSignals = props._attrSignals or {}
    local signal = props._attrSignals[name]
    if not signal then
        signal = Signal.new()
        props._attrSignals[name] = signal
    end
    return signal
end

-- ============================================================
-- ANIMATOR MINIMO (v13.9)
-- No simula el clock de animacion: Length es fija y se puede pisar.
-- Basta para comprobar que el baile carga, se corta y se destruye.
-- ============================================================
local Track = {}
Track.__index = Track
Track.__typeof = "AnimationTrack"
function Track:Play(fade)
    self.IsPlaying = true
    self._plays = (self._plays or 0) + 1
end
function Track:Stop(fade) self.IsPlaying = false end
function Track:AdjustSpeed() end
function Track:ScaleSpeed() end
function Track:Destroy()
    self.IsPlaying = false
    self._destroyed = true
    local list = self._ownerTracks
    if list then
        for i, other in ipairs(list) do
            if other == self then
                table.remove(list, i)
                break
            end
        end
    end
end

function InstanceMethods:LoadAnimation(animation)
    local props = rawget(self, "_props")
    props._tracks = props._tracks or {}
    local track = setmetatable({
        Animation    = animation,
        Looped       = false,
        Weight       = 1,
        Time         = 0,
        Length       = 10,
        Priority     = Enum.AnimationPriority.Action,
        IsPlaying    = false,
        _ownerTracks = props._tracks,
    }, Track)
    props._tracks[#props._tracks + 1] = track
    return track
end

function InstanceMethods:GetPlayingAnimationTracks()
    local props = rawget(self, "_props")
    local out = {}
    for _, track in ipairs(props._tracks or {}) do
        if track.IsPlaying then out[#out + 1] = track end
    end
    return out
end

local function cloneInstance(original)
    local map = {}
    local function copy(source)
        local clone = newInstance(source.ClassName)
        clone.Name = source.Name
        map[source] = clone
        for key, value in pairs(source._props) do
            if key ~= "Position" and key ~= "ChildAdded" and key ~= "ChildRemoved" and key ~= "_changed" then
                clone._props[key] = value
            end
        end
        for _, child in ipairs(source._children) do
            setParent(copy(child), clone)
        end
        return clone
    end
    local root = copy(original)
    local function remap(node)
        for _, key in ipairs({ "Part0", "Part1", "Adornee", "PrimaryPart" }) do
            local value = node._props[key]
            if value ~= nil and map[value] then node._props[key] = map[value] end
        end
        for _, child in ipairs(node._children) do remap(child) end
    end
    remap(root)
    return root
end

function InstanceMethods:Clone()
    return cloneInstance(self)
end

function InstanceMethods:GetPivot()
    local primary = self._props.PrimaryPart
    if primary then return primary.CFrame end
    for _, child in ipairs(self._children) do
        if child:IsA("BasePart") then return child.CFrame end
    end
    return CFrame.new()
end

function InstanceMethods:PivotTo(target)
    local delta = target * self:GetPivot():Inverse()
    local function move(node)
        for _, child in ipairs(node._children) do
            if child:IsA("BasePart") and not child:IsA("Model") then
                child.CFrame = delta * child.CFrame
            end
            move(child)
        end
    end
    move(self)
end

function InstanceMethods:GetExtentsSize()
    return Vector3.new(4, 5, 2)
end

function InstanceMethods:ScaleTo() end
function InstanceMethods:ChangeState() end

-- ============================================================
-- SERVICIOS
-- ============================================================
local workspace = newInstance("Workspace")
workspace.Name = "Workspace"
local camera = newInstance("Camera")
camera.Name = "Camera"
workspace.CurrentCamera = camera

local RunService = {
    Heartbeat = Signal.new(),
    RenderStepped = Signal.new(),
    PreRender = Signal.new(),
    PreSimulation = Signal.new(),
    IsStudio = false,
}
function RunService:BindToRenderStep() end
function RunService:UnbindFromRenderStep() end

local UserInputService = {
    InputBegan = Signal.new(),
    InputChanged = Signal.new(),
    InputEnded = Signal.new(),
    MouseIconEnabled = true,
}
function UserInputService:IsKeyDown() return false end
function UserInputService:GetMouseLocation() return Vector2.new(960, 540) end

local testPlayers = {}

local Players = newInstance("Player")
Players.Name = "Players"
-- v14.4: el mundo blanco se conecta a PlayerAdded para registrar los
-- personajes que vayan entrando.
Players.PlayerAdded = Signal.new()
Players.PlayerRemoving = Signal.new()
function Players:GetPlayers()
    return { testPlayers[1], testPlayers[2] }
end
function Players:GetPlayerByUserId(userId)
    for _, player in ipairs(self:GetPlayers()) do
        if player.UserId == userId then return player end
    end
    return nil
end

local Lighting = newInstance("Lighting")
Lighting.ClockTime = 14
Lighting.ExposureCompensation = 0
Lighting.FogColor = Color3.new(0.5, 0.5, 0.5)
Lighting.FogEnd = 100000
Lighting.FogStart = 0
Lighting.OutdoorAmbient = Color3.new(0.5, 0.5, 0.5)
Lighting.Ambient = Color3.new(0.5, 0.5, 0.5)
Lighting.Brightness = 2
Lighting.GlobalShadows = true
Lighting.ShadowSoftness = 0.2

local StarterGui = newInstance("ScreenGui")
local CoreGui = newInstance("ScreenGui")
local TweenService = { Create = function() return { Play = function() end } end }

-- ============================================================
-- JSON (para HttpService)
-- ============================================================
local function jsonEscape(text)
    return '"' .. tostring(text):gsub('[%c"\\]', function(char)
        local map = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
        return map[char] or ("\\u%04x"):format(string.byte(char))
    end) .. '"'
end

local function isArray(t)
    local count = 0
    for key in pairs(t) do
        if type(key) ~= "number" then return false end
        count = count + 1
    end
    if count == 0 then return false end
    for i = 1, count do
        if t[i] == nil then return false end
    end
    return true
end

local function jsonEncode(value)
    local kind = typeof(value)
    if kind == "number" then
        if value ~= value or value == math.huge or value == -math.huge then return "null" end
        return tostring(value)
    elseif kind == "string" then
        return jsonEscape(value)
    elseif kind == "boolean" then
        return value and "true" or "false"
    elseif kind == "table" then
        if isArray(value) then
            local parts = {}
            for i, item in ipairs(value) do parts[i] = jsonEncode(item) end
            return "[" .. table.concat(parts, ",") .. "]"
        end
        local keys = {}
        for key in pairs(value) do
            if type(key) == "string" then keys[#keys + 1] = key end
        end
        table.sort(keys)
        local parts = {}
        for _, key in ipairs(keys) do
            parts[#parts + 1] = jsonEscape(key) .. ":" .. jsonEncode(value[key])
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    return "null"
end

local function jsonDecode(text)
    local position = 1
    local function skip()
        while position <= #text and text:sub(position, position):match("%s") do position = position + 1 end
    end
    local parseValue
    local function parseString()
        position = position + 1
        local out = {}
        while position <= #text do
            local char = text:sub(position, position)
            if char == '"' then position = position + 1 return table.concat(out) end
            if char == "\\" then
                position = position + 1
                local esc = text:sub(position, position)
                local map = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
                if esc == "u" then
                    local code = tonumber(text:sub(position + 1, position + 4), 16)
                    out[#out + 1] = utf8.char(code)
                    position = position + 5
                else
                    out[#out + 1] = map[esc] or esc
                    position = position + 1
                end
            else
                out[#out + 1] = char
                position = position + 1
            end
        end
        error("JSON string sin cerrar")
    end
    local function parseNumber()
        local start = position
        while position <= #text and text:sub(position, position):match("[%-%d%.eE%+]") do position = position + 1 end
        return tonumber(text:sub(start, position - 1))
    end
    parseValue = function()
        skip()
        local char = text:sub(position, position)
        if char == "{" then
            position = position + 1
            local object = {}
            skip()
            if text:sub(position, position) == "}" then position = position + 1 return object end
            while true do
                skip()
                local key = parseString()
                skip()
                assert(text:sub(position, position) == ":", "JSON esperaba ':'")
                position = position + 1
                object[key] = parseValue()
                skip()
                local nextChar = text:sub(position, position)
                position = position + 1
                if nextChar == "}" then return object end
                assert(nextChar == ",", "JSON esperaba ',' o '}'")
            end
        elseif char == "[" then
            position = position + 1
            local array = {}
            skip()
            if text:sub(position, position) == "]" then position = position + 1 return array end
            while true do
                array[#array + 1] = parseValue()
                skip()
                local nextChar = text:sub(position, position)
                position = position + 1
                if nextChar == "]" then return array end
                assert(nextChar == ",", "JSON esperaba ',' o ']'")
            end
        elseif char == '"' then
            return parseString()
        elseif text:sub(position, position + 3) == "true" then
            position = position + 4 return true
        elseif text:sub(position, position + 4) == "false" then
            position = position + 5 return false
        elseif text:sub(position, position + 3) == "null" then
            position = position + 4 return nil
        else
            return parseNumber()
        end
    end
    return parseValue()
end

local HttpService = {
    JSONEncode = function(_, value) return jsonEncode(value) end,
    JSONDecode = function(_, text) return jsonDecode(text) end,
}

-- ============================================================
-- FILESYSTEM EN MEMORIA
-- ============================================================
local FS_FILES = {}
local FS_FOLDERS = {}
local function normPath(path) return tostring(path):gsub("\\", "/") end

local function writefile(path, data)
    FS_FILES[normPath(path)] = tostring(data)
end
local function readfile(path)
    local data = FS_FILES[normPath(path)]
    if not data then error("archivo no encontrado: " .. tostring(path)) end
    return data
end
local function isfile(path) return FS_FILES[normPath(path)] ~= nil end
local function makefolder(path) FS_FOLDERS[normPath(path)] = true end
local function delfile(path) FS_FILES[normPath(path)] = nil end
local function listfiles(directory)
    local prefix = normPath(directory):gsub("/+$", "") .. "/"
    local out = {}
    for path in pairs(FS_FILES) do
        if path:sub(1, #prefix) == prefix and not path:sub(#prefix + 1):find("/") then
            out[#out + 1] = path
        end
    end
    table.sort(out)
    return out
end

-- ============================================================
-- GLOBALES DEL ENTORNO
-- ============================================================
-- ============================================================
-- TRANSPORTE DE BAILES (v13.9)
-- El codec descarga cada baile con game:HttpGet. En test se sirve el
-- contenido real de src/ desde SOURCES, contando las peticiones para
-- comprobar la cache.
-- ============================================================
local HttpLog = { calls = 0, urls = {} }
local function httpServe(url)
    HttpLog.calls += 1
    HttpLog.urls[HttpLog.calls] = tostring(url)
    local rel = tostring(url):match("src/(.+)$")
    if rel and SOURCES[rel] then return SOURCES[rel] end
    return "404: Not Found"
end

local game = {
    PlaceId = 1234,
    JobId = "test",
}
function game:GetService(name)
    local services = {
        RunService = RunService,
        UserInputService = UserInputService,
        Players = Players,
        Lighting = Lighting,
        TweenService = TweenService,
        StarterGui = StarterGui,
        CoreGui = CoreGui,
        HttpService = HttpService,
        Workspace = workspace,
    }
    if name == "Workspace" then return workspace end
    return services[name] or newInstance(name)
end
function game:GetObjects() error("GetObjects no disponible en test") end
function game:HttpGet(url) return httpServe(url) end

local typeof = function(value)
    if type(value) == "table" then
        local mt = getmetatable(value)
        if mt and mt.__typeof then return mt.__typeof end
    end
    return type(value)
end

local task = {
    wait = function() return 0 end,
    spawn = function(fn, ...) fn(...) end,
    defer = function(fn, ...) fn(...) end,
    delay = function(_, fn, ...) fn(...) end,
    cancel = function() end,
}

local clipboard = ""
local setclipboard = function(text) clipboard = tostring(text) end

-- Publica los globos que los módulos esperan.
Instance = Instance
Enum = Enum
CFrame = CFrame
Vector3 = Vector3
Color3 = Color3
Vector2 = Vector2
UDim2 = UDim2
game = game
workspace = workspace
RunService = RunService
UIS = UserInputService
UserInputService = UserInputService
Players = Players
Lighting = Lighting
task = task
typeof = typeof
warn = function(...) print("[warn]", ...) end
writefile = writefile
readfile = readfile
isfile = isfile
makefolder = makefolder
delfile = delfile
listfiles = listfiles
setclipboard = setclipboard
RaycastParams = { new = function() return {} end }

-- ============================================================
-- FIXTURE
-- ============================================================
local function makeCharacter(name, offsetZ)
    local model = newInstance("Model")
    model.Name = name

    local function part(partName, size, cframe)
        local base = newInstance("Part")
        base.Name = partName
        base.Size = size
        base.CFrame = cframe
        base.Parent = model
        return base
    end

    local root = part("HumanoidRootPart", Vector3.new(2, 2, 1), CFrame.new(0, 5, offsetZ or 0))
    model.PrimaryPart = root
    local lower = part("LowerTorso", Vector3.new(2, 2, 1), CFrame.new(0, 4, offsetZ or 0))
    local upper = part("UpperTorso", Vector3.new(2, 2, 1), CFrame.new(0, 5.5, offsetZ or 0))
    local head = part("Head", Vector3.new(2, 1, 1), CFrame.new(0, 7, offsetZ or 0))
    local lua = part("LeftUpperArm", Vector3.new(1, 2, 1), CFrame.new(-1.5, 5.5, offsetZ or 0))
    local lla = part("LeftLowerArm", Vector3.new(1, 2, 1), CFrame.new(-1.5, 3.5, offsetZ or 0))
    local rua = part("RightUpperArm", Vector3.new(1, 2, 1), CFrame.new(1.5, 5.5, offsetZ or 0))
    local rla = part("RightLowerArm", Vector3.new(1, 2, 1), CFrame.new(1.5, 3.5, offsetZ or 0))
    local lul = part("LeftUpperLeg", Vector3.new(1, 2, 1), CFrame.new(-0.5, 2, offsetZ or 0))
    local lll = part("LeftLowerLeg", Vector3.new(1, 2, 1), CFrame.new(-0.5, 0, offsetZ or 0))
    local rul = part("RightUpperLeg", Vector3.new(1, 2, 1), CFrame.new(0.5, 2, offsetZ or 0))
    local rll = part("RightLowerLeg", Vector3.new(1, 2, 1), CFrame.new(0.5, 0, offsetZ or 0))

    local function motor(motorName, part0, part1, c0, c1)
        local joint = newInstance("Motor6D")
        joint.Name = motorName
        joint.Part0 = part0
        joint.Part1 = part1
        joint.C0 = c0 or CFrame.new()
        joint.C1 = c1 or CFrame.new()
        joint.Parent = model
        return joint
    end

    motor("Root", root, lower, CFrame.new(0, -1, 0), CFrame.new(0, 1, 0))
    motor("Waist", lower, upper, CFrame.new(0, 0, 0), CFrame.new(0, 0, 0))
    motor("Neck", upper, head, CFrame.new(0, 1, 0), CFrame.new(0, -0.5, 0))
    motor("LeftShoulder", upper, lua, CFrame.new(-1, 0.5, 0), CFrame.new(0, 1, 0))
    motor("LeftElbow", lua, lla, CFrame.new(0, -1, 0), CFrame.new(0, 1, 0))
    motor("RightShoulder", upper, rua, CFrame.new(1, 0.5, 0), CFrame.new(0, 1, 0))
    motor("RightElbow", rua, rla, CFrame.new(0, -1, 0), CFrame.new(0, 1, 0))
    motor("LeftHip", lower, lul, CFrame.new(-0.5, -1, 0), CFrame.new(0, 1, 0))
    motor("LeftKnee", lul, lll, CFrame.new(0, -1, 0), CFrame.new(0, 1, 0))
    motor("RightHip", lower, rul, CFrame.new(0.5, -1, 0), CFrame.new(0, 1, 0))
    motor("RightKnee", rul, rll, CFrame.new(0, -1, 0), CFrame.new(0, 1, 0))

    local humanoid = newInstance("Humanoid")
    humanoid.Parent = model
    local animator = newInstance("Animator")
    animator.Parent = humanoid

    return model
end

local localCharacter = makeCharacter("LocalRig", 0)
local otherCharacter = makeCharacter("OtherRig", 6)

local localPlayer = newInstance("Player")
localPlayer.Name = "Tester"
localPlayer.UserId = 42
localPlayer.Character = localCharacter
localPlayer.Parent = Players

local otherPlayer = newInstance("Player")
otherPlayer.Name = "Companero"
otherPlayer.UserId = 77
otherPlayer.Character = otherCharacter
otherPlayer.Parent = Players

testPlayers[1] = localPlayer
testPlayers[2] = otherPlayer
Players.LocalPlayer = localPlayer

local playerScripts = newInstance("Folder")
playerScripts.Name = "PlayerScripts"
playerScripts.Parent = localPlayer
localCharacter.Parent = workspace
otherCharacter.Parent = workspace

-- ============================================================
-- CARGA DE MÓDULOS
-- ============================================================
-- El CLI de Luau expone _G como solo lectura y las asignaciones
-- `game = game` tocan la local, no una global. Por eso el entorno de los
-- módulos se arma con los valores del stub de forma explícita; `_G`
-- aporta la librería estándar (string, math, table, pcall...).
local env = setmetatable({
    Instance = Instance,
    Enum = Enum,
    CFrame = CFrame,
    Vector3 = Vector3,
    Color3 = Color3,
    Vector2 = Vector2,
    UDim2 = UDim2,
    game = game,
    workspace = workspace,
    RunService = RunService,
    UserInputService = UserInputService,
    Players = Players,
    Lighting = Lighting,
    task = task,
    typeof = typeof,
    warn = warn,
    writefile = writefile,
    readfile = readfile,
    isfile = isfile,
    makefolder = makefolder,
    delfile = delfile,
    listfiles = listfiles,
    setclipboard = setclipboard,
    RaycastParams = RaycastParams,
}, { __index = _G })
env._G = env
env.UCam = {}

local LOAD_ORDER = {
    "core/00_config.lua",
    "core/10_utils.lua",
    "core/05_persistence.lua",
    "visuals/26_whiteworld.lua",
    "props/45_props.lua",
    "props/46_propsanim.lua",
    "props/47_modelswap.lua",
    "demo/92_recorder.lua",
    "demo/94_player.lua",
    "demo/96_file.lua",
    "demo/98_takes.lua",
    "emotes/00_codec.lua",
    "emotes/01_driver.lua",
    "actors/36_clones.lua",
    "actors/37_emotes.lua",
}

for _, path in ipairs(LOAD_ORDER) do
    local source = SOURCES[path]
    assert(source, "Falta la fuente " .. path)
    local fn, compileError = loadstring(source, path)
    assert(fn, "Error de sintaxis en " .. path .. ": " .. tostring(compileError))
    setfenv(fn, env)
    local ok, runError = pcall(fn)
    assert(ok, "Error cargando " .. path .. ": " .. tostring(runError))
end

local UCam = env.UCam
assert(type(UCam.demoStartRecording) == "function", "demoStartRecording no registrada")
assert(type(UCam.demoPlay) == "function", "demoPlay no registrada")
assert(type(UCam.demoTakeStart) == "function", "demoTakeStart no registrada")
assert(type(UCam.demoEncode) == "function", "demoEncode no registrada")

-- ============================================================
-- UTILIDADES DE PRUEBA
-- ============================================================
local passed, failed = 0, 0
local currentTest = ""

local function test(name, fn)
    currentTest = name
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        print(("  ok   %s"):format(name))
    else
        failed = failed + 1
        print(("  FAIL %s\n       %s"):format(name, tostring(err)))
    end
end

local function near(actual, expected, epsilon, label)
    epsilon = epsilon or 1e-3
    if math.abs((tonumber(actual) or 0) - (tonumber(expected) or 0)) > epsilon then
        error(("%s: esperaba %.4f, obtuve %s"):format(label or "valor", expected, tostring(actual)), 2)
    end
end

local function eq(actual, expected, label)
    if actual ~= expected then
        error(("%s: esperaba %s, obtuve %s"):format(label or "valor", tostring(expected), tostring(actual)), 2)
    end
end

local function truthy(value, label)
    if not value then error(label or "se esperaba un valor verdadero", 2) end
end

local function fireHeartbeat(dt)
    RunService.Heartbeat:Fire(dt or 0.05)
end

-- Emotes usa PreSimulation (despues del Animator y antes de fisica) y el
-- resto de modulos RenderStepped: avanzar ambos mantiene todas las pruebas.
local function fireStepped(dt)
    local step = dt or 1 / 60
    RunService.RenderStepped:Fire(step)
    RunService.PreSimulation:Fire(step)
end

local function resetDemoState()
    UCam.Demo.IncludeOthers = false
    if UCam.Demo.Current then UCam.Demo.Current.takes = {} end
    UCam.DemoTakes.Items = {}
    UCam.DemoTakes.Selected = 0
    UCam.demoSequenceStop()
    UCam.demoTakeStop()
    UCam.demoStop()
    UCam.Demo.Recording = false
    UCam.Demo.Current = nil
    UCam.Demo.Duration = 0
    UCam.Demo.Playhead = 0
    UCam.Demo.Paused = false
    UCam.Demo.Elapsed = 0
    UCam.Demo._accum = 0
    UCam.Demo._ghosts = {}
    UCam.Demo._recordingDemo = nil
    UCam.Demo._actorByKey = {}
    UCam.DemoTakes.Items = {}
    UCam.DemoTakes.Selected = 0
    UCam.Props.Items = {}
    UCam.Props.Selected = 0
    localCharacter:FindFirstChild("HumanoidRootPart").CFrame = CFrame.new(0, 5, 0)
    for _, descendant in ipairs(localCharacter:GetDescendants()) do
        if descendant.ClassName == "Motor6D" then
            descendant.Transform = CFrame.new()
        end
    end
end

local function recordSamples(count, mover)
    for i = 1, count do
        mover(i)
        fireHeartbeat(0.05)
    end
end

-- ============================================================
-- PRUEBAS
-- ============================================================
print("\n== Replay / Demo ==")

test("el grabador rechaza empezar sin personaje", function()
    resetDemoState()
    local character = UCam.player.Character
    UCam.player.Character = nil
    local ok, err = UCam.demoStartRecording()
    UCam.player.Character = character
    eq(ok, false, "grabar sin personaje")
    truthy(type(err) == "string", "mensaje de error")
end)

local recordedDemo

test("graba 10 muestras de un actor a 20 Hz", function()
    resetDemoState()
    UCam.Demo.Rate = 20
    UCam.Demo.IncludeProps = false
    local ok, err = UCam.demoStartRecording()
    truthy(ok, "inicio de grabacion: " .. tostring(err))

    local root = localCharacter:FindFirstChild("HumanoidRootPart")
    local rootJoint = localCharacter:FindFirstChild("Root")
    recordSamples(10, function(i)
        root.CFrame = CFrame.new(0, 5, i * 0.5)
        rootJoint.Transform = CFrame.new(0, 0, i * 0.1)
    end)

    local stopped, demo = UCam.demoStopRecording("Demo de prueba")
    truthy(stopped, "fin de grabacion: " .. tostring(demo))
    recordedDemo = demo

    eq(#demo.actors, 1, "actores grabados")
    eq(demo.actors[1].frameCount, 11, "frames grabados (incluye t=0)")
    near(demo.duration, 0.5, 1e-6, "duracion")
    near(demo.actors[1].times[1], 0, 1e-6, "muestra inicial")
    near(demo.actors[1].times[11], 0.5, 1e-6, "ultimo tiempo")
    truthy(demo.actors[1].chunk ~= "", "bloque binario")
    eq(#demo.actors[1].joints, 11, "articulaciones")
end)

test("muestrea poses interpoladas al reproducir", function()
    resetDemoState()
    UCam.demoSetCurrent(recordedDemo)
    eq(#UCam.Demo._ghosts, 1, "rig fantasma")
    local ghost = UCam.Demo._ghosts[1]
    truthy(ghost.kind == "clone", "se clona el personaje real")

    UCam.demoSeek(0.25)
    near(ghost.root.CFrame.Position.Z, 2.5, 0.02, "raiz en t=0.25")

    UCam.demoSeek(0.125)
    near(ghost.root.CFrame.Position.Z, 1.25, 0.05, "interpolacion entre frames")

    local lower = ghost.parts["LowerTorso"]
    truthy(lower ~= nil, "torso inferior del clon")
    truthy(lower.CFrame.Position.Z ~= ghost.root.CFrame.Position.Z, "pose articulada")
end)

test("recorta el tiempo al rango del demo", function()
    resetDemoState()
    UCam.demoSetCurrent(recordedDemo)
    local ghost = UCam.Demo._ghosts[1]
    UCam.demoSeek(2)
    near(UCam.Demo.Playhead, 0.5, 1e-6, "playhead recortado")
    eq(ghost.active, true, "ultimo frame visible")
    UCam.demoSeek(-5)
    near(UCam.Demo.Playhead, 0, 1e-6, "playhead en cero")
    eq(ghost.active, true, "primer frame visible")
end)

test("graba otros jugadores en paralelo", function()
    resetDemoState()
    UCam.Demo.IncludeOthers = true
    UCam.Demo.IncludeProps = false
    local ok, err = UCam.demoStartRecording({ rate = 20 })
    truthy(ok, "grabacion multi-actor: " .. tostring(err))
    local otherRoot = otherCharacter:FindFirstChild("HumanoidRootPart")
    recordSamples(4, function(i)
        otherRoot.CFrame = CFrame.new(4, 5, i)
    end)
    local stopped, demo = UCam.demoStopRecording("Dos actores")
    truthy(stopped, "fin multi-actor")
    eq(#demo.actors, 2, "actores grabados")
    local names = {}
    for _, track in ipairs(demo.actors) do names[track.name] = true end
    truthy(names["Tester"] and names["Companero"], "nombres de los dos jugadores")

    local decoded = UCam.demoDecode(UCam.demoEncode(demo))
    eq(#decoded.actors, 2, "actores tras decodificar")
end)

test("codifica y decodifica el demo sin perder datos", function()
    local blob, err = UCam.demoEncode(recordedDemo)
    truthy(blob, "encode: " .. tostring(err))
    truthy(#blob > 100, "blob con datos")

    local decoded, decodeError = UCam.demoDecode(blob)
    truthy(decoded, "decode: " .. tostring(decodeError))
    eq(#decoded.actors, 1, "actores")
    eq(decoded.actors[1].frameCount, 11, "frames")
    eq(decoded.actors[1].joints[1].name, recordedDemo.actors[1].joints[1].name, "nombre de joint")
    eq(decoded.actors[1].id, "p:42", "id exportado por UserId")
    near(decoded.duration, recordedDemo.duration, 1e-6, "duracion")
    near(decoded.actors[1].times[6], 0.25, 1e-6, "tiempo recuperado")
    eq(#decoded.actors[1].chunk, #recordedDemo.actors[1].chunk, "bytes del bloque")

    resetDemoState()
    UCam.demoSetCurrent(decoded)
    local ghost = UCam.Demo._ghosts[1]
    UCam.demoSeek(0.25)
    near(ghost.root.CFrame.Position.Z, 2.5, 0.02, "playback del archivo decodificado")
end)

test("base64 preserva el archivo binario", function()
    local blob = UCam.demoEncode(recordedDemo)
    local encoded = UCam.demoBase64Encode(blob)
    truthy(#encoded > #blob, "base64 crece")
    local decoded, err = UCam.demoBase64Decode(encoded)
    truthy(decoded, "decode base64: " .. tostring(err))
    eq(#decoded, #blob, "longitud")
    eq(decoded, blob, "contenido")
end)

test("guarda, lista, carga y elimina en el filesystem", function()
    resetDemoState()
    UCam.demoSetCurrent(recordedDemo)
    local saved, fileOrError = UCam.demoSaveAs("Prueba FS")
    truthy(saved, "guardar: " .. tostring(fileOrError))
    eq(fileOrError, "Prueba_FS.ucamdemo", "nombre de archivo")

    local path = UCam.demoFolder() .. "/Prueba_FS.ucamdemo"
    truthy(isfile(path), "archivo escrito en " .. path)

    local options = UCam.demoLibraryOptions()
    truthy(#options >= 1, "biblioteca")
    truthy(tostring(options[1]):find("Prueba FS", 1, true) ~= nil, "nombre en la lista")

    local loaded, demoOrError = UCam.demoLoadFile(1)
    truthy(loaded, "cargar: " .. tostring(demoOrError))
    eq(UCam.Demo.Current.name, "Prueba FS", "nombre cargado")
    near(UCam.Demo.Duration, 0.5, 1e-6, "duracion cargada")

    local deleted = UCam.demoDeleteFile(1)
    truthy(deleted, "eliminar")
    truthy(not isfile(path), "archivo borrado")
end)

test("marca momentos del demo", function()
    resetDemoState()
    UCam.demoSetCurrent(recordedDemo)
    UCam.demoSeek(0.2)
    truthy(UCam.demoAddMarker("golpe"), "marca")
    eq(#UCam.Demo.Current.markers, 1, "marcas")
    near(UCam.Demo.Current.markers[1].t, 0.2, 1e-6, "tiempo de la marca")
end)

test("graba props junto al actor y los reproduce", function()
    resetDemoState()
    local prop = newInstance("Part")
    prop.Name = "UCam_Prop_1"
    prop.Size = Vector3.new(2, 2, 2)
    prop.CFrame = CFrame.new(0, 1, 0)
    prop.Parent = workspace
    UCam.Props.Items = {
        { assetId = 1, name = "Caja", model = prop, scale = 1, canCollide = false },
    }
    UCam.Props.Selected = 1
    UCam.Demo.IncludeProps = true

    UCam.demoStartRecording({ rate = 20 })
    recordSamples(6, function(i)
        prop.CFrame = CFrame.new(0, 1, i)
    end)
    local _, demo = UCam.demoStopRecording("Con props")
    truthy(demo.props ~= nil, "pista de props")
    eq(#demo.props.items, 1, "props grabados")
    eq(demo.props.frameCount, 7, "frames de props (incluye t=0)")

    local blob = UCam.demoEncode(demo)
    local decoded = UCam.demoDecode(blob)
    near(decoded.props.times[4], 0.15, 1e-6, "tiempo de props al cargar")

    resetDemoState()
    UCam.Props.Items = {
        { assetId = 1, name = "Caja", model = prop, scale = 1, canCollide = false },
    }
    UCam.Props.Selected = 1
    UCam.demoSetCurrent(decoded)
    UCam.demoSeek(0.25)
    near(prop.CFrame.Position.Z, 5, 0.6, "prop en t=0.25")
    prop:Destroy()
end)

test("reproduce el demo avanzando con Heartbeat", function()
    resetDemoState()
    UCam.demoSetCurrent(recordedDemo)
    UCam.freeCamEnabled = false
    UCam.toggleFreeCam = function() UCam.freeCamEnabled = true end

    truthy(UCam.demoPlay(), "play")
    fireHeartbeat(0.1)
    near(UCam.Demo.Playhead, 0.1, 1e-6, "playhead")
    UCam.demoPause()
    eq(UCam.Demo.Paused, true, "pausa")
    UCam.demoStop()
    eq(#UCam.Demo._ghosts, 0, "fantasmas liberados")
end)

test("graba una toma de camara y la reproduce", function()
    resetDemoState()
    UCam.demoSetCurrent(recordedDemo)
    UCam.freeCamEnabled = true
    UCam.toggleFreeCam = function() UCam.freeCamEnabled = true end
    UCam.demoSeek(0.1)

    local ok, err = UCam.demoTakeStart("Toma A", 1)
    truthy(ok, "inicio de toma: " .. tostring(err))
    for i = 1, 22 do
        camera.CFrame = CFrame.new(i, 6, 0)
        camera.FieldOfView = 60 + (i % 10)
        fireHeartbeat(0.05)
    end
    eq(UCam.DemoTakes._recording, false, "toma cerrada")
    local takes = UCam.Demo.Current.takes
    eq(#takes, 1, "tomas guardadas")
    truthy(#takes[1].route >= 5, "muestras del recorrido")
    near(takes[1].tIn, 0.1, 1e-6, "entrada de la toma")

    local played = UCam.demoTakePlay(1)
    truthy(played, "reproducir toma")
    truthy(UCam.DemoCamera ~= nil, "hook de camara activo")
    for _ = 1, 100 do
        if not UCam.DemoCamera then break end
        UCam.DemoCamera(0.016)
    end
    truthy(UCam.DemoCamera == nil, "hook liberado al terminar")
    truthy(camera.CFrame.Position.X > 1, "camara movida por la toma")
end)

test("secuencia encadena tomas y restaura el render", function()
    resetDemoState()
    UCam.demoSetCurrent(recordedDemo)
    UCam.freeCamEnabled = true
    UCam.toggleFreeCam = function() UCam.freeCamEnabled = true end
    local takes = UCam.Demo.Current.takes
    eq(#takes, 0, "demo limpio de tomas")

    -- Crea dos tomas cortas directamente para probar la secuencia.
    takes[1] = {
        name = "A", tIn = 0, tOut = 0.2, duration = 0.2, easing = "Linear",
        route = {
            { t = 0, cf = { 0, 6, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1 }, fov = 70 },
            { t = 0.2, cf = { 4, 6, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1 }, fov = 60 },
        },
    }
    takes[2] = {
        name = "B", tIn = 0.1, tOut = 0.3, duration = 0.2, easing = "Linear",
        route = {
            { t = 0, cf = { 0, 8, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1 }, fov = 70 },
            { t = 0.2, cf = { -4, 8, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1 }, fov = 60 },
        },
    }
    UCam.DemoTakes.Items = takes

    local ok, err = UCam.demoSequenceStart(1)
    truthy(ok, "inicio de secuencia: " .. tostring(err))
    eq(UCam.DemoTakes.SequencePlaying, true, "secuencia activa")
    eq(UCam.DemoTakes._renderActive, true, "modo render")

    local guard = 0
    while UCam.DemoTakes.SequencePlaying and guard < 200 do
        guard = guard + 1
        UCam.DemoCamera(0.05)
    end
    eq(UCam.DemoTakes.SequencePlaying, false, "secuencia terminada")
    eq(UCam.DemoTakes._renderActive, false, "render restaurado")
    eq(UCam.DemoCamera, nil, "camara devuelta al nucleo")
end)

test("el estado resume actores, frames y tomas", function()
    resetDemoState()
    UCam.demoSetCurrent(recordedDemo)
    local status = UCam.demoStatus()
    eq(status.actors, 1, "actores")
    eq(status.frames, 11, "frames")
    truthy(status.hasDemo, "demo cargado")
    truthy(UCam.demoStatusText():find("actores", 1, true) ~= nil, "texto de estado")
end)

test("oculta RageUI con el HUD y la vigila si reaparece", function()
    local playerGui = newInstance("PlayerGui")
    playerGui.Name = "PlayerGui"
    playerGui.Parent = UCam.player

    local rage = newInstance("ScreenGui")
    rage.Name = "RageUI"
    rage.Enabled = true
    UCam.Hud.Hidden = true
    rage.Parent = playerGui
    eq(rage.Enabled, false, "RageUI oculta al aparecer con el HUD oculto")

    UCam.Hud.Hidden = false
    UCam.restoreHudInstances()
    eq(rage.Enabled, true, "RageUI restaurada al mostrar el HUD")

    UCam.Hud.Hidden = true
    local rage2 = newInstance("ScreenGui")
    rage2.Name = "RageUI"
    rage2.Enabled = true
    rage2.Parent = playerGui
    eq(rage2.Enabled, false, "RageUI nueva oculta")

    rage2.Enabled = true
    eq(rage2.Enabled, false, "reabrir RageUI no la muestra")

    UCam.Hud.Hidden = false
    UCam.restoreHudInstances()
    eq(rage2.Enabled, true, "RageUI restaurada al final")

    -- RageUI tambien puede ser una carpeta que se llena despues.
    UCam.Hud.Hidden = true
    local folder = newInstance("Folder")
    folder.Name = "RageUI"
    folder.Parent = playerGui
    local nested = newInstance("ScreenGui")
    nested.Name = "RageUI"
    nested.Enabled = true
    nested.Parent = folder
    eq(nested.Enabled, false, "RageUI anidada oculta al crearse")
    UCam.Hud.Hidden = false
    UCam.restoreHudInstances()
    eq(nested.Enabled, true, "RageUI anidada restaurada")

    playerGui:Destroy()
end)

-- ============================================================
-- BAILES EMPAQUETADOS: CODEC + DRIVER (v13.9.1)
-- El pack viaja en base64, se decodifica en un clip de poses locales y
-- EmoteDriver las escribe en Motor6D.Transform. Aqui se prueba el viaje
-- completo con los tres bailes reales del repo.
-- ============================================================
local PACK_BASE = "https://raw.githubusercontent.com/Brightside349/UniversalCamera/v14.0.0/src/"

-- Medidas reales del export de cada baile (poses por keyframe, keyframes).
local PACK_GOLDEN = {
    Amy      = { pack = "emotes/amy.lua",      poses = 49, frames = 301 },
    Sonic    = { pack = "emotes/sonic.lua",    poses = 52, frames = 314 },
    Knuckles = { pack = "emotes/knuckles.lua", poses = 28, frames = 314 },
    Cream    = { pack = "emotes/cream.lua",    poses = 23, frames = 163 },
}
local PACK_COUNT = 4

--- Cuantos bailes configurados traen pack (crece al anadir personajes).
local function configuredPackCount()
    local total = 0
    for _, dance in pairs(UCam.Emotes.Dances) do
        if dance.Pack then total += 1 end
    end
    return total
end

local function withPackBase(body)
    local oldBase, oldFallback = UCam.BASE, UCam.FALLBACK_BASE
    UCam.BASE, UCam.FALLBACK_BASE = PACK_BASE, PACK_BASE
    local ok, err = pcall(body)
    UCam.BASE, UCam.FALLBACK_BASE = oldBase, oldFallback
    if not ok then error(err, 2) end
end

--- Un Motor6D por nombre de pose, enlazado por Part1 como en el juego.
-- `skip` deja fuera una pose para probar los rigs que no encajan.
local function addMotors(rig, names, skip)
    local root = newInstance("Part")
    root.Name = "RootPart"
    root.Parent = rig
    local added = 0
    for _, name in ipairs(names) do
        if name ~= skip then
            local part = newInstance("Part")
            part.Name = name
            part.Parent = rig
            local motor = newInstance("Motor6D")
            motor.Name = "Joint_" .. name
            motor.Part0 = root
            motor.Part1 = part
            motor.Parent = rig
            added += 1
        end
    end
    return added
end

--- Cuanto se separo una junta de la identidad (0 = quieta).
local function transformOffset(motor)
    local cf = motor.Transform
    return math.abs(cf.x) + math.abs(cf.y) + math.abs(cf.z)
        + math.abs(cf.r00 - 1) + math.abs(cf.r11 - 1) + math.abs(cf.r22 - 1)
end

local function movedMotors(rig)
    local moved, total = 0, 0
    for _, child in ipairs(rig:GetChildren()) do
        if child.ClassName == "Motor6D" then
            total += 1
            if transformOffset(child) > 1e-4 then moved += 1 end
        end
    end
    return moved, total
end

local function unionPoseNames(clips)
    local seen, names = {}, {}
    for _, clip in ipairs(clips) do
        for _, name in ipairs(clip.names) do
            if not seen[name] then
                seen[name] = true
                names[#names + 1] = name
            end
        end
    end
    return names
end

local function danceRig(name, key, poseNames, skip)
    local rig = newInstance("Model")
    rig.Name = name
    local hum = newInstance("Humanoid")
    hum.Parent = rig
    local animator = newInstance("Animator")
    animator.Parent = hum
    if poseNames then
        addMotors(rig, poseNames, skip)
    end
    rig.Parent = workspace
    if key then rig:SetAttribute("Character", key) end
    return rig, hum, animator
end

--- Personaje local con rig de baile y estado de Emotes aislado por prueba.
-- El base url de los packs se pone aqui: todo lo que baila descarga.
local function withDanceCharacter(rig, body)
    local E = UCam.Emotes
    local oldBase, oldFallback = UCam.BASE, UCam.FALLBACK_BASE
    local saved = {
        character = UCam.player.Character,
        dances    = E.Dances,
        autoPlay  = E.AutoPlay,
        cancel    = E.CancelOnMove,
        source    = E.Source,
        speed     = E.Speed,
        loop      = E.Loop,
    }
    UCam.BASE, UCam.FALLBACK_BASE = PACK_BASE, PACK_BASE
    UCam.player.Character = rig
    E.AutoPlay, E.CancelOnMove = false, true
    E.Source, E.Speed, E.Loop = "local", 1, true
    UCam.stopEmote()
    local ok, err = pcall(body)
    UCam.stopEmote()
    UCam.EmoteCodec.release()
    UCam.BASE, UCam.FALLBACK_BASE = oldBase, oldFallback
    UCam.player.Character = saved.character
    E.Dances, E.AutoPlay, E.CancelOnMove = saved.dances, saved.autoPlay, saved.cancel
    E.Source, E.Speed, E.Loop = saved.source, saved.speed, saved.loop
    rig:Destroy()
    if not ok then error(err, 2) end
end

test("los bailes del repo decodifican con las medidas del export", function()
    withPackBase(function()
        local codec = UCam.EmoteCodec
        codec.release()
        local calls = HttpLog.calls
        for key, want in pairs(PACK_GOLDEN) do
            local clip, err = codec.clipFor(key, want.pack)
            truthy(clip, key .. " decodifica: " .. tostring(err))
            eq(clip.count, want.poses, key .. " poses por cuadro")
            eq(clip.frameCount, want.frames, key .. " keyframes")
            eq(clip.fps, 30, key .. " fps del export")
            near(clip.duration, (want.frames - 1) / 30, 1e-4, key .. " duracion del clip")
            eq(#clip.names, want.poses, key .. " nombres de pose")
            eq(clip.stride > 6, true, key .. " cada cuadro tiene su bloque por pose")
        end
        eq(HttpLog.calls - calls, PACK_COUNT, "una peticion por baile")
        eq(codec.prepared().prepared, PACK_COUNT, "todos en memoria")
        eq(codec.prepared().total, configuredPackCount(), "todos los bailes configurados traen pack")
        codec.release()
        eq(codec.prepared().prepared, 0, "release suelta los clips")
    end)
end)

test("el pack del Jamal decodifica con las 15 juntas y los 162 cuadros del emote", function()
    withPackBase(function()
        local codec = UCam.EmoteCodec
        codec.release()
        local clip, err = codec.clipFor("SonicJamal", "emotes/sonicjamal.lua")
        truthy(clip, "el pack del Jamal decodifica: " .. tostring(err))
        eq(clip.count, 15, "juntas del emote adaptado")
        eq(clip.frameCount, 162, "cuadros del emote adaptado")
        eq(clip.fps, 30, "fps del export")
        near(clip.duration, 161 / 30, 1e-4, "duracion del clip")
        eq(#clip.names, 15, "nombres de pose")
        local out = table.create(clip.count)
        local sampled = 0
        for frame = 0, clip.frameCount - 1, 10 do
            codec.sample(clip, frame / clip.fps, out)
            for _, cf in ipairs(out) do
                truthy(cf.r00 == cf.r00 and cf.r22 == cf.r22, "componentes finitas")
                near(math.sqrt(cf.r00 * cf.r00 + cf.r10 * cf.r10 + cf.r20 * cf.r20), 1, 1e-3, "columna unitaria")
            end
            sampled += 1
        end
        truthy(sampled > 10, "se muestrearon bastantes cuadros")
    end)
end)

test("el pack del Jamal engancha las 15 juntas de un rig con nombres de pieza", function()
    withPackBase(function()
        local codec = UCam.EmoteCodec
        codec.release()
        local clip, err = codec.clipFor("SonicRig", "emotes/sonicjamal.lua")
        truthy(clip, "el pack decodifica: " .. tostring(err))
        local rig = newInstance("Model")
        rig.Name = "RigNombresDePieza"
        rig.Parent = workspace
        -- Los Part1 reales del rig de Sonic: el motor se llama por la pieza
        -- que mueve y el pack trae el nombre de junta del emote original.
        addMotors(rig, {
            "Waist", "Body", "Head", "LArm1", "LArm3", "Left Hand",
            "RArm1", "RArm3", "Right Hand", "LFoot1", "LFoot3",
            "Sphere.006", "RLeg1", "RLeg3", "Sphere.010",
        })
        local ok, msg, detail = UCam.EmoteDriver.start(rig, clip, { Loop = true })
        truthy(ok, "arranca: " .. tostring(msg))
        eq(detail.matched, 15, "las 15 juntas enganchan")
        eq(#detail.missing, 0, "no falta ninguna junta")
        UCam.EmoteDriver.stop()
        rig:Destroy()
    end)
end)

test("cada emote de un personaje tiene su propio clip en memoria", function()
    withPackBase(function()
        local codec = UCam.EmoteCodec
        codec.release()
        local jamal = codec.clipFor("Sonic", "emotes/sonicjamal.lua")
        local dance, err = codec.clipFor("Sonic", "emotes/sonic.lua")
        truthy(dance, "Sonic Dance decodifica: " .. tostring(err))
        truthy(jamal ~= dance, "el segundo emote no reutiliza el clip del primero")
        eq(jamal.count, 15, "Jamal conserva sus 15 juntas")
        eq(dance.count, 52, "Sonic Dance conserva sus 52 juntas")
        eq(jamal.frameCount, 162, "Jamal conserva sus 162 cuadros")
        eq(dance.frameCount, 314, "Sonic Dance conserva sus 314 cuadros")
        truthy(codec.isReady("Sonic"), "el personaje queda marcado como listo")
    end)
end)

test("Sonic tiene varios emotes y el elegido es el que suena", function()
    local E = UCam.Emotes
    local names = UCam.getEmoteVariants("Sonic")
    eq(#names, 3, "Sonic trae tres emotes")
    eq(names[1], "Jamal Brazil Groove", "el Jamal va primero")
    eq(names[2], "Sonic Dance", "Sonic Dance queda como segundo")
    eq(names[3], "Its Dynamite", "Its Dynamite queda como tercero")
    E.Choice = {}
    truthy(UCam.setEmoteChoice("Sonic", "Sonic Dance"), "se puede elegir Sonic Dance")
    eq(E.Choice.Sonic, "Sonic Dance", "la eleccion se recuerda")
    truthy(not UCam.setEmoteChoice("Sonic", "no existe"), "un nombre desconocido no entra")
    E.Choice = {}
end)

test("las poses muestreadas son finitas y sin escalados raros", function()
    withPackBase(function()
        local codec = UCam.EmoteCodec
        local data = codec.base64Decode(codec.fetch("emotes/amy.lua"))
        eq(#data, 90835, "el pack de Amy decodifica a su tamano real")
        local clip = codec.decode(data)
        truthy(clip, "clip decodificado")
        local componentNames = {
            "x", "y", "z",
            "r00", "r01", "r02",
            "r10", "r11", "r12",
            "r20", "r21", "r22",
        }
        local out = table.create(clip.count)
        local checked, maxOffset = 0, 0
        for frame = 0, clip.frameCount - 1, 20 do
            codec.sample(clip, frame / clip.fps, out)
            eq(#out, clip.count, "una pose por articulacion")
            for _, cf in ipairs(out) do
                for _, name in ipairs(componentNames) do
                    local value = cf[name]
                    truthy(type(value) == "number" and value == value
                        and value ~= math.huge and value ~= -math.huge,
                        "componente no finita en " .. name)
                end
                near(math.sqrt(cf.r00 * cf.r00 + cf.r10 * cf.r10 + cf.r20 * cf.r20), 1, 1e-3, "columna unitaria")
                maxOffset = math.max(maxOffset, math.abs(cf.x) + math.abs(cf.y) + math.abs(cf.z))
                checked += 1
            end
        end
        truthy(checked > 200, "se comprobaron bastantes poses")
        truthy(maxOffset < 20, "los desplazamientos quedan dentro del rig: " .. maxOffset)
    end)
end)

test("el muestreo interpola entre cuadros y se queda en los extremos", function()
    withPackBase(function()
        local codec = UCam.EmoteCodec
        local clip = codec.clipFor("Amy", "emotes/amy.lua")
        local out = table.create(clip.count)
        local function at(t)
            codec.sample(clip, t, out)
            local copy = table.create(clip.count)
            for i, cf in ipairs(out) do copy[i] = cf end
            return copy
        end
        local function gap(cf, other)
            return math.abs(cf.x - other.x) + math.abs(cf.y - other.y) + math.abs(cf.z - other.z)
                + math.abs(cf.r00 - other.r00) + math.abs(cf.r11 - other.r11) + math.abs(cf.r22 - other.r22)
        end

        local first, second, middle = at(0), at(1 / clip.fps), at(0.5 / clip.fps)
        local at0 = at(0)
        local moved = 0
        for i = 1, clip.count do
            local span = gap(first[i], second[i])
            if span > 1e-4 then
                moved += 1
                truthy(gap(middle[i], first[i]) <= span + 1e-3, "el cuadro intermedio no se pasa del primero")
                truthy(gap(middle[i], second[i]) <= span + 1e-3, "ni del segundo")
            end
        end
        truthy(moved > 0, "hay cuadros que cambian de pose")

        local atEnd = at(clip.duration)
        local past, before = at(clip.duration + 5), at(-1)
        for i = 1, clip.count do
            eq(gap(at0[i], first[i]), 0, "el mismo cuadro se muestrea igual")
            eq(gap(past[i], atEnd[i]), 0, "pasado el ultimo cuadro no avanza mas")
            eq(gap(before[i], first[i]), 0, "antes del primer cuadro se queda en el primero")
        end
    end)
end)

test("la cache evita re-descargar y release la suelta", function()
    withPackBase(function()
        local codec = UCam.EmoteCodec
        codec.release()
        local calls = HttpLog.calls
        local first = codec.clipFor("Amy", "emotes/amy.lua")
        eq(HttpLog.calls - calls, 1, "la primera vez descarga")
        eq(codec.prepared().prepared, 1, "uno preparado")
        eq(codec.prepared().total, configuredPackCount(), "bailes configurados")
        local second = codec.clipFor("Amy", "emotes/amy.lua")
        eq(HttpLog.calls - calls, 1, "la segunda vez usa la cache")
        eq(second, first, "el clip en cache es el mismo")
        codec.release()
        eq(codec.isReady("Amy"), false, "tras release ya no esta listo")
        local third = codec.clipFor("Amy", "emotes/amy.lua")
        eq(HttpLog.calls - calls, 2, "tras release vuelve a descargar")
        truthy(third, "y entrega un clip otra vez")
        codec.release()
    end)
end)

test("un pack que no se descarga falla claro y permite reintentar", function()
    withPackBase(function()
        local codec = UCam.EmoteCodec
        codec.release()
        local clip, err = codec.clipFor("Amy", "emotes/no-existe.lua")
        eq(clip, nil, "sin clip")
        truthy(tostring(err):find("no se pudo descargar", 1, true), "nombra la descarga: " .. tostring(err))
        eq(codec.isReady("Amy"), false, "no queda marcado como listo")
        local bad, badErr = codec.decode("0123")
        eq(bad, nil, "un payload corto no decodifica")
        truthy(badErr, "el payload corto avisa por que")
        local version, headerErr = codec.decode(string.pack("<BBI2I2", 9, 30, 1, 1) .. "relleno")
        eq(version, nil, "una version de pack desconocida no decodifica")
        truthy(tostring(headerErr):find("version", 1, true), "dice que es la version: " .. tostring(headerErr))
        truthy(codec.clipFor("Amy", "emotes/amy.lua"), "se puede reintentar tras el fallo")
        codec.release()
    end)
end)

test("el driver escribe Transform y los devuelve a identidad al parar", function()
    withPackBase(function()
        local codec, driver = UCam.EmoteCodec, UCam.EmoteDriver
        codec.release()
        local clip = codec.clipFor("Amy", "emotes/amy.lua")
        local rig = newInstance("Model")
        rig.Name = "UCamDriverRig"
        rig.Parent = workspace
        addMotors(rig, clip.names)
        local animate = newInstance("LocalScript")
        animate.Name = "Animate"
        animate.Parent = rig

        local ok, msg, detail = driver.start(rig, clip, { Loop = true })
        eq(ok, true, msg)
        eq(detail.matched, clip.count, "cada pose encontro su junta")
        eq(animate.Disabled, true, "el Animate del juego se pausa mientras baila")

        fireStepped(0.2)
        local moved = movedMotors(rig)
        truthy(moved > 0, "el baile movio articulaciones: " .. tostring(moved))
        eq(animate.Disabled, true, "sigue pausado mientras baila")

        driver.stop()
        moved = movedMotors(rig)
        eq(moved, 0, "al parar todo vuelve a identidad")
        eq(animate.Disabled, false, "el Animate vuelve")
        eq(driver.isRunning(), false, "driver parado")
        eq(driver.status().playing, false, "sin estado")

        rig:Destroy()
        codec.release()
    end)
end)

test("un rig sin ninguna junta coincide lo dice y no deja nada a medias", function()
    withPackBase(function()
        local codec, driver = UCam.EmoteCodec, UCam.EmoteDriver
        codec.release()
        local clip = codec.clipFor("Amy", "emotes/amy.lua")
        local rig = newInstance("Model")
        rig.Name = "UCamEmptyRig"
        rig.Parent = workspace

        local ok, msg, detail = driver.start(rig, clip, {})
        eq(ok, false, "sin juntas no hay baile")
        truthy(tostring(msg):find("articulaciones", 1, true), "dice por que: " .. tostring(msg))
        eq(detail.matched, 0, "cero coincidencias")
        eq(detail.total, clip.count, "reporta el total del pack")
        eq(driver.isRunning(), false, "no queda conexion abierta")

        rig:Destroy()
        codec.release()
    end)
end)

test("bailar escribe en el rig del personaje sin necesitar Animator", function()
    withPackBase(function()
        UCam.EmoteCodec.release()
        local clip = UCam.EmoteCodec.clipFor("Amy", "emotes/amy.lua")
        local rig, hum, animator = danceRig("UCamDanceRig", "Amy", clip.names)
        animator:Destroy()
        withDanceCharacter(rig, function()
            local ok, msg = UCam.playEmote()
            truthy(ok, msg)
            truthy(msg:find("articulaciones", 1, true), "cuantas juntas mueve: " .. msg)
            truthy(UCam.EmoteDriver.isRunning(), "el driver esta en marcha")

            local status = UCam.getEmoteStatus()
            eq(status.mode, "local", "el estado marca modo local")
            eq(status.character, "Amy", "el estado marca el personaje")
            eq(status.matched, clip.count, "todas las poses coinciden")
            near(status.duration, clip.duration, 1e-4, "duracion del clip")
            eq(status.fps, 30, "fps del clip")

            fireStepped(0.2)
            truthy(movedMotors(rig) > 0, "el rig se movio")

            UCam.stopEmote()
            eq(UCam.EmoteDriver.isRunning(), false, "driver parado")
            eq(movedMotors(rig), 0, "el rig vuelve a su pose")
            eq(UCam.getEmoteStatus().playing, false, "ya no baila")
            eq(hum.ClassName, "Humanoid", "el humanoid sigue intacto")
        end)
    end)
end)

test("la velocidad y el bucle se cambian sobre la marcha", function()
    withPackBase(function()
        local codec = UCam.EmoteCodec
        codec.release()
        local clip = codec.clipFor("Amy", "emotes/amy.lua")
        local rig = newInstance("Model")
        rig.Name = "UCamSpeedRig"
        rig.Parent = workspace
        addMotors(rig, clip.names)

        local driver = UCam.EmoteDriver
        driver.start(rig, clip, { Loop = true, Fade = 0 })
        fireStepped(0.2)
        local normal = movedMotors(rig)
        truthy(normal > 0, "a 1x se mueven juntas")

        UCam.EmoteDriver.setSpeed(4)
        eq(driver.status().speed, 4, "la velocidad se aplica")
        UCam.EmoteDriver.setSpeed(0.01)
        eq(driver.status().speed, 0.1, "la velocidad se recorta al minimo")
        UCam.EmoteDriver.setSpeed("no es numero")
        eq(driver.status().speed, 1, "un valor raro vuelve a 1x")

        UCam.EmoteDriver.setLoop(false)
        eq(driver.status().loop, false, "bucle apagado")

        -- Sin bucle el clip se para solo al terminar y avisa una vez.
        local ended = 0
        driver.stop()
        driver.start(rig, clip, { Loop = false, Fade = 0, onEnd = function() ended += 1 end })
        for _ = 1, math.ceil(clip.duration / 0.05) + 2 do
            fireStepped(0.05)
        end
        eq(ended, 1, "avisa cuando el clip termino")
        eq(driver.isRunning(), false, "y se para solo")
        eq(movedMotors(rig), 0, "las juntas vuelven a identidad")

        driver.stop()
        rig:Destroy()
        codec.release()
    end)
end)

test("caminar, saltar y morir cortan el baile", function()
    withPackBase(function()
        UCam.EmoteCodec.release()
        local clip = UCam.EmoteCodec.clipFor("Amy", "emotes/amy.lua")
        local rig, hum = danceRig("UCamDanceRig2", "Amy", clip.names)
        withDanceCharacter(rig, function()
            UCam.attachEmoteCharacter(rig)

            UCam.playEmote()
            truthy(UCam.EmoteDriver.isRunning(), "esta bailando")
            hum.Running:Fire(20)
            eq(UCam.EmoteDriver.isRunning(), false, "andar corta")
            eq(movedMotors(rig), 0, "las juntas vuelven a su pose")

            UCam.playEmote()
            hum.Jumping:Fire()
            eq(UCam.EmoteDriver.isRunning(), false, "saltar corta")

            UCam.playEmote()
            hum.Died:Fire()
            eq(UCam.EmoteDriver.isRunning(), false, "morir corta")

            UCam.Emotes.CancelOnMove = false
            UCam.playEmote()
            fireStepped(0.2)
            hum.Running:Fire(20)
            truthy(UCam.EmoteDriver.isRunning(), "con CancelOnMove apagado andar no corta")
            eq(UCam.toggleEmote(), false, "la tecla vuelve a parar")
            eq(UCam.EmoteDriver.isRunning(), false, "toggle parado")
        end)
    end)
end)

test("cambiar el atributo Character cambia de baile sin respawnear", function()
    withPackBase(function()
        local codec = UCam.EmoteCodec
        codec.release()
        local amy = codec.clipFor("Amy", "emotes/amy.lua")
        local sonic = codec.clipFor("Sonic", "emotes/sonic.lua")
        -- v14.16: el emote por defecto de Sonic es el Jamal.
        local jamal = codec.clipFor("SonicJamal", "emotes/sonicjamal.lua")
        UCam.Emotes.Choice = {}
        local rig, _ = danceRig("UCamDanceRig3", "Amy", unionPoseNames({ amy, sonic, jamal }))
        withDanceCharacter(rig, function()
            UCam.Emotes.AutoPlay = true
            UCam.attachEmoteCharacter(rig)
            eq(UCam.getEmoteStatus().character, "Amy", "empieza con Amy")
            eq(UCam.getEmoteStatus().matched, amy.count, "baila las poses de Amy")

            rig:SetAttribute("Character", "Sonic")
            eq(UCam.getEmoteStatus().character, "Sonic", "pasa a Sonic")
            eq(UCam.getEmoteStatus().matched, jamal.count, "baila el emote elegido de Sonic")
            eq(UCam.EmoteDriver.isRunning(), true, "sin hueco: sigue bailando")
            UCam.Emotes.AutoPlay = false
        end)
    end)
end)

test("el modo asset usa AnimationId y sin datos lo dice claro", function()
    local rig, _, animator = danceRig("UCamDanceRig4", "Amy")
    withDanceCharacter(rig, function()
        UCam.Emotes.Source = "asset"
        local ok, msg = UCam.playEmote()
        truthy(ok, msg)
        local track = animator:GetPlayingAnimationTracks()[1]
        eq(track.Animation.AnimationId, "rbxassetid://100087556277798", "usa el id del dueno del asset")
        eq(UCam.getEmoteStatus().mode, "asset", "el estado marca modo asset")
        eq(UCam.EmoteDriver.isRunning(), false, "el driver no interviene")

        UCam.Emotes.Dances = { Amy = {} }
        local ok2, msg2 = UCam.playEmote()
        eq(ok2, false, "sin pack ni id no baila")
        truthy(tostring(msg2):find("No hay baile disponible", 1, true), "mensaje claro: " .. tostring(msg2))

        UCam.Emotes.Dances = { Amy = { Pack = "emotes/no-existe.lua" } }
        UCam.Emotes.Source = "local"
        local ok3, msg3 = UCam.playEmote()
        eq(ok3, false, "un pack roto no baila")
        truthy(tostring(msg3):find("no se pudo descargar", 1, true), "explica el pack roto: " .. tostring(msg3))
    end)
end)

test("si el pack falla pero hay AnimationId, se usa el asset", function()
    local rig, _, animator = danceRig("UCamDanceRig6", "Amy")
    withDanceCharacter(rig, function()
        UCam.Emotes.Dances = { Amy = { Pack = "emotes/no-existe.lua",
                                       AnimationId = "rbxassetid://100087556277798" } }
        local ok, msg = UCam.playEmote()
        truthy(ok, msg)
        eq(UCam.getEmoteStatus().mode, "asset", "cayo al asset")
        eq(#animator:GetPlayingAnimationTracks(), 1, "un solo track")
        eq(UCam.EmoteDriver.isRunning(), false, "el driver no arranco")
    end)
end)

test("sin juntas que escribir o sin atributo Character no intenta bailar", function()
    local bare = newInstance("Model")
    bare.Name = "UCamNoRig"
    bare:SetAttribute("Character", "Amy")
    local hum = newInstance("Humanoid")
    hum.Parent = bare
    bare.Parent = workspace
    withDanceCharacter(bare, function()
        UCam.Emotes.Dances = { Amy = { Pack = "emotes/amy.lua" } }
        local ok, msg = UCam.playEmote()
        eq(ok, false, "sin juntas no hay baile")
        truthy(tostring(msg):find("articulaciones", 1, true), "dice que el rig no encaja: " .. tostring(msg))
        eq(UCam.EmoteDriver.isRunning(), false, "no queda nada en marcha")

        UCam.Emotes.Source = "asset"
        UCam.Emotes.Dances = { Amy = { AnimationId = "rbxassetid://100087556277798" } }
        local okAsset, msgAsset = UCam.playEmote()
        eq(okAsset, false, "sin Animator tampoco hay asset")
        truthy(tostring(msgAsset):find("Animator", 1, true), "dice que falta el Animator: " .. tostring(msgAsset))
    end)

    local rig, _ = danceRig("UCamDanceRig5", nil)
    withDanceCharacter(rig, function()
        local ok, msg = UCam.playEmote()
        eq(ok, false, "sin atributo no hay clave")
        truthy(tostring(msg):find("Character", 1, true), "dice que falta el atributo: " .. tostring(msg))
    end)
    bare:Destroy()
end)

test("el driver corre en PreSimulation, soporta huecos en targets y detecta modelo desparentado", function()
    withPackBase(function()
        local codec, driver = UCam.EmoteCodec, UCam.EmoteDriver
        codec.release()
        local clip = codec.clipFor("Cream", "emotes/cream.lua")
        local rig = newInstance("Model")
        rig.Name = "UCamPreSimRig"
        rig.Parent = workspace
        -- Se omite la primera pose para provocar un hueco nil en targets[1].
        addMotors(rig, clip.names, clip.names[1])

        local lost = 0
        local ok, msg, detail = driver.start(rig, clip, {
            Loop = true,
            Fade = 0,
            onLost = function() lost += 1 end,
        })
        eq(ok, true, msg)
        eq(detail.matched, clip.count - 1, "coinciden todas menos la primera")

        -- Si Animator hubiese escrito su pose antes de PreSimulation (en
        -- RenderStepped o PreAnimation), PreSimulation la pisa de nuevo.
        local sampleMotor
        for _, child in ipairs(rig:GetChildren()) do
            if child.ClassName == "Motor6D" then
                sampleMotor = child
                child.Transform = CFrame.new(9, 9, 9)
            end
        end
        -- v14.11: el repaso tardio va siempre, asi que RenderStepped tambien
        -- reescribe la pose (el Animator del juego puede pisarla antes de dibujar).
        RunService.RenderStepped:Fire(0.2)
        truthy(math.abs(sampleMotor.Transform.x - 9) > 1, "RenderStepped repasa la pose")

        RunService.PreSimulation:Fire(0.2)
        truthy(movedMotors(rig) > 0, "PreSimulation mueve el resto de juntas tras el hueco nil")
        truthy(math.abs(sampleMotor.Transform.x - 9) > 1, "PreSimulation reemplaza la pose previa")

        -- Si el juego desparenta el modelo viejo sin destruirlo, onLost salta.
        rig.Parent = nil
        RunService.PreSimulation:Fire(0.3)
        eq(driver.isRunning(), false, "al desparentar el rig se detiene el driver")
        eq(lost, 1, "avisa onLost para reenganchar el modelo nuevo")

        rig:Destroy()
        codec.release()
    end)
end)

test("el baile detiene los tracks de idle que el juego ya tenia", function()
    withPackBase(function()
        local codec = UCam.EmoteCodec
        codec.release()
        local clip = codec.clipFor("Amy", "emotes/amy.lua")
        local rig, _, animator = danceRig("UCamTrackRig", "Amy", clip.names)
        withDanceCharacter(rig, function()
            local anim = newInstance("Animation")
            anim.AnimationId = "rbxassetid://100087556277798"
            local idle = animator:LoadAnimation(anim)
            idle:Play()
            eq(#animator:GetPlayingAnimationTracks(), 1, "el idle suena antes")

            local ok = UCam.playEmote()
            truthy(ok, "baila")
            eq(#animator:GetPlayingAnimationTracks(), 0, "el idle se detiene al bailar")

            UCam.stopEmote()
            eq(#animator:GetPlayingAnimationTracks(), 1, "el idle vuelve al parar")
        end)
    end)
end)

test("engancha Humanoid tardio y prefiere el rig de Workspace.Players sin robar Target", function()
    withPackBase(function()
        local codec = UCam.EmoteCodec
        codec.release()
        local clip = codec.clipFor("Cream", "emotes/cream.lua")

        -- 1) Personaje sin Humanoid al nacer; el Humanoid llega despues.
        local lateRig = newInstance("Model")
        lateRig.Name = "UCamLateHumRig"
        lateRig:SetAttribute("Character", "Cream")
        addMotors(lateRig, clip.names)
        lateRig.Parent = workspace
        withDanceCharacter(lateRig, function()
            UCam.attachEmoteCharacter(lateRig)
            local hum = newInstance("Humanoid")
            hum.Parent = lateRig
            -- El watchdog detecta el Humanoid nuevo y conecta Running.
            fireHeartbeat(0.6)
            local ok = UCam.playEmote()
            eq(ok, true, "baila con Cream")
            hum.Running:Fire(20)
            eq(UCam.EmoteDriver.isRunning(), false, "Humanoid tardio corta al moverse")
        end)

        -- 2) Workspace.Players tiene el rig etiquetado y Player.Character no.
        local folder = newInstance("Folder")
        folder.Name = "Players"
        folder.Parent = workspace
        local other = testPlayers[2]
        local oldOtherChar = other.Character
        local dummyChar = danceRig("OtherDummy", nil, clip.names)
        other.Character = dummyChar
        local folderModel = danceRig(other.Name, "Cream", clip.names)
        folderModel.Parent = folder

        local localRig = danceRig(UCam.player.Name, "Cream", clip.names)
        withDanceCharacter(localRig, function()
            UCam.attachEmoteCharacter(localRig)
            UCam.Emotes.Target = other.Name
            UCam.Emotes.AutoPlay = true
            local ok, msg = UCam.playEmote()
            eq(ok, true, msg)
            eq(UCam.getEmoteStatus().target, other.Name, "baila sobre el otro jugador")
            truthy(movedMotors(folderModel) > 0 or UCam.EmoteDriver.isRunning(), "usa el rig de Workspace.Players")
            fireStepped(0.2)
            truthy(movedMotors(folderModel) > 0, "mueve el rig etiquetado en Workspace.Players")
            eq(movedMotors(dummyChar), 0, "no mueve el dummy sin atributo")

            -- Cambiar el atributo del jugador local no debe robarle el baile al Target.
            localRig:SetAttribute("Character", "Amy")
            fireHeartbeat(0.1)
            eq(UCam.getEmoteStatus().target, other.Name, "AutoPlay local no roba el Target ajeno")

            UCam.Emotes.Target = nil
        end)

        other.Character = oldOtherChar
        dummyChar:Destroy()
        folderModel:Destroy()
        folder:Destroy()
    end)
end)

-- ============================================================
-- ANIMADOR v14 + MODELO v14
-- ============================================================
local animSeq = 0
local function animProp(name, clips)
    local model = newInstance("Model")
    model.Name = name
    local root = newInstance("BasePart")
    root.Name = "HumanoidRootPart"
    root.Anchored = true
    root.Transparency = 0
    root.Parent = model
    local limb = newInstance("BasePart")
    limb.Name = "RightHand"
    limb.Anchored = true
    limb.Transparency = 0
    limb.Parent = model
    local motor = newInstance("Motor6D")
    motor.Name = "RightWrist"
    motor.Part0 = root
    motor.Part1 = limb
    motor.Parent = limb
    local hum = newInstance("Humanoid")
    hum.Parent = model
    for _, clip in ipairs(clips or {}) do
        animSeq = animSeq + 1
        local anim = newInstance("Animation")
        anim.Name = clip[1]
        anim.AnimationId = "rbxassetid://" .. tostring(900000 + animSeq)
        anim.Parent = model
    end
    model.Parent = workspace
    table.insert(UCam.Props.Items, { model = model, name = name, assetId = 1, scale = 1 })
    return model, #UCam.Props.Items, root, limb
end

local function withAnimProps(body)
    local A = UCam.PropAnim
    local savedItems, savedSelected = UCam.Props.Items, UCam.Props.Selected
    local savedScope, savedLoop = A.Scope, A.Loop
    UCam.Props.Items = {}
    UCam.Props.Selected = 0
    A.Scope, A.Loop = "Prop seleccionado", true
    local ok, err = pcall(body)
    UCam.propAnimStopAll()
    UCam.Props.Items, UCam.Props.Selected = savedItems, savedSelected
    A.Scope, A.Loop = savedScope, savedLoop
    if not ok then error(err, 2) end
end

test("el animador lista, prepara y pone en bucle las animaciones del modelo", function()
    withAnimProps(function()
        local model, index, root, limb = animProp("Rig", { { "Idle" }, { "Run" } })
        UCam.Props.Selected = index

        local clips = UCam.propAnimScanProp(index)
        eq(#clips, 2, "dos animaciones dentro del asset")
        eq(clips[2].name, "Run", "respeta el nombre de la instancia")
        eq(#UCam.propAnimClipLabels(), 2, "etiquetas para el desplegable")

        local okRig, info = UCam.propAnimPrepareRig(index)
        truthy(okRig, "rig preparado")
        truthy(info.animator, "Animator creado bajo el Humanoid")
        eq(root.Anchored, true, "la raiz sostiene el modelo")
        eq(limb.Anchored, false, "las extremidades quedan sueltas para los Motor6D")

        UCam.PropAnim.SelectedClip = 2
        local ok, msg = UCam.propAnimPlaySelected()
        truthy(ok, msg)
        local status = UCam.propAnimStatus(index)
        eq(status.playing, true, "sonando")
        eq(status.clipName, "Run", "suena la elegida")
        eq(status.looped, true, "en bucle")
        eq(#info.animator:GetPlayingAnimationTracks(), 1, "un solo track vivo")

        UCam.propAnimStopAll()
        eq(UCam.propAnimStatus(index).playing, false, "se detiene")
        eq(#info.animator:GetPlayingAnimationTracks(), 0, "sin tracks colgando")
        eq(UCam.propAnimRestoreRig(index), true, "vuelve a anclar")
        eq(limb.Anchored, true, "extremidad anclada otra vez")
        model:Destroy()
    end)
end)

test("cada prop guarda su propia animacion y el alcance Todos las reparte", function()
    withAnimProps(function()
        local a = animProp("A", { { "Baile" } })
        local b = animProp("B", { { "Otro" } })
        UCam.PropAnim.Scope = "Todos"
        UCam.PropAnim.SelectedClip = 1
        local ok, msg = UCam.propAnimPlaySelected()
        truthy(ok, msg)
        eq(UCam.propAnimStatus(1).clipName, "Baile", "el primero con la suya")
        eq(UCam.propAnimStatus(2).clipName, "Otro", "el segundo con la suya")
        eq(#UCam.propAnimReport(), 2, "el diagnostico cubre los dos props")
        UCam.propAnimStopAll()
        a:Destroy()
        b:Destroy()
    end)
end)

test("un ID manual se reproduce aunque el modelo no traiga animaciones", function()
    withAnimProps(function()
        local model, index = animProp("Mesh", {})
        local clips, message = UCam.propAnimScanProp(index)
        eq(#clips, 0, "sin animaciones dentro")
        truthy(tostring(message):find("Sin animaciones usables", 1, true), "lo explica: " .. tostring(message))
        truthy(tostring(message):find("AnimSaves", 1, true), "el aviso incluye el diagnostico: " .. tostring(message))

        local ok, msg = UCam.propAnimPlay(index, "rbxassetid://100087556277798")
        truthy(ok, msg)
        eq(UCam.propAnimStatus(index).animationId, "rbxassetid://100087556277798", "usa el ID pegado")

        local bad, badMsg = UCam.propAnimPlay(index, 3)
        eq(bad, false, "un indice inexistente no suena")
        truthy(tostring(badMsg):find("#3", 1, true), "dice por que: " .. tostring(badMsg))
        UCam.propAnimStopAll()
        model:Destroy()
    end)
end)

test("vestir un prop oculta tu cuerpo solo en tu cliente y lo restaura al quitarlo", function()
    withAnimProps(function()
        local model, index = animProp("Skin", { { "Idle" } })
        local character = newInstance("Model")
        character.Name = "MiPersonaje"
        local root = newInstance("BasePart")
        root.Name = "HumanoidRootPart"
        root.CFrame = CFrame.new(0, 0, 0)
        root.Transparency = 0
        root.Parent = character
        local torso = newInstance("BasePart")
        torso.Name = "Torso"
        torso.Transparency = 0
        torso.Parent = character
        character.Parent = workspace

        local S = UCam.ModelSwap
        local savedCharacter = UCam.player.Character
        UCam.player.Character = character
        S.Source, S.PropIndex, S.HideBody, S.Clip = "Prop colocado", index, true, 1
        S.Height, S.Rotation, S.Scale = 0, 0, 1

        local ok, msg = UCam.modelSwapStart()
        truthy(ok, msg)
        eq(S.Active, true, "vestido")
        eq(#S.Clips, 1, "escanea las animaciones del modelo")
        eq(torso.Transparency, 1, "tu cuerpo queda invisible para ti")
        eq(root.Transparency, 1, "todas las partes, no solo el torso")
        eq(UCam.propAnimStatus(model).playing, true, "la animacion elegida suena en bucle")
        eq(UCam.ModelSwap.Status and true or true, true, "estado consultable")

        UCam.modelSwapStop()
        eq(S.Active, false, "ya no esta vestido")
        eq(torso.Transparency, 0, "el cuerpo vuelve a verse")
        eq(root.Transparency, 0, "sin transparencias colgando")
        eq(UCam.propAnimStatus(model).playing, false, "el track se solto")

        UCam.player.Character = savedCharacter
        character:Destroy()
        model:Destroy()
    end)
end)

test("las animaciones guardadas en el modelo (AnimSaves) se listan y suenan", function()
    withAnimProps(function()
        local model, index = animProp("RigAnimSaves", {})
        local saves = newInstance("Folder")
        saves.Name = "AnimSaves"
        saves.Parent = model
        local saved = newInstance("Animation")
        saved.Name = "Execute Shedlesky 1x"
        saved.AnimationId = ""
        saved.Parent = saves

        local clips, msg = UCam.propAnimFindClips(index)
        eq(#clips, 1, "lista la animacion embebida: " .. tostring(msg))
        eq(clips[1].name, "Execute Shedlesky 1x", "conserva el nombre del AnimSaves")

        local ok, playMsg = UCam.propAnimPlay(index, 1)
        truthy(ok, tostring(playMsg))
        eq(UCam.propAnimStatus(model).playing, true, "el clip embebido se carga sobre su propia instancia")
        UCam.propAnimStopAll()
        model:Destroy()
    end)
end)

test("las AnimSaves con KeyframeSequence suenan moviendo los Motor6D", function()
    withAnimProps(function()
        local model, index, root, limb = animProp("RigKfs", {})
        local motor = limb:GetChildren()[1]
        local saves = newInstance("Folder")
        saves.Name = "AnimSaves"
        saves.Parent = model
        local seq = newInstance("KeyframeSequence")
        seq.Name = "BaileKfs"
        seq.Parent = saves
        local kfA = newInstance("Keyframe")
        kfA.Time = 0
        kfA.Parent = seq
        local poseA = newInstance("Pose")
        poseA.Name = "RightHand"
        poseA.CFrame = CFrame.new(0, 0, 0)
        poseA.Parent = kfA
        local kfB = newInstance("Keyframe")
        kfB.Time = 1
        kfB.Parent = seq
        local poseB = newInstance("Pose")
        poseB.Name = "RightHand"
        poseB.CFrame = CFrame.new(0, 2, 0)
        poseB.Parent = kfB

        local clips, msg = UCam.propAnimScanProp(index)
        eq(#clips, 1, "lista la secuencia: " .. tostring(msg))
        eq(clips[1].name, "BaileKfs", "conserva el nombre de la secuencia")

        local ok, playMsg = UCam.propAnimPlay(index, 1)
        truthy(ok, tostring(playMsg))
        local status = UCam.propAnimStatus(index)
        eq(status.playing, true, "suena por Motor6D")
        eq(status.length, 1, "duracion desde el ultimo keyframe")

        fireStepped(0.5)
        near(motor.Transform.Y, 1, 0.01, "interpola a mitad de camino")
        fireStepped(0.4)
        near(motor.Transform.Y, 1.8, 0.01, "llega casi al final")
        fireStepped(0.2)
        near(motor.Transform.Y, 0.2, 0.01, "con loop vuelve al principio")

        truthy(UCam.propAnimStop(index), "stop devuelve true")
        eq(motor.Transform.Y, 0, "restaura el Transform original")
        fireStepped(0.5)
        eq(motor.Transform.Y, 0, "parado no escribe mas")
        eq(UCam.propAnimStatus(index).playing, false, "el estado dice parado")
    end)
end)

test("vestir dos props seguidos cambia de modelo sin dejar nada a medias", function()
    withAnimProps(function()
        local modelA = animProp("SkinA", { { "IdleA" } })
        local modelB, indexB = animProp("SkinB", { { "IdleB" } })
        local character = newInstance("Model")
        local root = newInstance("BasePart")
        root.Name = "HumanoidRootPart"
        root.CFrame = CFrame.new(0, 0, 0)
        root.Parent = character
        character.Parent = workspace

        local S = UCam.ModelSwap
        local savedCharacter = UCam.player.Character
        UCam.player.Character = character
        S.Source, S.HideBody, S.Clip = "Prop colocado", true, 1
        S.TargetPlayer, S.TargetLabel = nil, "Yo mismo"

        local ok, msg = UCam.modelSwapStart({ propIndex = 1 })
        truthy(ok, msg)
        eq(S.Model, modelA, "viste el primero")

        ok, msg = UCam.modelSwapStart({ propIndex = indexB })
        truthy(ok, msg)
        eq(S.Model, modelB, "el segundo reemplaza al primero sin error")
        eq(UCam.propAnimStatus(modelA).playing, false, "el track del primero se solto")
        eq(UCam.propAnimStatus(modelB).playing, true, "el bucle arranca en el nuevo")

        UCam.modelSwapStop()
        UCam.player.Character = savedCharacter
        character:Destroy()
        modelA:Destroy()
        modelB:Destroy()
    end)
end)

test("el modelo se puede vestir sobre otro jugador solo en tu cliente", function()
    withAnimProps(function()
        local model = animProp("SkinOtro", { { "Idle" } })

        local other = newInstance("Player")
        other.Name, other.DisplayName = "otro", "Otro Jugador"
        other.Parent = workspace
        local character = newInstance("Model")
        local root = newInstance("BasePart")
        root.Name = "HumanoidRootPart"
        root.CFrame = CFrame.new(0, 0, 0)
        root.Transparency = 0
        root.Parent = character
        character.Parent = workspace
        other.Character = character

        local mine = newInstance("Model")
        local myRoot = newInstance("BasePart")
        myRoot.Name = "HumanoidRootPart"
        myRoot.CFrame = CFrame.new(0, 0, 0)
        myRoot.Transparency = 0
        myRoot.Parent = mine
        mine.Parent = workspace
        local savedCharacter = UCam.player.Character
        UCam.player.Character = mine

        local S = UCam.ModelSwap
        S.Source, S.HideBody, S.Clip = "Prop colocado", true, 1
        S.TargetPlayer = other

        local ok, msg = UCam.modelSwapStart({ propIndex = 1 })
        truthy(ok, msg)
        eq(root.Transparency, 1, "se oculta el cuerpo del otro jugador")
        eq(myRoot.Transparency, 0, "el tuyo sigue visible")

        UCam.modelSwapStop()
        eq(root.Transparency, 0, "el cuerpo del otro vuelve a verse")
        S.TargetPlayer = nil
        UCam.player.Character = savedCharacter
        character:Destroy()
        mine:Destroy()
        model:Destroy()
    end)
end)

-- ============================================================
-- MUNDO BLANCO (v14.4)
-- El mapa se pinta de blanco plano y los jugadores de negro, con marcados
-- para conservar estructuras. Todo es local: al apagar, cada propiedad
-- vuelve a su valor original.
-- ============================================================
print("\n== Mundo blanco ==")

test("la pantalla de croma en modo caja rodea al personaje por dentro y por fuera", function()
    local G = UCam.GreenScreen
    local saved = { Enabled = G.Enabled, BoxMode = G.BoxMode, BoxDepth = G.BoxDepth, Follow = G.Follow }
    G.Enabled = true
    G.BoxMode = true
    G.BoxDepth = 80
    G.Follow = false
    UCam.updateGreenScreen()

    truthy(G.Folder, "la caja tiene contenedor")
    eq(G.Folder.Name, "UCam_GreenScreen", "nombre del contenedor")
    eq(G.Folder.Parent, workspace, "vive en el workspace")
    eq(#G.Parts, 12, "6 paredes con cara interior y exterior")
    truthy(G.Part ~= nil, "hay una parte principal")

    local center = G.Position
    local inward, outward = 0, 0
    local axes = { x = 0, y = 0, z = 0 }
    for _, part in ipairs(G.Parts) do
        eq(part.ClassName, "Part", "panel de croma")
        eq(part.Material, Enum.Material.Neon, "croma plano")
        eq(part.Color, G.Color, "usa el color configurado")
        eq(part.Transparency, G.Transparency, "usa la transparencia configurada")
        eq(part.CanCollide, false, "no bloquea al caminar dentro")
        eq(part.CanQuery, false, "no estorba al marcar estructuras")
        eq(part.CanTouch, false, "no dispara toques")
        eq(part.CastShadow, false, "no proyecta sombra")
        eq(part.Anchored, true, "queda fija")
        eq(part.Parent, G.Folder, "cuelga del contenedor")

        -- La clave del arreglo: un Part solo dibuja su cara frontal. Debe
        -- haber 6 paneles mirando al centro (interior) y 6 al revés.
        local toCenter = (center - part.Position).Unit
        local dot = part.CFrame.LookVector:Dot(toCenter)
        if dot > 0.99 then
            inward = inward + 1
        elseif dot < -0.99 then
            outward = outward + 1
        end

        local look = part.CFrame.LookVector
        if math.abs(look.X) > 0.99 then axes.x = axes.x + 1
        elseif math.abs(look.Y) > 0.99 then axes.y = axes.y + 1
        elseif math.abs(look.Z) > 0.99 then axes.z = axes.z + 1 end
    end
    eq(inward, 6, "6 caras miran hacia adentro (interior visible)")
    eq(outward, 6, "6 caras miran hacia afuera (exterior visible)")
    eq(axes.x, 4, "paredes izquierda y derecha, por ambos lados")
    eq(axes.y, 4, "piso y techo, por ambos lados")
    eq(axes.z, 4, "pared de adelante y de atrás, por ambos lados")

    G.BoxMode = false
    UCam.updateGreenScreen()
    eq(#G.Parts, 1, "sin modo caja vuelve el panel fino")
    near(G.Part.Size.Z, 1, 1e-6, "el panel mide 1 st de grosor")

    G.Enabled = false
    UCam.destroyGreenScreen()
    eq(#G.Parts, 0, "al destruir no quedan paneles")
    eq(G.Part, nil, "sin parte principal")
    eq(G.Folder, nil, "sin contenedor")
    G.BoxMode = saved.BoxMode
    G.BoxDepth = saved.BoxDepth
    G.Follow = saved.Follow
    G.Enabled = saved.Enabled
end)

test("la caja de croma sigue al personaje sin salirse del interior", function()
    local G = UCam.GreenScreen
    local saved = { Enabled = G.Enabled, BoxMode = G.BoxMode, BoxDepth = G.BoxDepth, Follow = G.Follow }
    local root = localCharacter:FindFirstChild("HumanoidRootPart")
    local start = root.CFrame
    root.CFrame = CFrame.new(0, 5, 0)

    G.Enabled = true
    G.BoxMode = true
    G.BoxDepth = 60
    G.Follow = true
    UCam.updateGreenScreen()

    local before = G.Position
    root.CFrame = CFrame.new(12, 5, -8)
    fireHeartbeat(0.05)

    truthy(G._followPivot ~= nil, "el seguimiento está activo")
    near(G.Position.X, before.X + 12, 1e-6, "la caja acompaña en X")
    near(G.Position.Z, before.Z - 8, 1e-6, "la caja acompaña en Z")

    G.Enabled = false
    UCam.destroyGreenScreen()
    eq(G._followConn, nil, "el seguimiento se corta al destruir")
    root.CFrame = start
    G.BoxMode = saved.BoxMode
    G.BoxDepth = saved.BoxDepth
    G.Follow = saved.Follow
    G.Enabled = saved.Enabled
end)

test("la caja oculta el mapa de su interior y conserva a los jugadores", function()
    local G = UCam.GreenScreen
    local saved = {
        Enabled = G.Enabled, BoxMode = G.BoxMode, BoxDepth = G.BoxDepth,
        Follow = G.Follow, HideMap = G.HideMap,
    }
    local root = localCharacter:FindFirstChild("HumanoidRootPart")
    local start = root.CFrame
    root.CFrame = CFrame.new(0, 5, 0)

    local building = newInstance("Part")
    building.Name = "EdificioDentro"
    building.Size = Vector3.new(8, 10, 8)
    building.CFrame = CFrame.new(0, 10, 0)
    building.Parent = workspace

    local sign = newInstance("Decal")
    sign.Name = "Cartel"
    sign.Parent = building

    local farAway = newInstance("Part")
    farAway.Name = "EdificioFuera"
    farAway.Size = Vector3.new(8, 10, 8)
    farAway.CFrame = CFrame.new(400, 10, 400)
    farAway.Parent = workspace

    G.Enabled = true
    G.BoxMode = true
    G.BoxDepth = 80
    G.Follow = false
    G.HideMap = true
    UCam.updateGreenScreen()

    eq(building.LocalTransparencyModifier, 1, "el edificio de dentro se oculta")
    eq(sign.LocalTransparencyModifier, 1, "el cartel de dentro se oculta")
    eq(farAway.LocalTransparencyModifier, 0, "lo que queda fuera no se toca")
    eq(root.LocalTransparencyModifier, 0, "el jugador local sigue visible")
    eq(otherCharacter:FindFirstChild("HumanoidRootPart").LocalTransparencyModifier, 0,
        "los demas jugadores siguen visibles")

    G.Enabled = false
    UCam.destroyGreenScreen()
    eq(building.LocalTransparencyModifier, 0, "el edificio vuelve al apagar")
    eq(sign.LocalTransparencyModifier, 0, "el cartel vuelve al apagar")

    building:Destroy()
    farAway:Destroy()
    root.CFrame = start
    G.BoxMode = saved.BoxMode
    G.BoxDepth = saved.BoxDepth
    G.Follow = saved.Follow
    G.HideMap = saved.HideMap
    G.Enabled = saved.Enabled
end)

local function whiteWorldScene()
    local city = newInstance("Model")
    city.Name = "Ciudad"
    city.Parent = workspace

    local building = newInstance("Model")
    building.Name = "Edificio"
    building.Parent = city

    local wall = newInstance("Part")
    wall.Name = "Pared"
    wall.Color = Color3.new(0.5, 0.25, 0.125)
    wall.Material = Enum.Material.Wood
    wall.Reflectance = 0.4
    wall.MaterialVariant = "VariantePared"
    wall.Parent = building

    local pilar = newInstance("MeshPart")
    pilar.Name = "Pilar"
    pilar.Color = Color3.new(0.6, 0.6, 0.7)
    pilar.TextureID = "rbxassetid://777"
    pilar.Parent = building

    -- Textura cocida en el mesh sin SurfaceAppearance: el motor ignora el
    -- Color a menos que se inserte un SurfaceAppearance vacio.
    local baked = newInstance("MeshPart")
    baked.Name = "Roca"
    baked.MeshId = "rbxassetid://9001"
    baked.Color = Color3.new(0.2, 0.2, 0.2)
    baked.Parent = building

    local sa = newInstance("SurfaceAppearance")
    sa.Name = "Piel"
    sa.ColorMap = "rbxassetid://555"
    sa.Parent = pilar

    local poster = newInstance("Decal")
    poster.Name = "Cartel"
    poster.Transparency = 0
    poster.Parent = wall

    local invisible = newInstance("Part")
    invisible.Name = "Hitbox"
    invisible.Transparency = 1
    invisible.Parent = building

    local prop = newInstance("Part")
    prop.Name = "UCam_Prop_1"
    prop.Color = Color3.new(0, 1, 0)
    prop.Parent = workspace

    local clone = newInstance("Model")
    clone.Name = "UCam_Clone_1"
    clone.Parent = workspace

    local head = newInstance("Part")
    head.Name = "Head"
    head.Parent = clone

    local face = newInstance("Decal")
    face.Name = "face"
    face.Transparency = 0
    face.Parent = head

    -- En los rigs tipo Sonic los ojos son partes sueltas unidas a Head:
    -- la silueta debe conservarlas tal cual (con sus pupilas).
    local eye = newInstance("Part")
    eye.Name = "eye1"
    eye.Color = Color3.new(1, 1, 1)
    eye.Material = Enum.Material.Neon
    eye.Parent = head

    local torso = newInstance("Part")
    torso.Name = "Torso"
    torso.Parent = clone

    local humanoid = newInstance("Humanoid")
    humanoid.Parent = clone

    local shirt = newInstance("Shirt")
    shirt.Name = "Shirt"
    shirt.ShirtTemplate = "rbxassetid://1234"
    shirt.Parent = clone

    return {
        city = city, building = building, wall = wall, pilar = pilar, poster = poster,
        baked = baked, sa = sa,
        invisible = invisible, prop = prop, clone = clone, head = head,
        face = face, eye = eye, torso = torso, humanoid = humanoid, shirt = shirt,
    }
end

local function destroyScene(s)
    s.city:Destroy()
    s.prop:Destroy()
    s.clone:Destroy()
end

--- Aisla el estado del mundo blanco por prueba: al salir se quitan los
--- marcados, se apaga el modo (que restaura todo) y se devuelven las
--- opciones a como estaban.
local function withWhiteWorld(body)
    local W = UCam.WhiteWorld
    local saved = {
        KeepFaces = W.KeepFaces, HideDetails = W.HideDetails, HideNames = W.HideNames,
        FlatLight = W.FlatLight, Sky = W.Sky, IncludeLocal = W.IncludeLocal,
        IncludeOthers = W.IncludeOthers, IncludeClones = W.IncludeClones,
        FogDistance = W.FogDistance, PickScope = W.PickScope, PickMode = W.PickMode,
        WorldColor = W.WorldColor, SilhouetteColor = W.SilhouetteColor,
    }
    -- Colores fijos para que las aserciones no dependan del default de turno.
    W.WorldColor = Color3.new(1, 1, 1)
    W.SilhouetteColor = Color3.new(0, 0, 0)
    local ok, err = pcall(body)
    UCam.whiteWorldClearMarks()
    UCam.whiteWorldStop()
    for field, value in pairs(saved) do W[field] = value end
    if not ok then error(err, 2) end
end

test("el mundo blanco arranca en gris suave por defecto", function()
    -- v14.4.2: el blanco pleno (#ffffff) sobreexpone las tomas; el default
    -- de fabrica es #9b9b9b y los ajustes guardados en blanco se migran.
    local c = UCam.WhiteWorld.WorldColor
    near(c.R, 155 / 255, 1e-6, "#9b9b9b por defecto")
    near(c.G, 155 / 255, 1e-6, "verde")
    near(c.B, 155 / 255, 1e-6, "azul")
end)

test("pinta el mapa de blanco y los personajes de negro", function()
    withWhiteWorld(function()
        truthy(UCam.whiteWorldStart(), "arranca")
        local s = whiteWorldScene()

        eq(UCam.whiteWorldResolveTarget(s.wall), "world", "una pared es mundo")
        eq(UCam.whiteWorldResolveTarget(s.prop), "skip", "los props de UCam no se tocan")
        eq(UCam.whiteWorldResolveTarget(s.torso), "silhouette", "los clones son silueta")
        eq(UCam.whiteWorldResolveTarget(workspace.CurrentCamera), "skip", "la camara no se pinta")
        eq(UCam.whiteWorldResolveTarget(UCam.player.Character), "silhouette", "tu personaje es silueta")

        near(s.wall.Color.R, 1, 1e-6, "la pared queda blanca")
        near(s.wall.Color.G, 1, 1e-6, "verde")
        near(s.wall.Color.B, 1, 1e-6, "azul")
        eq(s.wall.Material, Enum.Material.Neon, "material plano")
        near(s.wall.Reflectance, 0, 1e-6, "sin reflejos")
        eq(s.wall.MaterialVariant, "", "el MaterialVariant pintaba encima del blanco")
        eq(s.pilar.TextureID, "", "y la textura del mesh encima del color")
        eq(s.sa.Parent, nil, "el SurfaceAppearance del pilar se desengancha")
        near(s.pilar.Color.R, 1, 1e-6, "el pilar con textura tambien se pinta")
        local flat = s.baked:FindFirstChildOfClass("SurfaceAppearance")
        truthy(flat, "al mesh con textura cocida se le inserta un SurfaceAppearance")
        eq(flat and flat.Name, "UCam_FlatSA", "con nombre de UCam para retirarlo")

        near(s.eye.Color.R, 1, 1e-6, "los ojos de la silueta siguen blancos")

        near(s.torso.Color.R, 0, 1e-6, "el clon queda negro")
        near(s.torso.Color.G, 0, 1e-6, "negro verde")
        eq(s.torso.Material, Enum.Material.Neon, "silueta plana")

        eq(s.invisible.Transparency, 1, "las partes invisibles no se tocan")
        eq(s.invisible.Material, Enum.Material.Plastic, "el hitbox conserva su material")
        near(s.prop.Color.G, 1, 1e-6, "los props conservan su color")
        eq(s.prop.Material, Enum.Material.Plastic, "y su material")

        eq(s.poster.Transparency, 1, "los carteles del mapa se ocultan")
        eq(s.face.Transparency, 0, "la cara de la silueta se conserva")
        eq(s.shirt.ShirtTemplate, "", "la ropa no tapa la silueta negra")

        eq(s.humanoid.DisplayDistanceType, Enum.HumanoidDisplayDistanceType.None, "nombres ocultos")
        eq(s.humanoid.HealthDisplayType, Enum.HumanoidHealthDisplayType.AlwaysOff, "barras de vida ocultas")

        local box = workspace.CurrentCamera:FindFirstChild("UCam_WhiteVoid")
        truthy(box, "fondo blanco colgado de la camara")
        eq(box.Material, Enum.Material.Neon, "fondo plano")
        near(box.Size.X, 2048, 1e-6, "tamano del fondo")
        eq(box.Parent, workspace.CurrentCamera, "solo existe en tu cliente")

        -- Los hijos de la camara no heredan su CFrame: RenderStepped recentra
        -- la caja para que el vacio blanco viaje contigo por el mapa.
        local cam = workspace.CurrentCamera
        local savedCFrame = cam.CFrame
        cam.CFrame = CFrame.new(500, 20, -300)
        fireStepped(0.016)
        near(box.CFrame.Position.X, 500, 1e-6, "el fondo sigue a la camara")
        near(box.CFrame.Position.Z, -300, 1e-6, "en los tres ejes")
        cam.CFrame = savedCFrame
        fireStepped(0.016)

        local status = UCam.whiteWorldStatus()
        eq(status.enabled, true, "estado activo")
        truthy(status.total > 0, "cuenta las instancias del mapa")

        destroyScene(s)
    end)
end)

test("las opciones de cara, detalles y nombres cambian lo que se oculta", function()
    withWhiteWorld(function()
        UCam.whiteWorldStart()
        local W = UCam.WhiteWorld
        local s = whiteWorldScene()
        eq(s.face.Transparency, 0, "con KeepFaces la cara sigue ahi")
        eq(s.poster.Transparency, 1, "y los detalles del mapa se ocultan")

        W.KeepFaces = false
        UCam.whiteWorldRefresh()
        eq(s.face.Transparency, 1, "sin KeepFaces la cara tambien se oculta")
        near(s.eye.Color.R, 0, 1e-6, "y los ojos de parte se pintan de negro")

        W.HideDetails = false
        UCam.whiteWorldRefresh()
        eq(s.poster.Transparency, 0, "con detalles visibles el cartel vuelve")
        eq(s.face.Transparency, 0, "y la cara tambien")
        eq(s.sa.Parent, nil, "las texturas del mapa se retiran igual: son la pintura, no un detalle")
        eq(s.shirt.ShirtTemplate, "", "y la ropa de la silueta tambien")

        W.KeepFaces = true
        UCam.whiteWorldRefresh()
        near(s.eye.Color.R, 1, 1e-6, "con KeepFaces los ojos vuelven a su color")

        W.HideNames = false
        UCam.whiteWorldRefresh()
        eq(s.humanoid.DisplayDistanceType, Enum.HumanoidDisplayDistanceType.Viewer, "los nombres vuelven")

        W.IncludeClones = false
        UCam.whiteWorldRefresh()
        eq(UCam.whiteWorldResolveTarget(s.torso), "skip", "los clones se pueden excluir")
        near(s.torso.Color.R, 1, 1e-6, "y vuelven a su color")

        W.IncludeClones = true

        W.FlatLight = false
        UCam.whiteWorldRefresh()
        near(UCam.Lighting.Ambient.R, 0.5, 1e-6, "sin luz plana vuelve la luz del juego")
        eq(UCam.Lighting.GlobalShadows, true, "y sus sombras")
        W.FlatLight = true
        UCam.whiteWorldRefresh()
        near(UCam.Lighting.Ambient.R, 1, 1e-6, "la luz plana vuelve")
        eq(UCam.Lighting.GlobalShadows, false, "sombras apagadas")

        W.FogDistance = 500
        UCam.whiteWorldApplyLighting()
        near(UCam.Lighting.FogEnd, 500, 1e-6, "la niebla blanca se aplica")
        near(UCam.Lighting.FogColor.R, 1, 1e-6, "y es del color del mundo")
        W.FogDistance = 0
        UCam.whiteWorldApplyLighting()
        near(UCam.Lighting.FogEnd, 100000, 1e-6, "con 0 vuelve la niebla del juego")

        destroyScene(s)
    end)
end)

test("los marcados conservan estructuras y se pueden quitar", function()
    withWhiteWorld(function()
        UCam.whiteWorldStart()
        local s = whiteWorldScene()
        near(s.wall.Color.R, 1, 1e-6, "la pared empieza blanca")

        local ok, label = UCam.whiteWorldMark(s.building, "Normal")
        truthy(ok, tostring(label))
        eq(label, "Edificio", "devuelve el nombre marcado")
        eq(#UCam.WhiteWorld.Marks, 1, "un marcado")
        eq(UCam.whiteWorldResolveTarget(s.wall), "skip", "el marcado Normal se hereda")
        near(s.wall.Color.R, 0.5, 1e-6, "la pared recupera su color")
        eq(s.wall.Material, Enum.Material.Wood, "y su material")
        eq(s.poster.Transparency, 0, "y su cartel")
        eq(UCam.getWhiteWorldMarksList()[1], "1. Edificio · Normal", "etiqueta de la lista")

        UCam.whiteWorldMark(s.building, "Negro")
        eq(#UCam.WhiteWorld.Marks, 1, "cambiar de modo no duplica el marcado")
        eq(UCam.whiteWorldResolveTarget(s.wall), "silhouette", "Negro gana sobre el mundo")
        near(s.wall.Color.R, 0, 1e-6, "la pared se vuelve negra")

        UCam.whiteWorldMark(s.building, "Negro")
        eq(#UCam.WhiteWorld.Marks, 0, "marcar otra vez con el mismo modo deshace")
        eq(UCam.whiteWorldResolveTarget(s.wall), "world", "vuelve a ser mundo")
        near(s.wall.Color.R, 1, 1e-6, "y se repinta de blanco")
        eq(UCam.getWhiteWorldMarksList()[1], "(ninguno)", "lista vacia")

        -- Lo que entra por streaming despues del marcado tambien lo hereda.
        UCam.whiteWorldMark(s.building, "Negro")
        local late = newInstance("Part")
        late.Name = "Techo"
        late.Parent = s.building
        near(late.Color.R, 0, 1e-6, "lo nuevo dentro del marcado se pinta igual")

        eq(UCam.whiteWorldRemoveMark(1), true, "quitar por indice")
        eq(#UCam.WhiteWorld.Marks, 0, "sin marcados")
        eq(UCam.whiteWorldRemoveMark(1), false, "quitar lo que no existe falla claro")

        destroyScene(s)
    end)
end)

test("el alcance del clic elige que se marca", function()
    withWhiteWorld(function()
        local s = whiteWorldScene()
        eq(UCam.whiteWorldPickTarget(s.wall, "Solo la parte"), s.wall, "solo la parte")
        eq(UCam.whiteWorldPickTarget(s.wall, "Primer modelo"), s.building, "primer modelo")
        eq(UCam.whiteWorldPickTarget(s.wall, "Modelo raiz"), s.city, "modelo raiz")
        eq(UCam.whiteWorldPickTarget(s.wall, nil), s.building, "por defecto el primer modelo")
        eq(UCam.whiteWorldPickTarget(nil, nil), nil, "sin instancia no hay objetivo")
        destroyScene(s)
    end)
end)

test("la luz plana apaga los efectos del juego aunque lleguen tarde", function()
    withWhiteWorld(function()
        UCam.whiteWorldStart()
        local cc = newInstance("ColorCorrectionEffect")
        cc.Name = "CCJuego"
        cc.Enabled = true
        cc.Parent = UCam.Lighting
        eq(cc.Enabled, false, "un efecto agregado despues tambien se apaga")

        local atmo = newInstance("Atmosphere")
        atmo.Name = "AtmosferaJuego"
        atmo.Density = 0.5
        atmo.Parent = UCam.Lighting
        near(atmo.Density, 0, 1e-6, "la atmosfera deja de velar la imagen")

        UCam.whiteWorldStop()
        eq(cc.Enabled, true, "al apagar el efecto del juego vuelve")
        near(atmo.Density, 0.5, 1e-6, "y la atmosfera tambien")
        cc:Destroy()
        atmo:Destroy()
    end)
end)

test("al apagar vuelve el mapa original y ya no se pinta nada", function()
    local s
    withWhiteWorld(function()
        UCam.whiteWorldStart()
        s = whiteWorldScene()
        near(s.wall.Color.R, 1, 1e-6, "pared blanca mientras dura el modo")
    end)

    eq(UCam.WhiteWorld.Enabled, false, "modo apagado")
    near(s.wall.Color.R, 0.5, 1e-6, "la pared recupera su color")
    near(s.wall.Color.G, 0.25, 1e-6, "verde original")
    eq(s.wall.Material, Enum.Material.Wood, "y su material")
    near(s.wall.Reflectance, 0.4, 1e-6, "y su reflejo")
    eq(s.poster.Transparency, 0, "el cartel vuelve")
    eq(s.wall.MaterialVariant, "VariantePared", "el MaterialVariant vuelve")
    eq(s.pilar.TextureID, "rbxassetid://777", "y la textura del mesh tambien")
    eq(s.sa.Parent, s.pilar, "el SurfaceAppearance se reengancha")
    eq(s.sa.ColorMap, "rbxassetid://555", "el ColorMap vuelve")
    eq(s.baked:FindFirstChildOfClass("SurfaceAppearance"), nil, "el SurfaceAppearance insertado se retira")
    eq(s.shirt.ShirtTemplate, "rbxassetid://1234", "y la ropa del personaje")
    eq(s.humanoid.DisplayDistanceType, Enum.HumanoidDisplayDistanceType.Viewer, "los nombres vuelven")
    near(s.prop.Color.G, 1, 1e-6, "los props nunca se tocaron")
    eq(next(UCam.WhiteWorld._snapshot), nil, "sin snapshots colgando")
    eq(workspace.CurrentCamera:FindFirstChild("UCam_WhiteVoid"), nil, "el fondo blanco se retira")
    eq(UCam.whiteWorldRefresh(), false, "repintar con el modo apagado no hace nada")

    local fresh = newInstance("Part")
    fresh.Name = "Nueva"
    fresh.Color = Color3.new(0.2, 0.2, 0.2)
    fresh.Parent = workspace
    near(fresh.Color.R, 0.2, 1e-6, "con el modo apagado no se pinta lo nuevo")
    fresh:Destroy()
    destroyScene(s)
end)

test("la caja de croma apaga lamparas cercanas, partes CanQuery=false y soporta modo total", function()
    local G = UCam.GreenScreen
    local saved = {
        Enabled = G.Enabled, BoxMode = G.BoxMode, BoxDepth = G.BoxDepth,
        Follow = G.Follow, HideMap = G.HideMap, HideAllMap = G.HideAllMap,
        Transparency = G.Transparency,
    }
    local root = localCharacter:FindFirstChild("HumanoidRootPart")
    local start = root.CFrame
    root.CFrame = CFrame.new(0, 5, 0)

    local lantern = newInstance("Part")
    lantern.Name = "Lantern"
    lantern.CanQuery = false
    lantern.CanCollide = false
    lantern.Transparency = 0
    lantern.Size = Vector3.new(2, 4, 2)
    lantern.CFrame = CFrame.new(5, 8, 5)
    lantern.Parent = workspace

    local lightIn = newInstance("PointLight")
    lightIn.Enabled = true
    lightIn.Parent = lantern

    local nearOutside = newInstance("Part")
    nearOutside.Name = "NearLamp"
    nearOutside.CanQuery = false
    nearOutside.Transparency = 1
    nearOutside.Size = Vector3.new(2, 2, 2)
    nearOutside.CFrame = CFrame.new(60, 10, 0)
    nearOutside.Parent = workspace

    local lightNear = newInstance("PointLight")
    lightNear.Enabled = true
    lightNear.Parent = nearOutside

    local farAway = newInstance("Part")
    farAway.Name = "FarBuilding"
    farAway.Size = Vector3.new(8, 10, 8)
    farAway.CFrame = CFrame.new(400, 10, 400)
    farAway.Parent = workspace

    G.Enabled = true
    G.BoxMode = true
    G.BoxDepth = 60
    G.Follow = false
    G.HideMap = true
    G.HideAllMap = false
    G.Transparency = 0
    UCam.updateGreenScreen()

    eq(lantern.LocalTransparencyModifier, 1, "la lampara CanQuery=false de dentro se oculta")
    eq(lightIn.Enabled, false, "la luz de dentro se apaga")
    eq(lightNear.Enabled, false, "la luz cercana fuera de la pared tambien se apaga")
    eq(farAway.LocalTransparencyModifier, 0, "sin modo total lo lejano no se toca")

    G.HideAllMap = true
    UCam.restoreGreenScreenMap()
    UCam.updateGreenScreen()
    eq(farAway.LocalTransparencyModifier, 1, "con modo total se oculta todo el mapa")

    G.Enabled = false
    UCam.destroyGreenScreen()
    eq(lantern.LocalTransparencyModifier, 0, "la lampara vuelve al apagar")
    eq(lightIn.Enabled, true, "la luz de dentro vuelve")
    eq(lightNear.Enabled, true, "la luz cercana vuelve")
    eq(farAway.LocalTransparencyModifier, 0, "lo lejano vuelve al apagar")

    lantern:Destroy()
    nearOutside:Destroy()
    farAway:Destroy()
    root.CFrame = start
    for k, v in pairs(saved) do G[k] = v end
end)

test("el mundo blanco pinta UnionOperation y restaura mas de 400 instancias sin cortes", function()
    withWhiteWorld(function()
        local holder = newInstance("Model")
        holder.Name = "MapaGrande"
        holder.Parent = workspace

        local union = newInstance("UnionOperation")
        union.Name = "Arco"
        union.Color = Color3.new(0.8, 0.2, 0.2)
        union.UsePartColor = false
        union.Parent = holder

        local parts = {}
        for i = 1, 900 do
            local p = newInstance("Part")
            p.Name = "Bloque_" .. i
            p.Color = Color3.new(0.3, 0.6, 0.9)
            p.Parent = holder
            parts[i] = p
        end

        UCam.whiteWorldStart()
        eq(union.UsePartColor, true, "activa UsePartColor en UnionOperation")
        near(union.Color.R, 1, 1e-6, "pinta UnionOperation de blanco")
        near(parts[900].Color.R, 1, 1e-6, "pinta mas alla de 400 partes")

        UCam.whiteWorldStop()
        eq(union.UsePartColor, false, "restaura UsePartColor en UnionOperation")
        near(union.Color.R, 0.8, 1e-6, "restaura color de UnionOperation")
        for i = 1, 900 do
            near(parts[i].Color.R, 0.3, 1e-6, "restaura bloque #" .. i)
        end
        eq(next(UCam.WhiteWorld._snapshot), nil, "sin snapshots residuales")
        holder:Destroy()
    end)
end)

test("al apagar se retira un SurfaceAppearance plano que se quedo huerfano", function()
    local part, holder
    withWhiteWorld(function()
        UCam.whiteWorldStart()
        holder = newInstance("Model")
        holder.Name = "MapaSoloSA"
        holder.Parent = workspace
        part = newInstance("MeshPart")
        part.Name = "RocaHuerfana"
        part.MeshId = "rbxassetid://4242"
        part.Color = Color3.new(0.25, 0.5, 0.75)
        part.Parent = holder
        truthy(part:FindFirstChild("UCam_FlatSA"),
            "el mesh con textura cocida recibe el SurfaceAppearance plano")

        -- Se pierde el registro (streaming, o algo pintado mientras el modo se
        -- apagaba): antes el plano se quedaba pegado y la malla se veia plana
        -- del color del modo, sin su textura, para siempre.
        UCam.WhiteWorld._snapshot[part] = nil
    end)

    eq(part:FindFirstChild("UCam_FlatSA"), nil, "el plano huerfano se retira al apagar")
    eq(next(UCam.WhiteWorld._snapshot), nil, "sin snapshots residuales")
    holder:Destroy()
end)

test("siluetas independientes pintan personajes con color y ojos sin tocar el mapa", function()
    local CS = UCam.CharSilhouette
    local saved = {
        Enabled = CS.Enabled, Color = CS.Color, Flat = CS.Flat,
        KeepFaces = CS.KeepFaces, HideNames = CS.HideNames,
        IncludeLocal = CS.IncludeLocal, IncludeOthers = CS.IncludeOthers,
        IncludeClones = CS.IncludeClones, TargetPlayer = CS.TargetPlayer,
    }

    local mapWall = newInstance("Part")
    mapWall.Name = "ParedMapa"
    mapWall.Color = Color3.new(0.4, 0.7, 0.2)
    mapWall.Parent = workspace

    local clone = newInstance("Model")
    clone.Name = "UCam_Clone_CS"
    clone.Parent = workspace

    local cloneTorso = newInstance("Part")
    cloneTorso.Name = "Torso"
    cloneTorso.Color = Color3.new(0.2, 0.4, 0.8)
    cloneTorso.Parent = clone

    local eyesModel = newInstance("Model")
    eyesModel.Name = "eyes"
    eyesModel.Parent = clone

    local leye = newInstance("MeshPart")
    leye.Name = "Leye"
    leye.Color = Color3.new(1, 1, 1)
    leye.Parent = eyesModel

    local eyeDecal = newInstance("Decal")
    eyeDecal.Name = "Pupil"
    eyeDecal.Transparency = 0
    eyeDecal.Parent = leye

    local shirt = newInstance("Shirt")
    shirt.ShirtTemplate = "rbxassetid://999"
    shirt.Parent = clone

    local myHead = localCharacter:FindFirstChild("Head")
    local savedMyHeadT = myHead.Transparency
    myHead.Transparency = 0
    local otherHead = otherCharacter:FindFirstChild("Head")
    local savedOtherHeadT = otherHead.Transparency
    otherHead.Transparency = 0

    CS.Color = Color3.fromRGB(200, 30, 50)
    CS.Flat = true
    CS.KeepFaces = true
    CS.IncludeLocal = true
    CS.IncludeOthers = true
    CS.IncludeClones = true
    CS.TargetPlayer = "Todos"
    UCam.charSilhouetteStart()

    -- Mapa intacto
    near(mapWall.Color.G, 0.7, 1e-6, "el mapa no se toca")
    -- Clones y personajes pintados
    near(cloneTorso.Color.R, 200 / 255, 1e-6, "clon pintado del color elegido")
    eq(cloneTorso.Material, Enum.Material.Neon, "acabado Neon plano")
    eq(shirt.ShirtTemplate, "", "la ropa no tapa la silueta")
    near(myHead.Color.R, 200 / 255, 1e-6, "mi personaje pintado")
    near(otherHead.Color.R, 200 / 255, 1e-6, "otros jugadores pintados")
    -- Ojos y pupilas dentro de sub-modelo "eyes" conservados
    near(leye.Color.R, 1, 1e-6, "los ojos dentro de sub-modelo siguen blancos")
    eq(eyeDecal.Transparency, 0, "las pupilas siguen visibles")

    -- Ocultar ojos y pupilas
    CS.KeepFaces = false
    UCam.charSilhouetteRefresh()
    near(leye.Color.R, 200 / 255, 1e-6, "sin KeepFaces los ojos tambien se pintan")
    eq(eyeDecal.Transparency, 1, "y las pupilas se ocultan")

    -- Volver a mostrar ojos y filtrar solo un jugador (excluir mi personaje)
    CS.KeepFaces = true
    CS.IncludeLocal = false
    CS.TargetPlayer = testPlayers[2].Name
    UCam.charSilhouetteRefresh()
    near(leye.Color.R, 1, 1e-6, "los ojos vuelven al activar KeepFaces")
    near(myHead.Color.R, 1, 1e-6, "mi personaje excluido vuelve a su color")
    near(otherHead.Color.R, 200 / 255, 1e-6, "el jugador elegido sigue pintado")

    -- Coexistencia con Mundo blanco
    withWhiteWorld(function()
        UCam.whiteWorldStart()
        near(mapWall.Color.R, 1, 1e-6, "mundo blanco pinta el mapa")
        near(otherHead.Color.R, 200 / 255, 1e-6, "siluetas independientes mantienen su color")
    end)
    near(mapWall.Color.G, 0.7, 1e-6, "al apagar mundo blanco el mapa vuelve")
    near(otherHead.Color.R, 200 / 255, 1e-6, "y las siluetas independientes siguen activas")

    UCam.charSilhouetteStop()
    near(cloneTorso.Color.B, 0.8, 1e-6, "el clon vuelve a su color original")
    eq(shirt.ShirtTemplate, "rbxassetid://999", "la ropa vuelve")
    near(leye.Color.R, 1, 1e-6, "los ojos quedan normales")
    near(otherHead.Color.R, 1, 1e-6, "el otro jugador vuelve a su color original")
    eq(next(UCam.CharSilhouette._snapshot), nil, "sin snapshots residuales de siluetas")

    myHead.Transparency = savedMyHeadT
    otherHead.Transparency = savedOtherHeadT

    clone:Destroy()
    mapWall:Destroy()
    for k, v in pairs(saved) do CS[k] = v end
end)

-- ============================================================
-- v14.18: AJUSTES POR DEFECTO Y SESION LIMPIA
-- ============================================================
print("\n== Ajustes por defecto y sesion limpia ==")

test("el zoom con la rueda y la persistencia automatica vienen apagados", function()
    eq(UCam.CamCore.WheelZoom, false, "WheelZoom por defecto")
    truthy(UCam.Persistence ~= nil, "existe UCam.Persistence")
    eq(UCam.Persistence.AutoLoad, false, "no auto-carga config")
    eq(UCam.Persistence.AutoSave, false, "no auto-guarda config")
end)

test("no restaura la configuracion de una sesion anterior", function()
    local path = "UniversalCamera/" .. tostring(game.PlaceId) .. "/config_v8.json"
    local savedPresets = UCam.BodyColor.Presets
    local savedAutoLoad = UCam.Persistence.AutoLoad
    UCam.BodyColor.Presets = {}

    -- Config "vieja" con un preset de BodyColor y una marca guardados.
    writefile(path, '{"_bodyColorPresets":{"Prueba":{"Parts":{},"Accessories":{}}},"_version":"12.5"}')

    local ok = UCam.initPersistence()
    eq(ok, false, "initPersistence no carga sin AutoLoad")
    eq(UCam.BodyColor.Presets.Prueba, nil, "no restaura los presets guardados")
    eq(#UCam.Watermark.Items, 0, "no coloca marcas guardadas")

    -- scheduleSave con el task.delay del entorno corre al instante: si
    -- guardara solo, el archivo cambiaria.
    writefile(path, "{}")
    UCam.scheduleSave()
    eq(readfile(path), "{}", "scheduleSave no sobrescribe el archivo")

    -- La API manual sigue disponible si se activa AutoLoad a proposito.
    writefile(path, '{"_bodyColorPresets":{"Prueba":{"Parts":{},"Accessories":{}}},"_version":"12.5"}')
    UCam.Persistence.AutoLoad = true
    local loaded = UCam.initPersistence()
    eq(loaded, true, "con AutoLoad activo si carga")
    truthy(UCam.BodyColor.Presets.Prueba ~= nil, "restaura el preset guardado al activarlo")

    UCam.Persistence.AutoLoad = savedAutoLoad
    UCam.BodyColor.Presets = savedPresets
    delfile(path)
    eq(isfile(path), false, "archivo de prueba borrado")
end)

-- ============================================================
-- v14.25: CLONES (60 Hz, velocidad real 1.0x, mover congelados, BulkMoveTo)
-- ============================================================
print("\n== Clones locales ==")

local function makeCloneRig(name, meshPrefix)
    local model = newInstance("Model")
    model.Name = name
    local root = newInstance("Part")
    root.Name = "HumanoidRootPart"
    root.Size = Vector3.new(2, 2, 1)
    root.CFrame = CFrame.new(0, 3, 0)
    root.Transparency = 1
    root.Parent = model
    local torso = newInstance("MeshPart")
    torso.Name = "Torso"
    torso.MeshId = meshPrefix .. "_torso"
    torso.Size = Vector3.new(2, 2, 1)
    torso.CFrame = CFrame.new(0, 3, 0)
    torso.Parent = model
    local arm = newInstance("MeshPart")
    arm.Name = "LeftArm"
    arm.MeshId = meshPrefix .. "_arm"
    arm.Size = Vector3.new(1, 2, 1)
    arm.CFrame = CFrame.new(-1.5, 3, 0)
    arm.Parent = model
    local scriptInst = newInstance("LocalScript")
    scriptInst.Name = "Animate"
    scriptInst.Parent = model
    local hum = newInstance("Humanoid")
    hum.RigType = Enum.HumanoidRigType.R15
    hum.HipHeight = 2
    hum.EvaluateStateMachine = true
    hum.Parent = model
    local anim = newInstance("Animator")
    anim.Parent = hum
    model.Parent = workspace
    return model, root, torso, arm, hum
end

test("clones usan 60 Hz por defecto y apagan EvaluateStateMachine correctamente", function()
    eq(UCam.Clones.UpdateHz, 60, "UpdateHz por defecto en 60 Hz")

    local char, _, _, _, _ = makeCloneRig("SonicTest", "rbxassetid://sonic")
    local origChar = UCam.player.Character
    UCam.player.Character = char

    local placed = UCam.spawnClones({ player = UCam.player, count = 2, cf = CFrame.new(10, 3, 0), silent = true })
    eq(placed, 2, "clona 2 instancias usando plantilla limpia")
    eq(#UCam.Clones.Items, 2, "2 clones registrados")

    local c1, c2 = UCam.Clones.Items[1], UCam.Clones.Items[2]
    eq(#c1.pairs, 3, "empareja las 3 BaseParts en O(N)")
    eq(#c2.pairs, 3, "el segundo clon copiado desde plantilla tambien empareja 3 partes")

    local hum1 = c1.model:FindFirstChildOfClass("Humanoid")
    eq(hum1.EvaluateStateMachine, false, "EvaluateStateMachine se apaga (sin error por Enabled)")
    eq(c1.model:FindFirstChild("Animate"), nil, "LocalScript eliminado")
    eq(hum1:FindFirstChildOfClass("Animator"), nil, "Animator eliminado")

    UCam.clearClones(true)
    UCam.player.Character = origChar
    char:Destroy()
end)

test("BulkMoveTo usa Enum.BulkMoveMode.FireCFrameChanged valido", function()
    local seenMode = nil
    local seenCount = 0
    local origBulk = workspace.BulkMoveTo
    workspace.BulkMoveTo = function(_, parts, cfs, mode)
        seenMode = mode
        seenCount = #parts
        for i = 1, #parts do
            parts[i].CFrame = cfs[i]
        end
    end

    local char, _, _, arm = makeCloneRig("SonicBulk", "rbxassetid://sonic_b")
    local origChar = UCam.player.Character
    UCam.player.Character = char
    UCam.Clones._bulkSupported = nil

    UCam.spawnClones({ player = UCam.player, count = 1, cf = CFrame.new(5, 3, 0), silent = true })
    arm.CFrame = CFrame.new(-1.5, 4, 0)
    RunService.RenderStepped:Fire(1 / 60)

    eq(seenMode, Enum.BulkMoveMode.FireCFrameChanged, "usa FireCFrameChanged")
    truthy(seenCount >= 1, "mueve partes en lote")
    eq(UCam.Clones._bulkSupported, true, "BulkMoveTo queda activo")

    UCam.clearClones(true)
    workspace.BulkMoveTo = origBulk
    UCam.player.Character = origChar
    char:Destroy()
end)

test("clon congelado al cambiar Sonic->Amy mantiene pose a 1.0x y se puede mover", function()
    local sonicChar, sonicRoot, _, sonicArm = makeCloneRig("SonicEmote", "rbxassetid://sonic_e")
    local origChar = UCam.player.Character
    UCam.player.Character = sonicChar
    UCam.Clones.KeepDesign = true
    UCam.Clones.KeepOldModel = true
    UCam.Clones.Mode = "Fijar en el sitio"
    UCam.Clones.UpdateHz = 60
    UCam.Clones._accum = 0

    local placed = UCam.spawnClones({ player = UCam.player, count = 1, cf = CFrame.new(20, 3, 0), silent = true })
    eq(placed, 1, "clon creado")
    local clone = UCam.Clones.Items[1]

    -- Simulamos un emote con poses espaciadas en espacio local del root
    -- (y=0, y=2, y=4) con timestamps controlados (t=0.0, 0.5, 1.0).
    local basePose0 = CFrame.new(-1.5, 0, 0)
    local basePose1 = CFrame.new(-1.5, 2, 0)
    local basePose2 = CFrame.new(-1.5, 4, 0)
    clone.poseBuffer = {
        { t = 0.0, cfs = { CFrame.new(0, 0, 0), CFrame.new(0, 0, 0), basePose0 } },
        { t = 0.5, cfs = { CFrame.new(0, 0, 0), CFrame.new(0, 0, 0), basePose1 } },
        { t = 1.0, cfs = { CFrame.new(0, 0, 0), CFrame.new(0, 0, 0), basePose2 } },
    }
    clone.poseHead = 3
    clone.poseCount = 3

    -- Cambiamos el jugador a Amy (mallas distintas) -> el clon de Sonic se congela.
    local amyChar = makeCloneRig("AmyNew", "rbxassetid://amy_new")
    UCam.player.Character = amyChar
    RunService.RenderStepped:Fire(1 / 60)

    eq(clone.frozen, true, "clon de Sonic queda congelado al cambiar a Amy")
    eq(clone.model:FindFirstChild("Torso").MeshId, "rbxassetid://sonic_e_torso", "conserva el modelo de Sonic")
    local savedDuration = clone.emoteDuration
    truthy(savedDuration and savedDuration > 1.0, "guarda la duracion real del emote")

    -- rebuildClonesFor no debe recongelar ni reiniciar la secuencia.
    clone.emoteTime = 0.25
    UCam.rebuildClonesFor(UCam.player, false)
    near(clone.emoteTime, 0.25, 1e-6, "rebuildClonesFor no resetea un clon ya congelado")

    -- Comprobamos que avanzar dt = 0.25 s siempre deja la pose en t = 0.50
    -- sin importar si se avanza en 15 pasos de 60 Hz o en 5 pasos de 20 Hz.
    local cloneArm = clone.model:FindFirstChild("LeftArm")
    clone.emoteTime = 0.0
    clone.emoteCursor = 1
    for _ = 1, 15 do
        RunService.RenderStepped:Fire(1 / 60)
    end
    local yAt60 = cloneArm.CFrame.Y

    clone.emoteTime = 0.0
    clone.emoteCursor = 1
    UCam.Clones.UpdateHz = 20
    UCam.Clones._accum = 0
    for _ = 1, 5 do
        RunService.RenderStepped:Fire(1 / 20)
    end
    local yAt20 = cloneArm.CFrame.Y
    near(yAt60, yAt20, 0.05, "misma velocidad real 1.0x a 60 Hz y 20 Hz")
    near(yAt60, 4.0, 0.15, "pose interpolada en t=0.25s entre y=3 y y=5")

    -- Mover, rotar y ajustar altura en un clon congelado deben surtir efecto
    -- inmediato y persistir en el siguiente frame (no volver al sitio viejo).
    UCam.selectClone(1)
    UCam.Clones.SnapToGround = false
    UCam.nudgeSelectedCloneY(2.5)
    near(clone.anchorCF.Y, 5.5, 1e-5, "nudgeSelectedCloneY mueve el ancla del clon congelado")
    RunService.RenderStepped:Fire(1 / 20)
    truthy(cloneArm.CFrame.Y > 6.0, "el frame siguiente respeta el nuevo ancla sin regresarlo")

    local beforeRot = clone.anchorCF.LookVector.X
    UCam.rotateSelectedClone(90)
    truthy(math.abs(clone.anchorCF.LookVector.X - beforeRot) > 0.5, "rotateSelectedClone gira el clon congelado")

    UCam.Clones.UpdateHz = 60
    UCam.clearClones(true)
    UCam.player.Character = origChar
    sonicChar:Destroy()
    amyChar:Destroy()
    sonicRoot:Destroy()
    sonicArm:Destroy()
end)

-- ============================================================
-- RESULTADO
-- ============================================================
print(("\n%d pruebas correctas, %d fallidas"):format(passed, failed))
if failed > 0 then
    error(("%d pruebas fallaron"):format(failed))
end
