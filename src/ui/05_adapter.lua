-- ============================================================
-- Universal Camera Pro v13 · ui/05_adapter
-- Adaptador entre la API que ya usan las 16 pestañas (estilo
-- Rayfield: Window:CreateTab / Tab:CreateSlider / ...) y WindUI.
--
-- v13: las pestañas NO cambian. Este archivo traduce:
--   Name/CurrentValue/Flag/Range/Increment  ->  Title/Value/Flag/Value{Min,Max}/Step
--   CreateSection(texto)                    ->  Tab:Section({ Title=... })
--   Rayfield.Flags[nombre]                  ->  proxy del elemento (CurrentValue, ...)
--   createUIGroup + escaneo de la GUI       ->  visibilidad por ElementFrame
--
-- Dependencias: lib/00_windui.lua, core/00_config.lua.
-- Expone: UCam.UI (y UCam.Rayfield como alias de compatibilidad).
-- ============================================================
local UCam = _G.UCam

local UI = {
    Flags      = {},
    tabsByTitle = {},
    elements   = {},
    Kind       = "windui",
    Version    = UCam.WINDU_VERSION,
    themeName  = "UCam Pro",
}

UCam.UI = UI
-- Alias: el resto del script lee UCam.Rayfield.Flags[...]
UCam.Rayfield = UI

-- ============================================================
-- FONDO DE LA UI
-- ============================================================
-- WindUI redondea la transparencia a decimas, asi que el valor por
-- defecto es 0.5 (50% de opacidad) para que slider y render coincidan.
local BACKGROUND_ID = "rbxassetid://8741056068"
local BACKGROUND_TRANSPARENCY = 0

UI.background = {
    id           = BACKGROUND_ID,
    transparency = BACKGROUND_TRANSPARENCY,
}

-- ============================================================
-- HELPERS
-- ============================================================
local function cleanTitle(title)
    local text = tostring(title or "")
    local stripped = text:gsub("^[^%w]+", "")
    stripped = stripped:gsub("^%s+", "")
    if stripped == "" then
        return text
    end
    return stripped
end
UI.cleanTitle = cleanTitle

local function iconOf(icon)
    if type(icon) == "number" then
        return "rbxassetid://" .. tostring(icon)
    end
    if type(icon) == "string" and icon ~= "" then
        if icon:match("^%d+$") then
            return "rbxassetid://" .. icon
        end
        if icon:find(":", 1, true) then
            return icon
        end
        return "lucide:" .. icon
    end
    return nil
end

local function themeCopy(source)
    local copy = {}
    for key, value in pairs(source or {}) do
        copy[key] = value
    end
    return copy
end

-- ============================================================
-- PROXIES DE ELEMENTO
-- Las pestañas usan :Set(), :Refresh() y campos como .CurrentValue,
-- .CurrentOption o .CurrentKeybind. Todo eso vive aqui.
-- ============================================================
local Proxy = {}

Proxy.__index = function(self, key)
    local direct = rawget(self, key)
    if direct ~= nil then
        return direct
    end
    if key == "CurrentValue" or key == "Value" or key == "CurrentOption"
        or key == "CurrentKeybind" or key == "Color" then
        return rawget(self, "_value")
    end
    return rawget(Proxy, key)
end

function Proxy:Set(value)
    if type(self._apply) == "function" then
        local ok, err = pcall(self._apply, value)
        if not ok then
            warn(("[UCam] UI:%s falló al aplicar un valor: %s"):format(tostring(self._kind), tostring(err)))
        end
    else
        self._value = value
    end
end

function Proxy:Refresh(value)
    -- Los dropdowns refrescan su LISTA de opciones; tratarlo como una
    -- seleccion solo elegia la primera y dejaba la lista vieja.
    local native = rawget(self, "_native")
    if type(value) == "table" and native and type(native.Refresh) == "function" then
        -- Si el dropdown era lazy y se refresca por codigo antes de abrirlo,
        -- marcarlo como ya armado para que MouseEnter no pise la lista nueva.
        if type(rawget(self, "_markRowsBuilt")) == "function" then
            self._markRowsBuilt()
        end
        -- Cubre las dos formas de la libreria: Refresh(options) y
        -- Values = options + Refresh().
        native.Values = value
        local ok = pcall(function() native:Refresh(value) end)
        if ok then
            self._value = value[1]
            return
        end
    end
    self:Set(value)
end

function Proxy:setVisible(visible)
    self._visible = visible ~= false
    local frame = rawget(self, "_frame")
    if frame and frame.Parent ~= nil then
        pcall(function()
            frame.Visible = self._visible
        end)
    end
end

function Proxy:SetVisible(visible)
    self:setVisible(visible)
end

-- v14.22: mapa de proxies con keybind. Un solo InputBegan los atiende a
-- todos (antes: una conexion InputBegan por cada tecla).
local keyProxies = {}

function Proxy:Destroy()
    keyProxies[self] = nil
    local native = rawget(self, "_native")
    if native and type(native.Destroy) == "function" then
        pcall(function()
            native:Destroy()
        end)
    end
end

local function attach(spec, native, value, apply)
    local proxy = setmetatable({
        _kind    = spec.kind,
        _spec    = spec,
        _native  = native,
        _value   = value,
        _visible = true,
    }, Proxy)

    -- ElementFrame lo define WindUI en elements/Init.lua; Section lo expone
    -- directamente. Es lo que permite ocultar un panel entero sin reconstruir.
    proxy._frame = native and (native.ElementFrame or native.Frame or native.UIContainer)
    proxy._apply = apply

    if spec.Flag then
        UI.Flags[spec.Flag] = proxy
    end
    if UI._recording then
        table.insert(UI._recording._items, proxy)
    end
    table.insert(UI.elements, proxy)

    return proxy
end

