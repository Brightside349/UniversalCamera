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

-- PreSimulation corre DESPUES de que Animator evalua los tracks activos y
-- ANTES del paso de fisica/juntas: escribir Motor6D.Transform aqui gana
-- sobre cualquier animacion del juego (tanto tus tracks previos como los
-- replicados del servidor en otros jugadores). Si el motor no expone
-- PreSimulation, se cae a Stepped (que pasa (tiempo, dt)) y en el arnes
-- de pruebas headless a Heartbeat.
local function stepSignal()
    local okPre, preSim = pcall(function()
        return RunService.PreSimulation
    end)
    if okPre and preSim then return preSim, false end
    local okStep, stepped = pcall(function()
        return RunService.Stepped
    end)
    if okStep and stepped then return stepped, true end
    return RunService.Heartbeat, false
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

-- v14.16: los packs guardan el nombre de la junta que traia el emote
-- original ("Left Arm", "Cylinder.032") y el rig de Sonic nombra sus
-- Motor6D por la pieza que mueven (LArm1, LArm3...). Sin esta tabla, 8 de
-- las 15 juntas del Jamal no se encontraban: bailaban torso, cabeza, manos
-- y pies, y brazos y piernas quedaban quietos.
local BONE_ALIASES = {
    { "Left Arm",    "LArm1" },
    { "Right Arm",   "RArm1" },
    { "Cylinder.032", "LArm3" },
    { "Cylinder.007", "RArm3" },
    { "Left Leg",    "LFoot1" },
    { "Right Leg",   "RLeg1" },
    { "Cylinder.002", "LFoot3" },
    { "Cylinder.015", "RLeg3" },
}

--- Nombre comparable: sin espacios, puntos, guiones ni mayusculas.
local function plainName(name)
    return (name:gsub("[%s_%-%.]", "")):lower()
end

-- Alias en los dos sentidos: el pack pudo guardar el nombre de la pieza o
-- el del emote original.
local aliasByPlain = {}
for _, pair in ipairs(BONE_ALIASES) do
    local pose, part = plainName(pair[1]), plainName(pair[2])
    aliasByPlain[pose] = aliasByPlain[pose] or part
    aliasByPlain[part] = aliasByPlain[part] or pose
end

--- Indices de las juntas del rig: por Part1 exacto, por nombre comparable y
-- por par "Part0>Part1" (un rig puede repetir Part1.Name; el par lo distingue).
local function motorsByName(character)
    local byName, byPlain, byPair = {}, {}, {}
    for _, descendant in ipairs(character:GetDescendants()) do
        if descendant:IsA("Motor6D") and descendant.Part1
            and descendant.Part1:IsDescendantOf(character)
            and (not descendant.Part0 or descendant.Part0:IsDescendantOf(character))
            and not isNestedRig(character, descendant) then
            local name = descendant.Part1.Name
            if byName[name] == nil then
                byName[name] = descendant
            end
            local plain = plainName(name)
            if byPlain[plain] == nil then
                byPlain[plain] = descendant
            end
            if descendant.Part0 then
                local pair = descendant.Part0.Name .. ">" .. name
                if byPair[pair] == nil then
                    byPair[pair] = descendant
                end
            end
        end
    end
    return byName, byPlain, byPair
end

--- Busca la junta de una pose: par exacto, nombre exacto, comparable y alias.
local function findMotor(byName, byPlain, byPair, name)
    local motor = byPair[name]
    if motor then return motor end
    motor = byName[name]
    if motor then return motor end
    local plain = plainName(name)
    motor = byPlain[plain]
    if motor then return motor end
    local alias = aliasByPlain[plain]
    if alias then
        return byPlain[alias]
    end
    return nil
end

local function isAnimateScript(inst)
    if inst.Name ~= "Animate" then return false end
    if inst:IsA("LocalScript") then return true end
    if inst:IsA("Script") then
        local ok, runContext = pcall(function()
            return inst.RunContext
        end)
        if ok and Enum.RunContext and runContext == Enum.RunContext.Client then
            return true
        end
    end
    return false
end

