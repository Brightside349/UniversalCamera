-- ============================================================
-- Universal Camera PRO v14.4.2 · Loader
-- El unico script que se pega en el juego.
-- Descarga las partes desde GitHub raw y las ejecuta en orden.
-- ============================================================

local VERSION = "v14.4.2"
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

local sources = {}
local pending = #ORDER
local downloadDone = Instance.new("BindableEvent")

local function fetchPart(name)
    local urls = { BASE .. name, FALLBACK_BASE .. name }
    for attempt = 1, MAX_RETRIES do
        for _, url in ipairs(urls) do
            local ok, body = pcall(function()
                return game:HttpGet(url)
            end)
            if ok and type(body) == "string" and #body > 0 then
                sources[name] = body
                pending = pending - 1
                if pending <= 0 then downloadDone:Fire() end
                return
            end
        end
        if attempt < MAX_RETRIES then
            task.wait(0.5 * (2 ^ (attempt - 1)))
        end
    end
    warn(("[UCam] No se pudo descargar %s tras %d intentos."):format(name, MAX_RETRIES))
    pending = pending - 1
    if pending <= 0 then downloadDone:Fire() end
end

for _, part in ipairs(ORDER) do
    task.spawn(fetchPart, part)
end
downloadDone.Event:Wait()
downloadDone:Destroy()

local loaded = 0
local failedList = {}

local function execPart(name)
    local source = sources[name]
    if not source then return false end

    local fn, compileErr = loadstring(source, name)
    if not fn then
        warn(("[UCam] Error de sintaxis en %s: %s"):format(name, tostring(compileErr)))
        return false
    end

    local ok, runErr = pcall(function()
        setfenv(fn, getfenv())
        fn()
    end)
    if not ok then
        warn(("[UCam] Error ejecutando %s: %s"):format(name, tostring(runErr)))
        return false
    end
    return true
end

local consecutiveFailures = 0
for _, part in ipairs(ORDER) do
    if execPart(part) then
        loaded = loaded + 1
        consecutiveFailures = 0
    else
        consecutiveFailures = consecutiveFailures + 1
        table.insert(failedList, part)
        if consecutiveFailures >= 2 then
            warn("[UCam] Demasiados fallos seguidos, abortando carga.")
            break
        end
    end
end

table.clear(sources)

if #failedList == 0 then
    print(("[UCam] Universal Camera Pro %s cargado OK (%d partes). Camara libre, props con animador, clones, estudio, camara lenta y skins."):format(VERSION, loaded))
else
    warn(("[UCam] Carga completada con %d errores. Fallaron: %s"):format(
        #failedList,
        table.concat(failedList, ", ")
    ))
end