-- ============================================================
-- CREACION
-- ============================================================
-- Los elementos se crean siempre en el Tab, nunca dentro del Section.
-- Un Section que contiene elementos se vuelve plegable y fija su altura al
-- construirse: como las 16 pestañas se construyen ocultas, mediria 0 y el
-- contenido quedaria colapsado. Como cabecera mantiene altura automatica.
local function createNative(tab, method, config)
    -- v14.9: cuando ui/90_builder arma una pestaña en una corrutina, cada
    -- elemento cede el frame antes de crearse. Así un frame paga un elemento
    -- (decenas de ms) y no la pestaña entera (350-1450 ms medidos).
    -- v14.22: solo cede el hilo del builder. Si un callback o un tab dinamico
    -- crea un control mientras tanto, no se cede fuera de contexto.
    if UI._chunked and UI._chunkThread == coroutine.running() then
        coroutine.yield()
    end

    local container = tab._native
    local fn = container and container[method]
    if type(fn) ~= "function" then
        warn(("[UCam] WindUI no expone el elemento '%s'."):format(method))
        return nil
    end

    local startedAt = os.clock()
    local ok, native = pcall(fn, container, config)

    -- Perfilador: los controles pesados (dropdowns con muchas opciones,
    -- selectores de color) cuestan cientos de ms cada uno y no se pueden
    -- partir en trozos. Se anotan con su nombre para que el informe del Loader
    -- diga cuáles son.
    local profiler = _G.UCam and _G.UCam._profiler
    if profiler and profiler.run then
        local ms = (os.clock() - startedAt) * 1000
        if ms >= 40 then
            profiler.run[#profiler.run + 1] = {
                name = ("%s '%s'"):format(method, tostring(config and config.Title or "?")),
                ms = ms,
            }
        end
    end

    if not ok then
        warn(("[UCam] WindUI %s falló: %s"):format(method, tostring(native)))
        return nil
    end
    return native
end

-- Ocultar/mostrar el elemento con :Set dispara el Callback del propio
-- elemento. Lo silenciamos un frame para que un Set programatico no
-- reentre en el callback del usuario (p. ej. resetear el FOV).
local function suppressFor(proxy)
    proxy._suppress = true
    task.delay(0, function()
        proxy._suppress = false
    end)
end

-- WindUI ejecuta el Callback con el valor inicial al crear un control (los
-- Dropdowns siempre, dentro de un task.spawn). Rayfield no lo hacia, asi que
-- con la migracion a WindUI abrir una pestana "activaba" sola todas sus
-- opciones: el preset de iluminacion, el modo de camara, el filtro inicial...
-- Esta compuerta descarta esos callbacks sinteticos.
-- v14.18: se arma DESPUES de crear el control. ui/90_builder arma las pestanas
-- por trozos y createNative cede el frame (coroutine.yield) antes de crear cada
-- elemento: si el presupuesto del frame se agotaba justo ahi, el Heartbeat
-- pasaba antes de que el control existiera, la compuerta ya estaba armada y su
-- callback inicial se ejecutaba como si el usuario lo hubiera tocado (las
-- notificaciones "Marca" al cargar salian de los toggles de esa pestana).
-- Cada CreateX llama gate.arm() cuando createNative ya devolvio el control.
-- v14.22: una sola cola compartida. Antes cada control creaba su propio
-- task.spawn + Heartbeat:Wait() (~740 hilos y esperas durante la precarga).
local pendingGates = {}
local gateScheduled = false

local function flushGates()
    local list = pendingGates
    pendingGates = {}
    gateScheduled = false
    for _, gate in ipairs(list) do
        gate.armed = true
    end
end

local function initialGate()
    local gate = { armed = false, _started = false }
    function gate.arm()
        if gate._started then return gate end
        gate._started = true
        pendingGates[#pendingGates + 1] = gate
        if not gateScheduled then
            gateScheduled = true
            task.spawn(function()
                UCam.RunService.Heartbeat:Wait()
                pcall(flushGates)
            end)
        end
        return gate
    end
    return gate
end

-- ============================================================
-- KEYBINDS
-- WindUI solo captura la tecla; la ejecucion corre por nuestra cuenta.
-- ============================================================
local keyConnections = {}

local function keyCodeOf(value)
    if typeof(value) == "EnumItem" then
        return value
    end
    if type(value) == "string" then
        local ok, code = pcall(function()
            return Enum.KeyCode[value]
        end)
        if ok then
            return code
        end
    end
    return nil
end

local keyListener = false

local function ensureKeyListener()
    if keyListener then return end
    keyListener = true
    local connection = UCam.UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then return end
        local code = input.KeyCode
        if code == Enum.KeyCode.Unknown then return end

        local any = false
        for proxy in pairs(keyProxies) do
            if proxy._key == code then
                any = true
                break
            end
        end
        if not any then return end
        if UCam.UserInputService:GetFocusedTextBox() then return end

        for proxy in pairs(keyProxies) do
            if proxy._key == code then
                local callback = rawget(proxy, "_callback")
                if type(callback) == "function" then
                    local ok, err = pcall(callback, proxy._key)
                    if not ok then
                        warn(("[UCam] Keybind '%s' falló: %s"):format(tostring(proxy._title), tostring(err)))
                    end
                end
            end
        end
    end)
    table.insert(keyConnections, connection)
end

local function bindKey(proxy)
    keyProxies[proxy] = true
    ensureKeyListener()
end

-- ============================================================
-- TAB PROXY
-- ============================================================
local TabProxy = {}
TabProxy.__index = TabProxy

function TabProxy:CreateSection(title)
    local native = createNative(self, "Section", {
        Title = tostring(title or "Sección"),
    })
    if not native then return nil end

    local proxy = attach({ kind = "Section" }, native, title, nil)
    proxy._frame = native.ElementFrame or proxy._frame
    return proxy
