-- ============================================================
-- Universal Camera PRO v14.8.0 · Loader
-- El unico script que se pega en el juego.
-- Descarga las partes desde GitHub raw y las ejecuta en orden.
--
-- v14.8 · por que el cliente se trababa a 1 fps al cargar
--   Antes: se lanzaba una peticion HTTP por parte (52 hilos a la vez) y,
--   cuando terminaban, las 52 partes se compilaban y ejecutaban en UN SOLO
--   frame. Ese mismo frame incluia ademas la descarga de la libreria de UI
--   (290 KB, pedida OTRA vez por lib/00_windui.lua) y la de su modulo de
--   iconos, que a su vez baja seis sets completos (~1.3 MB de Lua). Un
--   frame de varios segundos es el 1 fps: Roblox no vuelve a dibujar hasta
--   que ese frame termina.
--   Ahora:
--     * las descargas van en un pool de 5 workers, no 52 hilos peleando;
--     * la libreria de UI y el set lucide viajan en ese mismo pool y los
--       modulos las reutilizan (UCam.PRELOADED) en vez de pedirlas de
--       nuevo dentro del frame de la UI;
--     * cada parte se ejecuta con presupuesto de frame (~8 ms de codigo);
--       al agotarlo se cede el frame, asi el juego sigue dibujando;
--     * hay aviso de progreso en pantalla y el log dice que partes
--       tardaron mas (para detectar regresiones sin adivinar).
-- ============================================================

local VERSION = "v14.8.0"
local TAG = VERSION
local REF = TAG

local function baseFor(ref)
    return ("https://raw.githubusercontent.com/Brightside349/UniversalCamera/%s/src/"):format(ref)
end
local function fallbackFor(ref)
    return ("https://cdn.jsdelivr.net/gh/Brightside349/UniversalCamera@%s/src/"):format(ref)
end

local BASE = baseFor(REF)
local FALLBACK_BASE = fallbackFor(REF)
local MAX_RETRIES = 3
local DOWNLOAD_WORKERS = 5        -- peticiones simultaneas (antes: una por parte)
local FRAME_BUDGET = 0.008        -- segundos de codigo por frame antes de ceder
local DOWNLOAD_TIMEOUT = 120      -- tope de espera de la fase de descarga

-- Set de iconos que usa la UI (WindUI resuelve "lucide:nombre" contra el).
-- Se descarga aqui, en paralelo con las partes, para que la libreria no lo
-- pida a mitad del frame en que se construye la ventana.
local ICONS_URL = "https://raw.githubusercontent.com/Footagesus/Icons/main/lucide/dist/Icons.lua"

-- v13.5.1: si el tag configurado no esta publicado (o GitHub no responde),
-- el Loader se quedaba con 0 partes y no habia forma de saber por que. Antes
-- de descargar todo se comprueba un archivo conocido y, si el tag no existe,
-- se cae a main: la version de desarrollo siempre esta disponible.
local PROBE = "core/00_config.lua"
local function reachable(url)
    for _ = 1, 2 do
        local ok, body = pcall(function()
            return game:HttpGet(url)
        end)
        -- Un 404 de raw devuelve un cuerpo corto ("404: Not Found"), asi que
        -- no basta con que la peticion no lance error.
        if ok and type(body) == "string" and #body > 1000 and body:find("UCam", 1, true) then
            return true
        end
        task.wait(0.2)
    end
    return false
end

if not reachable(BASE .. PROBE) and not reachable(FALLBACK_BASE .. PROBE) then
    warn(("[UCam] El tag %s no esta publicado; se carga main."):format(TAG))
    REF = "main"
    VERSION = REF
    BASE = baseFor(REF)
    FALLBACK_BASE = fallbackFor(REF)
end

if _G.UCam and type(_G.UCam.Unload) == "function" then
    local ok, err = pcall(_G.UCam.Unload)
    if ok then
        print("[UCam] Instancia previa descargada correctamente. Recargando...")
    else
        warn(("[UCam] Unload previo fallo: %s"):format(tostring(err)))
    end
end

local UCam = {}
_G.UCam = UCam

-- v13: las partes necesitan saber de donde descargar recursos propios
-- (la UI vendorizada vive en src/lib/windui.lua).
UCam.VERSION = VERSION
UCam.BASE = BASE
UCam.FALLBACK_BASE = FALLBACK_BASE

-- v14.8: fuentes que el pool ya descargo, por URL exacta. lib/00_windui.lua
-- y su set de iconos las leen de aqui en vez de repetir la descarga.
UCam.PRELOADED = {}

