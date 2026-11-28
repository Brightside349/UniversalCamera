-- ============================================================
-- Universal Camera Pro v13.9.1 · actors/37_emotes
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
-- Mientras baila en modo local se apaga el LocalScript "Animate" del
-- personaje (es el que escribe C0 en idle/caminar) y se reactiva al parar.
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

--- Nombre del personaje segun el juego.
-- El Animate del personaje lee Parent:GetAttribute("Character"), asi que
-- esa es la fuente. ASUMPTION: si el juego no marca el modelo, se acepta
-- el nombre del modelo solo cuando coincide con un baile configurado.
local function characterKey(character)
    if not character then return nil end
    local attr = character:GetAttribute("Character")
    if type(attr) == "string" and attr ~= "" then return attr end
    if E.Dances[character.Name] then return character.Name end
    return nil
end

--- Si el rig ya tiene articulaciones que el driver puede escribir.
local function hasMotors(character)
    for _, descendant in ipairs(character:GetDescendants()) do
        if descendant:IsA("Motor6D") then
            return true
        end
    end
    return false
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
local function playLocal(character, key, packPath)
    if not UCam.EmoteCodec.isReady(key) and UCam.notify then
        UCam.notify("Emotes", ("Cargando el baile de %s en tu cliente (solo la primera vez)…"):format(tostring(key)), 4)
    end

    local clip, err = UCam.EmoteCodec.clipFor(key, packPath)
    if not clip then
        return false, ("No se pudo preparar el baile de %s: %s"):format(tostring(key), tostring(err))
    end

    -- clipFor cede el frame al descargar: el personaje pudo morir o
    -- cambiarse mientras tanto.
    if not character.Parent or character ~= (UCam.player and UCam.player.Character) then
        return false, "El personaje cambió mientras se cargaba el baile."
    end

    local ok, message, detail = UCam.EmoteDriver.start(character, clip, {
        Speed = E.Speed or 1,
        Loop = E.Loop == true,
        Fade = 0.15,
        onEnd = function()
            E._character, E._mode = nil, nil
        end,
    })
    if not ok then
        return false, message
    end

    E._character, E._mode, E._match = key, "local", detail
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
    return wasPlaying
end

--- Reproduce el baile del personaje (o el de `keyOverride`).
-- @return ok: boolean, mensaje: string
function UCam.playEmote(keyOverride)
    local player = UCam.player
    local character = player and player.Character
    if not character or not character.Parent then
        return false, "Sin personaje todavía."
    end

    local key = keyOverride or characterKey(character)
    if not key then
        return false, "El personaje no está marcado con el atributo \"Character\"."
    end

    local dance = E.Dances[key]
    if not dance then
        return false, ("No hay baile configurado para %s."):format(tostring(key))
    end

    release()
    UCam.EmoteDriver.stop()

    if isLocalSource() and dance.Pack then
        local ok, message = playLocal(character, key, dance.Pack)
        if ok then return true, message end
        if dance.AnimationId and dance.AnimationId ~= "" then
            warn(("[UCam] Baile local de %s fallo (%s); se prueba con el asset."):format(key, message))
            return playAsset(character, key, dance)
        end
        return false, message
    end

    if dance.AnimationId and dance.AnimationId ~= "" then
        return playAsset(character, key, dance)
    end

    return false, ("No hay baile disponible para %s: %s."):format(
        tostring(key), isLocalSource() and "el baile no trae pack" or "el baile no trae AnimationId")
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
    if not E.AutoPlay then return end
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
        -- Se compruebo otra vez: pudo cambiar de personaje o morir mientras
        -- se esperaba al rig.
        if character ~= (UCam.player and UCam.player.Character) then return end
        if not E.AutoPlay or characterKey(character) ~= key then return end
        UCam.playEmote(key)
    end)
end

local watchedCharacter = nil

--- Engancha el personaje actual (muerte, movimiento, cambio de personaje).
function UCam.attachEmoteCharacter(character)
    character = character or (UCam.player and UCam.player.Character)
    if not character then return false end
    if watchedCharacter == character then return true end

    watchedCharacter = character
    UCam.stopEmote()

    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if humanoid then
        UCam.trackConnection(humanoid.Died:Connect(function()
            if character == watchedCharacter then
                UCam.stopEmote()
            end
        end), "Emotes:Died")

        -- Caminar o saltar corta el baile (opcional). Se usa Running en vez
        -- de un loop por frame: el juego ya emite estos cambios.
        UCam.trackConnection(humanoid.Running:Connect(function(speed)
            if E.CancelOnMove and speed > 1 and (UCam.EmoteDriver.isRunning() or E._track) then
                UCam.stopEmote()
            end
        end), "Emotes:Running")

        UCam.trackConnection(humanoid.Jumping:Connect(function()
            if E.CancelOnMove and (UCam.EmoteDriver.isRunning() or E._track) then
                UCam.stopEmote()
            end
        end), "Emotes:Jumping")
    end

    -- El juego puede cambiar de personaje sin respawnear, cambiando el
    -- atributo "Character" (panel de seleccion). Se corta el baile viejo
    -- y, con AutoPlay, empieza el del nuevo.
    UCam.trackConnection(character:GetAttributeChangedSignal("Character"):Connect(function()
        UCam.stopEmote()
        maybeAutoPlay(character)
    end), "Emotes:CharacterAttribute")

    maybeAutoPlay(character)
    return true
end

-- ============================================================
-- CONEXIONES DEL JUGADOR LOCAL
-- ============================================================
UCam.trackConnection(UCam.player.CharacterAdded:Connect(function(character)
    task.defer(function()
        UCam.attachEmoteCharacter(character)
    end)
end), "Emotes:CharacterAdded")

UCam.trackConnection(UCam.player.CharacterRemoving:Connect(function()
    UCam.stopEmote()
end), "Emotes:CharacterRemoving")

-- Si el script se inyecta a mitad de ronda, el personaje ya existe.
task.defer(function()
    local character = UCam.player.Character
    if character then
        UCam.attachEmoteCharacter(character)
    end
end)