end

function TabProxy:CreateParagraph(spec)
    spec = spec or {}
    local native = createNative(self, "Paragraph", {
        Title = spec.Title,
        Desc  = spec.Content,
    })
    if not native then return nil end
    return attach({ kind = "Paragraph" }, native, nil, nil)
end

function TabProxy:CreateToggle(spec)
    spec = spec or {}
    local proxy
    local initial = spec.CurrentValue == true
    local gate = initialGate()

    local native = createNative(self, "Toggle", {
        Title    = spec.Name,
        Desc     = spec.Desc,
        Icon     = iconOf(spec.Icon),
        Value    = initial,
        Flag     = spec.Flag,
        Callback = function(state)
            if not gate.armed then return end
            if proxy then proxy._value = state end
            if proxy and proxy._suppress then return end
            if type(spec.Callback) == "function" then spec.Callback(state == true) end
        end,
    })
    if not native then return nil end
    gate.arm()

    proxy = attach({ kind = "Toggle", Flag = spec.Flag }, native, initial, function(value)
        local flag = value == true
        proxy._value = flag
        suppressFor(proxy)
        if type(native.Set) == "function" then
            pcall(function() native:Set(flag) end)
        end
    end)
    return proxy
end

function TabProxy:CreateSlider(spec)
    spec = spec or {}
    local range = spec.Range or { 0, 100 }
    local minValue = tonumber(range[1]) or 0
    local maxValue = tonumber(range[2]) or 100
    if maxValue < minValue then
        minValue, maxValue = maxValue, minValue
    end

    local step = tonumber(spec.Increment) or 1
    if step <= 0 then step = 1 end

    local initial = tonumber(spec.CurrentValue) or minValue
    initial = math.clamp(initial, minValue, maxValue)

    local proxy
    local gate = initialGate()

    local native = createNative(self, "Slider", {
        Title = spec.Name,
        -- WindUI no tiene Suffix: la unidad viaja como descripcion corta.
        Desc  = spec.Desc or spec.Suffix,
        Step  = step,
        Value = { Min = minValue, Max = maxValue, Default = initial },
        Flag  = spec.Flag,
        Callback = function(value)
            if not gate.armed then return end
            if proxy then proxy._value = value end
            if proxy and proxy._suppress then return end
            if type(spec.Callback) == "function" then spec.Callback(value) end
        end,
    })
    if not native then return nil end
    gate.arm()

    proxy = attach({ kind = "Slider", Flag = spec.Flag }, native, initial, function(value)
        local numeric = tonumber(value)
        if not numeric then return end
        numeric = math.clamp(numeric, minValue, maxValue)
        proxy._value = numeric
        suppressFor(proxy)
        if type(native.Set) == "function" then
            pcall(function() native:Set(numeric) end)
        end
    end)
    return proxy
end

function TabProxy:CreateDropdown(spec)
    spec = spec or {}
    local multi = spec.MultipleOptions == true

    local values = {}
    for index, option in ipairs(spec.Options or {}) do
        values[index] = option
    end
    if #values == 0 then
        warn(("[UCam] Dropdown '%s' sin opciones."):format(tostring(spec.Name)))
        return nil
    end

    local initial = spec.CurrentOption
    if type(initial) == "table" then
        initial = multi and initial or initial[1]
    end
    if multi then
        if type(initial) ~= "table" then
            initial = initial and { initial } or { values[1] }
        end
    else
        if type(initial) ~= "string" and type(initial) ~= "number" then
            initial = values[1]
        end
    end

    local proxy
    local gate = initialGate()

    -- v14.9.2: WindUI arma una fila por opcion al crear el dropdown (cada fila
    -- son varios marcos, imagenes y conexiones). Con 30+ opciones eso son
    -- ~200 ms de un tiron: medido en la pestaña Filtros. Con listas largas se
    -- crea solo la opcion actual y las demas filas se arman la primera vez que
    -- el usuario pasa el mouse por arriba o hace clic, que es cuando hacen
    -- falta. La lista chica no cambia.
    -- v14.24: bajar de 10 a 2 para evitar los picos de 61-139 ms en
    -- bodycolor/estudio/clones al crear dropdowns de 3-10 opciones.
    local LAZY_AFTER = 2
    local lazy = #values > LAZY_AFTER
    local initialList
    if lazy then
        if multi and type(initial) == "table" then
            initialList = {}
            for index, option in ipairs(initial) do
                initialList[index] = option
            end
        else
            initialList = { type(initial) == "table" and initial[1] or initial }
        end
    else
        initialList = values
    end

    local native = createNative(self, "Dropdown", {
        Title            = spec.Name,
        Desc             = spec.Desc,
        Values           = initialList,
        Value            = initial,
        Multi            = multi,
        AllowNone        = false,
        SearchBarEnabled = (not lazy) and #values > 8 or false,
        Flag             = spec.Flag,
        Callback         = function(option)
            if not gate.armed then return end
            if proxy then proxy._value = option end
            if proxy and proxy._suppress then return end
            if type(spec.Callback) == "function" then spec.Callback(option) end
        end,
    })
    if not native then return nil end
    gate.arm()

    local markRowsBuilt
    if lazy then
        local built = false
        markRowsBuilt = function()
            built = true
        end
        local function buildRows()
            if built then return end
            built = true
            proxy._suppress = true
            -- La barra de busqueda vive en el refresco; las listas largas la
            -- recuperan al armar sus filas.
            if native.SearchBarEnabled ~= nil then
                native.SearchBarEnabled = #values > 8
            end
            pcall(function() native:Refresh(values) end)
            task.delay(0, function()
                proxy._suppress = false
            end)
        end
        pcall(function()
            local hitbox = native.UIElements and native.UIElements.Dropdown
                or native.DropdownFrame and native.DropdownFrame.UIElements.Main
            if not hitbox then return end
            if hitbox.MouseEnter then hitbox.MouseEnter:Connect(buildRows) end
            if hitbox.MouseButton1Click then hitbox.MouseButton1Click:Connect(buildRows) end
        end)
    end

    proxy = attach({ kind = "Dropdown", Flag = spec.Flag }, native, initial, function(value)
        local target = value
        if multi then
            if type(target) ~= "table" then
                target = target and { target } or {}
            end
        elseif type(target) == "table" then
            target = target[1]
        end
        proxy._value = target
        suppressFor(proxy)
        if type(native.Select) == "function" then
            pcall(function() native:Select(target) end)
        end
    end)
    if markRowsBuilt then
        proxy._markRowsBuilt = markRowsBuilt
    end
    return proxy
