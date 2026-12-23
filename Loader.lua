-- ============================================================
-- Universal Camera PRO v14.24 · Loader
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
--
-- v14.8 · informe de rendimiento (solo mide, no cambia la carga)
--   Algunos clientes siguen teniendo bajones, asi que el Loader deja un
--   informe en la consola con: equipo y ejecutor, tiempo de sonda y de
--   descarga, compilacion y ejecucion por parte, y cada frame largo con la
--   parte que se estaba ejecutando en ese momento. Sale ~8 s despues de
--   terminar la carga (para ver tambien lo que los modulos dejan corriendo)
--   y se puede repetir a mano con: UCam._profiler.report()
-- ============================================================

local VERSION = "v14.24"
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

-- ============================================================
-- PERFILADOR · informe de rendimiento
-- Solo mide: no cambia que partes se cargan ni el orden. Sirve para saber
-- donde se va el tiempo y que parte coincide con cada bajon de frames.
-- ============================================================
local MONITOR_AFTER = 8 -- segundos de vigilancia despues de terminar la carga

local profile = {
    t0 = os.clock(),
    phase = "arranque",
    partTotal = 0,
    spikes = {},   -- frames largos: { ms, phase, at }
    download = {}, -- { name, ms, extra }
    compile = {},  -- { name, ms, extra }
    run = {},      -- { name, ms, extra }
    compileMs = 0,
    runMs = 0,
    frame = { count = 0, sum = 0, max = 0, over50 = 0, over100 = 0, over250 = 0, over1000 = 0 },
    reported = false,
}

local function setPhase(name)
    profile.phase = name
end

local function safe(fn, default)
    local ok, value = pcall(fn)
    if ok and value ~= nil then
        return value
    end
    return default
end

local function envLine()
    return table.concat({
        ("ejecutor=%s"):format(tostring(safe(function()
            return identifyexecutor and identifyexecutor()
        end, "?"))),
        ("fpscap=%s"):format(tostring(safe(function()
            return getfpscap and getfpscap()
        end, "?"))),
        ("studio=%s"):format(tostring(safe(function()
            return game:GetService("RunService"):IsStudio()
        end, "?"))),
        ("movil=%s"):format(tostring(safe(function()
            return game:GetService("UserInputService").TouchEnabled
        end, "?"))),
        ("memoria=%s MB"):format(tostring(safe(function()
            return math.floor(game:GetService("Stats"):GetTotalMemoryUsageMb())
        end, "?"))),
        ("lua=%s KB"):format(tostring(safe(function()
            return gcinfo()
        end, "?"))),
    }, " · ")
end

