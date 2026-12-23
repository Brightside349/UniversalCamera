-- ============================================================
-- Universal Camera Pro v14.8 · lib/00_windui
-- Carga la libreria de UI WindUI (MIT, Footagesus) una sola vez.
--
-- v13: se vendoriza la version 1.6.66 dentro del repo (lib/windui.lua)
-- para que la UI no dependa de que "latest" exista o cambie. Los
-- fallbacks oficiales quedan solo por si el archivo local no llega.
--
-- v14.8: la libreria ya no se descarga dos veces ni arrastra su cadena de
-- iconos dentro del frame de la UI.
--   * El Loader trae lib/windui.lua en su pool de descargas y la deja en
--     UCam.PRELOADED: aqui se reutiliza esa fuente (antes se repetia un
--     GET de 290 KB justo cuando se iba a construir la ventana).
--   * WindUI, al ejecutarse, hace
--         m = loadstring(game:HttpGet(".../Icons/main/Main-v2.lua"))()
--     y ese Main-v2 descarga SEIS sets completos de iconos (lucide, solar,
--     craft, geist, sfsymbols, gravity: ~1.2 MB de Lua y seis compilados)
--     antes de devolver el control. Todo en un frame, con el juego
--     congelado. Esta UI solo usa iconos `lucide:`, asi que se le entrega
--     el mismo modulo limitado a ese set, ya descargado por el Loader
--     (~87 KB). La sustitucion es textual sobre el codigo que se compila
--     en memoria: el archivo vendorizado queda intacto en disco y, si el
--     patron no aparece o el set falla, se usa la ruta original de WindUI.
--
-- Dependencias: core/00_config.lua (UCam.BASE / UCam.FALLBACK_BASE) y,
-- opcionalmente, UCam.PRELOADED (Loader).
-- Expone: UCam.WindUI, UCam.WINDU_VERSION, UCam.UI_LIB_ERROR.
-- ============================================================
local UCam = _G.UCam

UCam.WINDU_VERSION = "1.6.66"

local OVERRIDES = {
    "https://github.com/Footagesus/WindUI/releases/download/" .. UCam.WINDU_VERSION .. "/main.lua",
    "https://github.com/Footagesus/WindUI/releases/latest/download/main.lua",
}

-- Unica diferencia con lo que pide WindUI: se le pasa el modulo de iconos
-- ya cargado. `_G.UCamIcons.Enabled` es el interruptor de seguridad.
local REMOTE_ICONS_CALL = "loadstring%(%s*game%.HttpGet and game%:HttpGet%(l%)or h%:GetAsync%(l%)%s*%)%(%)"

-- ============================================================
-- ICONOS (SOLO LUCIDE)
-- Replica el modulo publico de iconos que WindUI espera: SetIconsType,
-- Init, Icon/Icon2/GetIcon, AddIcons e Image. Misma forma de datos que
-- Main-v2, pero un solo set y sin red si el Loader ya lo descargo.
-- ============================================================
local ICONS_URL = "https://raw.githubusercontent.com/Footagesus/Icons/main/lucide/dist/Icons.lua"
local ICONS_FALLBACK = "https://cdn.jsdelivr.net/gh/Footagesus/Icons@main/lucide/dist/Icons.lua"

local function fetchText(url)
    local preloaded = UCam.PRELOADED and UCam.PRELOADED[url]
    if type(preloaded) == "string" and #preloaded > 0 then
        -- v14.22: se suelta en cuanto se consume (baja el pico de memoria).
        UCam.PRELOADED[url] = nil
        return preloaded
    end
    local ok, body = pcall(function()
        return game:HttpGet(url)
    end)
    if ok and type(body) == "string" and #body > 0 then
        return body
    end
    return nil
end