end

function TabProxy:CreateButton(spec)
    spec = spec or {}
    local native = createNative(self, "Button", {
        Title    = spec.Name,
        Desc     = spec.Desc,
        Callback = function()
            if type(spec.Callback) == "function" then spec.Callback() end
        end,
    })
    if not native then return nil end
    return attach({ kind = "Button" }, native, nil, nil)
end

function TabProxy:CreateInput(spec)
    spec = spec or {}
    local proxy
    local initial = tostring(spec.CurrentValue or "")
    local gate = initialGate()

    local native = createNative(self, "Input", {
        Title       = spec.Name,
        Desc        = spec.Desc,
        Value       = initial,
        Placeholder = spec.PlaceholderText or "",
        Type        = "Input",
        Flag        = spec.Flag,
        Callback    = function(text)
            if not gate.armed then return end
            if proxy then proxy._value = text end
            if proxy and proxy._suppress then return end
            if type(spec.Callback) == "function" then spec.Callback(tostring(text or "")) end
            -- Rayfield borraba el campo tras el callback (IDs de asset).
            if spec.RemoveTextAfterFocusLost and proxy and not proxy._suppress then
                task.defer(function()
                    if type(native.Set) == "function" then
                        pcall(function() native:Set("") end)
                    end
                    proxy._value = ""
                end)
            end
        end,
    })
    if not native then return nil end
    gate.arm()

    proxy = attach({ kind = "Input", Flag = spec.Flag }, native, initial, function(value)
        local text = tostring(value or "")
        proxy._value = text
        suppressFor(proxy)
        if type(native.Set) == "function" then
            pcall(function() native:Set(text) end)
        end
    end)
    return proxy
end

-- Las teclas de movimiento viven en UCam.Keybinds[action] y el Flag manda:
-- al reasignar una tecla hay que reflejarlo sin ejecutar la accion (que es
-- lo que haria el Callback de un keybind normal).
local function syncKeybindAction(flagName, code)
    -- typeof, no type: un EnumItem de Roblox es userdata para type().
    if not flagName or typeof(code) ~= "EnumItem" then return end
    local action = flagName:match("^UCamKeybind_(.+)$")
    if not action then return end
    local keybinds = UCam.Keybinds
    if keybinds and keybinds[action] ~= nil then
        keybinds[action] = code.Name
    end
end

function TabProxy:CreateKeybind(spec)
    spec = spec or {}
    local proxy
    local initial = tostring(spec.CurrentKeybind or "F")

    local native = createNative(self, "Keybind", {
        Title    = spec.Name,
        Desc     = spec.Desc,
        Value    = initial,
        Flag     = spec.Flag,
        Callback = function(value)
            local code = keyCodeOf(value)
            if code and proxy then
                proxy._key = code
                proxy._value = code.Name
                syncKeybindAction(spec.Flag, code)
                if type(proxy._onChange) == "function" then
                    pcall(proxy._onChange, code)
                end
            end
        end,
    })
    if not native then return nil end

    proxy = attach({ kind = "Keybind", Flag = spec.Flag }, native, initial, function(value)
        local code = keyCodeOf(value)
        if not code then return end
        proxy._key = code
        proxy._value = code.Name
        syncKeybindAction(spec.Flag, code)
    end)
    proxy._key = keyCodeOf(initial) or Enum.KeyCode.F
    proxy._value = proxy._key.Name
    proxy._title = spec.Name
    proxy._callback = spec.Callback
    proxy._hold = spec.HoldToInteract == true
    bindKey(proxy)
    return proxy
end

function TabProxy:CreateColorPicker(spec)
    spec = spec or {}
    local proxy
    local initial = spec.Color or Color3.fromRGB(255, 255, 255)
    local gate = initialGate()

    local native = createNative(self, "Colorpicker", {
        Title    = spec.Name,
        Desc     = spec.Desc,
        Default  = initial,
        Flag     = spec.Flag,
        Callback = function(color)
            if not gate.armed then return end
            if proxy then proxy._value = color end
            if proxy and proxy._suppress then return end
            if type(spec.Callback) == "function" then spec.Callback(color) end
        end,
    })
    if not native then return nil end
    gate.arm()

    proxy = attach({ kind = "Colorpicker", Flag = spec.Flag }, native, initial, function(value)
        if typeof(value) ~= "Color3" then return end
        proxy._value = value
        suppressFor(proxy)
        if type(native.Set) == "function" then
            pcall(function() native:Set(value) end)
        end
    end)
    return proxy
end

