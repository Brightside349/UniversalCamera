-- ============================================================
-- Universal Camera Pro v8 · 05_persistence
-- Persistencia de configuracion via writefile/readfile + JSON.
-- Guarda el estado completo de UCam en un archivo JSON local
-- para que los ajustes sobrevivan entre sesiones.
--
-- Dependencias: 00_config
-- Expone (UCam.*):
--   Persistence (tabla con toda la logica), saveConfig, loadConfig,
--   scheduleSave, exportConfig, importConfig, resetConfig
-- ============================================================
local UCam = _G.UCam

-- ============================================================
-- DETECCION DE CAPACIDAD DE FILESYSTEM
-- ============================================================
local HAS_FS = (typeof(writefile) == "function" and typeof(readfile) == "function" and typeof(makefolder) == "function")
UCam.HasFileSystem = HAS_FS

-- ============================================================
-- CONFIG
-- ============================================================
local FOLDER      = "UniversalCamera"
local FILE        = "config_v8.json"
local AUTOSAVE_DELAY = 3.0  -- segundos de debounce

local HttpService = game:GetService("HttpService")

-- ============================================================
-- SERIALIZADORES (tabla -> JSON-safe)
-- ============================================================
local function serColor3(c)   return { r = c.R, g = c.G, b = c.B } end
local function serVector3(v)  return { x = v.X, y = v.Y, z = v.Z } end
local function serCFrame(cf)
    local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = cf:GetComponents()
    return { x=x, y=y, z=z, r00=r00, r01=r01, r02=r02, r10=r10, r11=r11, r12=r12, r20=r20, r21=r21, r22=r22 }
end

-- ============================================================
-- DESERIALIZADORES (JSON-safe -> tabla)
-- ============================================================
local function desColor3(t)   return Color3.new(t.r, t.g, t.b) end

-- v14.3: el mismo schema se usa al guardar y al cargar. DesColor3 solo
-- entiende tablas, así que un Color3 se perdía al guardar; este helper
-- acepta las dos formas.
local function colorSchema(value)
    if typeof(value) == "Color3" then return serColor3(value) end
    if type(value) == "table" then
        local ok, color = pcall(desColor3, value)
        if ok then return color end
    end
    return nil
end

local function desColor3Safe(value)
    if type(value) ~= "table" then return nil end
    local ok, color = pcall(desColor3, value)
    return ok and color or nil
end
local function desVector3(t)  return Vector3.new(t.x, t.y, t.z) end
local function desCFrame(t)
    return CFrame.new(t.x, t.y, t.z, t.r00, t.r01, t.r02, t.r10, t.r11, t.r12, t.r20, t.r21, t.r22)
end