--- Todos los "Animate" del modelo, esten donde esten.
local function animateScripts(character)
    local list = {}
    for _, descendant in ipairs(character:GetDescendants()) do
        if isAnimateScript(descendant) then
            list[#list + 1] = descendant
        end
    end
    return list
end

--- Apunta el clip a las juntas actuales del personaje.
-- @return matched, missing
function Driver._bind(state)
    local clip = state.clip
    local byName, byPlain, byPair = motorsByName(state.character)
    local targets = table.create(clip.count)
    local missing = {}
    local matched = 0
    for index, name in ipairs(clip.names) do
        local motor = findMotor(byName, byPlain, byPair, name)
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

--- Apaga cualquier Animate que haya aparecido (el modelo pudo rehacerse)
-- o que el script de respawn haya reactivado despues de arrancar.
local function syncAnimates(state)
    for _, script in ipairs(animateScripts(state.character)) do
        if state.animate[script] == nil then
            -- Se guarda un booleano explicito: al parar hay que devolver
            -- false, no dejar el campo en nil.
            state.animate[script] = script.Disabled == true
            script.Disabled = true
        elseif state.animate[script] == false and not script.Disabled then
            script.Disabled = true
        end
    end
end

--- Todos los Animator del rig (puede haber mas de uno en las partes
-- anidadas).
local function rigAnimators(character)
    local list, seen = {}, {}
    local function add(animator)
        if animator and not seen[animator] then
            seen[animator] = true
            list[#list + 1] = animator
        end
    end
    add(character:FindFirstChildOfClass("Animator"))
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if humanoid then
        add(humanoid:FindFirstChildOfClass("Animator"))
    end
    for _, descendant in ipairs(character:GetDescendants()) do
        if descendant:IsA("Animator") then
            add(descendant)
        end
    end
    return list
end

--- v14.11: frena los tracks que el juego ya tenia sonando. Desactivar el
-- script "Animate" no basta: el Animator sigue evaluando el track de idle
-- que se cargo antes, y ese track gana sobre nuestro Transform (el cuerpo
-- se queda en la pose de reposo con Sonic y otros rigs).
local function suspendTracks(state)
    local found = 0
    for _, animator in ipairs(rigAnimators(state.character)) do
        local ok, tracks = pcall(function() return animator:GetPlayingAnimationTracks() end)
        if ok and tracks then
            for _, track in ipairs(tracks) do
                if not state.tracks[track] then
                    state.tracks[track] = {
                        time = track.TimePosition,
                        speed = track.Speed,
                        weight = track.WeightCurrent,
                        looped = track.Looped,
                        priority = track.Priority,
                    }
                    found += 1
                end
            end
        end
    end
    if found > 0 then
        for track in pairs(state.tracks) do
            pcall(function() track:Stop(0) end)
        end
        state.tracksStopped += found
    end
end

--- Devuelve los tracks del juego a como estaban al terminar el baile.
local function resumeTracks(state)
    for track, data in pairs(state.tracks) do
        pcall(function()
            track.Looped = data.looped
            track.Priority = data.priority
            track.TimePosition = math.min(data.time or 0, math.max(0, (track.Length or 0) - 0.01))
            track:Play(0)
            if data.weight then
                track:AdjustWeight(data.weight, 0)
            end
            if data.speed then
                track:AdjustSpeed(data.speed)
            end
        end)
    end
    table.clear(state.tracks)
end

--- Escribe la pose actual en las juntas enlazadas.
-- v14.10: se puede llamar sin avanzar el tiempo. Es lo que usa el repaso
-- tardio para jugadores ajenos, cuya animacion la replica el servidor y
-- puede pisar la escritura de PreSimulation antes de dibujar el frame.
local function applyFrame(state)
    local clip = state.clip
    local alpha = 1
    if state.fade > 0 then
        alpha = math.min(1, state.time / state.fade)
    end
    local elapsed = state.time
    if clip.duration > 0 then
        elapsed = elapsed % clip.duration
    end

    local buffer = state.buffer
    Codec.sample(clip, elapsed, buffer)

    for index = 1, clip.count do
        local motor = state.targets[index]
        if motor and motor.Parent then
            local cf = buffer[index]
            if alpha < 1 then
                motor.Transform = CFrame.new():Lerp(cf, alpha)
            else
                motor.Transform = cf
            end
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
    if state.lateConn then
        state.lateConn:Disconnect()
    end
    for index = 1, state.clip.count do
        local motor = state.targets[index]
        if motor and motor.Parent then
            motor.Transform = CFrame.new()
        end
    end
    for script, wasDisabled in pairs(state.animate) do
        if script.Parent then
            script.Disabled = wasDisabled
        end
    end
    resumeTracks(state)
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
        -- v14.11: repaso en RenderStepped siempre. El Animator del juego
        -- puede escribir el Transform despues del paso de simulacion, asi
        -- que se reescribe justo antes de dibujar.
        late = options.Late ~= false,
        animate = {},
        tracks = {},
        tracksStopped = 0,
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
    suspendTracks(state)

    -- El tiempo se acumula con el dt del frame (igual que el Replay) en vez
    -- de un reloj absoluto: asi un pico de lag no salta cuadros del baile.
    local signal, hasElapsedPrefix = stepSignal()
    state.conn = signal:Connect(function(a, b)
        local dt = hasElapsedPrefix and b or a
        local frameDt = math.clamp(tonumber(dt) or 0, 0, 0.5)
        state.time = state.time + frameDt * state.speed

        -- El juego puede rehacer el modelo (panel de personajes, cambio de
        -- skin, killer -> superviviente) o desparentar el modelo viejo sin
        -- destruirlo: comprobamos Parent y reenlanzamos juntas cuando haga falta.
        state.rescan = state.rescan + frameDt
        if state.rescan >= REBIND_EVERY then
            state.rescan = 0
            local ownCharacter = state.character
            if not ownCharacter.Parent then
                Driver.stop()
                if options.onLost then
                    options.onLost(ownCharacter)
                end
                return
            end

            local live = 0
            for index = 1, clip.count do
                local motor = state.targets[index]
                if motor and motor.Parent and motor:IsDescendantOf(ownCharacter) then
                    live += 1
                end
            end
            if live < state.matched then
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
            else
                syncAnimates(state)
                suspendTracks(state)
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
        applyFrame(state)
    end)

    if state.late then
        state.lateConn = RunService.RenderStepped:Connect(function()
            if Driver._state == state then
                applyFrame(state)
            end
        end)
    end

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
        animateCount = #animateScripts(state.character),
        late = state.late == true,
        tracks = state.tracksStopped,
        elapsed = state.time,
    }
end