-- ============================================================
-- SECCIONES DE LA BARRA LATERAL
-- Agrupa 16 pestañas en 5 bloques para que la ventana respire.
-- ============================================================
local SECTION_INFO = {
    ["Cámara"] = {
        Icon = "lucide:clapperboard",
        Tabs = { Inicio = true, ["Cámaras"] = true, Espectador = true, ["Cinematográfico"] = true, Gimbal = true },
    },
    ["Escena"] = {
        Icon = "lucide:sparkles",
        Tabs = { Filtros = true, ["Iluminación"] = true, Estudio = true },
    },
    ["Personajes"] = {
        Icon = "lucide:users",
        Tabs = { Clones = true, Cuerpo = true, Emotes = true, Modelo = true },
    },
    ["Creación"] = {
        Icon = "lucide:wand-sparkles",
        Tabs = { Props = true, Marca = true, Animador = true, Replay = true, ["Diversión"] = true },
    },
    ["Sistema"] = {
        Icon = "lucide:settings-2",
        Tabs = { Ajustes = true, Creator = true, Info = true },
    },
}
local SECTION_ORDER = { "Cámara", "Escena", "Personajes", "Creación", "Sistema" }

local function sectionFor(tabName)
    for _, sectionName in ipairs(SECTION_ORDER) do
        local info = SECTION_INFO[sectionName]
        if info.Tabs[tabName] then
            return sectionName
        end
    end
    return "Extras"
end

-- ============================================================
-- TEMAS
-- ============================================================
local THEME_ALIASES = {
    Dark     = "UCam Pro",
    Light    = "Claro",
    Aqua     = "Aqua",
    Amethyst = "Amatista",
}

local function installThemes(lib)
    if UI._themesInstalled then return end

    -- OJO: Gradient es un METODO (self primero). Llamarlo con punto desplaza
    -- los argumentos, la tabla de keypoints queda vacia y la libreria revienta
    -- en "attempt to index nil with 'Value'". Y si el gradiente falla por
    -- cualquier motivo, la UI no debe caerse: se usa un color plano.
    local glow
    if type(lib.Gradient) == "function" then
        local okGrad, built = pcall(function()
            return lib:Gradient({
                ["0"]   = { Color = Color3.fromHex("#00E6C3"), Transparency = 0 },
                ["100"] = { Color = Color3.fromHex("#00B4FF"), Transparency = 0 },
            }, { Rotation = 0 })
        end)
        if okGrad then
            glow = built
        else
            warn("[UCam] Gradiente de acento no disponible: " .. tostring(built))
        end
    end

    local themes = lib:GetThemes() or {}
    local dark = themeCopy(themes["Dark"])
    local light = themeCopy(themes["Light"])

    local pro = themeCopy(dark)
    pro.Name = "UCam Pro"
    pro.Accent = Color3.fromHex("#141821")
    pro.Background = Color3.fromHex("#0b0d12")
    pro.Dialog = Color3.fromHex("#11141b")
    pro.Outline = Color3.fromHex("#2a3140")
    pro.Text = Color3.fromHex("#eef2f8")
    pro.Placeholder = Color3.fromHex("#7c8798")
    pro.Button = Color3.fromHex("#1d2230")
    pro.Icon = Color3.fromHex("#93a4bb")
    pro.Toggle = Color3.fromHex("#00E6C3")
    pro.Checkbox = Color3.fromHex("#00B4FF")
    pro.Slider = Color3.fromHex("#00B4FF")
    pro.Primary = glow or Color3.fromHex("#00E6C3")
    pro.ElementBackground = Color3.fromHex("#161a22")
    pro.ElementBackgroundTransparency = 0.15
    pro.PanelBackground = Color3.fromHex("#0f1218")
    pro.PanelBackgroundTransparency = 0.6
    lib:AddTheme(pro)

    local clear = themeCopy(light)
    clear.Name = "Claro"
    clear.Background = Color3.fromHex("#f6f7fb")
    clear.Dialog = Color3.fromHex("#ffffff")
    clear.Text = Color3.fromHex("#11141b")
    clear.Placeholder = Color3.fromHex("#6b7280")
    clear.Toggle = Color3.fromHex("#00a88f")
    clear.Slider = Color3.fromHex("#0d8bff")
    clear.Checkbox = Color3.fromHex("#0d8bff")
    clear.Primary = Color3.fromHex("#0d8bff")
    clear.ElementBackground = Color3.fromHex("#ffffff")
    clear.ElementBackgroundTransparency = 0
    clear.PanelBackground = Color3.fromHex("#ffffff")
    clear.PanelBackgroundTransparency = 0.5
    lib:AddTheme(clear)

    local aqua = themeCopy(dark)
    aqua.Name = "Aqua"
    aqua.Background = Color3.fromHex("#04141a")
    aqua.Dialog = Color3.fromHex("#06202a")
    aqua.Accent = Color3.fromHex("#082b34")
    aqua.Text = Color3.fromHex("#dcfbf6")
    aqua.Placeholder = Color3.fromHex("#6ea9a4")
    aqua.Icon = Color3.fromHex("#7fd8cd")
    aqua.Toggle = Color3.fromHex("#00E6C3")
    aqua.Checkbox = Color3.fromHex("#22d3ee")
    aqua.Slider = Color3.fromHex("#22d3ee")
    aqua.Primary = glow or Color3.fromHex("#00E6C3")
    aqua.ElementBackground = Color3.fromHex("#0a2630")
    aqua.ElementBackgroundTransparency = 0.15
    aqua.PanelBackground = Color3.fromHex("#041f28")
    aqua.PanelBackgroundTransparency = 0.6
    lib:AddTheme(aqua)

    local amethyst = themeCopy(dark)
    amethyst.Name = "Amatista"
    amethyst.Background = Color3.fromHex("#0d0a16")
    amethyst.Dialog = Color3.fromHex("#161022")
    amethyst.Accent = Color3.fromHex("#1b1430")
    amethyst.Text = Color3.fromHex("#f1ecff")
    amethyst.Placeholder = Color3.fromHex("#9b8fc0")
    amethyst.Icon = Color3.fromHex("#b9a9ff")
    amethyst.Toggle = Color3.fromHex("#a855f7")
    amethyst.Checkbox = Color3.fromHex("#8b5cf6")
    amethyst.Slider = Color3.fromHex("#8b5cf6")
    amethyst.Primary = Color3.fromHex("#a855f7")
    amethyst.ElementBackground = Color3.fromHex("#181228")
    amethyst.ElementBackgroundTransparency = 0.15
    amethyst.PanelBackground = Color3.fromHex("#0f0b1c")
    amethyst.PanelBackgroundTransparency = 0.6
    lib:AddTheme(amethyst)

    UI._themesInstalled = true
