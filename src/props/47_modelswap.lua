-- ============================================================
-- Universal Camera Pro v14 · props/47_modelswap
-- Reemplazo de modelo local: solo tú lo ves.
--
-- Tu personaje se oculta en TU cliente (Transparency 1, sin sombras) y un
-- modelo importado pasa a seguir a tu HumanoidRootPart cuadro a cuadro, con
-- una de las animaciones que trae ese modelo en bucle. Caminas, saltas y
-- giras como siempre: el Humanoid y el servidor no se tocan, así que nadie
-- más ve el cambio y tu movimiento sigue siendo el tuyo.
--
-- El modelo se "pide prestado" de la pestaña 🪑 Props (o se importa aquí
-- con un ID de asset). Si venía de Props, al quitarlo vuelve a la lista en
-- su sitio; si se importó aquí, se destruye.
--
-- Dependencias: props/45_props.lua, props/46_propsanim.lua (rig + tracks).
-- Expone (UCam.*):
--   ModelSwap (estado en 00_config),
--   modelSwapStart, modelSwapStop, modelSwapToggle,
--   modelSwapPlay, modelSwapScan, modelSwapHideBody,
--   modelSwapSetHeight, modelSwapSetRotation, modelSwapSetOffset,
--   modelSwapSetScale, modelSwapStatus, modelSwapReport
-- ============================================================
local UCam = _G.UCam
local S = UCam.ModelSwap

-- Clave débil: si el personaje se destruye (muerte/respawn) el registro se
-- libera solo en vez de dejar referencias colgando.
S._hidden = setmetatable({}, { __mode = "k" })

local WATCHDOG_EVERY = 1

-- RenderStepped pinta el mismo frame; en el arnés de pruebas no existe y se
-- usa Heartbeat (misma regla que emotes/01_driver).
local function stepSignal()
    local ok, stepped = pcall(function() return UCam.RunService.RenderStepped end)
    if ok and stepped then return stepped end
    return UCam.RunService.Heartbeat
end

-- ============================================================
-- HELPERS
-- ============================================================

local function myCharacter()
    local player = UCam.player
    return player and player.Character or nil
end

-- v14.1: el modelo también se puede vestir sobre OTRO jugador, siempre solo
-- en tu cliente. S.TargetPlayer nil significa "yo mismo".
local function targetPlayer()
    local target = S.TargetPlayer
    if target and target.Parent then return target end
    return UCam.player
end

local function targetCharacter()
    local player = targetPlayer()
    return player and player.Character or nil
end

local function characterRoot(character)
    if not character then return nil end
    local root = character:FindFirstChild("HumanoidRootPart")
    if root and root:IsA("BasePart") then return root end
    return character:FindFirstChildWhichIsA("BasePart")
end

local function placeModel(model, cf)
    pcall(function()
        if model:IsA("Model") then
            model:PivotTo(cf)
        elseif model:IsA("BasePart") then
            model.CFrame = cf
        end
    end)
end

local function stopConnection()
    -- v14.18: untrackConnection desconecta y saca la conexion del registry.
    -- Antes solo se desconectaba y cada cambio de modelo dejaba entradas
    -- viejas guardadas para siempre.
    if S._conn then
        local conn = S._conn
        S._conn = nil
        if UCam.untrackConnection then
            pcall(UCam.untrackConnection, conn)
        else
            pcall(function() conn:Disconnect() end)
        end
    end
    for _, conn in ipairs(S._charConns or {}) do
        if UCam.untrackConnection then
            pcall(UCam.untrackConnection, conn)
        else
            pcall(function() conn:Disconnect() end)
        end
    end
    S._charConns = {}
end

--- Devuelve el cuerpo a su estado original.
local function restoreCharacter()
    for part, saved in pairs(S._hidden) do
        if part.Parent then
            pcall(function()
                if saved.Transparency ~= nil then part.Transparency = saved.Transparency end
                if saved.CastShadow ~= nil then part.CastShadow = saved.CastShadow end
            end)
        end
    end
    table.clear(S._hidden)

    local character = S._character or myCharacter()
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if humanoid and S._display ~= nil then
        pcall(function() humanoid.DisplayDistanceType = S._display end)
    end
    S._display = nil
