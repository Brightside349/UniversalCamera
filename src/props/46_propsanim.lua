-- ============================================================
-- Universal Camera Pro v14 · props/46_propsanim
-- Animador: reproduce las animaciones que trae el modelo importado.
--
-- Antes esto era una timeline de keyframes de CFrame. Ahora el módulo
-- busca las instancias Animation dentro del asset (muchos modelos del
-- catálogo traen idle/caminar/baile empaquetados), prepara el rig para
-- que el motor pueda moverlo y las reproduce con el Animator: en loop,
-- a la velocidad que quieras y de forma independiente por prop.
--
-- Las AnimSaves del Animation Editor llegan al cliente en vivo como
-- KeyframeSequence (el Animator no sabe reproducirlas, pero traen todos
-- los keyframes dentro): se recorren cuadro a cuadro y sus poses se
-- escriben en los Motor6D del rig, la misma vía que los bailes de Emotes,
-- sin asset ni muro de permisos.
--
-- Preparar el rig importa: props/45_props ancla TODAS las partes al
-- importar, y una parte anclada ignora los Motor6D (la animación no se
-- ve). Aquí se deja anclada solo la raíz y se sueltan las extremidades,
-- de modo que las articulaciones mueven el modelo y la raíz lo sostiene.
--
-- Permisos: cargar un AnimationId ajeno no siempre está permitido.
-- Roblox solo deja reproducir animaciones del creador de la experiencia
-- o animaciones libres; el resto carga vacío. Por eso cada reproducción
-- devuelve un mensaje claro y el diagnóstico dice cuál falló, en lugar
-- de quedarse callado.
--
-- Dependencias: props/45_props.lua (Items/model), core/10_utils.lua.
-- Expone (UCam.*):
--   PropAnim (estado en 00_config),
--   propAnimFindClips, propAnimScanProp, propAnimClipLabels,
--   propAnimPrepareRig, propAnimRestoreRig,
--   propAnimPlay, propAnimPlaySelected, propAnimStop, propAnimStopAll,
--   propAnimSetLoop, propAnimSetSpeed, propAnimSetPriority,
--   propAnimStatus, propAnimReport
-- ============================================================
local UCam = _G.UCam
local A = UCam.PropAnim

-- Rigs preparados y tracks activos, indexados por el modelo. Clave débil:
-- si el prop se destruye, el registro se va solo con él.
local rigs = setmetatable({}, { __mode = "k" })
A._rigs = rigs
A._playing = setmetatable({}, { __mode = "k" })

-- ============================================================
-- HELPERS
-- ============================================================

--- Acepta un índice de prop o la instancia del modelo.
local function resolveModel(target)
    local index = tonumber(target)
    if index then
        local item = UCam.Props.Items[math.floor(index)]
        return item and item.model or nil
    end
    if typeof(target) == "Instance" then return target end
    return nil
end

local function propIndexOf(model)
    for i, item in ipairs(UCam.Props.Items) do
        if item.model == model then return i end
    end
    return 0
end

--- El Animator puede colgar del modelo, del Humanoid o de un
-- AnimationController (misma regla que actors/37_emotes).
local function animatorOf(model)
    if not model then return nil end
    local animator = model:FindFirstChildOfClass("Animator")
    if animator then return animator end
    local humanoid = model:FindFirstChildOfClass("Humanoid")
    if humanoid then
        animator = humanoid:FindFirstChildOfClass("Animator")
        if animator then return animator end
    end
    local controller = model:FindFirstChildOfClass("AnimationController")
    if controller then
        return controller:FindFirstChildOfClass("Animator")
    end
    return nil
end

local function rootOf(model)
    local primary = model.PrimaryPart
    if primary then return primary end
    local hrp = model:FindFirstChild("HumanoidRootPart")
    if hrp and hrp:IsA("BasePart") then return hrp end
    for _, desc in ipairs(model:GetDescendants()) do
        if desc:IsA("Motor6D") and desc.Part0 and desc.Part0:IsDescendantOf(model) then
            return desc.Part0
        end
    end
    return model:FindFirstChildWhichIsA("BasePart")
end

local function motorsOf(model)
    local count = 0
    for _, desc in ipairs(model:GetDescendants()) do
        if desc:IsA("Motor6D") then count = count + 1 end
    end
    return count
