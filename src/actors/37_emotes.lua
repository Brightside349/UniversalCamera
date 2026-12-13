-- ============================================================
-- Universal Camera Pro v14.7.0 · actors/37_emotes
-- Baile por personaje, solo en tu cliente.
--
-- Dos rutas, por orden de preferencia:
--   local: el baile empaquetado (src/emotes/<char>.lua) se decodifica y lo
--          escribe EmoteDriver en Motor6D.Transform. No necesita asset,
--          no necesita permiso del dueño del juego y funciona en cualquier
--          experiencia.
--   asset: AnimationId + Animator:LoadAnimation, la ruta clasica. Solo
--          sirve en experiencias autorizadas por el dueño del asset, por
--          eso es el fallback.
--
-- El juego no se toca: no se usan remotes, ni el Humanoid, ni la camara.
-- Mientras baila en modo local se apagan los LocalScript "Animate" del
-- personaje (son los que escriben C0 en idle/caminar) y se reactivan al
-- parar.
--
-- v14.6: el baile puede ir sobre OTRO jugador, siempre solo en tu cliente
-- (Transform no se replica: los demas siguen viendo su idle). Y se reengancha
-- solo cuando el juego rehace el modelo, que es lo que pasa al cambiarte de
-- personaje con el panel: antes el baile se quedaba apuntando a las juntas
-- viejas y el cuerpo se veia fijo en la pose de reposo hasta cambiar de rol.
--
-- Dependencias: core/00_config.lua, core/10_utils.lua, emotes/00_codec.lua,
-- emotes/01_driver.lua.
-- Expone (UCam.*):
--   Emotes (estado en 00_config),
--   playEmote, stopEmote, toggleEmote, getEmoteStatus,
--   attachEmoteCharacter
-- ============================================================
local UCam = _G.UCam
local E = UCam.Emotes
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local WATCH_EVERY = 0.5
local RETRY_EVERY = 1
local watchAccum = 0
local retryAccum = 0

-- ============================================================
-- v14.10: LOGS DE DIAGNOSTICO
-- Se encienden con E.Debug (por defecto si) y se apagan en la pestana
-- Emotes. Cada linea lleva el prefijo [UCam Emotes] para filtrar en la
-- consola (F9). No se escribe nada por frame: solo al pulsar, al detectar
-- un rig y cuando el baile se pierde.
-- ============================================================
local LOG = "[UCam Emotes]"
local function log(fmt, ...)
    if not E.Debug then return end
    print(LOG .. " " .. string.format(fmt, ...))
end
local function logWarn(fmt, ...)
    if not E.Debug then return end
    warn(LOG .. " " .. string.format(fmt, ...))
end

--- Resumen corto de un rig para los logs.
local function describe(character)
    if not character then return "sin rig" end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local motors, animate = 0, 0
    for _, d in ipairs(character:GetDescendants()) do
        if d:IsA("Motor6D") then motors += 1 end
        if d.Name == "Animate" then animate += 1 end
    end
    return ("%s [%s] Humanoid=%s Motor6D=%d Animate=%d atributoCharacter=%s"):format(
        character:GetFullName(), character.ClassName,
        humanoid and "si" or "no", motors, animate,
        tostring(character:GetAttribute("Character")))
end

--- v14.10: recuerda que el usuario pidio bailar y que el rig aun no
-- estaba listo. El vigilante lo reintenta durante 10 s.
local function rememberPending(player)
    if not player or player == UCam.player then return end
    -- Si ya estaba pendiente, no se alarga la ventana: 10 s en total.
    local nuevo = E._pendingTarget ~= player.Name or os.clock() > (E._pendingUntil or 0)
    E._pendingTarget = player.Name
    if nuevo then
        E._pendingUntil = os.clock() + 10
        logWarn("objetivo %s sin rig utilizable; se reintenta solo durante 10 s", player.Name)
    end
end

-- El juego usa rigs con Humanoid (y a veces AnimationController para
-- huesos sueltos). Se busca por clase, sin asumir la jerarquia: misma
-- regla que visuals/25_slowmo.
local function animatorOf(character)
    if not character then return nil end
    local animator = character:FindFirstChildOfClass("Animator")
    if animator then return animator end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if humanoid then
        animator = humanoid:FindFirstChildOfClass("Animator")
        if animator then return animator end
    end
    local controller = character:FindFirstChildOfClass("AnimationController")
    if controller then
        return controller:FindFirstChildOfClass("Animator")
    end
    return nil