-- El orden es explicito: las carpetas organizan el dominio, pero no
-- sustituyen las dependencias de ejecucion de Luau.
local ORDER = {
    "core/00_config.lua",
    "lib/00_windui.lua",
    "ui/05_adapter.lua",
    "core/05_persistence.lua",
    "core/10_utils.lua",
    "visuals/20_filters.lua",
    "visuals/25_slowmo.lua",
    "visuals/26_whiteworld.lua",
    "actors/30_fun.lua",
    "actors/32_bodycolor.lua",
    "actors/36_clones.lua",
    "emotes/00_codec.lua",
    "emotes/01_driver.lua",
    "actors/37_emotes.lua",
    "actors/38_skinexport.lua",
    "props/45_props.lua",
    "props/46_propsanim.lua",
    "props/47_modelswap.lua",
    "props/48_watermark.lua",
    "camera/50_spectate.lua",
    "camera/60_director.lua",
    "camera/70_camcore.lua",
    "camera/72_compat.lua",
    -- v13.7: Replay. El grabador necesita props; el reproductor necesita
    -- clones/utilidades ya cargados y el archivo necesita al reproductor.
    "demo/92_recorder.lua",
    "demo/94_player.lua",
    "demo/96_file.lua",
    "demo/98_takes.lua",
    "ui/00_registry.lua",
    "runtime/85_performance.lua",
    "extensions/85_plugins.lua",
    "runtime/88_v9extras.lua",
    "runtime/89_v10extras.lua",
    "runtime/90_shotbuilder.lua",
    "ui/tabs/inicio.lua",
    "ui/tabs/camaras.lua",
    "ui/tabs/espectador.lua",
    "ui/tabs/cinematic.lua",
    "ui/tabs/filters.lua",
    "ui/tabs/light.lua",
    "ui/tabs/estudio.lua",
    "ui/tabs/gimbal.lua",
    "ui/tabs/props.lua",
    "ui/tabs/marca.lua",
    "ui/tabs/propsanim.lua",
    "ui/tabs/replay.lua",
    "ui/tabs/clones.lua",
    "ui/tabs/fun.lua",
    "ui/tabs/bodycolor.lua",
    "ui/tabs/emotes.lua",
    "ui/tabs/modelo.lua",
    "ui/tabs/config.lua",
    "ui/tabs/creator.lua",
    "ui/tabs/info.lua",
    "ui/90_builder.lua",
    "core/90_init.lua",
}

-- ============================================================
-- AVISO DE PROGRESO
-- Ahora el cliente sigue dibujando mientras carga, asi que conviene decir
-- que esta pasando: sin esto la pantalla se ve igual y parece que el juego
-- se colgo. Es opcional: si el executor no deja crear la GUI, se ignora.
-- ============================================================
local function createProgress()
    local gui, label
    local ok = pcall(function()
        gui = Instance.new("ScreenGui")
        gui.Name = "UCamLoad"
        gui.IgnoreGuiInset = true
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 101

        label = Instance.new("TextLabel")
        label.Name = "Status"
        label.AnchorPoint = Vector2.new(0.5, 1)
        label.Position = UDim2.new(0.5, 0, 0.93, 0)
        label.Size = UDim2.new(0, 380, 0, 28)
        label.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
        label.BackgroundTransparency = 0.2
        label.TextColor3 = Color3.fromRGB(235, 235, 242)
        label.TextXAlignment = Enum.TextXAlignment.Center
        label.Font = Enum.Font.GothamMedium
        label.TextSize = 14
        label.Text = "Universal Camera · preparando"
        label.Parent = gui

        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 8)
        corner.Parent = label

        local parent
        if gethui then pcall(function() parent = gethui() end) end
        if not parent then pcall(function() parent = game:GetService("CoreGui") end) end
        if not parent then
            pcall(function()
                parent = game:GetService("Players").LocalPlayer:FindFirstChildOfClass("PlayerGui")
            end)
        end
        if parent then gui.Parent = parent end
    end)
    if not ok or not gui then
        return nil
    end
    return {
        setText = function(text)
            pcall(function() label.Text = text end)
        end,
        destroy = function()
            pcall(function() gui:Destroy() end)
        end,
    }
end

-- ============================================================
-- DESCARGA EN POOL
-- Antes: task.spawn(fetchPart, part) por cada parte, o sea 52 peticiones
-- a la vez. Un pool de workers mantiene el mismo paralelismo util sin
-- saturar la cola HTTP del executor.
-- ============================================================
local sources = {}
local jobs = {}