end

-- Instala los temas en cuanto se necesitan. La configuracion se aplica antes
-- de que exista la ventana (persistencia), asi que sin esto el primer
-- applyUISettings buscaba "UCam Pro" antes de que existiera y avisaba de un
-- tema fantasma que luego si se aplicaba.
local function ensureThemes(lib)
    if UI._themesInstalled or not lib then return end
    local ok, err = pcall(installThemes, lib)
    if not ok then
        warn("[UCam] No se pudieron instalar los temas propios: " .. tostring(err))
    end
end

local function themeExists(lib, name)
    local themes
    pcall(function() themes = lib:GetThemes() end)
    return type(themes) == "table" and themes[name] ~= nil
end

function UI.setTheme(name)
    local lib = UCam.WindUI
    if not lib then return end
    ensureThemes(lib)
    local theme = THEME_ALIASES[name] or name or "UCam Pro"
    -- Un tema inexistente se ignora en silencio dentro de la libreria, y luego
    -- CreateWindow recibe Theme=nil: mejor caer a Dark y decirlo.
    if not themeExists(lib, theme) then
        warn(("[UCam] Tema '%s' no disponible; se usa Dark."):format(tostring(theme)))
        theme = "Dark"
    end
    local ok = pcall(function()
        lib:SetTheme(theme)
    end)
    if not ok then
        pcall(function() lib:SetTheme("Dark") end)
        theme = "Dark"
    end
    UI.themeName = theme
    -- Si llego un alias ("Dark"), se guarda el nombre real para que el selector
    -- de Ajustes no muestre un tema distinto del que se esta usando.
    if UCam.UISettings and name ~= theme and UCam.UISettings.Theme ~= theme then
        UCam.UISettings.Theme = theme
    end
end

--- Pinta la capa de fondo en magenta durante 3 s para comprobar que se ve.
--- Sirve para distinguir "la imagen es oscura" de "la capa no se dibuja".
function UI.flashBackground()
    local overlay = UI._overlay
    if not overlay then
        return false
    end
    local previousImage = overlay.Image
    local previousTransparency = overlay.ImageTransparency
    overlay.Image = ""
    overlay.BackgroundColor3 = Color3.fromRGB(255, 0, 200)
    overlay.BackgroundTransparency = 0
    task.delay(3, function()
        overlay.BackgroundTransparency = 1
        overlay.Image = previousImage
        overlay.ImageTransparency = previousTransparency
    end)
    return true
end

-- Miniatura del asset: sirve para IDs que no cargan como imagen directa
-- (tipicamente decals, que en ImageLabel se quedan en blanco).
function UI.thumbnailFor(id)
    local number = tostring(id or ""):match("(%d+)")
    if not number then
        return nil
    end
    return ("rbxthumb://type=Asset&id=%s&w=720&h=720"):format(number)
end

-- Los decals no siempre cargan en ImageLabel y rbxthumb tampoco siempre esta
-- permitido en juego. Esta via si funciona: se pide la miniatura a la API de
-- Roblox, se descarga el PNG y se registra como asset local (getcustomasset),
-- que es lo mismo que hace la propia libreria con los fondos por URL.
function UI.resolveWebThumbnail(id, done)
    local numeric = tostring(id or ""):match("(%d+)")
    if not numeric or type(done) ~= "function" then
        return false
    end
    if not writefile or not getcustomasset then
        return false
    end

    task.spawn(function()
        local API = "https://thumbnails.roblox.com/v1/assets?assetIds=%s&size=720x720&format=Png"
        local ok, body = pcall(function()
            return game:HttpGet(API:format(numeric))
        end)
        if not ok or type(body) ~= "string" then
            return
        end

        local url = body:match('"imageUrl":"([^"]+)"')
        if not url then
            return
        end

        local folder = "UniversalCameraPro"
        if isfolder and not isfolder(folder) then
            pcall(makefolder, folder)
        end

        local path = folder .. "/background_" .. numeric .. ".png"
        if not isfile or not isfile(path) then
            local ok2, image = pcall(function()
                return game:HttpGet(url)
            end)
            if not ok2 or type(image) ~= "string" or #image < 512 then
                return
            end
            pcall(writefile, path, image)
        end

        local ok3, asset = pcall(getcustomasset, path)
        if ok3 and type(asset) == "string" and asset ~= "" then
            done(asset)
        end
    end)

    return true
end

-- Acepta "123456", "rbxassetid://123456" o una URL http(s) de imagen.
function UI.normalizeBackgroundId(value)
    local text = tostring(value or "")
    text = text:gsub("%s", "")
    if text == "" then
        return nil
    end
    if text:match("^%d+$") then
        return "rbxassetid://" .. text
    end
    return text
end