end

--- Oculta todas las partes del personaje (y las que aparezcan después).
-- @param skipName true para no tocar el nombre flotante (repasos del vigía)
local function hideCharacter(character, skipName)
    if not character then return 0 end
    local hidden = 0
    for _, desc in ipairs(character:GetDescendants()) do
        if (desc:IsA("BasePart") or desc:IsA("Decal")) and S._hidden[desc] == nil then
            S._hidden[desc] = {
                Transparency = desc.Transparency,
                CastShadow = desc:IsA("BasePart") and desc.CastShadow or nil,
            }
            pcall(function()
                desc.Transparency = 1
                if desc:IsA("BasePart") then desc.CastShadow = false end
            end)
            hidden = hidden + 1
        end
    end

    if not skipName then
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if humanoid and S.HideName ~= false and S._display == nil then
            pcall(function()
                S._display = humanoid.DisplayDistanceType
                humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
            end)
        end
    end
    return hidden
end

--- Devuelve el prop prestado a la lista de Props (o lo borra si es nuestro).
local function releaseModel()
    local model = S.Model
    if not model then return end

    if UCam.propAnimStop then pcall(UCam.propAnimStop, model) end

    if S.OwnsModel then
        -- Lo importamos aquí: quitarlo también de la lista de props.
        for i, item in ipairs(UCam.Props.Items) do
            if item.model == model then
                pcall(function() UCam.deleteProp(i) end)
                break
            end
        end
        if model.Parent then
            if UCam.untrackInstance then UCam.untrackInstance(model) end
            pcall(function() model:Destroy() end)
        end
    elseif UCam.notify then
        UCam.notify("Modelo", "El prop volvió a la pestaña 🪑 Props donde estaba.", 4)
    end

    S.Model = nil
    S.OwnsModel = false
end

-- ============================================================
-- BUCLE DE SEGUIMIENTO
-- ============================================================

local function updateSwap(dt)
    if not S.Active then return end
    local model = S.Model
    if not (model and model.Parent) then
        UCam.modelSwapStop(true)
        return
    end

    -- Si el objetivo era otro jugador y se fue del juego, no heredar su modelo.
    if S.TargetPlayer and not S.TargetPlayer.Parent then
        UCam.modelSwapStop(true)
        if UCam.notify then
            UCam.notify("Modelo", "El jugador objetivo salió del juego; modelo quitado.", 4)
        end
        return
    end

    local character = targetCharacter()
    local root = characterRoot(character)
    if not root then return end

    local cf = CFrame.new(0, S.Height or 0, 0)
        * root.CFrame
        * CFrame.Angles(0, math.rad(S.Rotation or 0), 0)
        * CFrame.new(S.Offset or Vector3.new())
    placeModel(model, cf)

    -- Vigía: el juego puede añadir accesorios (o repintar transparencias)
    -- después de vestir el modelo. Se repasa una vez por segundo, no por
    -- frame, para que no cueste nada.
    S._accum = (S._accum or 0) + (tonumber(dt) or 0)
    if S._accum >= WATCHDOG_EVERY then
        S._accum = 0
        if S.HideBody ~= false and character then hideCharacter(character, true) end
    end
end

local function startLoop()
    stopConnection()
    S._conn = stepSignal():Connect(updateSwap)
    UCam.trackConnection(S._conn, "ModelSwap:follow")

    -- Al respawnear hay que ocultar el personaje nuevo; el modelo se queda.
    local player = targetPlayer()
    S._charConns = {
        player.CharacterAdded:Connect(function(character)
            task.defer(function()
                if not S.Active then return end
                if S.HideBody ~= false then hideCharacter(character) end
                S._character = character
            end)
        end),
        player.CharacterRemoving:Connect(function()
            table.clear(S._hidden)
            S._display = nil
        end),
    }
    for _, conn in ipairs(S._charConns) do
        UCam.trackConnection(conn, "ModelSwap:character")
    end
end

-- ============================================================
-- API
-- ============================================================