end

--- Nombre de un baile sin espacios ni signos, en minusculas: "Metal Sonic"
-- y "MetalSonic" cuentan como el mismo personaje.
local function plainKey(name)
    if type(name) ~= "string" then return "" end
    return (name:gsub("[%s_%-%.]", "")):lower()
end

local function danceKeyFor(name)
    if type(name) ~= "string" or name == "" then return nil end
    if E.Dances[name] then return name end
    local want = plainKey(name)
    if want == "" then return nil end
    for key in pairs(E.Dances) do
        if plainKey(key) == want then return key end
    end
    return nil
end

-- ============================================================
-- v14.16: VARIOS EMOTES POR PERSONAJE
-- Dances[clave].Emotes = lista ordenada { { Name, Pack, AnimationId } }.
-- Si no hay lista, el personaje tiene un solo baile (Pack/AnimationId),
-- como siempre. E.Choice[clave] recuerda el que eligio el usuario.
-- ============================================================
local function variantsFor(key)
    local dance = key and E.Dances[key]
    if not dance then return {} end
    if type(dance.Emotes) == "table" and #dance.Emotes > 0 then
        return dance.Emotes
    end
    return { { Name = key, Pack = dance.Pack, AnimationId = dance.AnimationId } }
end

--- El emote que toca para un personaje: el elegido o el primero de la lista.
local function chosenVariant(key)
    local list = variantsFor(key)
    if #list == 0 then return nil end
    local wanted = type(E.Choice) == "table" and E.Choice[key] or nil
    if wanted then
        for _, variant in ipairs(list) do
            if variant.Name == wanted then return variant end
        end
    end
    return list[1]
end

--- Nombres de los emotes de un personaje, para la pestaña.
function UCam.getEmoteVariants(key)
    local names = {}
    for i, variant in ipairs(variantsFor(key)) do
        names[i] = variant.Name or ("Emote " .. i)
    end
    return names
end

--- Elige el emote de un personaje. Si ese personaje esta bailando, lo cambia.
function UCam.setEmoteChoice(key, name)
    if not E.Dances[key] or type(name) ~= "string" or name == "" then return false end
    local found = false
    for _, variant in ipairs(variantsFor(key)) do
        if variant.Name == name then
            found = true
            break
        end
    end
    if not found then return false end
    E.Choice = E.Choice or {}
    E.Choice[key] = name
    if E._key == key and (UCam.EmoteDriver.isRunning() or E._track) then
        return UCam.playEmote(key)
    end
    return true
end

--- Clon de UCam.Clones sobre el que se baila, si la pestaña lo eligio.
-- Sigue vivo mientras el clon exista y tenga modelo.
local function targetClone()
    local C = UCam.Clones
    local index = tonumber(E.TargetClone)
    if not C or not index or index < 1 then return nil end
    local clone = C.Items[index]
    if not clone or not clone.model or not clone.model.Parent then return nil end
    return clone, index
end

--- Nombre del personaje segun el juego.
-- El Animate del personaje lee Parent:GetAttribute("Character"), asi que
-- esa es la fuente. ASUMPTION: si el juego no marca el modelo, se acepta
-- el nombre del modelo solo cuando coincide con un baile configurado.
local function characterKey(character)
    if not character then return nil end
    local attr = character:GetAttribute("Character")
    if type(attr) == "string" and attr ~= "" then
        return danceKeyFor(attr) or attr
    end
    return danceKeyFor(character.Name)
end

--- Si el rig ya tiene articulaciones que el driver puede escribir.
local function hasMotors(character)
    if not character then return false end
    for _, descendant in ipairs(character:GetDescendants()) do
        if descendant:IsA("Motor6D") then
            return true
        end
    end
    return false
end

--- Carpeta donde esta experiencia guarda los personajes visibles.
-- En este juego los rigs viven en Workspace.Players (no siempre en
-- Player.Character), asi que se prefiere el modelo de ahi cuando existe.
local function rigFolder()
    local folder = workspace:FindFirstChild("Players")
    if folder and folder:IsA("Folder") then return folder end
    return nil
end

