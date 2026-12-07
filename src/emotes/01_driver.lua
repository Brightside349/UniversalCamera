-- ============================================================
-- Universal Camera Pro v13.9.1 · emotes/01_driver
-- Mueve el rig del personaje: escribe Motor6D.Transform cuadro a cuadro
-- desde un clip decodificado. Solo en tu cliente; no toca el servidor.
--
-- Por que Transform y no el Animator: no hay Animation ni asset que
-- cargar, asi que no hay permiso que pedir. El motor pone el resultado de
-- cada junta en Transform, y aqui se escribe exactamente ese mismo valor
-- (ver emotes/00_codec: se midio contra la animacion real).
--
-- Mientras baila se desactiva el LocalScript "Animate" del personaje: es lo
-- que escribe C0 en idle/caminar/saltar, y si sigue activo pelea con el
-- baile. Se busca en TODO el modelo, no solo en la raiz: en el juego del
-- panel el Animate cuelga de scriptstuff/Animate. Se reactiva al parar.
-- Los Transform que no usa el baile se dejan intactos y los del baile
-- vuelven a identidad al parar.
--
-- Sin raiz: la pose "HumanoidRootPart" de la clip no tiene Motor6D con ese
-- Part1, asi que cae en el conteo de no-coincidencias y el personaje no
-- viaja por el mapa (nada de rubberband con el servidor).
--
-- Dependencias: emotes/00_codec.lua.
-- Expone (UCam.*):
--   EmoteDriver (start, stop, isRunning, status, setLoop, setSpeed)
-- ============================================================
local UCam = _G.UCam
local Codec = UCam.EmoteCodec
local RunService = game:GetService("RunService")

local Driver = {}
UCam.EmoteDriver = Driver

Driver._state = nil

-- Cada cuanto se comprueba que las juntas sigan existiendo. El juego del
-- panel rehace el modelo al cambiar de rol: si no se reenlazan, el baile
-- sigue escribiendo en juntas muertas y el cuerpo se queda en reposo.
local REBIND_EVERY = 0.25

-- RenderStepped pinta el mismo frame; en servidor (o en el arnes de
-- pruebas) no existe y se usa Heartbeat.
local function stepSignal()
    local ok, stepped = pcall(function()
        return RunService.RenderStepped
    end)
    if ok and stepped then return stepped end
    return RunService.Heartbeat
end

--- Un modelo anidado con su propio Humanoid/AnimationController (Cream lleva
-- su "cheese" dentro) tiene juntas con los mismos nombres que el cuerpo
-- (Head, Left Arm...). Enlazarlas por nombre movia el muneco equivocado y
-- dejaba el cuerpo quieto.
local function isNestedRig(character, motor)
    local node = motor.Parent
    while node and node ~= character do
        if node:IsA("Model")
            and (node:FindFirstChildOfClass("Humanoid") or node:FindFirstChildOfClass("AnimationController")) then
            return true
        end
        node = node.Parent
    end
    return false
end

local function motorsByName(character)
    local byName = {}
    for _, descendant in ipairs(character:GetDescendants()) do
        if descendant:IsA("Motor6D") and descendant.Part1
            and not isNestedRig(character, descendant)
            and byName[descendant.Part1.Name] == nil then
            byName[descendant.Part1.Name] = descendant
        end
    end
    return byName
end