--- Escanea las animaciones del modelo vestido (para el desplegable).
function UCam.modelSwapScan()
    local clips = UCam.propAnimFindClips(S.Model or 0)
    S.Clips = clips
    local labels = {}
    for i, clip in ipairs(clips) do
        labels[i] = ("%02d · %s"):format(i, clip.name)
    end
    if #labels == 0 then labels[1] = "(ninguna)" end
    S.ClipLabels = labels
    S.Clip = math.min(S.Clip or 0, #clips)
    return clips
end

--- Viste al objetivo (tú u otro jugador) con un prop colocado o un asset nuevo.
-- @param options {propIndex=, assetId=} (si se omite, usa el estado de la UI)
function UCam.modelSwapStart(options)
    options = options or {}

    -- v14.1: soltar el modelo anterior ANTES de importar el nuevo. Antes se
    -- importaba primero y el stop posterior (que borra el prop viejo de la
    -- lista y repone transparencias) podía reventar a mitad: el prop nuevo
    -- quedaba tirado en el mundo y el vestido no llegaba a aplicarse.
    if S.Active then UCam.modelSwapStop(true) end

    local character = targetCharacter()
    local root = characterRoot(character)
    if not root then
        if S.TargetPlayer and S.TargetPlayer.Parent then
            return false, S.TargetPlayer.DisplayName .. " no tiene personaje activo ahora."
        end
        return false, "Sin personaje: espera a aparecer en el juego."
    end

    local model, owns = nil, false
    local assetId = options.assetId or (S.Source == "ID de asset" and S.AssetId or nil)
    if assetId and assetId ~= "" then
        local ok = UCam.spawnProp(assetId, { silent = true, cf = root.CFrame })
        if not ok then
            return false, "No se pudo importar el modelo " .. tostring(assetId) .. "."
        end
        local item = UCam.Props.Items[#UCam.Props.Items]
        model = item and item.model
        owns = true
    else
        local index = math.floor(tonumber(options.propIndex or S.PropIndex or 0))
        if index < 1 then index = UCam.Props.Selected or 0 end
        local item = UCam.Props.Items[index]
        if not (item and item.model and item.model.Parent) then
            return false, "Elige un prop colocado (o pega un ID de asset)."
        end
        model = item.model
    end

    if not model then
        return false, "El modelo no se pudo resolver."
    end

    -- El índice se busca por instancia: al soltar el modelo viejo los
    -- índices de la lista de props pueden haberse desplazado.
    for i, item in ipairs(UCam.Props.Items) do
        if item.model == model then
            S.PropIndex = i
            break
        end
    end

    S.Model = model
    S.OwnsModel = owns
    S._character = character
    S.Active = true
    S._accum = 0

    -- Cada etapa es independiente: un fallo preparando el rig o arrancando el
    -- bucle no debe dejar el modelo a medias ni reventar el botón de la UI.
    local warning
    if UCam.propAnimPrepareRig then
        local okRig, rigErr = pcall(UCam.propAnimPrepareRig, model)
        if not okRig then warning = "El rig no se pudo preparar: " .. tostring(rigErr) end
    end
    pcall(UCam.modelSwapScan)
    if S.Scale and S.Scale ~= 1 then pcall(UCam.modelSwapSetScale, S.Scale) end

    placeModel(model, CFrame.new(0, S.Height or 0, 0) * root.CFrame)

    if S.HideBody ~= false then hideCharacter(character) end
    startLoop()

    if (S.Clip or 0) > 0 then
        local okPlay, playErr = pcall(UCam.modelSwapPlay, S.Clip)
        if not okPlay then warning = "La animación no arrancó: " .. tostring(playErr) end
    end

    local clips = #S.Clips
    local who = (S.TargetPlayer and S.TargetPlayer.Parent)
        and (" sobre " .. S.TargetPlayer.DisplayName) or ""
    local msg = ("Modelo vestido%s%s. Elige una de sus %d animaciones para el bucle."):format(
        owns and " (importado aquí)" or "", who, clips)
    if warning then msg = msg .. " Aviso: " .. warning end
    return true, msg
end

--- Quita el modelo y devuelve tu cuerpo a la normalidad.
function UCam.modelSwapStop(silent)
    local wasActive = S.Active or S.Model ~= nil
    S.Active = false
    stopConnection()
    restoreCharacter()
    releaseModel()
    S._character = nil
    if wasActive and not silent and UCam.notify then
        local who = (S.TargetPlayer and S.TargetPlayer.Parent)
            and ("El cuerpo de " .. S.TargetPlayer.DisplayName) or "Tu personaje"
        UCam.notify("Modelo", who .. " volvió a la normalidad.", 3)
    end
    return wasActive
end

function UCam.modelSwapToggle()
    if S.Active then
        UCam.modelSwapStop()
        return false, "Modelo quitado."
    end
    return UCam.modelSwapStart()
end

--- Reproduce una animación del modelo vestido.
-- @param clipRef number|string índice en S.Clips o ID de asset
function UCam.modelSwapPlay(clipRef)
    if not (S.Model and S.Model.Parent) then
        return false, "Viste primero un modelo."
    end
    local ref = clipRef or S.Clip or 0
    if type(ref) == "number" then S.Clip = ref end

    -- El Animador trabaja con índices de prop; aquí el modelo puede no estar
    -- en la lista, así que se reproduce directo sobre la instancia.
    local id
    if type(ref) == "string" then
        id = ref
    else
        local clip = S.Clips[math.floor(ref)]
        if not clip then
            return false, "Elige una animación de la lista del modelo."
        end
        id = clip.id
    end

    if UCam.propAnimSetLoop then UCam.propAnimSetLoop(S.Loop ~= false) end
    if UCam.propAnimSetSpeed then UCam.propAnimSetSpeed(S.Speed or 1) end
    return UCam.propAnimPlay(S.Model, id)
end

--- Oculta o muestra tu cuerpo sin quitar el modelo.
function UCam.modelSwapHideBody(enabled)
    S.HideBody = enabled == true
    if not S.Active then return false end
    if S.HideBody then
        hideCharacter(targetCharacter())
    else
        restoreCharacter()
    end
    return true
end

function UCam.modelSwapSetHeight(value)
    S.Height = UCam.clamp(tonumber(value) or 0, -50, 50)
    return true
end

function UCam.modelSwapSetRotation(degrees)
    S.Rotation = (tonumber(degrees) or 0) % 360
    return true
end

function UCam.modelSwapSetOffset(x, y, z)
    S.Offset = Vector3.new(tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0)
    return true
end

function UCam.modelSwapSetScale(scale)
    local model = S.Model
    if not (model and model.Parent) then return false end
    S.Scale = UCam.clamp(tonumber(scale) or 1, 0.05, 20)
    pcall(function()
        if model:IsA("Model") and model.ScaleTo then
            model:ScaleTo(S.Scale)
        end
    end)
    return true
end

function UCam.modelSwapStatus()
    local model = S.Model
    local character = targetCharacter()
    local hidden = 0
    for _ in pairs(S._hidden) do hidden = hidden + 1 end
    return {
        active    = S.Active == true,
        model     = model and model.Name or nil,
        clips     = #S.Clips,
        hidden    = hidden,
        character = character and character.Name or nil,
        height    = S.Height,
        rotation  = S.Rotation,
        scale     = S.Scale,
        loop      = S.Loop ~= false,
    }
end

function UCam.modelSwapReport()
    if not S.Active then return { "No hay modelo vestido." } end
    local status = UCam.modelSwapStatus()
    local lines = {
        ("Modelo: %s · %d partes ocultas · %d animaciones"):format(
            tostring(status.model), status.hidden, status.clips),
        ("Altura %.1f · giro %.0f° · escala %.1fx · loop %s"):format(
            status.height or 0, status.rotation or 0, status.scale or 1,
            status.loop and "sí" or "no"),
    }
    if UCam.propAnimStatus then
        local anim = UCam.propAnimStatus(S.Model)
        lines[3] = anim.playing
            and ("Sonando: %s%s"):format(tostring(anim.clipName),
                (anim.length or 0) == 0 and " (vacía: sin permiso)" or "")
            or "Sin animación en bucle."
    end
    return lines
end