local function folderRig(player)
    local folder = rigFolder()
    if not folder then
        log("rig de %s: no existe Workspace.Players", player.Name)
        return nil
    end
    local byName = folder:FindFirstChild(player.Name)
    if byName and byName:IsA("Model") and hasMotors(byName) then
        log("rig de %s: Workspace.Players.%s por nombre", player.Name, byName.Name)
        return byName
    end
    for _, model in ipairs(folder:GetChildren()) do
        if model:IsA("Model") and hasMotors(model) then
            local owner = model:GetAttribute("Owner") or model:GetAttribute("Player") or model:GetAttribute("UserId")
            if model.Name == player.Name
                or owner == player.Name
                or owner == player.UserId then
                log("rig de %s: %s por atributo/nombre", player.Name, model:GetFullName())
                return model
            end
            local humanoid = model:FindFirstChildOfClass("Humanoid")
            if humanoid and humanoid.DisplayName ~= "" and humanoid.DisplayName == player.DisplayName then
                log("rig de %s: %s por DisplayName", player.Name, model:GetFullName())
                return model
            end
        end
    end
    logWarn("rig de %s: Workspace.Players no tiene un modelo con Motor6D (%d hijos)", player.Name, #folder:GetChildren())
    return nil
end

--- El rig que se ve de un jugador: prefiere el de Workspace.Players cuando
-- existe (sobre todo si lleva el atributo "Character"), si no Player.Character.
local function resolveRig(player)
    if not player then return nil end
    local direct = player.Character
    local folder = folderRig(player)
    if folder and folder == direct then
        log("rig de %s: Workspace.Players y Player.Character son el mismo modelo", player.Name)
        return folder
    end
    if folder and characterKey(folder) then
        log("rig de %s: se usa el de Workspace.Players (%s)", player.Name, describe(folder))
        return folder
    end
    local directLive = direct and direct.Parent and hasMotors(direct)
    if directLive and characterKey(direct) then
        log("rig de %s: se usa Player.Character (%s)", player.Name, describe(direct))
        return direct
    end
    if folder then
        logWarn("rig de %s: Workspace.Players sin atributo Character; se usa igual", player.Name)
        return folder
    end
    if directLive then
        logWarn("rig de %s: Player.Character sin atributo Character; se usa igual", player.Name)
        return direct
    end
    log("rig de %s: aun no hay modelo (Character=%s, Workspace.Players=%s)", player.Name,
        direct and "si" or "no", folder and "si" or "no")
    return direct
end

--- Jugador objetivo: el elegido en la UI o, por defecto, tu.
local function targetPlayer()
    local name = E.Target
    if type(name) == "string" and name ~= "" then
        local player = Players:FindFirstChild(name)
        if player then return player end
        return nil
    end
    return UCam.player
end

local function isLocalTarget()
    return E._targetName == nil and (type(E.Target) ~= "string" or E.Target == "")
end

local function isLocalSource()
    return E.Source ~= "asset"
end

--- Suelta el track y la instancia Animation del modo asset.
-- Destruir la Animation es lo que impide que quede reproduciendose
-- cuando el personaje cambia de modelo o muere.
local function release()
    local track, anim = E._track, E._anim
    E._track, E._anim = nil, nil
    if track then
        pcall(function() track:Stop(0.1) end)
        pcall(function() track:Destroy() end)
    end
    if anim then
        if UCam.untrackInstance then UCam.untrackInstance(anim) end
        pcall(function() anim:Destroy() end)
    end
end

--- Baila el clip empaquetado en el rig.
local function playLocal(character, key, packPath, player, isClone)
    if not UCam.EmoteCodec.isReady(key) and UCam.notify then
        UCam.notify("Emotes", ("Cargando el baile de %s en tu cliente (solo la primera vez)…"):format(tostring(key)), 4)
    end

    local clip, err = UCam.EmoteCodec.clipFor(key, packPath)
    if not clip then
        return false, ("No se pudo preparar el baile de %s: %s"):format(tostring(key), tostring(err))
    end

    -- clipFor cede el frame al descargar: el personaje pudo morir o
    -- cambiarse mientras tanto (y el rig resuelto pudo dejar de ser el suyo).
    -- Un clon no es el rig del jugador, asi que no se compara con resolveRig.
    if not character.Parent or (not isClone and resolveRig(player) ~= character) then
        return false, "El personaje cambió mientras se cargaba el baile."
    end

    local isOther = player ~= UCam.player
    local ok, message, detail = UCam.EmoteDriver.start(character, clip, {
        Speed = E.Speed or 1,
        Loop = E.Loop == true,
        Fade = 0.15,
        -- v14.11: el repaso tardio ya va siempre (el Animator del juego
        -- puede escribir el Transform despues del paso de simulacion).
        Late = true,
        onEnd = function()
            E._character, E._mode, E._key, E._restore = nil, nil, nil, nil
            E._pendingTarget = nil
        end,
        onLost = function(oldCharacter)
            -- El juego se llevo el rig (rehizo el modelo): el watchdog lo
            -- vuelve a enganchar cuando el nuevo este listo.
            logWarn("se perdio el rig de %s; el vigilante lo reengancha cuando aparezca",
                oldCharacter and oldCharacter:GetFullName() or "?")
            E._character, E._mode = nil, nil
        end,
    })
    if not ok then
        logWarn("baile local de %s sobre %s fallo: %s", key, character:GetFullName(), tostring(message))
        return false, message
    end

    E._character, E._mode, E._match = key, "local", detail
    local missing = "ninguna"
    if detail and detail.missing and #detail.missing > 0 then
        missing = table.concat(detail.missing, ", ")
    end
    log("bailando %s sobre %s: %d/%d juntas, faltan: %s, escritura tardia=%s, tracks del juego detenidos=%d",
        key, character:GetFullName(), detail.matched, detail.total, missing,
        tostring(UCam.EmoteDriver.status().late), UCam.EmoteDriver.status().tracks or 0)
    return true, ("%s: bailando en tu cliente (%s)"):format(key, tostring(message))
end

--- Baila el AnimationId del juego por el Animator.
local function playAsset(character, key, dance)
    local animator = animatorOf(character)
    if not animator then
        return false, "El personaje todavía no tiene Animator."
    end
    if not dance.AnimationId or dance.AnimationId == "" then
        return false, ("No hay animacion cargable para %s."):format(key)
    end

    local anim = Instance.new("Animation")
    anim.Name = "UCamDance_" .. key
    anim.AnimationId = dance.AnimationId

    local ok, track = pcall(function()
        return animator:LoadAnimation(anim)
    end)
    if not ok or not track then
        anim:Destroy()
        return false, ("%s no cargó."):format(dance.AnimationId)
    end

    -- Action4 queda por encima de idle/caminar/saltar del juego.
    track.Looped = E.Loop == true
    track.Priority = Enum.AnimationPriority.Action4

    E._track, E._anim, E._character, E._mode = track, anim, key, "asset"
    E._match = nil
    if UCam.trackInstance then
        UCam.trackInstance(anim, "Emotes:animation")
    end
    track:Play(0.15)

    -- Un track sin datos no lanza error: carga vacio (Length 0) y el baile
    -- simplemente no se ve. Se avisa una sola vez.
    log("baile por asset de %s sobre %s: %s", key, character:GetFullName(), tostring(dance.AnimationId))

    task.delay(1, function()
        if E._track == track and track.Length == 0 then
            warn(("[UCam] El baile de %s no reporta duración."):format(key))
        end
    end)

    return true, ("%s: bailando (asset del juego)."):format(key)
end

--- Para el baile actual, sea cual sea el modo. Devuelve true si habia algo.
function UCam.stopEmote()
    local wasPlaying = UCam.EmoteDriver.stop() or E._track ~= nil
    release()
    E._character, E._mode, E._match = nil, nil, nil
    E._key, E._restore, E._targetName, E._variant = nil, nil, nil, nil
    return wasPlaying
end

--- Reproduce el baile del personaje (o el de `keyOverride`).
-- @param keyOverride nombre del baile (Amy, Sonic, Knuckles, Cream...)
-- @param playerOverride jugador sobre el que bailar (por defecto, E.Target o tu)
-- @return ok: boolean, mensaje: string
function UCam.playEmote(keyOverride, playerOverride)
    -- v14.16: si la pestaña eligio un clon de UCam.Clones, el baile se
    -- escribe en su modelo (local: solo lo ves tu). Con playerOverride
    -- manda el jugador indicado.
    local clone, cloneIndex = targetClone()
    if playerOverride then
        clone, cloneIndex = nil, nil
    end

    local player, character
    if clone then
        player = clone.source or UCam.player
        character = clone.model
    else
        player = playerOverride or targetPlayer()
        if not player then
            logWarn("playEmote: el objetivo '%s' no esta en Players", tostring(E.Target))
            return false, "El jugador elegido ya no está en la partida."
        end
        character = resolveRig(player)
    end
    if not character or not character.Parent then
        rememberPending(player)
        return false, "Sin personaje todavía."
    end

    local isOther = (not clone) and (player ~= UCam.player)
    log("playEmote: objetivo=%s (clon=%s, otro jugador=%s), E.Target=%s, baile pedido=%s",
        character:GetFullName(), tostring(clone ~= nil), tostring(isOther),
        tostring(E.Target), tostring(keyOverride))

    local key = keyOverride or characterKey(character)
    if not key then
        rememberPending(player)
        logWarn("playEmote: %s no tiene atributo Character ni nombre de baile (%s)",
            tostring(player and player.Name), describe(character))
        return false, "El personaje no está marcado con el atributo \"Character\"."
    end

    local dance = chosenVariant(key)
    if not dance then
        logWarn("playEmote: no hay baile configurado para la clave '%s'", tostring(key))
        return false, ("No hay baile configurado para %s."):format(tostring(key))
    end

    log("playEmote: personaje=%s, emote=%s, origen=%s, rig=%s", key, tostring(dance.Name),
        isLocalSource() and "local" or "asset", describe(character))

    release()
    UCam.EmoteDriver.stop()

    local ok, message
    if isLocalSource() and dance.Pack then
        ok, message = playLocal(character, key, dance.Pack, player, clone ~= nil)
        if not ok and dance.AnimationId and dance.AnimationId ~= "" then
            warn(("[UCam] Baile local de %s fallo (%s); se prueba con el asset."):format(key, message))
            ok, message = playAsset(character, key, dance)
        end
    elseif dance.AnimationId and dance.AnimationId ~= "" then
        ok, message = playAsset(character, key, dance)
    else
        return false, ("No hay baile disponible para %s: %s."):format(
            tostring(key), isLocalSource() and "el baile no trae pack" or "el baile no trae AnimationId")
    end

    if ok then
        E._key = key
        E._variant = dance.Name
        E._restore = true
        if clone then
            E._targetName = ("Clon %02d · %s"):format(cloneIndex, player and player.Name or "?")
        else
            E._targetName = isOther and player.Name or nil
        end
        E._pendingTarget = nil
    else
        logWarn("playEmote: fallo el baile %s sobre %s: %s", key, player.Name, tostring(message))
    end
    return ok, message
end

--- Reproduce si no habia nada, y para si ya estaba sonando.
function UCam.toggleEmote()
    if UCam.EmoteDriver.isRunning() or E._track then
        UCam.stopEmote()
        return false, "Baile detenido."
    end
    return UCam.playEmote()
end

--- Estado actual, para la pestaña y para depurar.
function UCam.getEmoteStatus()
    local driver = UCam.EmoteDriver.status()
    local track = E._track
    return {
        playing     = driver.playing or track ~= nil,
        mode        = E._mode,
        character   = E._character,
        variant     = E._variant,
        target      = E._targetName,
        source      = E.Source,
        speed       = E.Speed or 1,
        loop        = E.Loop == true,
        matched     = driver.playing and driver.matched or nil,
        joints      = driver.playing and driver.total or nil,
        missing     = driver.playing and driver.missing or nil,
        duration    = driver.duration,
        fps         = driver.fps,
        frames      = driver.frames,
        animateOff  = driver.animateDisabled,
        animationId = E._anim and E._anim.AnimationId or nil,
        length      = track and track.Length or 0,
    }
end

--- Baila solo cuando el personaje equipado tiene baile configurado.
-- Se espera al rig (los Motor6D del modelo clonado, o el Animator en el
-- modo asset) porque aparecen un momento despues del CharacterAdded.
local function maybeAutoPlay(character)
    if not E.AutoPlay or not isLocalTarget() then return end
    local key = characterKey(character)
    if not key or not E.Dances[key] then return end
    local needsAnimator = not isLocalSource() or not E.Dances[key].Pack

    task.spawn(function()
        local deadline = os.clock() + 5
        while character.Parent and os.clock() < deadline do
            if needsAnimator then
                if animatorOf(character) then break end
            elseif hasMotors(character) then
                break
            end
            task.wait(0.1)
        end
        -- Se comprueba otra vez: pudo cambiar de personaje, elegir otro
        -- jugador o morir mientras se esperaba al rig.
        if not character.Parent or not E.AutoPlay or not isLocalTarget() or characterKey(character) ~= key then return end
        if resolveRig(UCam.player) ~= character then return end
        UCam.playEmote(key, UCam.player)
    end)
end

local watchedCharacter = nil
local watchedHumanoid = nil
local watchedConns = {}
local humanoidConns = {}

local function clearConnList(list)
    for i = #list, 1, -1 do
        local conn = list[i]
        list[i] = nil
        if UCam.untrackConnection then
            UCam.untrackConnection(conn)
        else
            pcall(function() conn:Disconnect() end)
        end
    end
end

local function bindWatchedHumanoid(character, humanoid)
    if not humanoid or humanoid == watchedHumanoid then return end
    clearConnList(humanoidConns)
    watchedHumanoid = humanoid

    local function trackHum(conn, tag)
        UCam.trackConnection(conn, tag)
        humanoidConns[#humanoidConns + 1] = conn
    end

    trackHum(humanoid.Died:Connect(function()
        if character == watchedCharacter and isLocalTarget() then
            UCam.stopEmote()
        end
    end), "Emotes:Died")

    -- Caminar o saltar corta el baile (opcional). Se usa Running en vez
    -- de un loop por frame: el juego ya emite estos cambios.
    trackHum(humanoid.Running:Connect(function(speed)
        if E.CancelOnMove and speed > 1 and isLocalTarget()
            and (UCam.EmoteDriver.isRunning() or E._track) then
            UCam.stopEmote()
        end
    end), "Emotes:Running")

    trackHum(humanoid.Jumping:Connect(function()
        if E.CancelOnMove and isLocalTarget()
            and (UCam.EmoteDriver.isRunning() or E._track) then
            UCam.stopEmote()
        end
    end), "Emotes:Jumping")
end

--- Engancha el personaje actual (muerte, movimiento, cambio de personaje).
function UCam.attachEmoteCharacter(character)
    character = character or (UCam.player and (resolveRig(UCam.player) or UCam.player.Character))
    if not character then
        log("attachEmoteCharacter: sin personaje local")
        return false
    end
    log("attachEmoteCharacter: %s (Character=%s, Skin=%s)", describe(character),
        tostring(character:GetAttribute("Character")), tostring(character:GetAttribute("Skin")))
    if watchedCharacter == character then
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if humanoid and humanoid ~= watchedHumanoid then
            bindWatchedHumanoid(character, humanoid)
        end
        return true
    end

    clearConnList(humanoidConns)
    clearConnList(watchedConns)
    watchedHumanoid = nil
    watchedCharacter = character

    -- El baile puesto a mano se retoma en el modelo nuevo: el juego rehace el
    -- personaje al cambiarte de rol con el panel y, sin esto, habia que
    -- volver a pulsar la tecla (o cambiar de rol dos veces) para verlo.
    local resume = (isLocalTarget() and E._key) or nil

    -- Solo se corta un baile que este sobre el jugador local: si el baile es
    -- de otro jugador, que mueras o te muevas no tiene nada que ver.
    if isLocalTarget() then
        UCam.stopEmote()
    end

    bindWatchedHumanoid(character, character:FindFirstChildOfClass("Humanoid"))

    -- El juego puede cambiar de personaje sin respawnear, cambiando el
    -- atributo "Character" (panel de seleccion). Se corta el baile viejo
    -- y, con AutoPlay, empieza el del nuevo.
    local attrConn = character:GetAttributeChangedSignal("Character"):Connect(function()
        if isLocalTarget() then
            UCam.stopEmote()
        end
        maybeAutoPlay(character)
    end)
    UCam.trackConnection(attrConn, "Emotes:CharacterAttribute")
    watchedConns[#watchedConns + 1] = attrConn

    -- Con AutoPlay encendido manda el baile del personaje nuevo; si estaba
    -- apagado, se reanuda el que el usuario habia puesto.
    if resume and not E.AutoPlay then
        task.spawn(function()
            local deadline = os.clock() + 5
            while character.Parent and os.clock() < deadline and not hasMotors(character) do
                task.wait(0.1)
            end
            if character.Parent and isLocalTarget() and resolveRig(UCam.player) == character then
                UCam.playEmote(resume, UCam.player)
            end
        end)
    end

    maybeAutoPlay(character)
    return true
end

-- ============================================================
-- VIGILANTE DEL RIG
-- El juego rehace el modelo al cambiarte de personaje con el panel (y al
-- pasar de killer a superviviente) sin avisar por CharacterAdded. Aqui se
-- detecta el personaje nuevo y se retoma el baile que estaba puesto, para
-- que no quede el cuerpo fijo en la pose de reposo.
-- ============================================================
UCam.trackConnection(RunService.Heartbeat:Connect(function(dt)
    watchAccum = watchAccum + math.clamp(tonumber(dt) or 0, 0, 0.5)
    if watchAccum < WATCH_EVERY then return end
    watchAccum = 0

    local localCharacter = UCam.player and (resolveRig(UCam.player) or UCam.player.Character)
    if localCharacter and localCharacter ~= watchedCharacter then
        UCam.attachEmoteCharacter(localCharacter)
    elseif watchedCharacter and watchedCharacter.Parent then
        local humanoid = watchedCharacter:FindFirstChildOfClass("Humanoid")
        if humanoid and humanoid ~= watchedHumanoid then
            bindWatchedHumanoid(watchedCharacter, humanoid)
        end
    end

    if type(E.Target) == "string" and E.Target ~= "" and not Players:FindFirstChild(E.Target) then
        -- El jugador elegido se fue: no hay nada que bailar.
        if E._key then UCam.stopEmote() end
        E.Target = nil
        return
    end

    -- v14.10: si se pulso el baile sobre otro jugador antes de que su rig
    -- estuviera listo, se reintenta unos segundos.
    if E._pendingTarget then
        if os.clock() > (E._pendingUntil or 0) then
            logWarn("se agoto el reintento del baile pendiente en %s", E._pendingTarget)
            E._pendingTarget = nil
        else
            local pendingPlayer = Players:FindFirstChild(E._pendingTarget)
            if not pendingPlayer then
                E._pendingTarget = nil
            else
                retryAccum = retryAccum + WATCH_EVERY
                if retryAccum >= RETRY_EVERY then
                    retryAccum = 0
                    log("reintento del baile pendiente en %s", E._pendingTarget)
                    UCam.playEmote(nil, pendingPlayer)
                end
            end
            return
        end
    end

    if not E._restore or not E._key then return end
    if UCam.EmoteDriver.isRunning() or E._track then return end
    -- v14.16: el modelo de un clon no se rehace; si se perdio, se para.
    if targetClone() then return end

    retryAccum = retryAccum + WATCH_EVERY
    if retryAccum < RETRY_EVERY then return end
    retryAccum = 0

    local player = targetPlayer()
    if not player then return end
    local character = resolveRig(player)
    if not character or not character.Parent or not hasMotors(character) then return end

    local nextKey = characterKey(character)
    local chosenKey = (nextKey and E.Dances[nextKey]) and nextKey or E._key
    UCam.playEmote(chosenKey, player)
end), "Emotes:watchdog")

-- ============================================================
-- CONEXIONES DEL JUGADOR LOCAL
-- ============================================================
UCam.trackConnection(UCam.player.CharacterAdded:Connect(function(character)
    task.defer(function()
        local rig = resolveRig(UCam.player) or character
        UCam.attachEmoteCharacter(rig)
    end)
end), "Emotes:CharacterAdded")

UCam.trackConnection(UCam.player.CharacterRemoving:Connect(function()
    clearConnList(humanoidConns)
    clearConnList(watchedConns)
    watchedHumanoid = nil
    watchedCharacter = nil
    if isLocalTarget() then
        UCam.stopEmote()
    else
        -- El rig local desaparece; el del objetivo puede seguir en pie.
        E._character, E._mode = nil, nil
    end
end), "Emotes:CharacterRemoving")

-- Si el script se inyecta a mitad de ronda, el personaje ya existe.
task.defer(function()
    local character = UCam.player and (resolveRig(UCam.player) or UCam.player.Character)
    if character then
        UCam.attachEmoteCharacter(character)
    end
end)