local function topN(list, n)
    local copy = table.clone(list)
    table.sort(copy, function(a, b)
        return (a.ms or 0) > (b.ms or 0)
    end)
    local parts = {}
    for i = 1, math.min(n, #copy) do
        local entry = copy[i]
        parts[#parts + 1] = ("%s %.0f ms%s"):format(tostring(entry.name), entry.ms or 0, entry.extra or "")
    end
    return table.concat(parts, " · ")
end

-- Vigila el ritmo de frames: cuenta los largos y anota la fase o la parte
-- que se estaba ejecutando. Los de mas de 150 ms avisan al momento.
local monitorConn
local function startMonitor()
    pcall(function()
        local RunService = game:GetService("RunService")
        local last = os.clock()
        monitorConn = RunService.Heartbeat:Connect(function()
            local now = os.clock()
            local ms = (now - last) * 1000
            last = now
            local f = profile.frame
            f.count = f.count + 1
            f.sum = f.sum + ms
            if ms > f.max then f.max = ms end
            if ms >= 1000 then f.over1000 = f.over1000 + 1 end
            if ms >= 250 then f.over250 = f.over250 + 1 end
            if ms >= 100 then f.over100 = f.over100 + 1 end
            if ms >= 50 then f.over50 = f.over50 + 1 end
            if ms >= 60 and #profile.spikes < 80 then
                profile.spikes[#profile.spikes + 1] = { ms = ms, phase = profile.phase, at = now - profile.t0 }
                if ms >= 150 then
                    warn(("[UCam][PERF] frame de %.0f ms durante %s (+%.1f s)"):format(ms, profile.phase, now - profile.t0))
                end
            end
        end)
    end)
end

local loaderCancelled = false
local function report()
    if profile.reported or loaderCancelled then
        return
    end
    profile.reported = true
    if monitorConn then
        pcall(function() monitorConn:Disconnect() end)
        monitorConn = nil
    end

    local f = profile.frame
    local now = os.clock()
    local tAfterProbe = profile.tAfterProbe or profile.t0
    local tDlEnd = profile.tDlEnd or now
    local tExecEnd = profile.tExecEnd or now
    local fps = (f.sum > 0) and (f.count * 1000 / f.sum) or 0

    print("[UCam][PERF] ===== informe de rendimiento =====")
    print("[UCam][PERF] entorno: " .. envLine())
    print(("[UCam][PERF] tiempos: sonda %.0f ms · descarga %.2f s · ejecucion %.2f s · despues %.2f s · total %.2f s"):format(
        profile.probeMs or 0,
        tDlEnd - tAfterProbe,
        tExecEnd - tDlEnd,
        now - tExecEnd,
        now - profile.t0
    ))
    print(("[UCam][PERF] codigo: compilar %.0f ms · ejecutar %.0f ms · suma %.0f ms (%d partes)"):format(
        profile.compileMs, profile.runMs, profile.compileMs + profile.runMs, profile.partTotal
    ))
    print(("[UCam][PERF] frames: %d medidos · %.0f fps promedio · peor %.0f ms · sobre 50 ms: %d · 100 ms: %d · 250 ms: %d · 1000 ms: %d"):format(
        f.count, fps, f.max, f.over50, f.over100, f.over250, f.over1000
    ))

    if #profile.spikes > 0 then
        local parts = {}
        for i = 1, math.min(#profile.spikes, 12) do
            local s = profile.spikes[i]
            parts[#parts + 1] = ("%.0f ms en %s (+%.1f s)"):format(s.ms, s.phase, s.at)
        end
        print("[UCam][PERF] picos: " .. table.concat(parts, " · "))
    else
        print("[UCam][PERF] picos: ningun frame sobre 60 ms.")
    end

    if #profile.download > 0 then
        print("[UCam][PERF] descargas mas lentas: " .. topN(profile.download, 8))
    end
    if #profile.compile > 0 then
        print("[UCam][PERF] compilacion mas lenta: " .. topN(profile.compile, 8))
    end
    if #profile.run > 0 then
        print("[UCam][PERF] ejecucion mas lenta: " .. topN(profile.run, 10))
    end
    print("[UCam][PERF] ===== fin del informe =====")
end

-- v13.5.1: si el tag configurado no esta publicado (o GitHub no responde),
-- el Loader se quedaba con 0 partes y no habia forma de saber por que. Antes
-- de descargar todo se comprueba un archivo conocido y, si el tag no existe,
-- se cae a main: la version de desarrollo siempre esta disponible.
local PROBE = "core/00_config.lua"
local function probeBody(url)
    for _ = 1, 2 do
        local ok, body = pcall(function()
            return game:HttpGet(url)
        end)
        -- Un 404 de raw devuelve un cuerpo corto ("404: Not Found"), asi que
        -- no basta con que la peticion no lance error.
        if ok and type(body) == "string" and #body > 1000 and body:find("UCam", 1, true) then
            return body
        end
        task.wait(0.2)
    end
    return nil
end

setPhase("sonda")
-- v14.22: la sonda devuelve el cuerpo para reutilizarlo (core/00_config.lua
-- es el modulo propio mas grande: 60 KB que antes se bajaban dos veces) y
-- recuerda si jsDelivr fue el espejo que respondio, para priorizarlo despues.
local probeSource = probeBody(BASE .. PROBE)
local preferFallback = false
if not probeSource then
    probeSource = probeBody(FALLBACK_BASE .. PROBE)
    preferFallback = probeSource ~= nil
end
if not probeSource then
    warn(("[UCam] El tag %s no esta publicado; se carga main."):format(TAG))
    REF = "main"
    VERSION = REF
    BASE = baseFor(REF)
    FALLBACK_BASE = fallbackFor(REF)
    probeSource = probeBody(BASE .. PROBE)
    if not probeSource then
        probeSource = probeBody(FALLBACK_BASE .. PROBE)
        preferFallback = probeSource ~= nil
    end
end

profile.probeMs = (os.clock() - profile.t0) * 1000
profile.tAfterProbe = os.clock()

if _G.UCam and type(_G.UCam.Unload) == "function" then
    local ok, err = pcall(_G.UCam.Unload)
    if ok then
        print("[UCam] Instancia previa descargada correctamente. Recargando...")
    else
        warn(("[UCam] Unload previo fallo: %s"):format(tostring(err)))
    end
end

-- Si habia una carga anterior a medias, se cancela: su monitor, su aviso de
-- progreso y sus workers se detienen antes de empezar esta.
if type(_G._UCamLoaderCancel) == "function" then
    pcall(_G._UCamLoaderCancel)
end

local progress
local sessionToken = {}
local function cancelled()
    return loaderCancelled or _G._UCamLoaderToken ~= sessionToken
end

local UCam = {}
_G.UCam = UCam
_G._UCamLoaderToken = sessionToken

-- Cancela solo esta instancia del Loader (nunca una carga posterior).
local function cancelSelf()
    loaderCancelled = true
    if _G._UCamLoaderToken == sessionToken then
        _G._UCamLoaderToken = nil
    end
    if monitorConn then
        pcall(function() monitorConn:Disconnect() end)
        monitorConn = nil
    end
    if progress then
        pcall(progress.destroy)
        progress = nil
    end
end
UCam._cancelLoader = cancelSelf
_G._UCamLoaderCancel = cancelSelf

-- v14.22: Unload minimo de emergencia. Si la carga se corta antes de
-- core/90_init.lua, el usuario igual puede descargar lo que ya se monto.
-- 90_init lo reemplaza por el Unload completo.
UCam._aborted = false
function UCam.Unload()
    UCam._aborted = true
    UCam._loading = false
    pcall(cancelSelf)
    pcall(function()
        if UCam.cleanupConnections then UCam.cleanupConnections() end
        if UCam.cleanupInstances then UCam.cleanupInstances() end
    end)
end

-- Informe: UCam._profiler.report() lo imprime a mano cuando se quiera.
UCam._profiler = profile
profile.report = report
startMonitor()
setPhase("inicio")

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

-- Reutiliza el cuerpo de la sonda y prioriza el espejo que respondio.
if probeSource then
    sources[PROBE] = probeSource
end
if preferFallback then
    BASE, FALLBACK_BASE = FALLBACK_BASE, BASE
    UCam.BASE, UCam.FALLBACK_BASE = BASE, FALLBACK_BASE
end

for _, part in ipairs(ORDER) do
    if part ~= PROBE or not probeSource then
        jobs[#jobs + 1] = { name = part, urls = { BASE .. part, FALLBACK_BASE .. part } }
    end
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
    local label = job.name or "precarga"
    local started = os.clock()
    local tries = 0
    for attempt = 1, MAX_RETRIES do
        if cancelled() or UCam._aborted then return nil end
        for _, url in ipairs(job.urls) do
            if cancelled() or UCam._aborted then return nil end
            tries = tries + 1
            local ok, body = pcall(function()
                return game:HttpGet(url)
            end)
            if ok and not looksLikeError(body) then
                profile.download[#profile.download + 1] = {
                    name = label,
                    ms = (os.clock() - started) * 1000,
                    extra = (" (%d KB, %s%s)"):format(
                        math.floor(#body / 1024),
                        url:find("jsdelivr", 1, true) and "jsdelivr" or "raw",
                        tries > 1 and (", %d intentos"):format(tries) or ""
                    ),
                }
                return body, url
            end
        end
        if attempt < MAX_RETRIES then
            if cancelled() or UCam._aborted then return nil end
            task.wait(0.4 * attempt)
        end
    end
    profile.download[#profile.download + 1] = {
        name = label,
        ms = (os.clock() - started) * 1000,
        extra = (" (FALLO tras %d intentos)"):format(tries),
    }
    return nil
end

progress = createProgress()
local stats = { claimed = 0, done = 0, total = #jobs }

local function runWorker()
    while not cancelled() and not UCam._aborted do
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
        if progress and not cancelled() then
            progress.setText(("Universal Camera · descargando %d/%d"):format(stats.done, stats.total))
        end
    end
end

setPhase("descarga")
for _ = 1, math.min(DOWNLOAD_WORKERS, #jobs) do
    task.spawn(runWorker)
end

local deadline = os.clock() + DOWNLOAD_TIMEOUT
while stats.done < stats.total and os.clock() < deadline
    and not cancelled() and not UCam._aborted do
    -- v14.22: task.wait() en vez de task.wait(0.1): quita hasta 100 ms de
    -- espera muerta al terminar la ultima descarga.
    task.wait()
end
if stats.done < stats.total and not cancelled() and not UCam._aborted then
    warn(("[UCam] Descarga incompleta (%d/%d). Se sigue con lo que llego."):format(stats.done, stats.total))
end
profile.tDlEnd = os.clock()

-- ============================================================
-- EJECUCION CON PRESUPUESTO DE FRAME
-- Cada modulo se compila y ejecuta, y entre tandas se cede el frame. El
-- costo total no cambia; lo que cambia es que ya no cae entero en un frame.
-- ============================================================
-- Devuelve: ok, ms de compilar, ms de ejecutar, error.
local function execPart(name)
    local source = sources[name]
    if not source then
        return false, 0, 0, "no se descargo"
    end

    setPhase(name)

    local t0 = os.clock()
    local fn, compileErr = loadstring(source, name)
    local compileMs = (os.clock() - t0) * 1000
    profile.compile[#profile.compile + 1] = {
        name = name,
        ms = compileMs,
        extra = (" (%d KB)"):format(math.floor(#source / 1024)),
    }
    profile.compileMs = profile.compileMs + compileMs
    if not fn then
        return false, compileMs, 0, ("error de sintaxis: %s"):format(tostring(compileErr))
    end

    local t1 = os.clock()
    -- v14.22: sin setfenv(fn, getfenv()). En Luau eso desactiva las
    -- optimizaciones del compilador (fast-calls de math/table, caching de
    -- globales) en los 55 modulos; loadstring ya hereda el entorno global.
    local ok, runErr = pcall(fn)
    local runMs = (os.clock() - t1) * 1000
    profile.run[#profile.run + 1] = { name = name, ms = runMs }
    profile.runMs = profile.runMs + runMs
    if not ok then
        return false, compileMs, runMs, tostring(runErr)
    end
    return true, compileMs, runMs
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
local aborted = false

profile.partTotal = #ORDER
for index, part in ipairs(ORDER) do
    if cancelled() or UCam._aborted then
        aborted = true
        break
    end
    if progress then
        progress.setText(("Universal Camera · cargando %d/%d · %s"):format(index, #ORDER, part))
    end

    local ok, compileMs, runMs, err = execPart(part)
    local ms = (compileMs or 0) + (runMs or 0)
    frameSpent = frameSpent + ms / 1000

    if ok then
        loaded = loaded + 1
        consecutiveFailures = 0
        if ms >= 25 then
            slowParts[#slowParts + 1] = ("%s %.0f ms (compilar %.0f, ejecutar %.0f)"):format(part, ms, compileMs, runMs)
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
profile.tExecEnd = os.clock()
if progress then
    progress.destroy()
    progress = nil
end

local elapsed = os.clock() - startedAt
table.clear(sources)
if UCam.PRELOADED then
    table.clear(UCam.PRELOADED)
end

if aborted or cancelled() then
    warn("[UCam] Carga cancelada antes de terminar.")
elseif #failedList == 0 then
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

-- El informe espera a que pasen los primeros segundos con todo montado (ahi
-- suelen salir los barridos y la UI diferida) y luego lo imprime. No bloquea:
-- corre aparte, asi que si el cliente tarda en dibujar no alarga la carga.
setPhase("post-carga")
if not aborted and not cancelled() then
    task.delay(MONITOR_AFTER, function()
        if cancelled() or UCam._aborted then return end
        pcall(report)
    end)
    print(("[UCam][PERF] midiendo %d s mas; el informe sale al terminar (o ya: UCam._profiler.report())."):format(MONITOR_AFTER))
end