local function buildIconModule()
    local body = fetchText(ICONS_URL) or fetchText(ICONS_FALLBACK)
    if type(body) ~= "string" then
        return nil, "no se pudo descargar el set lucide"
    end

    local chunk, err = loadstring(body, "lucide-icons")
    if not chunk then
        return nil, ("error de sintaxis: %s"):format(tostring(err))
    end
    local ok, data = pcall(chunk)
    if not ok or type(data) ~= "table" then
        return nil, tostring(data)
    end

    -- El set real trae ~1500 iconos: una tabla vacia (respuesta recortada,
    -- 404 con cuerpo valido) no sirve y solo dejaria la UI sin iconos.
    local count = 0
    for _ in next, data do
        count = count + 1
    end
    if count < 50 then
        return nil, ("set lucide incompleto (%d iconos)"):format(count)
    end

    local module = {
        IconsType = "lucide",
        Icons = { lucide = data },
        New = nil,
        IconThemeTag = nil,
        Enabled = true,
    }

    local function parseIconString(iconString)
        if type(iconString) == "string" then
            local at = iconString:find(":")
            if at then
                return iconString:sub(1, at - 1), iconString:sub(at + 1)
            end
        end
        return nil, iconString
    end

    function module.AddIcons(packName, iconsData)
        if type(packName) ~= "string" or type(iconsData) ~= "table" then
            error("AddIcons: packName must be string, iconsData must be table")
        end
        if not module.Icons[packName] then
            module.Icons[packName] = { Icons = {}, Spritesheets = {} }
        end
        for iconName, iconValue in pairs(iconsData) do
            if type(iconValue) == "number"
                or (type(iconValue) == "string" and iconValue:match("^rbxassetid://")) then
                local imageId = type(iconValue) == "number" and ("rbxassetid://" .. tostring(iconValue)) or iconValue
                module.Icons[packName].Icons[iconName] = {
                    Image = imageId,
                    ImageRectSize = Vector2.new(0, 0),
                    ImageRectPosition = Vector2.new(0, 0),
                }
                module.Icons[packName].Spritesheets[imageId] = imageId
            elseif type(iconValue) == "table"
                and iconValue.Image and iconValue.ImageRectSize and iconValue.ImageRectPosition then
                local imageId = iconValue.Image
                if type(imageId) == "number" then
                    imageId = "rbxassetid://" .. tostring(imageId)
                end
                module.Icons[packName].Icons[iconName] = {
                    Image = imageId,
                    ImageRectSize = iconValue.ImageRectSize,
                    ImageRectPosition = iconValue.ImageRectPosition,
                    Parts = iconValue.Parts,
                }
                if not module.Icons[packName].Spritesheets[imageId] then
                    module.Icons[packName].Spritesheets[imageId] = imageId
                end
            end
        end
    end

    function module.SetIconsType(iconType)
        module.IconsType = iconType
    end

    function module.Init(new, iconThemeTag)
        module.New = new
        module.IconThemeTag = iconThemeTag
        return module
    end

    function module.Icon(icon, iconType, defaultFormat)
        defaultFormat = defaultFormat ~= false
        local namedType, iconName = parseIconString(icon)
        local targetType = namedType or iconType or module.IconsType
        local iconSet = module.Icons[targetType]

        if iconSet and iconSet.Icons and iconSet.Icons[iconName] then
            local entry = iconSet.Icons[iconName]
            return { iconSet.Spritesheets[tostring(entry.Image)], entry }
        elseif iconSet and iconSet[iconName] and type(iconSet[iconName]) == "string" then
            local imageId = iconSet[iconName]
            if defaultFormat then
                return { imageId, { ImageRectSize = Vector2.new(0, 0), ImageRectPosition = Vector2.new(0, 0) } }
            end
            return imageId
        end
        return nil
    end

    function module.GetIcon(icon, iconType)
        return module.Icon(icon, iconType, false)
    end

    function module.Icon2(icon, iconType, defaultFormat)
        return module.Icon(icon, iconType, true)
    end

    function module.Image(config)
        config = config or {}
        local colors = config.Colors or { module.IconThemeTag or Color3.new(1, 1, 1), Color3.new(1, 1, 1) }
        local size = config.Size or UDim2.new(0, 24, 0, 24)
        local label = module.Icon2(config.Icon, config.Type)
        local image, rectSize, rectOffset
        if type(label) == "string" then
            image = label
        elseif type(label) == "table" then
            image = label[1]
            rectSize = label[2] and label[2].ImageRectSize
            rectOffset = label[2] and label[2].ImageRectPosition
        end

        -- Igual que Main-v2: el ThemeTag solo va cuando el primer color es
        -- un nombre de tag del tema, no cuando es un Color3 ni nil.
        local primary = colors[1]
        local themeTag = type(primary) == "string" and primary or nil
        local tint = type(primary) == "Color3" and primary or nil

        local frame
        if type(module.New) == "function" then
            frame = module.New("ImageLabel", {
                Size = size,
                BackgroundTransparency = 1,
                ImageColor3 = tint,
                ThemeTag = themeTag and { ImageColor3 = themeTag } or nil,
                Image = image,
                ImageRectSize = rectSize,
                ImageRectOffset = rectOffset,
            })
        else
            frame = Instance.new("ImageLabel")
            frame.Size = size
            frame.BackgroundTransparency = 1
            if tint then
                frame.ImageColor3 = tint
            end
            frame.Image = image
            frame.ImageRectSize = rectSize
            frame.ImageRectOffset = rectOffset
        end
        return { IconFrame = frame }
    end

    return module