-- ============================================================
-- SCHEMA: qué campos persistir de cada tabla UCam.*
-- Formato: { campo = serializer_fn }
-- serializer_fn == nil  -> copiar raw (string/number/boolean/table simple)
-- ============================================================
local SCHEMA = {
    -- Cámara libre / modo
    camMode              = nil,
    currentSpeed         = nil,
    MOUSE_SENSITIVITY    = nil,
    SPRINT_MULTIPLIER    = nil,

    -- Modos de cámara (parametros)
    Orbit = {
        Distance = nil, Height = nil, Speed = nil,
    },
    Follow = {
        Distance = nil, Height = nil, SideOffset = nil,
    },
    Lateral = {
        Distance = nil, Height = nil,
    },
    CrashZoom = {
        EndFOV = nil, Duration = nil,
    },
    Vertigo = {
        MinDistance = nil, MaxDistance = nil, Speed = nil, BaseFOV = nil,
    },
    Crane = {
        Height = nil, MinHeight = nil, MaxHeight = nil, SpinSpeed = nil,
    },
    Dolly = {
        Distance = nil,
    },
    Handheld = {
        Intensity = nil, Frequency = nil, Roll = nil,
    },
    RollAxis = {
        Speed = nil, Direction = nil,
    },
    FPVDrone = { Inertia = nil, RollSpeed = nil, MaxRoll = nil },
    Snorricam = { Distance = nil, HeightOffset = nil },
    SecurityCam = { PanSpeed = nil, PanAngle = nil },

    -- Keybinds
    Keybinds = {
        Forward = nil, Backward = nil, Left = nil, Right = nil,
        Up = nil, Down = nil, Sprint = nil,
    },

    -- Cinematic
    Letterbox = { HeightRatio = nil },
    Bloom = { Intensity = nil, Size = nil, Threshold = nil },
    DOF = { FarIntensity = nil, NearIntensity = nil, FocusDistance = nil, InFocusRadius = nil },
    SunRays = { Intensity = nil, Spread = nil },
    Vignette = {
        Intensity = nil, Smoothness = nil,
        Color = desColor3,  -- v8.1 FIX: usar desColor3 para deserializar {r,g,b} → Color3
    },
    Shake = { Intensity = nil, Pattern = nil },
    FovPulse = { Amplitude = nil, Speed = nil },

    -- CamCore (smooth zoom, auto-exposure)
    -- v11: MotionBlur/MBAmount retirados del schema (feature eliminada).
    CamCore = {
        SmoothZoom = nil, ZoomSpeed = nil,
        WheelZoom = nil, ZoomStep = nil,
        AutoExposure = nil,
        ExposureRange = { min = nil, max = nil },
        -- SavedPositions NO va aquí: ver serializeCameraPositions
    },

    -- Auto-HUD
    AutoHUD = { Enabled = nil },

    -- v13.8: baile local (la tabla Dances no se persiste: es codigo).
    Emotes = {
        Enabled = nil, AutoPlay = nil, CancelOnMove = nil,
        Loop = nil, Key = nil, Speed = nil, Source = nil,
    },
    -- v14.3: estilo de la marca de agua (las marcas colocadas se guardan
    -- aparte, en _watermarks, porque llevan CFrame y Color3).
    Watermark = {
        Mode = nil, Text = nil, Font = nil,
        TextSize = nil, Depth = nil, DepthColor = colorSchema,
        TextColor = colorSchema, TextTransparency = nil,
        Stroke = nil, StrokeThickness = nil, StrokeColor = colorSchema,
        StrokeTransparency = nil,
        Background = nil, BackgroundColor = colorSchema, BackgroundTransparency = nil,
        Align = nil, AlwaysOnTop = nil,
        MoveDistance = nil, SnapToGround = nil,
    },
    Capture = { Countdown = nil, HideGuides = nil },
    LookAtLock = { HeightOffset = nil, Smoothing = nil },
    Guides = { Enabled = nil, Type = nil, Opacity = nil },

    -- v14.4: mundo blanco. Enabled no se guarda (repintar el mapa entero
    -- al cargar sería una sorpresa) y los marcados son de sesión: apuntan
    -- a instancias que no existen entre partidas.
    WhiteWorld = {
        KeepFaces = nil, HideDetails = nil, FlatLight = nil, Sky = nil,
        HideNames = nil, IncludeLocal = nil, IncludeOthers = nil,
        IncludeClones = nil, FogDistance = nil, PickScope = nil,
        WorldColor = function(value)
            local color = colorSchema(value)
            -- v14.4.2: el blanco pleno de las versiones anteriores se migra
            -- al gris por defecto (#9b9b9b); sobreexpone menos las tomas.
            if color and color.R > 0.999 and color.G > 0.999 and color.B > 0.999 then
                return Color3.fromRGB(155, 155, 155)
            end
            return color
        end,
        SilhouetteColor = colorSchema,
    },

    CharSilhouette = {
        Color = colorSchema,
        Flat = nil,
        KeepFaces = nil,
        HideNames = nil,
        IncludeLocal = nil,
        IncludeOthers = nil,
        IncludeClones = nil,
    },

    -- Lighting
    LightingTweaks = {
        ClockTime = nil, ExposureCompensation = nil,
        FogColor = desColor3, FogStart = nil, FogEnd = nil,  -- v8.1 FIX
        OutdoorAmbient = desColor3, Ambient = desColor3,      -- v8.1 FIX
        Brightness = nil, ShadowsEnabled = nil, ShadowIntensity = nil,
        SkyboxAssetId = nil,
    },

    -- PathVisualizer
    PathVisualizer = { Enabled = nil },

    -- Filtros
    currentFilterIndex = nil,
    LookIntensity = nil,
    FilterTransition = { Enabled = nil, Speed = nil },
    FilterCombine = { Enabled = nil, IndexA = nil, IndexB = nil, Mix = nil },
    -- CustomFilters NO va aquí: se serializa con funciones especiales
    -- (un schema vacío {} haría que serializeValue devuelva {} siempre)

    -- Espectador
    Spectate = {
        Mode = nil, Smoothing = nil, Distance = nil, Height = nil,
        FOV = nil, UseCustomFOV = nil, HideSelf = nil,
        AntiClip = nil, AutoJump = nil, ZoomScroll = nil, OnlyFavorites = nil,
    },

    -- Editor de filtros custom (estado del editor)
    customEditing = {
        Brightness = nil, Contrast = nil, Saturation = nil,
        R = nil, G = nil, B = nil,
    },

    -- Fun module (parametros que el usuario ajusta)
    Fun = {
        Mount = { Anchor = nil, HeightOffset = nil, FollowRotation = nil },
        Gravity = { Mode = nil, Custom = nil },
        SuperJump = { Power = nil },
        SpeedBoost = { WalkSpeed = nil },
        BodySpin = { Speed = nil, Axis = nil },
        Rainbow = { Speed = nil },
        Trail = { Width = nil, Duration = nil, Color = desColor3, Type = nil, Rainbow = nil, Painting = nil },  -- v8.1 FIX
        Disco = { Size = nil, Color = desColor3, Shape = nil, AnimatedLights = nil, Mirror = nil },            -- v8.1 FIX
        Particles = { Type = nil, Intensity = nil, Color = desColor3 },                                       -- v8.1 FIX
        Fly = { Speed = nil },
    },

    -- v9: notificaciones (modo / duración / silencio en tomas)
    Config = {
        Notifications = { Mode = nil, Duration = nil, MuteOnCapture = nil },
    },

    -- BodyColor: presets custom del usuario (se serializan aparte)
    BodyColor = {
        RainbowSpeed = nil, RainbowPart = nil,
    },

    -- Waypoint / Director
    Waypoint = {
        Duration = nil, Loop = nil, Easing = nil,
        UseFOV = nil, FOV = nil, UseRoll = nil, Roll = nil,
        CurveMode = nil, PreviewArrows = nil,
        Next = { useFOV = nil, fov = nil, roll = nil, speed = nil, hold = nil, label = nil },
    },
    Director = {
        SavedRoutes = nil,
    },

    -- Shot Builder v12.2
    ShotBuilder = {
        Template = nil, TargetMode = nil, Duration = nil,
        ArcDegrees = nil, DistanceScale = nil, HeightOffset = nil,
        Library = nil,
    },

    -- v13.7: ajustes del Replay (los demos se guardan aparte, en .ucamdemo)
    Demo = {
        Rate = nil, MaxDuration = nil, MaxActors = nil,
        IncludeLocal = nil, IncludeOthers = nil, IncludeProps = nil,
        HideLive = nil, Loop = nil, Speed = nil,
    },
    DemoTakes = {
        Duration = nil, Easing = nil, HideUI = nil, Letterbox = nil,
    },

    -- TimeControl
    -- v8.1: Módulos eliminados (SlowMo, TimeControl, Combos, Macros, AudioReactive, FiltersPro)
    -- Ya no se persisten
}

-- ============================================================
-- HELPERS de serialización / deserialización genérica
-- ============================================================
local function serializeValue(schemaEntry, value)
    if value == nil then return nil end
    if type(schemaEntry) == "function" then
        local ok, res = pcall(schemaEntry, value)
        return ok and res or nil
    elseif type(schemaEntry) == "table" then
        -- Array serializer (CFrame, Vector3, Color3)
        if schemaEntry[1] and type(schemaEntry[1]) == "function" then
            local out = {}
            for i, item in ipairs(value) do
                local ok, res = pcall(schemaEntry[1], item)
                out[i] = ok and res or nil
            end
            return out
        end
        -- Nested schema (table campos)
        if type(value) ~= "table" then return nil end
        local out = {}
        for k, subSchema in pairs(schemaEntry) do
            out[k] = serializeValue(subSchema, value[k])
        end
        return out
    else
        -- Raw copy (number, string, bool, plain table)
        local t = typeof(value)
        if t == "number" or t == "string" or t == "boolean" then
            return value
        elseif t == "table" then
            -- Deep copy de tablas simples
            local function deepCopy(tbl)
                local out = {}
                for k, v in pairs(tbl) do
                    local tv = type(v)
                    if tv == "number" or tv == "string" or tv == "boolean" then
                        out[k] = v
                    elseif tv == "table" then
                        out[k] = deepCopy(v)
                    end
                end
                return out
            end
            return deepCopy(value)
        end
        return nil
    end
end

local function deserializeValue(schemaEntry, savedValue)
    if savedValue == nil then return nil end
    if type(schemaEntry) == "function" then
        local ok, res = pcall(schemaEntry, savedValue)
        return ok and res or nil
    elseif type(schemaEntry) == "table" then
        -- Array deserializer
        if schemaEntry[1] and type(schemaEntry[1]) == "function" then
            local out = {}
            for i, item in ipairs(savedValue) do
                local ok, res = pcall(schemaEntry[1], item)
                out[i] = ok and res or nil
            end
            return out
        end
        if type(savedValue) ~= "table" then return nil end
        local out = {}
        for k, subSchema in pairs(schemaEntry) do
            out[k] = deserializeValue(subSchema, savedValue[k])
        end
        return out
    else
        return savedValue
    end
end

-- ============================================================
-- Serializadores especializados para CustomFilters
-- Cada filtro: { Name=string, Brightness/Contrast/Saturation=number,
--                TintColor=Color3 } — Color3 no es JSON-safe.
-- ============================================================
local function serializeCustomFilters(filters)
    if type(filters) ~= "table" then return nil end
    local out = {}
    for i, f in ipairs(filters) do
        if type(f) == "table" then
            local nf = {}
            for k, v in pairs(f) do
                local tv = typeof(v)
                if tv == "number" or tv == "string" or tv == "boolean" then
                    nf[k] = v
                elseif tv == "Color3" then
                    nf[k] = { r = v.R, g = v.G, b = v.B }
                end
            end
            out[i] = nf
        end
    end
    if next(out) == nil then return nil end
    return out
end

local function deserializeCustomFilters(saved)
    if type(saved) ~= "table" then return nil end
    local out = {}
    for i, f in ipairs(saved) do
        if type(f) == "table" then
            local nf = {}
            for k, v in pairs(f) do
                if k == "TintColor" and type(v) == "table" then
                    nf[k] = Color3.new(v.r or 1, v.g or 1, v.b or 1)
                else
                    nf[k] = v
                end
            end
            out[i] = nf
        end
    end
    if next(out) == nil then return nil end
    return out
end

-- ============================================================
-- Serializador para CamCore.SavedPositions (diccionario slot->CFrame)
-- ============================================================
local function serializeCameraPositions(pos)
    if type(pos) ~= "table" then return nil end
    local out = {}
    for slot, cf in pairs(pos) do
        if typeof(cf) == "CFrame" then
            out[tostring(slot)] = serCFrame(cf)
        end
    end
    if next(out) == nil then return nil end
    return out
end

local function deserializeCameraPositions(saved)
    if type(saved) ~= "table" then return nil end
    local out = {}
    for slot, cfTable in pairs(saved) do
        local slotNum = tonumber(slot)
        if slotNum and type(cfTable) == "table" then
            local ok, cf = pcall(desCFrame, cfTable)
            if ok then out[slotNum] = cf end
        end
    end
    if next(out) == nil then return nil end
    return out
end

-- ============================================================
-- Serializador para BodyColor.Presets (v8.1 FIX crítico #2)
-- Cada preset: { Parts = {[k]={Color, Material, Transparency}},
--               Accessories = {...} } — Color(Color3) se pierde
-- y Material puede ser EnumItem → convertirlos a JSON-safe.
-- ============================================================
local function serializeBodyColorPresets(presets)
    if type(presets) ~= "table" then return nil end
    local function serValue(v)
        if type(v) ~= "table" then return nil end
        local out = {}
        if typeof(v.Color) == "Color3" then out.Color = serColor3(v.Color) end
        local m = v.Material
        if typeof(m) == "EnumItem" or type(m) == "string" then out.Material = tostring(m) end
        out.Transparency = v.Transparency
        return out
    end
    local out = {}
    for name, preset in pairs(presets) do
        if type(preset) == "table" then
            local p = {}
            if type(preset.Parts) == "table" then
                p.Parts = {}
                for k, v in pairs(preset.Parts) do p.Parts[k] = serValue(v) end
            end
            if type(preset.Accessories) == "table" then
                p.Accessories = serValue(preset.Accessories)
            end
            out[name] = p
        end
    end
    if next(out) == nil then return nil end
    return out
end

local function deserializeBodyColorPresets(saved)
    if type(saved) ~= "table" then return nil end
    local function desValue(v)
        if type(v) ~= "table" then return { Color = nil, Material = nil, Transparency = 0 } end
        local out = { Color = nil, Material = v.Material, Transparency = v.Transparency or 0 }
        if type(v.Color) == "table" then
            out.Color = Color3.new(v.Color.r or 1, v.Color.g or 1, v.Color.b or 1)
        end
        return out
    end
    local out = {}
    for name, preset in pairs(saved) do
        if type(preset) == "table" then
            local p = { Parts = {}, Accessories = {} }
            if type(preset.Parts) == "table" then
                for k, v in pairs(preset.Parts) do p.Parts[k] = desValue(v) end
            end
            if type(preset.Accessories) == "table" then
                p.Accessories = desValue(preset.Accessories)
            end
            out[name] = p
        end
    end
    if next(out) == nil then return nil end
    return out
end

-- ============================================================
-- Serializador para Keybinds (v8.1: EnumItem → string)
-- Si un keybind guarda un Enum.KeyCode en vez de un string,
-- convertir al nombre para que JSONEncode no explote.
-- ============================================================
local function serEnumOrString(v)
    local t = typeof(v)
    if t == "EnumItem" then return v.Name end
    return v
end

-- v8.1 FIX: Spectate.Favorites guarda instancias Player → JSON explota.
-- Se serializan como nombres de jugador (typeof, no type: las Instances son userdata).
local function serFavorites(favs)
    if type(favs) ~= "table" then return nil end
    local out = {}
    for _, p in ipairs(favs) do
        if typeof(p) == "Instance" then
            if p.Name then out[#out + 1] = p.Name end
        elseif type(p) == "string" then
            out[#out + 1] = p
        end
    end
    if next(out) == nil then return nil end
    return out
end

-- ============================================================
-- v11: Serializador de PROPS locales
-- Cada prop: { assetId (number), cf (12 componentes), scale, canCollide, name }
-- ============================================================
local function serializeProps(items)
    if type(items) ~= "table" or #items == 0 then return nil end
    local out = {}
    for i, item in ipairs(items) do
        if type(item) == "table" and item.assetId and typeof(item.cf) == "CFrame" then
            out[#out + 1] = {
                assetId   = item.assetId,
                cf        = serCFrame(item.cf),
                scale     = tonumber(item.scale) or 1,
                canCollide = item.canCollide == true,
                name      = tostring(item.name or ""):sub(1, 60),
            }
        end
    end
    if #out == 0 then return nil end
    return out
end

local function serColor3Safe(color)
    if typeof(color) == "Color3" then return serColor3(color) end
    return nil
end

-- v14.3: marcas de agua en texto.
-- Cada marca: texto, CFrame, modo (Cartel/Plano) y estilo completo.
local function serializeWatermarks(items)
    if type(items) ~= "table" or #items == 0 then return nil end
    local out = {}
    for _, item in ipairs(items) do
        if type(item) == "table" and typeof(item.cf) == "CFrame" then
            out[#out + 1] = {
                text                   = tostring(item.text or ""):sub(1, 120),
                cf                     = serCFrame(item.cf),
                mode                   = tostring(item.mode or "Cartel"),
                font                   = tostring(item.font or "GothamBlack"),
                textSize               = tonumber(item.textSize) or 1,
                depth                  = tonumber(item.depth) or 0.5,
                depthColor             = serColor3Safe(item.depthColor),
                color                  = serColor3Safe(item.color),
                textTransparency       = tonumber(item.textTransparency) or 0,
                stroke                 = item.stroke == true,
                strokeThickness        = tonumber(item.strokeThickness) or 2,
                strokeColor            = serColor3Safe(item.strokeColor),
                strokeTransparency     = tonumber(item.strokeTransparency) or 0.15,
                background             = item.background == true,
                backgroundColor        = serColor3Safe(item.backgroundColor),
                backgroundTransparency = tonumber(item.backgroundTransparency) or 0.45,
                align                  = tostring(item.align or "Centro"),
                alwaysOnTop            = item.alwaysOnTop ~= false,
            }
        end
    end
    if #out == 0 then return nil end
    return out
end

local function deserializeWatermarks(saved)
    if type(saved) ~= "table" then return nil end
    local out = {}
    for _, p in ipairs(saved) do
        if type(p) == "table" and type(p.cf) == "table" then
            local ok, cf = pcall(desCFrame, p.cf)
            if ok then
                out[#out + 1] = {
                    text                   = tostring(p.text or ""),
                    cf                     = cf,
                    mode                   = p.mode,
                    font                   = p.font,
                    textSize               = tonumber(p.textSize),
                    depth                  = tonumber(p.depth),
                    depthColor             = desColor3Safe(p.depthColor),
                    color                  = desColor3Safe(p.color),
                    textTransparency       = tonumber(p.textTransparency),
                    stroke                 = p.stroke == true,
                    strokeThickness        = tonumber(p.strokeThickness),
                    strokeColor            = desColor3Safe(p.strokeColor),
                    strokeTransparency     = tonumber(p.strokeTransparency),
                    background             = p.background == true,
                    backgroundColor        = desColor3Safe(p.backgroundColor),
                    backgroundTransparency = tonumber(p.backgroundTransparency),
                    align                  = p.align,
                    alwaysOnTop            = p.alwaysOnTop ~= false,
                }
            end
        end
    end
    if #out == 0 then return nil end
    return out
end

local function deserializeProps(saved)
    if type(saved) ~= "table" then return nil end
    local out = {}
    for _, p in ipairs(saved) do
        if type(p) == "table" and tonumber(p.assetId) and type(p.cf) == "table" then
            local ok, cf = pcall(desCFrame, p.cf)
            if ok then
                out[#out + 1] = {
                    assetId    = tonumber(p.assetId),
                    cf         = cf,
                    scale      = tonumber(p.scale) or 1,
                    canCollide = p.canCollide == true,
                    name       = tostring(p.name or ""),
                }
            end
        end
    end
    if #out == 0 then return nil end
    return out
end

-- ============================================================
-- NÚCLEO: construir tabla JSON-safe desde UCam.* según SCHEMA
local function buildConfigTable()
    local cfg = {}
    for topKey, schemaEntry in pairs(SCHEMA) do
        local src = UCam[topKey]
        if src ~= nil then
            cfg[topKey] = serializeValue(schemaEntry, src)
        end
    end
    -- v8 FIX: filtros custom con TintColor Color3 → {r,g,b}
    cfg._customFilters = serializeCustomFilters(UCam.CustomFilters)
    -- Posiciones de cámara guardadas: serialización especializada (dict slot->CFrame)
    cfg._cameraPositions = serializeCameraPositions(UCam.CamCore and UCam.CamCore.SavedPositions)
    -- v8.1 FIX (crítico #2): presets de BodyColor (Color3/EnumItem)
    cfg._bodyColorPresets = serializeBodyColorPresets(UCam.BodyColor and UCam.BodyColor.Presets)
    -- v14.3: marcas de agua (texto, CFrame y estilo)
    cfg._watermarks = serializeWatermarks(UCam.Watermark and UCam.Watermark.Items)
    -- v8.1 FIX (riesgo #S.Keybinds): keybinds nunca deben contener EnumItem
    if UCam.Keybinds then
        local kb = {}
        for k, v in pairs(UCam.Keybinds) do kb[k] = serEnumOrString(v) end
        cfg.Keybinds = kb
    end
    -- v8.1 FIX: Spectate.Favorites guarda instancias Player (riesgo JSON).
    -- Persistir solo los nombres.
    if UCam.Spectate and type(UCam.Spectate.Favorites) == "table" then
        local names = serFavorites(UCam.Spectate.Favorites)
        if names then cfg.SpectateNames = names end
    end
    -- Director routes son strings → raw copy ya cubierto por SCHEMA
    return cfg
end

-- ============================================================
-- PATH del archivo
-- ============================================================
local function getSavePath()
    local placeId = tostring(game.PlaceId)
    return FOLDER .. "/" .. placeId .. "/" .. FILE
end

local function ensureFolder()
    if not HAS_FS then return false end
    local ok, err = pcall(function()
        makefolder(FOLDER)
        makefolder(FOLDER .. "/" .. tostring(game.PlaceId))
    end)
    return ok
end

-- ============================================================
-- API PÚBLICA
-- ============================================================
local saveTimer = nil

function UCam.saveConfig()
    if not HAS_FS then
        return false, "WriteFile no disponible"
    end
    if not ensureFolder() then
        return false, "No se pudo crear la carpeta"
    end

    local cfg = buildConfigTable()
    -- Campos extra no en SCHEMA pero que queremos persistir
    cfg._version = "12.5"
    cfg._savedAt = os.time()
    -- v11: props locales (assetId + CFrame + escala + colisión)
    cfg._props = serializeProps(UCam.Props and UCam.Props.Items)
    if UCam.Scenes then cfg._scenes = UCam.Scenes.Slots or {} end
    if UCam.UISettings then cfg._uiSettings = UCam.UISettings end
    if UCam.Gamepad then cfg._gamepad = { Enabled = UCam.Gamepad.Enabled } end
    -- v14.8: marca de la migracion que apaga el baile por defecto (ver
    -- loadConfig). Sin ella, una config vieja volveria a encenderlo.
    cfg._emotesOff = true

    local ok, json = pcall(function() return HttpService:JSONEncode(cfg) end)
    if not ok then
        return false, "JSONEncode falló: " .. tostring(json)
    end

    local path = getSavePath()
    local wOk, wErr = pcall(writefile, path, json)
    if not wOk then
        return false, "writefile falló: " .. tostring(wErr)
    end
    return true
end

function UCam.loadConfig()
    if not HAS_FS then return false, "FileSystem no disponible" end
    local path = getSavePath()
    local rOk, data = pcall(readfile, path)
    if not rOk or not data then
        return false, "No hay archivo de configuración"
    end

    local jOk, cfg = pcall(function() return HttpService:JSONDecode(data) end)
    if not jOk or type(cfg) ~= "table" then
        return false, "JSONDecode falló o datos corruptos"
    end

    -- Aplicar cada tabla del config a UCam.*
    for topKey, schemaEntry in pairs(SCHEMA) do
        local saved = cfg[topKey]
        if saved ~= nil then
            local restored = deserializeValue(schemaEntry, saved)
            if restored ~= nil then
                if type(restored) == "table" and UCam[topKey] and type(UCam[topKey]) == "table" then
                    -- Merge: copiar campos restaurados sobre el estado actual
                    local function deepMerge(dst, src)
                        for k, v in pairs(src) do
                            if type(v) == "table" and type(dst[k]) == "table" then
                                deepMerge(dst[k], v)
                            else
                                dst[k] = v
                            end
                        end
                    end
                    deepMerge(UCam[topKey], restored)
                else
                    UCam[topKey] = restored
                end
            end
        end
    end

    -- CustomFilters: reemplazar directamente (es una tabla de presets)
    if cfg.CustomFilters and type(cfg.CustomFilters) == "table" then
        UCam.CustomFilters = cfg.CustomFilters
    end
    -- v8 FIX: CustomFilters se serializan con funciones especiales
    -- (ver buildConfigTable) — los TintColor (Color3) se restauran
    -- desde su forma {r,g,b}.
    if cfg._customFilters then
        UCam.CustomFilters = deserializeCustomFilters(cfg._customFilters)
    end
    -- v8.1 FIX (crítico #2): presets de BodyColor con Color3/EnumItem
    if cfg._bodyColorPresets then
        local presets = deserializeBodyColorPresets(cfg._bodyColorPresets)
        if presets and UCam.BodyColor then UCam.BodyColor.Presets = presets end
    end
    if cfg.Director and cfg.Director.SavedRoutes then
        UCam.Director.SavedRoutes = cfg.Director.SavedRoutes
    end
    -- Posiciones de cámara guardadas: reemplazo directo
    if cfg._cameraPositions then
        local pos = deserializeCameraPositions(cfg._cameraPositions)
        if pos then
            UCam.CamCore.SavedPositions = pos
        end
    end
    if cfg._scenes and UCam.Scenes then UCam.Scenes.Slots = cfg._scenes end
    if cfg._uiSettings and UCam.UISettings then
        for key, value in pairs(cfg._uiSettings) do UCam.UISettings[key] = value end
        if UCam.applyUISettings then UCam.applyUISettings() end
    end
    if cfg._gamepad and UCam.Gamepad then UCam.Gamepad.Enabled = cfg._gamepad.Enabled == true end
    -- v14.8: Emotes arranca APAGADO (tecla G y auto-play). Las configuraciones
    -- guardadas antes de esta version lo traian encendido, asi que se apaga
    -- una sola vez; a partir de ahi manda lo que el usuario elija, porque el
    -- guardado ya lleva la marca _emotesOff.
    if UCam.Emotes and cfg._emotesOff ~= true then
        UCam.Emotes.Enabled = false
        UCam.Emotes.AutoPlay = false
    end
    -- v11: re-spawnear props guardados de este place
    if cfg._props then
        local restored = deserializeProps(cfg._props)
        if restored and UCam.spawnPropsFromData then
            task.spawn(function()
                -- Esperar a que el mundo exista antes de colocar los props
                task.wait(2)
                -- v14.22: no spawnear si el script se descargo o se recargo
                -- entre medio.
                if _G.UCam ~= UCam or UCam._aborted or UCam.Initialized == false then return end
                UCam.spawnPropsFromData(restored)
            end)
        end
    end
    -- v14.3: re-spawnear las marcas de agua guardadas de este place
    if cfg._watermarks then
        local restored = deserializeWatermarks(cfg._watermarks)
        if restored and UCam.spawnWatermarksFromData then
            task.spawn(function()
                task.wait(2)
                if _G.UCam ~= UCam or UCam._aborted or UCam.Initialized == false then return end
                UCam.spawnWatermarksFromData(restored)
            end)
        end
    end
    -- v8.1 FIX: restaurar favoritos desde nombres resueltos a instancias Player
    if cfg.SpectateNames and type(cfg.SpectateNames) == "table" and UCam.Spectate then
        local favs = {}
        for _, name in ipairs(cfg.SpectateNames) do
            local p = UCam.Players:FindFirstChild(name)
            if p and p ~= UCam.player then table.insert(favs, p) end
        end
        UCam.Spectate.Favorites = favs
    end

    return true
end

-- ============================================================
-- AUTOSAVE con debounce
-- ============================================================
function UCam.scheduleSave()
    -- v14.18: sin AutoSave no se escribe nada solo. Antes cada cambio disparaba
    -- un JSONEncode completo (props, marcas, rutas...) y escribia el archivo
    -- aunque la siguiente sesion ya no lo iba a leer.
    if not (UCam.Persistence and UCam.Persistence.AutoSave) then
        return false
    end
    if saveTimer then task.cancel(saveTimer) end
    saveTimer = task.delay(AUTOSAVE_DELAY, function()
        saveTimer = nil
        pcall(UCam.saveConfig)
    end)
    return true
end

-- ============================================================
-- EXPORT / IMPORT (Base64 string para compartir)
-- ============================================================
function UCam.exportConfig()
    local cfg = buildConfigTable()
    local ok, json = pcall(function() return HttpService:JSONEncode(cfg) end)
    if not ok then return nil, "JSONEncode falló" end
    return HttpService:Base64Encode(json)
end

function UCam.importConfig(base64)
    local ok1, json = pcall(function() return HttpService:Base64Decode(base64) end)
    if not ok1 then return false, "Base64Decode falló" end
    local ok2, cfg = pcall(function() return HttpService:JSONDecode(json) end)
    if not ok2 then return false, "JSONDecode falló" end

    for topKey, schemaEntry in pairs(SCHEMA) do
        local saved = cfg[topKey]
        if saved ~= nil then
            local restored = deserializeValue(schemaEntry, saved)
            if restored ~= nil then
                if type(restored) == "table" and type(UCam[topKey]) == "table" then
                    local function deepMerge(dst, src)
                        for k, v in pairs(src) do
                            if type(v) == "table" and type(dst[k]) == "table" then
                                deepMerge(dst[k], v)
                            else
                                dst[k] = v
                            end
                        end
                    end
                    deepMerge(UCam[topKey], restored)
                else
                    UCam[topKey] = restored
                end
            end
        end
    end

    if cfg.CustomFilters and type(cfg.CustomFilters) == "table" then
        UCam.CustomFilters = cfg.CustomFilters
    end
    -- v8 FIX: restaurar filtros custom desde el formato especial
    if cfg._customFilters then
        local restored = deserializeCustomFilters(cfg._customFilters)
        if restored then UCam.CustomFilters = restored end
    end
    -- v8.1 FIX (crítico #3): importConfig restaura posiciones de cámara
    -- y presets de BodyColor.
    if cfg.Director and cfg.Director.SavedRoutes and UCam.Director then
        UCam.Director.SavedRoutes = cfg.Director.SavedRoutes
    end
    if cfg._cameraPositions then
        local pos = deserializeCameraPositions(cfg._cameraPositions)
        if pos and UCam.CamCore then UCam.CamCore.SavedPositions = pos end
    end
    if cfg._bodyColorPresets then
        local presets = deserializeBodyColorPresets(cfg._bodyColorPresets)
        if presets and UCam.BodyColor then UCam.BodyColor.Presets = presets end
    end
    -- v11: props de una config importada (solo si el usuario no tiene props aún)
    if cfg._props and UCam.Props and #UCam.Props.Items == 0 then
        local restored = deserializeProps(cfg._props)
        if restored and UCam.spawnPropsFromData then
            task.spawn(function()
                task.wait(2)
                if _G.UCam ~= UCam or UCam._aborted or UCam.Initialized == false then return end
                UCam.spawnPropsFromData(restored)
            end)
        end
    end
    -- v14.3: marcas de agua de una config importada
    if cfg._watermarks and UCam.Watermark and #UCam.Watermark.Items == 0 then
        local restored = deserializeWatermarks(cfg._watermarks)
        if restored and UCam.spawnWatermarksFromData then
            task.spawn(function()
                task.wait(2)
                if _G.UCam ~= UCam or UCam._aborted or UCam.Initialized == false then return end
                UCam.spawnWatermarksFromData(restored)
            end)
        end
    end
    -- v8.1 FIX: restaurar favoritos desde nombres
    if cfg.SpectateNames and type(cfg.SpectateNames) == "table" and UCam.Spectate then
        local favs = {}
        for _, name in ipairs(cfg.SpectateNames) do
            local p = UCam.Players:FindFirstChild(name)
            if p and p ~= UCam.player then table.insert(favs, p) end
        end
        UCam.Spectate.Favorites = favs
    end

    return true
end

function UCam.resetConfig()
    UCam.DEFAULTS = UCam.DEFAULTS or {}
    -- Los defaults se aplican via ui/inicio.lua → botón Restablecer
    -- Aquí solo borramos el archivo persistido
    if HAS_FS then
        local dOk = pcall(function() delfile(getSavePath()) end)
        return dOk
    end
    return false
end

-- ============================================================
-- Auto-load al cargar este módulo (llamado desde 90_init)
-- ============================================================
function UCam.initPersistence()
    if not HAS_FS then
        warn("[UCam] Persistencia: writefile/readfile no disponibles. Config no persistirá.")
        return false
    end
    -- v14.18: por defecto NO se restaura la configuracion de la sesion
    -- anterior. Si se quiere el comportamiento viejo, activar
    -- UCam.Persistence.AutoLoad = true antes de llamar aqui.
    if not (UCam.Persistence and UCam.Persistence.AutoLoad) then
        return false
    end
    local ok, err = UCam.loadConfig()
    if ok then
        print("[UCam] Persistencia: configuración cargada desde disco.")
    elseif err ~= "No hay archivo de configuración" then
        warn("[UCam] Persistencia: error cargando config: " .. tostring(err))
    end
    return ok
end