function UI.setBackground(enabled, opacityPercent, assetId)
    local window = UI.window
    if not window then return end

    local opacity = tonumber(opacityPercent) or 85
    opacity = math.clamp(opacity, 0, 100)

    local id = UI.normalizeBackgroundId(assetId)
        or UI.normalizeBackgroundId(UCam.UISettings and UCam.UISettings.BackgroundId)
        or BACKGROUND_ID

    -- v14.24: si ya existe el PNG local cacheado (p. ej. background_8741056068.png),
    -- se usa directo y se evita el fallo de PreloadAsync + espera de 2-6 s.
    local resolvedId = id
    local usedLocalCache = false
    if enabled and id:match("^rbxassetid://") and isfile and getcustomasset then
        local numeric = id:match("(%d+)")
        if numeric then
            local path = "UniversalCameraPro/background_" .. numeric .. ".png"
            local exists = false
            pcall(function() exists = isfile(path) end)
            if exists then
                local ok, asset = pcall(getcustomasset, path)
                if ok and type(asset) == "string" and asset ~= "" then
                    resolvedId = asset
                    usedLocalCache = true
                end
            end
        end
    end

    UI.background.id = resolvedId
    UI.background.transparency = 1 - (opacity / 100)

    pcall(function()
        if type(window.SetBackgroundImage) == "function" then
            window:SetBackgroundImage(enabled and resolvedId or "")
        end
        if type(window.SetBackgroundImageTransparency) == "function" then
            window:SetBackgroundImageTransparency(1 - (opacity / 100))
        end
    end)

    -- Capa propia: la ruta interna de la libreria colocaba la imagen detras del
    -- panel opaco de la ventana y no se veia. Esta vive dentro del mismo marco
    -- redondeado, por encima del fondo de la ventana y por debajo del panel.
    local overlay
    pcall(function()
        local background = window.UIElements.Main.Background
        overlay = background:FindFirstChild("UCamBackground")
        if not overlay then
            overlay = Instance.new("ImageLabel")
            overlay.Name = "UCamBackground"
            overlay.BackgroundTransparency = 1
            overlay.Size = UDim2.fromScale(1, 1)
            overlay.ScaleType = Enum.ScaleType.Crop
            overlay.ZIndex = 1
            local corner = Instance.new("UICorner")
            corner.CornerRadius = UDim.new(0, 18)
            corner.Parent = overlay
            overlay.Parent = background
        end
        overlay.Image = enabled and resolvedId or ""
        overlay.ImageTransparency = 1 - (opacity / 100)
        overlay.Visible = enabled == true
    end)

    UI._overlay = overlay

    -- Si el asset no carga como imagen directa (los decals suelen quedarse en
    -- blanco), se cambia a su miniatura, que si resuelve el ID.
    UI._bgToken = (UI._bgToken or 0) + 1
    local token = UI._bgToken
    if enabled and overlay and not usedLocalCache and id:match("^rbxassetid://") then
        task.delay(2, function()
            if token ~= UI._bgToken or not overlay.Parent then
                return
            end
            if overlay.IsLoaded ~= false then
                return
            end

            local settled = false
            local function use(asset)
                if settled or token ~= UI._bgToken or not asset then
                    return
                end
                settled = true
                overlay.Image = asset
                if UI._loggedFallback ~= id then
                    UI._loggedFallback = id
                    print(("[UCam] Fondo %s no carga directo; se usa su miniatura."):format(id))
                end
            end

            -- 1) miniatura real descargada del CDN (sirve para decals)
            UI.resolveWebThumbnail(id, use)

            -- 2) si en 4 s no llego, rbxthumb (funciona si el executor lo permite)
            task.delay(4, function()
                if not settled then
                    use(UI.thumbnailFor(id))
                end
            end)
        end)
    end

    -- Avisa si el asset no se puede ni descargar: es la diferencia entre "no se
    -- ve" y "no carga". Con cache local ya esta listo en disco.
    if enabled and overlay and not usedLocalCache and UI._preloadedId ~= id then
        UI._preloadedId = id
        task.spawn(function()
            pcall(function()
                game:GetService("ContentProvider"):PreloadAsync({ overlay })
            end)
            local loaded = overlay.IsLoaded
            print(("[UCam] Imagen de fondo %s: %s"):format(
                id,
                loaded == true and "cargada" or "no cargó como imagen directa (se probará la miniatura)"
            ))
        end)
    end
end

function UI.setCompact(enabled)
    UI.compact = enabled == true
    if UI.window and type(UI.window.SetIconSize) == "function" then
        pcall(function()
            UI.window:SetIconSize(UI.compact and 16 or 20)
        end)
    end
end

-- ============================================================
-- VENTANA
-- ============================================================
function UI.isReady()
    return UCam.WindUI ~= nil
end

--- Pestaña inerte. Sirve para ejecutar un builder sin crear instancias: así el
-- arranque descubre el título y el icono de cada pestaña y solo la construye de
-- verdad cuando el usuario la abre.
function UI.noopTab()
    local tab = { _noop = true }
    local methods = {
        "CreateSection", "CreateParagraph", "CreateToggle", "CreateSlider",
        "CreateDropdown", "CreateButton", "CreateInput", "CreateKeybind",
        "CreateColorPicker", "CreateDivider", "CreateLabel", "CreateImage",
        "Set", "SetValue", "SetText", "SetVisible", "Refresh", "Hide", "Show",
        "Destroy",
    }
    for _, name in ipairs(methods) do
        tab[name] = function() return tab end
    end
    return tab
end

--- Resumen legible del aspecto real de la ventana (para el log de arranque).
function UI.describeAppearance()
    local window = UI.window
    local theme
    pcall(function()
        theme = UCam.WindUI:GetThemes()[UI.themeName]
    end)
    local image, transparency = "?", "?"
    pcall(function()
        local background = window.UIElements.Main.Background
        local label = background:FindFirstChild("UCamBackground") or background.ImageLabel
        image = tostring(label.Image)
        transparency = tostring(string.format("%.2f", label.ImageTransparency))
    end)
    return ("tema=%s, panel=%s, imagen=%s (transparencia %s)"):format(
        tostring(UI.themeName),
        theme and tostring(theme.PanelBackgroundTransparency) or "?",
        image, transparency
    )
end