end

-- La libreria solo lee `_G.UCamIcons` si esta "Enabled"; si no, usa su ruta
-- original (Main-v2 y sus seis sets). Nunca se deja un modulo a medias.
-- v14.22: ceder el frame antes de compilar (~87 KB) separa este trabajo del
-- modulo anterior y del que compila windui.lua (~268 KB).
task.wait()
if UCam._aborted then return end
local iconModule, iconErr = buildIconModule()
_G.UCamIcons = iconModule
if getgenv then
    pcall(function() getgenv().UCamIcons = iconModule end)
end
if not iconModule then
    print(("[UCam] Iconos lucide locales no disponibles (%s); WindUI usara su ruta original."):format(
        tostring(iconErr)
    ))
end

-- ============================================================
-- FUENTES DE LA LIBRERIA
-- ============================================================
local function buildSources()
    local list = {}
    if UCam.BASE then
        table.insert(list, UCam.BASE .. "lib/windui.lua")
    end
    if UCam.FALLBACK_BASE then
        table.insert(list, UCam.FALLBACK_BASE .. "lib/windui.lua")
    end
    for _, url in ipairs(OVERRIDES) do
        table.insert(list, url)
    end
    return list
end

-- WindUI pide su modulo de iconos a mitad de su propia inicializacion.
-- Se cambia esa unica llamada por el modulo ya construido, sin tocar el
-- archivo vendorizado (que se sigue compilando tal cual desde el repo).
-- Sin capturas a proposito: el reemplazo es literal, asi que el patron
-- solo tiene que encontrar la llamada exacta una vez.
local LOCAL_ICONS_CALL = "((_G.UCamIcons and _G.UCamIcons.Enabled and _G.UCamIcons)or loadstring(game.HttpGet and game:HttpGet(l)or h:GetAsync(l))())"

local function patchIconsCall(source)
    local patched, hits = source:gsub(REMOTE_ICONS_CALL, LOCAL_ICONS_CALL)
    if hits ~= 1 then
        return source, false
    end
    return patched, true
end

local function loadOne(url)
    local body = fetchText(url)
    if type(body) ~= "string" or #body < 1024 then
        return nil, "sin respuesta"
    end

    local usedLocalIcons = false
    if iconModule then
        local patched, ok = patchIconsCall(body)
        if ok then
            body = patched
            usedLocalIcons = true
        end
    end

    local chunk, err = loadstring(body, "windui")
    if not chunk then
        return nil, err
    end
    local ran, lib = pcall(chunk)
    if not ran or type(lib) ~= "table" or type(lib.CreateWindow) ~= "function" then
        return nil, ran and "sin CreateWindow" or tostring(lib)
    end
    return lib, nil, usedLocalIcons
end

task.wait()
if UCam._aborted then return end
local lib, lastError
for _, url in ipairs(buildSources()) do
    lib, lastError = loadOne(url)
    if lib then break end
end

if lib then
    UCam.WindUI = lib
    -- La UI se construye con la fuente intermedia de Roblox: no heredamos
    -- lanzamientos del ejecutor que rompen los iconos Lucide.
    pcall(function() lib.Language = lib.Language or "en" end)
else
    UCam.WindUI = nil
    UCam.UI_LIB_ERROR = tostring(lastError or "desconocido")
    warn("[UCam] WindUI no se pudo cargar: " .. UCam.UI_LIB_ERROR)
end