--- Todos los "Animate" del modelo, esten donde esten.
local function animateScripts(character)
    local list = {}
    for _, descendant in ipairs(character:GetDescendants()) do
        if descendant:IsA("LocalScript") and descendant.Name == "Animate" then
            list[#list + 1] = descendant
        end
    end
    return list
end

--- Apunta el clip a las juntas actuales del personaje.
-- @return matched, missing
function Driver._bind(state)
    local clip = state.clip
    local byName = motorsByName(state.character)
    local targets = table.create(clip.count)
    local missing = {}
    local matched = 0
    for index, name in ipairs(clip.names) do
        local motor = byName[name]
        targets[index] = motor
        if motor then
            matched += 1
        else
            missing[#missing + 1] = name
        end
    end
    state.targets = targets
    state.matched = matched
    state.missing = missing
    return matched, missing
end

--- Apaga cualquier Animate que haya aparecido (el modelo pudo rehacerse).
local function syncAnimates(state)
    for _, script in ipairs(animateScripts(state.character)) do
        if state.animate[script] == nil then
            -- Se guarda un booleano explicito: al parar hay que devolver
            -- false, no dejar el campo en nil.
            state.animate[script] = script.Disabled == true
            script.Disabled = true
        end
    end
end

--- Para el baile y deja el rig como estaba.
-- @return true si habia algo en marcha
function Driver.stop()
    local state = Driver._state
    Driver._state = nil
    if not state then return false end

    if state.conn then
        state.conn:Disconnect()
    end
    for _, motor in ipairs(state.targets) do
        if motor and motor.Parent then
            motor.Transform = CFrame.new()
        end
    end
    for script, wasDisabled in pairs(state.animate) do
        if script.Parent then
            script.Disabled = wasDisabled
        end
    end
    return true
end

--- Arranca el clip sobre el personaje.
-- @return ok, mensaje, detalle {matched, total, missing}
function Driver.start(character, clip, options)
    options = options or {}

    if not character or not character.Parent then
        return false, "Sin personaje para bailar."
    end

    local speed = tonumber(options.Speed) or 1
    local state = {
        clip = clip,
        character = character,
        buffer = table.create(clip.count),
        time = 0,
        speed = speed < 0.1 and 0.1 or (speed > 4 and 4 or speed),
        loop = options.Loop ~= false,
        fade = options.Fade or 0.15,
        animate = {},
        rescan = 0,
        matched = 0,
        missing = {},
    }

    local matched, missing = Driver._bind(state)
    local detail = { matched = matched, total = clip.count, missing = missing }
    if matched == 0 then
        return false, ("Ninguna de las %d articulaciones del baile existe en este rig."):format(clip.count), detail
    end

    Driver.stop()
    syncAnimates(state)

    -- El tiempo se acumula con el dt del frame (igual que el Replay) en vez
    -- de un reloj absoluto: asi un pico de lag no salta cuadros del baile.
    state.conn = stepSignal():Connect(function(dt)
        local frameDt = math.clamp(tonumber(dt) or 0, 0, 0.5)
        state.time = state.time + frameDt * state.speed

        -- El juego puede rehacer el modelo (panel de personajes, cambio de
        -- skin, killer -> superviviente) sin que cambie la instancia del
        -- personaje: las juntas enlazadas mueren y el baile no se veia.
        state.rescan = state.rescan + frameDt
        if state.rescan >= REBIND_EVERY then
            state.rescan = 0
            local live = 0
            for _, motor in ipairs(state.targets) do
                if motor and motor.Parent then
                    live += 1
                end
            end
            if live < state.matched then
                local ownCharacter = state.character
                local rebound = Driver._bind(state)
                if rebound > 0 then
                    syncAnimates(state)
                else
                    -- Sin rig no se puede bailar: se corta y se devuelve el
                    -- Animate para no dejar el cuerpo congelado en la pose.
                    Driver.stop()
                    if options.onLost then
                        options.onLost(ownCharacter)
                    end
                    return
                end
            end
        end

        local elapsed = state.time
        if not state.loop and elapsed > clip.duration then
            Driver.stop()
            if options.onEnd then
                options.onEnd()
            end
            return
        end

        -- El fundido mide desde que empezo el baile, no desde la vuelta del
        -- loop: si no, cada vuelta volvia a arrancar desde la pose de reposo.
        local alpha = 1
        if state.fade > 0 then
            alpha = math.min(1, elapsed / state.fade)
        end
        if clip.duration > 0 then
            elapsed = elapsed % clip.duration
        end

        local buffer = state.buffer
        Codec.sample(clip, elapsed, buffer)

        for index, motor in ipairs(state.targets) do
            if motor and motor.Parent then
                local cf = buffer[index]
                if alpha < 1 then
                    motor.Transform = CFrame.new():Lerp(cf, alpha)
                else
                    motor.Transform = cf
                end
            end
        end
    end)

    Driver._state = state
    return true, ("%d/%d articulaciones bailando."):format(matched, clip.count), detail
end

function Driver.isRunning()
    return Driver._state ~= nil
end

--- Cambia el ritmo sobre la marcha; el baile sigue donde iba.
function Driver.setSpeed(value)
    local state = Driver._state
    if not state then return end
    value = tonumber(value) or 1
    if value < 0.1 then value = 0.1 elseif value > 4 then value = 4 end
    state.speed = value
end

--- Activa o desactiva la repetición sobre la marcha.
function Driver.setLoop(value)
    local state = Driver._state
    if state then
        state.loop = value == true
    end
end

--- Estado del driver, para la pestaña y para depurar.
function Driver.status()
    local state = Driver._state
    if not state then
        return { playing = false }
    end
    local clip = state.clip
    return {
        playing = true,
        matched = state.matched,
        total = clip.count,
        missing = state.missing,
        duration = clip.duration,
        fps = clip.fps,
        frames = clip.frameCount,
        speed = state.speed,
        loop = state.loop,
        animateDisabled = next(state.animate) ~= nil,
        elapsed = state.time,
    }
end