end

--- Normaliza cualquier forma de ID (number, "123", "rbxassetid://123").
local function normalizeId(value)
    if type(value) == "number" then return tostring(math.floor(value)) end
    if type(value) ~= "string" then return nil end
    local digits = value:match("(%d+)")
    if not digits then return nil end
    return "rbxassetid://" .. digits
end

local function priorityEnum(name)
    local ok, value = pcall(function() return Enum.AnimationPriority[name or "Action4"] end)
    if ok and value then return value end
    return Enum.AnimationPriority.Action4
end

-- ============================================================
-- ESCANEO DE ANIMACIONES DEL MODELO
-- ============================================================

--- Lista las animaciones que trae el modelo, sin repetir ID.
-- @param target number|Instance prop o modelo
-- @return clips {{name=,id=}}, mensaje
function UCam.propAnimFindClips(target)
    local model = resolveModel(target)
    if not (model and model.Parent) then
        return {}, "No hay modelo que escanear."
    end

    local clips, seen = {}, {}
    for _, desc in ipairs(model:GetDescendants()) do
        -- v14.2: las AnimSaves llegan al cliente en vivo como
        -- KeyframeSequence; entran en la lista igual que las Animation.
        if desc:IsA("Animation") or desc:IsA("KeyframeSequence") then
            -- Leer AnimationId en una KeyframeSequence reventaría en cliente:
            -- solo las Animation lo tienen.
            local id = desc:IsA("Animation") and normalizeId(desc.AnimationId) or nil
            -- v14.1: las animaciones guardadas en el modelo (carpeta
            -- AnimSaves del Animation Editor) viajan SIN AnimationId: el
            -- clip va embebido en la propia instancia. Descartarlas por no
            -- tener id dejaba fuera justo los modelos que sí traen bailes.
            local key = id or desc
            if not seen[key] then
                seen[key] = true
                local name = desc.Name
                if name == "" or name == "Animation" or name == "KeyframeSequence" then
                    -- Sin nombre útil: usar el contenedor (Idle/, Run/…)
                    local holder = desc.Parent
                    name = (holder and holder.Name ~= "" and holder.Name ~= model.Name)
                        and holder.Name or ("Animación " .. #clips + 1)
                end
                clips[#clips + 1] = { name = name, id = id, instance = id and nil or desc }
            end
        end
    end

    if #clips == 0 then
        -- v14.1.1: diagnóstico en el aviso. Si en tu cliente el modelo llega
        -- sin las Animation (hay entornos que recortan AnimSaves al
        -- descargar el asset), los números lo dicen en vez de dejarlo en
        -- misterio: hijos totales, cuántas Animation y si AnimSaves existe.
        local total, anims, saves = 0, 0, nil
        for _, desc in ipairs(model:GetDescendants()) do
            total = total + 1
            if desc:IsA("Animation") then anims = anims + 1 end
            if desc.Name == "AnimSaves" then saves = desc end
        end
        -- v14.1.2: censo por clase de lo que sí llegó dentro de AnimSaves.
        -- "0 Animation" con la carpeta llena de KeyframeSequence u otra
        -- clase sería un caso distinto al de la carpeta vacía, y así se ve.
        local census = ""
        if saves then
            local kids = saves:GetChildren()
            local byClass, parts = {}, {}
            for _, kid in ipairs(kids) do
                byClass[kid.ClassName] = (byClass[kid.ClassName] or 0) + 1
            end
            for className, count in pairs(byClass) do
                parts[#parts + 1] = ("%s x%d"):format(className, count)
            end
            table.sort(parts)
            census = (" con %d hijos%s"):format(#kids,
                #parts > 0 and (" (" .. table.concat(parts, ", ") .. ")") or "")
        end
        return {}, ("Sin animaciones usables: %d hijos, %d Animation, AnimSaves %s%s. Las animaciones locales de AnimSaves no salen de Studio: en un juego en vivo Roblox las recorta, el mismo muro de permisos que rechaza los ID ajenos. Publícalas como assets para usarlas en un lugar tuyo, o recréalas como baile Motor6D (Emotes), que funciona en cualquier juego."):format(
            total, anims, saves and "sí" or "no", census)
    end
    return clips, ("%d animaciones encontradas."):format(#clips)
end

--- Escanea el prop indicado y deja la lista en el estado (para la UI).
function UCam.propAnimScanProp(target)
    local clips, message = UCam.propAnimFindClips(target)
    A.Clips = clips
    local labels = {}
    for i, clip in ipairs(clips) do
        labels[i] = ("%02d · %s"):format(i, clip.name)
    end
    if #labels == 0 then labels[1] = "(ninguna)" end
    A.ClipLabels = labels
    A.SelectedClip = math.min(A.SelectedClip or 0, #clips)
    return clips, message
end

function UCam.propAnimClipLabels()
    return A.ClipLabels
end

-- ============================================================
-- PREPARACIÓN DEL RIG
-- ============================================================

--- Deja el modelo listo para animarse: Animator presente, raíz anclada y
-- extremidades sueltas. Es idempotente (se puede llamar varias veces).
-- @return ok boolean, info {animator, root, motors, unanchored}
function UCam.propAnimPrepareRig(target)
    local model = resolveModel(target)
    if not (model and model.Parent) then
        return false, { error = "No hay modelo que preparar." }
    end

    local record = rigs[model]
    if not record then
        record = { model = model, unanchored = {}, watched = false }
        rigs[model] = record
    end

    -- Animator: si el asset no lo trae, se crea. Con Humanoid va dentro del
    -- Humanoid; sin él hace falta un AnimationController (rigs de huesos).
    local animator = animatorOf(model)
    if not animator then
        pcall(function()
            local humanoid = model:FindFirstChildOfClass("Humanoid")
            if humanoid then
                animator = Instance.new("Animator")
                animator.Name = "UCam_Animator"
                animator.Parent = humanoid
            else
                local controller = model:FindFirstChildOfClass("AnimationController")
                if not controller then
                    controller = Instance.new("AnimationController")
                    controller.Name = "UCam_AnimationController"
                    controller.Parent = model
                end
                animator = Instance.new("Animator")
                animator.Name = "UCam_Animator"
                animator.Parent = controller
            end
        end)
        if UCam.trackInstance and animator then
            UCam.trackInstance(animator, "PropAnim:animator")
        end
    end
    record.animator = animator

    -- Raíz anclada + extremidades sueltas. Sin esto los Motor6D no mueven
    -- nada: props/45_props ancla todo al importar.
    local root = rootOf(model)
    record.root = root
    local motors = motorsOf(model)
    if motors > 0 and root then
        for _, desc in ipairs(model:GetDescendants()) do
            if desc:IsA("BasePart") then
                local shouldBeAnchored = (desc == root)
                if desc.Anchored ~= shouldBeAnchored then
                    if record.unanchored[desc] == nil then
                        record.unanchored[desc] = desc.Anchored
                    end
                    pcall(function()
                        desc.Anchored = shouldBeAnchored
                        if not shouldBeAnchored then
                            desc.CanCollide = false
                            desc.Massless = true
                        end
                    end)
                end
            end
        end
    end
    record.motors = motors

    -- Si el prop se borra mientras anima, soltar el track y la Animation.
    if not record.watched then
        record.watched = true
        pcall(function()
            UCam.trackConnection(model.Destroying:Connect(function()
                UCam.propAnimStop(model)
                rigs[model] = nil
            end), "PropAnim:destroying")
        end)
    end

    if not animator then
        return false, { error = "No se pudo crear un Animator en este modelo.", motors = motors }
    end
    return true, { animator = animator, root = root, motors = motors }
end

--- Vuelve a anclar el modelo como estaba antes de prepararlo.
function UCam.propAnimRestoreRig(target)
    local model = resolveModel(target)
    local record = model and rigs[model]
    if not record then return false end
    for part, was in pairs(record.unanchored) do
        if part.Parent then
            pcall(function() part.Anchored = was end)
        end
    end
    table.clear(record.unanchored)
    return true
end

-- ============================================================
-- REPRODUCTOR DE KEYFRAMESEQUENCE (Motor6D directos)
-- ============================================================

-- RenderStepped pinta el mismo frame; en el arnés de pruebas no existe y se
-- usa Heartbeat (misma regla que emotes/01_driver y props/47_modelswap).
local function stepSignal()
    local ok, stepped = pcall(function() return UCam.RunService.RenderStepped end)
    if ok and stepped then return stepped end
    return UCam.RunService.Heartbeat
end

--- Aplana el árbol de Poses del keyframe a {nombreDeParte = CFrame}.
local function flattenPoses(pose, out)
    for _, child in ipairs(pose:GetChildren()) do
        if child:IsA("Pose") then
            out[child.Name] = child.CFrame
            flattenPoses(child, out)
        end
    end
    return out
end

local function keyframeFrames(sequence)
    local frames = {}
    for _, child in ipairs(sequence:GetChildren()) do
        if child:IsA("Keyframe") then
            frames[#frames + 1] = {
                time = tonumber(child.Time) or 0,
                poses = flattenPoses(child, {}),
            }
        end
    end
    table.sort(frames, function(a, b) return a.time < b.time end)
    return frames
end

--- Junta por nombre de parte: el Motor6D cuyo Part1 se llama como la pose.
local function motorsByName(model)
    local map = {}
    for _, desc in ipairs(model:GetDescendants()) do
        if desc:IsA("Motor6D") and desc.Part1 then
            map[desc.Part1.Name] = desc
        end
    end
    return map
end

--- Mueve el rig con los keyframes de la secuencia, sin Animator ni asset.
-- El track fingido expone la misma cara que un AnimationTrack (Stop,
-- Destroy, AdjustSpeed, Looped, Length, Priority) para que el resto del
-- módulo (stop, loop, velocidad, estado) funcione sin cambios.
local function startKeyframePlayer(model, sequence, clipName)
    local frames = keyframeFrames(sequence)
    if #frames == 0 then
        return false, ("La secuencia %s no trae keyframes dentro."):format(clipName)
    end
    local length = 0
    for _, frame in ipairs(frames) do length = math.max(length, frame.time) end

    local allMotors = motorsByName(model)
    local motors, rest = {}, {}
    for _, frame in ipairs(frames) do
        for name in pairs(frame.poses) do
            local motor = allMotors[name]
            if motor and not motors[name] then
                motors[name] = motor
                rest[motor] = motor.Transform
            end
        end
    end
    if next(motors) == nil then
        return false, "Ninguna pose de la secuencia coincide con las juntas del rig."
    end

    local player = {
        Length = length,
        Looped = A.Loop == true,
        Priority = priorityEnum(A.Priority),
        speed = A.Speed or 1,
        elapsed = 0,
        _rest = rest,
    }
    function player:Stop()
        if self._conn then
            local conn = self._conn
            self._conn = nil
            -- v14.18: sacarla tambien del registry; antes quedaba ahi para
            -- siempre y guardaba viva la tabla de keyframes y los motores.
            if UCam.untrackConnection then
                pcall(UCam.untrackConnection, conn)
            else
                pcall(function() conn:Disconnect() end)
            end
        end
        for motor, transform in pairs(self._rest) do
            if motor.Parent then
                pcall(function() motor.Transform = transform end)
            end
        end
        table.clear(self._rest)
    end
    function player:Destroy() self:Stop() end
    function player:AdjustSpeed(value) self.speed = tonumber(value) or self.speed end

    local function step(dt)
        if not (A._playing[model] and A._playing[model].track == player) then return end
        local elapsed = player.elapsed + (tonumber(dt) or 0) * player.speed
        if length > 0 and elapsed >= length then
            if player.Looped then
                elapsed = elapsed % length
            else
                elapsed = length
            end
        end
        player.elapsed = elapsed

        local i = 1
        while i < #frames and frames[i + 1].time <= elapsed do i = i + 1 end
        local a, b = frames[i], frames[i + 1] or frames[i]
        local span = b.time - a.time
        local alpha = span > 0 and UCam.clamp((elapsed - a.time) / span, 0, 1) or 0

        for name, motor in pairs(motors) do
            local ca, cb = a.poses[name], b.poses[name]
            local target
            if ca and cb then
                target = alpha > 0 and ca:Lerp(cb, alpha) or ca
            else
                target = ca or cb
            end
            if target then pcall(function() motor.Transform = target end) end
        end

        if not player.Looped and length > 0 and elapsed >= length then
            UCam.propAnimStop(model)
        end
    end

    player._conn = stepSignal():Connect(step)
    if UCam.trackConnection then UCam.trackConnection(player._conn, "PropAnim:keyframes") end

    A._playing[model] = {
        track = player, anim = nil, name = clipName, id = nil,
        model = model, propIndex = propIndexOf(model), started = os.clock(),
        keyframes = true,
    }
    local label = propIndexOf(model)
    return true, ("▶ %s%s (keyframes por Motor6D)"):format(
        clipName, label > 0 and (" (prop %02d)"):format(label) or "")
end

-- ============================================================
-- REPRODUCCIÓN
-- ============================================================

--- Suelta el track activo de un modelo (o de todos).
function UCam.propAnimStop(target)
    if target == nil or target == "all" then
        return UCam.propAnimStopAll()
    end
    local model = resolveModel(target)
    local record = model and A._playing[model]
    if not record then return false end
    A._playing[model] = nil
    pcall(function() record.track:Stop(A.Fade or 0.15) end)
    pcall(function() record.track:Destroy() end)
    if record.anim then
        if UCam.untrackInstance then UCam.untrackInstance(record.anim) end
        pcall(function() record.anim:Destroy() end)
    end
    return true
end

function UCam.propAnimStopAll()
    local stopped = 0
    for model in pairs(A._playing) do
        if UCam.propAnimStop(model) then stopped = stopped + 1 end
    end
    return stopped > 0
end

--- Reproduce una animación en un prop (o en un modelo cualquiera).
-- @param target number|Instance
-- @param clipRef number|string índice en la lista del propio modelo, o ID
-- @return ok boolean, mensaje string
function UCam.propAnimPlay(target, clipRef)
    local model = resolveModel(target)
    if not (model and model.Parent) then
        return false, "Selecciona un prop colocado (o trae uno nuevo)."
    end

    -- Resolver qué animación toca: índice (se escanea ese modelo) o ID.
    local id, clipName, clipInstance
    if type(clipRef) == "string" and normalizeId(clipRef) then
        id = normalizeId(clipRef)
        clipName = id
    else
        local index = math.floor(tonumber(clipRef) or 0)
        if index < 1 then
            return false, "Elige primero una animación de la lista."
        end
        local clips = UCam.propAnimFindClips(model)
        local clip = clips[index]
        if not clip then
            return false, ("Ese modelo no tiene una animación #%d."):format(index)
        end
        id, clipName, clipInstance = clip.id, clip.name, clip.instance
    end

    -- v14.2: los guardados locales del Animation Editor llegan al cliente en
    -- vivo como KeyframeSequence; el Animator no las reproduce, así que se
    -- mueven los Motor6D directamente (sin asset, sin permisos).
    if clipInstance and clipInstance:IsA("KeyframeSequence") then
        if A.PrepareRig ~= false then
            local okRig, info = UCam.propAnimPrepareRig(model)
            if not okRig then
                return false, (info and info.error) or "Este modelo no se pudo preparar para animar."
            end
        end
        UCam.propAnimStop(model)
        return startKeyframePlayer(model, clipInstance, clipName)
    end

    local okRig, info = true, nil
    if A.PrepareRig ~= false then
        okRig, info = UCam.propAnimPrepareRig(model)
    end
    local animator = animatorOf(model)
    if not okRig or not animator then
        return false, (info and info.error) or "Este modelo no tiene Animator y no se pudo crear."
    end

    UCam.propAnimStop(model)

    -- Sin ID (AnimSaves) el clip viaja embebido en la instancia del modelo:
    -- se carga esa misma Animation en vez de fabricar una vacía.
    local anim = clipInstance
    if id then
        anim = Instance.new("Animation")
        anim.Name = "UCamPropAnim"
        anim.AnimationId = id
    end
    if not anim then
        return false, "Esa animación ya no existe dentro del modelo."
    end

    local okLoad, track = pcall(function() return animator:LoadAnimation(anim) end)
    if not okLoad or not track then
        if id then pcall(function() anim:Destroy() end) end
        return false, ("Roblox no dejó cargar %s. Suele ser un asset privado o no libre: prueba otra animación del modelo."):format(tostring(id or clipName))
    end

    track.Looped = A.Loop == true
    pcall(function() track.Priority = priorityEnum(A.Priority) end)
    if id and UCam.trackInstance then UCam.trackInstance(anim, "PropAnim:animation") end

    A._playing[model] = {
        track = track, anim = anim, name = clipName, id = id,
        model = model, propIndex = propIndexOf(model), started = os.clock(),
    }

    track:Play(A.Fade or 0.15)
    pcall(function() track:AdjustSpeed(A.Speed or 1) end)

    -- Un track rechazado por permisos no lanza error: carga vacío y no se
    -- mueve nada. Se avisa una vez, cuando ya debería tener duración.
    task.delay(0.75, function()
        local current = A._playing[model]
        if current and current.track == track then
            local length = 0
            pcall(function() length = track.Length or 0 end)
            if length == 0 then
                warn(("[UCam] La animación %s no reporta duración (permiso denegado o asset vacío)."):format(id))
                if UCam.notify then
                    UCam.notify("Animador", ("'%s' no se reproduce: el asset no es usable en este juego."):format(clipName), 6, { important = true })
                end
            end
        end
    end)

    local label = propIndexOf(model)
    return true, ("▶ %s%s"):format(clipName, label > 0 and (" (prop %02d)"):format(label) or "")
end

--- Reproduce según el alcance: el prop seleccionado o todos a la vez.
function UCam.propAnimPlaySelected(clipRef)
    local clip = clipRef or A.SelectedClip or 0
    if A.Scope == "Todos" then
        local played, failed = 0, nil
        for i = 1, #UCam.Props.Items do
            local ok, msg = UCam.propAnimPlay(i, clip)
            if ok then
                played = played + 1
            else
                failed = msg
            end
        end
        if played == 0 then
            return false, failed or "No hay props colocados."
        end
        return true, ("▶ Animación #%d en %d props."):format(clip, played)
    end

    local index = UCam.Props.Selected or 0
    if index < 1 then
        return false, "Selecciona un prop primero."
    end
    return UCam.propAnimPlay(index, clip)
end

--- Cambia el loop de los tracks activos (y de los futuros).
function UCam.propAnimSetLoop(value)
    A.Loop = value == true
    for _, record in pairs(A._playing) do
        pcall(function() record.track.Looped = A.Loop end)
    end
    return true
end

--- Cambia la velocidad sobre la marcha.
function UCam.propAnimSetSpeed(value)
    local speed = UCam.clamp(tonumber(value) or 1, 0.1, 4)
    A.Speed = speed
    for _, record in pairs(A._playing) do
        pcall(function() record.track:AdjustSpeed(speed) end)
    end
    return true
end

function UCam.propAnimSetPriority(name)
    A.Priority = name or A.Priority
    local value = priorityEnum(A.Priority)
    for _, record in pairs(A._playing) do
        pcall(function() record.track.Priority = value end)
    end
    return true
end

-- ============================================================
-- ESTADO / DIAGNÓSTICO
-- ============================================================

function UCam.propAnimStatus(target)
    local model = resolveModel(target or UCam.Props.Selected)
    if not model then return { present = false } end
    local record = A._playing[model]
    local rig = rigs[model]
    return {
        present     = true,
        propIndex   = propIndexOf(model),
        clips       = #UCam.propAnimFindClips(model),
        motors      = rig and rig.motors or motorsOf(model),
        root        = rig and rig.root and rig.root.Name or nil,
        hasAnimator = animatorOf(model) ~= nil,
        playing     = record ~= nil,
        clipName    = record and record.name or nil,
        animationId = record and record.id or nil,
        looped      = record and record.track.Looped or nil,
        length      = record and record.track.Length or 0,
        speed       = A.Speed,
    }
end

--- Líneas legibles para el botón de diagnóstico.
function UCam.propAnimReport()
    local lines = {}
    if #UCam.Props.Items == 0 then
        return { "No hay props colocados." }
    end
    for i, item in ipairs(UCam.Props.Items) do
        local status = UCam.propAnimStatus(i)
        local text = ("%02d · %s · %d anim · %d juntas"):format(
            i, (item.name or "?"):sub(1, 22), status.clips or 0, status.motors or 0)
        if status.playing then
            text = ("%s · ▶ %s%s"):format(text, tostring(status.clipName),
                status.length == 0 and " (vacía: sin permiso)" or "")
        elseif status.hasAnimator == false then
            text = text .. " · sin Animator"
        end
        lines[i] = text
    end
    return lines
end