for _, part in ipairs(ORDER) do
    jobs[#jobs + 1] = { name = part, urls = { BASE .. part, FALLBACK_BASE .. part } }
end

-- Lo que los modulos pedirian por su cuenta en pleno frame de carga:
-- libreria de UI (290 KB) y set de iconos lucide (87 KB).
local PRELOAD = {
    { BASE .. "lib/windui.lua", FALLBACK_BASE .. "lib/windui.lua" },
    { ICONS_URL },
}
for _, urls in ipairs(PRELOAD) do
    jobs[#jobs + 1] = { urls = urls, preload = true }
end

-- Un cuerpo de error ("404: Not Found") no es un modulo: se descarta para
-- que no llegue a loadstring como si fuera codigo.
local function looksLikeError(body)
    if type(body) ~= "string" then return true end
    if #body < 32 then return true end
    if body:find("^404") or body:find("^Not Found") then return true end
    return false
end

local function fetchJob(job)
    for attempt = 1, MAX_RETRIES do
        for _, url in ipairs(job.urls) do
            local ok, body = pcall(function()
                return game:HttpGet(url)
            end)
            if ok and not looksLikeError(body) then
                return body, url
            end
        end
        if attempt < MAX_RETRIES then
            task.wait(0.4 * attempt)
        end
    end
    return nil
end

local progress = createProgress()
local stats = { claimed = 0, done = 0, total = #jobs }

local function runWorker()
    while true do
        local index = stats.claimed + 1
        stats.claimed = index
        local job = jobs[index]
        if not job then return end

        pcall(function()
            local body, url = fetchJob(job)
            if body then
                if job.preload then
                    UCam.PRELOADED[url] = body
                else
                    sources[job.name] = body
                end
            elseif job.name then
                warn(("[UCam] No se pudo descargar %s tras %d intentos."):format(job.name, MAX_RETRIES))
            end
        end)

        stats.done = stats.done + 1
        if progress then
            progress.setText(("Universal Camera · descargando %d/%d"):format(stats.done, stats.total))
        end
    end
end

for _ = 1, math.min(DOWNLOAD_WORKERS, #jobs) do
    task.spawn(runWorker)
end

local deadline = os.clock() + DOWNLOAD_TIMEOUT
while stats.done < stats.total and os.clock() < deadline do
    task.wait(0.1)
end
if stats.done < stats.total then
    warn(("[UCam] Descarga incompleta (%d/%d). Se sigue con lo que llego."):format(stats.done, stats.total))
end

-- ============================================================
-- EJECUCION CON PRESUPUESTO DE FRAME
-- Cada modulo se compila y ejecuta, y entre tandas se cede el frame. El
-- costo total no cambia; lo que cambia es que ya no cae entero en un frame.
-- ============================================================
local function execPart(name)
    local source = sources[name]
    if not source then
        return false, 0, "no se descargo"
    end

    local t0 = os.clock()
    local fn, compileErr = loadstring(source, name)
    if not fn then
        return false, (os.clock() - t0) * 1000, ("error de sintaxis: %s"):format(tostring(compileErr))
    end

    local ok, runErr = pcall(function()
        setfenv(fn, getfenv())
        fn()
    end)
    local ms = (os.clock() - t0) * 1000
    if not ok then
        return false, ms, tostring(runErr)
    end
    return true, ms
end

-- Mientras el Loader reparte modulos, el render loop de camara espera
-- (camera/70_camcore lo consulta): no tiene sentido mover la camara con
-- medio script montado.
UCam._loading = true

local loaded = 0
local failedList = {}
local slowParts = {}
local consecutiveFailures = 0
local frameSpent = 0
local startedAt = os.clock()

for index, part in ipairs(ORDER) do
    if progress then
        progress.setText(("Universal Camera · cargando %d/%d · %s"):format(index, #ORDER, part))
    end

    local ok, ms, err = execPart(part)
    frameSpent = frameSpent + (ms or 0) / 1000

    if ok then
        loaded = loaded + 1
        consecutiveFailures = 0
        if ms >= 25 then
            slowParts[#slowParts + 1] = ("%s %.0f ms"):format(part, ms)
        end
    else
        consecutiveFailures = consecutiveFailures + 1
        table.insert(failedList, part)
        warn(("[UCam] Error en %s: %s"):format(part, tostring(err)))
        if consecutiveFailures >= 2 then
            warn("[UCam] Demasiados fallos seguidos, abortando carga.")
            break
        end
    end

    if frameSpent >= FRAME_BUDGET then
        task.wait()
        frameSpent = 0
    end
end

UCam._loading = false
if progress then
    progress.destroy()
end

local elapsed = os.clock() - startedAt
table.clear(sources)
if UCam.PRELOADED then
    table.clear(UCam.PRELOADED)
end

if #failedList == 0 then
    print(("[UCam] Universal Camera Pro %s cargado OK (%d partes en %.1f s). Camara libre, props con animador, clones, estudio, camara lenta y skins."):format(
        VERSION, loaded, elapsed
    ))
    if #slowParts > 0 then
        print("[UCam] Partes mas lentas: " .. table.concat(slowParts, ", "))
    end
else
    warn(("[UCam] Carga completada con %d errores en %.1f s. Fallaron: %s"):format(
        #failedList,
        elapsed,
        table.concat(failedList, ", ")
    ))
end