function UI.createWindow()
    local lib = UCam.WindUI
    if not lib then
        warn("[UCam] Sin WindUI: la UI no se construye. Motivo: " .. tostring(UCam.UI_LIB_ERROR))
        return nil
    end

    -- Un fallo al instalar temas (color, gradiente) nunca debe impedir que se
    -- abra la ventana: si algo falla, se sigue con los temas por defecto.
    ensureThemes(lib)
    -- Sea cual sea el resultado, la ventana solo puede pedir un tema que exista.
    if not themeExists(lib, UI.themeName) then
        UI.themeName = "Dark"
        pcall(function() lib:SetTheme("Dark") end)
    end

    local ok, window = pcall(function()
        return lib:CreateWindow({
            Title                       = "Universal Camera Pro " .. tostring(UCam.VERSION or "v13"),
            Icon                        = "lucide:clapperboard",
            Author                      = "by Cocoa Feliz",
            Folder                      = "UniversalCameraPro",
            Size                        = UDim2.fromOffset(620, 490),
            MinSize                     = Vector2.new(520, 360),
            MaxSize                     = Vector2.new(940, 620),
            ToggleKey                   = Enum.KeyCode.Delete,
            Transparent                 = false,
            Theme                       = UI.themeName,
            Resizable                   = true,
            SideBarWidth                = 178,
            Background                  = (UCam.UISettings and UI.normalizeBackgroundId(UCam.UISettings.BackgroundId)) or BACKGROUND_ID,
            BackgroundImageTransparency = BACKGROUND_TRANSPARENCY,
            HideSearchBar               = false,
            ScrollBarEnabled            = true,
            OpenButton                  = {
                Title       = "Universal Camera",
                Icon        = "lucide:clapperboard",
                OnlyMobile  = true,
                Enabled     = true,
                Draggable   = true,
                CornerRadius = UDim.new(0, 16),
            },
        })
    end)

    if not ok or not window then
        warn("[UCam] WindUI CreateWindow falló: " .. tostring(window))
        return nil
    end

    UI.window = window
    UI._sectionName = nil

    -- El fondo se aplica aqui, no solo desde Ajustes: sin esto el panel se
    -- quedaba pintado sobre una imagen que nunca se ponia.
    pcall(UI.setBackground, true, (UCam.UISettings and UCam.UISettings.BackgroundOpacity) or 100)

    function window:CreateTab(title, icon)
        return UI.makeTab(self, title, icon)
    end

    return window
end

function UI.makeTab(window, title, icon)
    local name = cleanTitle(title)
    local sectionName = sectionFor(name)

    if UI._sectionName ~= sectionName then
        local info = SECTION_INFO[sectionName] or { Icon = "lucide:box" }
        pcall(function()
            window:Section({ Title = sectionName, Icon = info.Icon, Opened = true })
        end)
        UI._sectionName = sectionName
    end

    local ok, native = pcall(function()
        return window:Tab({ Title = name, Icon = iconOf(icon) })
    end)
    if not ok or not native then
        warn(("[UCam] No se pudo crear la pestaña '%s': %s"):format(name, tostring(native)))
        return nil
    end

    local tab = setmetatable({ _native = native, _name = name, _section = nil }, TabProxy)
    UI.tabsByTitle[name] = tab
    return tab
end

-- ============================================================
-- GRUPOS CONDICIONALES
-- Sustituye el escaneo de Main/Elements/<pestaña> de Rayfield por la
-- visibilidad del ElementFrame de cada elemento creado entre begin/finish.
-- ============================================================
function UI.createGroup(tabName)
    local group = {
        _items   = {},
        _visible = true,
        _tabName = tabName,
    }

    function group.begin()
        UI._recording = group
    end

    function group.finish()
        UI._recording = nil
        group.setVisible(group._visible)
    end

    function group.setVisible(visible)
        group._visible = visible ~= false
        for _, proxy in ipairs(group._items) do
            if type(proxy.setVisible) == "function" then
                proxy:setVisible(group._visible)
            end
        end
    end

    return group
end

-- ============================================================
-- NOTIFICACIONES Y CIERRE
-- ============================================================
function UI.notify(opts)
    local lib = UCam.WindUI
    if not lib then return end
    opts = opts or {}
    pcall(function()
        lib:Notify({
            Title    = opts.Title or "Universal Camera",
            Content  = opts.Content,
            Duration = opts.Duration or 3,
            Icon     = iconOf(opts.Icon) or "lucide:video",
        })
    end)
end

-- Ocultar toda la UI (Clean Shot / captura) sin cerrar la ventana.
function UI.setVisible(visible)
    local lib = UCam.WindUI
    if not lib then return end
    for _, key in ipairs({ "ScreenGui", "NotificationGui", "DropdownGui", "TooltipGui" }) do
        local gui = lib[key]
        if gui then
            pcall(function()
                gui.Enabled = visible ~= false
            end)
        end
    end
end

function UI.destroy()
    for _, connection in ipairs(keyConnections) do
        pcall(function() connection:Disconnect() end)
    end
    keyConnections = {}
    table.clear(keyProxies)
    keyListener = false

    local lib = UCam.WindUI
    if not lib then return end

    for _, key in ipairs({ "ScreenGui", "NotificationGui", "DropdownGui", "TooltipGui" }) do
        local gui = lib[key]
        if gui then
            pcall(function() gui:Destroy() end)
        end
    end
    if lib.Window and type(lib.Window.Destroy) == "function" then
        pcall(function() lib.Window:Destroy() end)
    end

    -- Restos de la UI anterior (v12 y anteriores usaban Rayfield).
    pcall(function()
        local coreGui = game:GetService("CoreGui")
        local old = coreGui:FindFirstChild("Rayfield")
        if old then old:Destroy() end
    end)

    UI.window = nil
    UI._sectionName = nil
    UI._recording = nil
end

-- 90_init llama UCam.Rayfield:Destroy() por compatibilidad con v12.
UI.Destroy = UI.destroy
