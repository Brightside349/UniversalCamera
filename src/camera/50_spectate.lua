-- ============================================================
-- Universal Camera Pro v8 · 50_spectate
-- Modo espectador: 9 estilos de camara sobre el objetivo, auto-ciclo
-- y navegacion rapida Q/E.
--
-- Dependencias: 00_config, 10_utils
-- Expone (UCam.*):
--   startSpectate, stopSpectate, updateSpectateCamera,
--   spectateNextPlayer, spectatePrevPlayer,
--   getCharacterRoot, getCharacterHead
-- ============================================================
local UCam = _G.UCam

-- ============================================================
-- HELPERS DE PERSONAJE
-- ============================================================
function UCam.getCharacterRoot(char)
    if not char then return nil end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if hrp then return hrp end
    if char.PrimaryPart then return char.PrimaryPart end
    for _, v in ipairs(char:GetChildren()) do
        if v:IsA("BasePart") then return v end
    end
    return nil
end

function UCam.getCharacterHead(char)
    if not char then return nil end
    local head = char:FindFirstChild("Head")
    if head and head:IsA("BasePart") then return head end
    for _, v in ipairs(char:GetChildren()) do
        if v:IsA("BasePart") and v.Name:lower():find("head") then return v end
    end
    return nil
end

-- ============================================================
-- CALCULO DE CFrame segun el modo
-- ============================================================
-- v14: Distancia, Altura y el ratón (Yaw/Pitch) valen ahora para TODOS los
-- estilos. Antes "Sobre hombro" tenía la distancia (4) y la altura (1.8)
-- escritas a mano, Dolly lateral y Steadicam ignoraban el ratón por
-- completo y Dron aéreo / Contrapicado solo usaban el Yaw.
--
-- Cada estilo conserva su encuadre característico con un factor propio sobre
-- la Distancia/Altura del usuario (con los valores por defecto el resultado es
-- el mismo que antes). Yaw/Pitch son un desplazamiento sobre la orientación
-- BASE del estilo: la del personaje en los que le siguen, el ángulo de la
-- órbita automática en los cinemáticos y el mundo en los aéreos.
UCam.SPECTATE_DIST_RANGE = { 2, 60 }

-- Posición orbital alrededor del objetivo. vertRadius permite que el pitch
-- tenga recorrido en estilos muy altos y de radio corto (el dron).
local function orbitAround(targetPos, yaw, pitch, radius, height, vertRadius)
    pitch = UCam.clamp(pitch or 0, math.rad(-80), math.rad(80))
    local flat = radius * math.cos(pitch)
    local rise = (vertRadius or radius) * math.sin(pitch)
    return targetPos + Vector3.new(math.sin(yaw) * flat, rise + height, math.cos(yaw) * flat)
end

-- CFrame.lookAt degenera si la cámara queda encima del punto de mira.
local function safeLook(camPos, lookAt)
    if (camPos - lookAt).Magnitude < 0.5 then
        camPos = camPos + Vector3.new(0, 0.5, 0.5)
    end
    return CFrame.lookAt(camPos, lookAt), lookAt
end

-- Dirección horizontal hacia la que mira una cámara colocada en `yaw`.
local function aimDir(yaw)
    return Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
end

-- Devuelve CFrame, puntoDeMira. El punto de mira lo necesita el anti-clip
-- para no reencuadrar a su bola y destruir el plano del estilo.
local function computeSpectateCFrame(char)
    local hrp = UCam.getCharacterRoot(char)
    if not hrp then return nil end

    local S       = UCam.Spectate
    local head    = UCam.getCharacterHead(char)
    local rootPos = hrp.Position
    local rootCF  = hrp.CFrame
    local dist    = S.Distance
    local height  = S.Height
    local yawOff  = S.Yaw or 0
    local pitch   = S.Pitch or 0
    local rootYaw = math.atan2(-rootCF.LookVector.X, -rootCF.LookVector.Z)
    local focus   = rootPos + Vector3.new(0, 1.5, 0)

    if S.Mode == "Primera persona" then
        if head then
            return head.CFrame * CFrame.new(0, 0.2, 0), head.Position
        end
        return rootCF * CFrame.new(0, 1.5, 0), rootPos + Vector3.new(0, 1.5, 0)

    elseif S.Mode == "Tercera persona" then
        return safeLook(orbitAround(rootPos, rootYaw + yawOff, pitch, dist, height), focus)

    elseif S.Mode == "Cinematico" then
        local t = os.clock() * 0.35 + yawOff
        return safeLook(orbitAround(rootPos, t, pitch, dist, height), focus)

    elseif S.Mode == "Sobre hombro" then
        local shoulder = S.Shoulder or {}
        local side     = shoulder.Side == "Izquierdo" and -1 or 1
        local lateral  = (shoulder.Offset or 1.5) * side
        local aim      = rootYaw + yawOff
        local camPos   = orbitAround(rootPos, aim, pitch, dist * 0.4, height * 0.6, dist)
            + rootCF.RightVector * lateral
        return safeLook(camPos, focus + aimDir(aim) * 10)

    elseif S.Mode == "Dron aereo" then
        local bobY   = math.sin(os.clock() * 0.6)
        local camPos = orbitAround(rootPos, yawOff, pitch, dist * 0.3, 8 + height + bobY, dist)
        return safeLook(camPos, rootPos + Vector3.new(0, 1, 0))

    elseif S.Mode == "Contrapicado" then
        local camPos = orbitAround(rootPos, yawOff, pitch, dist * 0.5, height * 0.3 - 1.4, dist * 0.5)
        return safeLook(camPos, rootPos + Vector3.new(0, 2.5, 0))

    elseif S.Mode == "Dolly lateral" then
        local aim  = rootYaw + yawOff
        local side = aim + math.rad(90)
        local sway = math.sin(os.clock() * 0.3) * 3
        local camPos = orbitAround(rootPos, side, pitch, dist, height) + rootCF.LookVector * sway
        return safeLook(camPos, focus + aimDir(aim) * 4)

    elseif S.Mode == "Orbita dinamica" then
        local t       = os.clock() * 0.4 + yawOff
        local wobbleD = dist + math.sin(t * 0.7) * dist * 0.3
        local wobbleH = height + math.sin(t * 0.5) * height * 0.4
        return safeLook(orbitAround(rootPos, t, pitch, wobbleD, wobbleH), focus)

    elseif S.Mode == "Steadicam" then
        local aim = rootYaw + yawOff
        local camPos = orbitAround(rootPos, aim, pitch, dist, height)
        return safeLook(camPos, focus + aimDir(aim) * 5)
    end

    return CFrame.lookAt(rootPos + Vector3.new(0, 8, 0), rootPos), rootPos
end
UCam.computeSpectateCFrame = computeSpectateCFrame

-- ============================================================
-- LISTA / BUSQUEDA DE JUGADORES
-- ============================================================
local function getPlayerLabels()
    local labels = {}
    for _, p in ipairs(UCam.Players:GetPlayers()) do
        if p ~= UCam.player then
            table.insert(labels, p.DisplayName .. " (@" .. p.Name .. ")")
        end
    end
    table.sort(labels)
    return labels
end
UCam.getPlayerLabels = getPlayerLabels

local function findPlayerByLabel(label)
    for _, p in ipairs(UCam.Players:GetPlayers()) do
        if p.DisplayName .. " (@" .. p.Name .. ")" == label then
            return p
        end
    end
end
UCam.findPlayerByLabel = findPlayerByLabel

-- ============================================================
-- START / STOP / UPDATE
-- ============================================================
function UCam.stopSpectate()
    if not UCam.Spectate.Active then return end
    UCam.Spectate.Active = false
    UCam.Spectate.Target = nil
    UCam.Spectate.Yaw    = 0
    UCam.Spectate.Pitch  = 0

    UCam.refreshCharacterRefs()
    pcall(function()
        UCam.camera.CameraType    = Enum.CameraType.Custom
        UCam.camera.CameraSubject = UCam.humanoid or UCam.player.Character
        UCam.camera.FieldOfView   = UCam.Saved.FOV
    end)

    if UCam.Hud.CharacterHidden then UCam.setCharacterHidden(false) end

    task.defer(function()
        if not UCam.UIRefs.PlayerDropdown then return end
        local labels = getPlayerLabels()
        if #labels == 0 then
            pcall(function() UCam.UIRefs.PlayerDropdown:Refresh({ "(Sin otros jugadores)" }) end)
        else
            table.insert(labels, 1, "(Selecciona uno)")
            pcall(function() UCam.UIRefs.PlayerDropdown:Refresh(labels) end)
        end
    end)
end

function UCam.startSpectate(targetPlayer)
    if not targetPlayer or targetPlayer == UCam.player then return end

    local char     = targetPlayer.Character
    local charRoot = char and UCam.getCharacterRoot(char)

    if not char or not charRoot then
        UCam.notify("Espectador", "Ese jugador no tiene personaje activo.")
        return
    end

    if UCam.freeCamEnabled then
        UCam.freeCamEnabled  = false
        UCam.currentVelocity = Vector3.new()
        UCam.refreshCharacterRefs()
        pcall(function()
            UCam.camera.CameraType    = Enum.CameraType.Custom
            UCam.camera.CameraSubject = UCam.humanoid
            UCam.camera.FieldOfView   = UCam.Saved.FOV
        end)
    end

    if UCam.Spectate.Active then
        UCam.Spectate.Target = targetPlayer
        UCam.Spectate.Yaw    = 0
        UCam.Spectate.Pitch  = 0
        local cf = UCam.computeSpectateCFrame(char)
        if cf then
            if UCam.triggerTransition then UCam.triggerTransition() end
            UCam.camCFrame = cf
            UCam.camera.CFrame = cf
        end
        UCam.notify("Espectador", "Cambiado a: " .. targetPlayer.DisplayName)
        return
    end

    UCam.Saved.FOV       = UCam.camera.FieldOfView
    UCam.Spectate.Active = true
    UCam.Spectate.Target = targetPlayer
    UCam.Spectate.Yaw    = 0
    UCam.Spectate.Pitch  = 0

    pcall(function()
        UCam.camera.CameraType    = Enum.CameraType.Scriptable
        UCam.camera.CameraSubject = nil
    end)

    if UCam.Spectate.HideSelf then UCam.setCharacterHidden(true) end
    if UCam.Spectate.UseCustomFOV then UCam.camera.FieldOfView = UCam.Spectate.FOV end

    local cf = UCam.computeSpectateCFrame(char)
    if not cf then
        cf = CFrame.new(charRoot.Position + Vector3.new(0, 6, 0), charRoot.Position)
    end

    if UCam.triggerTransition then UCam.triggerTransition() end
    UCam.camCFrame     = cf
    UCam.camera.CFrame = cf

    UCam.notify("Espectador", "Viendo a " .. targetPlayer.DisplayName)
end

-- ============================================================
-- NAVEGACION RAPIDA Q / E
-- ============================================================
local function getSpectablePlayers()
    local list = {}
    for _, p in ipairs(UCam.Players:GetPlayers()) do
        if p ~= UCam.player and p.Character and UCam.getCharacterRoot(p.Character) then
            table.insert(list, p)
        end
    end
    table.sort(list, function(a, b) return a.Name < b.Name end)
    return list
end

-- v9: la primera definición de spectateNextPlayer/spectatePrevPlayer (sin
-- soporte de favoritos) fue eliminada; la versión vigente está más abajo,
-- basada en getNavigablePlayers().

-- ============================================================
-- UPDATE: suaviza la camara segun el modo
-- ============================================================
-- v14: el slider "Suavizado" ahora afecta a todos los estilos. Antes cuatro
-- de ellos tenían el alfa escrito a mano y el slider no hacía nada. Los
-- factores reproducen esos valores con el Suavizado por defecto (12).
local SMOOTH_FACTOR = {
    ["Primera persona"] = 2.5,
    ["Sobre hombro"]    = 1.8,
    ["Dolly lateral"]   = 0.7,
    ["Steadicam"]       = 0.35,
}

function UCam.updateSpectateCamera(deltaTime)
    if not UCam.Spectate.Active or not UCam.Spectate.Target then return end

    if UCam.AutoCycle.Enabled then
        UCam.AutoCycle.Elapsed = UCam.AutoCycle.Elapsed + deltaTime
        if UCam.AutoCycle.Elapsed >= UCam.AutoCycle.Interval then
            UCam.AutoCycle.Elapsed = 0
            UCam.spectateNextPlayer()
            return
        end
    end

    local char     = UCam.Spectate.Target.Character
    local charRoot = char and UCam.getCharacterRoot(char)
    if not char or not charRoot then
        if UCam.Spectate.AutoJump then
            UCam.spectateAutoJump()
        else
            -- v9: cooldown de 3 s — si el target parpadea (respawn) no spamear
            local now = os.clock()
            if not UCam.Spectate._lostCharAt or (now - UCam.Spectate._lostCharAt) > 3 then
                UCam.Spectate._lostCharAt = now
                UCam.notify("Espectador", UCam.Spectate.Target.DisplayName .. " perdio su personaje.")
            end
            UCam.stopSpectate()
        end
        return
    end

    local targetCF = UCam.computeSpectateCFrame(char)
    if not targetCF then
        targetCF = CFrame.new(charRoot.Position + Vector3.new(0, 8, 0), charRoot.Position)
    end

    local factor = SMOOTH_FACTOR[UCam.Spectate.Mode] or 1
    local alpha  = UCam.clamp(deltaTime * UCam.Spectate.Smoothing * factor, 0, 1)
    UCam.camCFrame = UCam.camCFrame:Lerp(targetCF, alpha)

    UCam.camera.CFrame = UCam.camCFrame
    if UCam.Spectate.UseCustomFOV then UCam.camera.FieldOfView = UCam.Spectate.FOV end
    -- v9: Picture-in-Picture eliminado (clonar personajes ajenos en cliente
    -- casi siempre fallaba → ventana en negro). El zoom con rueda sigue vivo.
end

-- ============================================================
-- FOV DEL ESPECTADOR
-- ============================================================
-- v14: el FOV personalizado solo se escribía, nunca se restauraba. Al
-- desactivar "Usar FOV personalizado" mientras espectabas, la cámara se
-- quedaba pegada en el valor personalizado hasta dejar de espectar.
function UCam.applySpectateFOV()
    if not UCam.Spectate.Active then return end
    local S = UCam.Spectate
    UCam.camera.FieldOfView = S.UseCustomFOV and S.FOV or (UCam.Saved.FOV or 70)
end

function UCam.setSpectateFOV(value)
    UCam.Spectate.FOV = UCam.clamp(tonumber(value) or UCam.Spectate.FOV, UCam.MIN_FOV, UCam.MAX_FOV)
    UCam.applySpectateFOV()
end

function UCam.setSpectateUseCustomFOV(enabled)
    UCam.Spectate.UseCustomFOV = enabled and true or false
    UCam.applySpectateFOV()
end

-- ============================================================
-- EXPANSIÓN ESPECTADOR v7
-- ============================================================

-- Anti-clip: dado un camPos deseado y un lookAt, si hay una pared entre
-- el lookAt y la camara, empuja la camara hacia el lookAt hasta despejar.
local function applyAntiClip(camPos, lookAtPos)
    if not UCam.Spectate.AntiClip then return camPos end
    local dir = camPos - lookAtPos
    local dist = dir.Magnitude
    if dist < 0.5 then return camPos end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { UCam.character, UCam.Spectate.Target and UCam.Spectate.Target.Character or nil }
    local result = workspace:Raycast(lookAtPos, dir.Unit * dist, params)
    if result and result.Instance then
        -- Colocar la cámara justo antes de la pared + margen
        local safeDist = (result.Position - lookAtPos).Magnitude - 0.5
        if safeDist < 0.3 then safeDist = 0.3 end
        return lookAtPos + dir.Unit * safeDist
    end
    return camPos
end
UCam.applySpectateAntiClip = applyAntiClip

-- Envuelve computeSpectateCFrame con anti-clip si está activo
local _origComputeSpectateCFrame = UCam.computeSpectateCFrame
UCam.computeSpectateCFrame = function(char)
    local cf, lookAt = _origComputeSpectateCFrame(char)
    -- v14: en primera persona la cámara HEREDA el CFrame de la cabeza
    -- (inclinación incluida) y reconstruirlo con lookAt la destruye; además
    -- el punto de mira ya es la propia cabeza, así que no hay nada que evitar.
    if cf and UCam.Spectate.AntiClip and UCam.Spectate.Mode ~= "Primera persona" then
        -- v14: se usa el punto de mira del estilo. Antes se apuntaba siempre
        -- al pecho del objetivo y el anti-clip reencuadraba los planos
        -- (hombro, dolly, steadicam) aunque no hubiera ninguna pared.
        local lookAtPos = lookAt or (cf.Position + cf.LookVector)
        local safePos = applyAntiClip(cf.Position, lookAtPos)
        if (safePos - cf.Position).Magnitude > 0.01 then
            cf = CFrame.lookAt(safePos, lookAtPos)
        end
    end
    return cf, lookAt
end

-- ============================================================
-- FAVORITOS
-- ============================================================
function UCam.toggleSpectateFavorite(player)
    if not player then return end
    for i, p in ipairs(UCam.Spectate.Favorites) do
        if p == player then
            table.remove(UCam.Spectate.Favorites, i)
            UCam.notify("Espectador", player.DisplayName .. " quitado de favoritos.")
            return
        end
    end
    table.insert(UCam.Spectate.Favorites, player)
    UCam.notify("Espectador", player.DisplayName .. " añadido a favoritos.")
end

function UCam.isSpectateFavorite(player)
    for _, p in ipairs(UCam.Spectate.Favorites) do
        if p == player then return true end
    end
    return false
end

-- Lista de jugadores a navegar (todos o solo favoritos según OnlyFavorites)
local function getNavigablePlayers()
    if UCam.Spectate.OnlyFavorites and #UCam.Spectate.Favorites > 0 then
        local list = {}
        for _, p in ipairs(UCam.Spectate.Favorites) do
            if p ~= UCam.player and p.Character and UCam.getCharacterRoot(p.Character) then
                table.insert(list, p)
            end
        end
        table.sort(list, function(a, b) return a.Name < b.Name end)
        return list
    end
    return getSpectablePlayers()
end

-- Reescribe la navegación para usar getNavigablePlayers
function UCam.spectateNextPlayer()
    local list = getNavigablePlayers()
    if #list == 0 then
        UCam.notify("Espectador", "No hay jugadores disponibles.")
        return
    end
    local currentIdx = 0
    if UCam.Spectate.Target then
        for i, p in ipairs(list) do
            if p == UCam.Spectate.Target then currentIdx = i; break end
        end
    end
    local nextIdx = (currentIdx % #list) + 1
    UCam.startSpectate(list[nextIdx])
end

function UCam.spectatePrevPlayer()
    local list = getNavigablePlayers()
    if #list == 0 then
        UCam.notify("Espectador", "No hay jugadores disponibles.")
        return
    end
    local currentIdx = 0
    if UCam.Spectate.Target then
        for i, p in ipairs(list) do
            if p == UCam.Spectate.Target then currentIdx = i; break end
        end
    end
    local prevIdx = currentIdx - 1
    if prevIdx < 1 then prevIdx = #list end
    UCam.startSpectate(list[prevIdx])
end

-- Auto-jump: si el target pierde personaje y AutoJump está activo, salta al
-- siguiente en vez de simplemente detener. Reemplaza el comportamiento en update.
function UCam.spectateAutoJump()
    local list = getNavigablePlayers()
    if #list == 0 then
        UCam.stopSpectate()
        UCam.notify("Espectador", "El target cayó y no hay otros jugadores.")
        return
    end
    -- Saltar al primero que no sea el actual/target
    local current = UCam.Spectate.Target
    local nextPlayer = nil
    for _, p in ipairs(list) do
        if p ~= current then nextPlayer = p; break end
    end
    if not nextPlayer and #list > 0 then nextPlayer = list[1] end
    if nextPlayer then
        UCam.notify("Espectador", "Target perdido. Saltando a " .. nextPlayer.DisplayName)
        UCam.startSpectate(nextPlayer)
    else
        UCam.stopSpectate()
    end
end

-- ============================================================
-- ZOOM SCROLL: rueda del mouse ajusta la distancia mientras espectas
-- (v9: Picture-in-Picture eliminado — ver comentario en updateSpectateCamera)
-- ============================================================
local _zoomWheelConn = nil
function UCam.enableSpectateZoomScroll()
    if _zoomWheelConn then return end
    -- v9 FIX (fuga de memoria): la rueda del mouse quedaba conectada para
    -- siempre sin pasar por trackConnection. Ahora cleanupConnections() la
    -- desconecta en cada Unload/recarga.
    _zoomWheelConn = UCam.trackConnection(
        UCam.UserInputService.InputChanged:Connect(function(input)
            if not UCam.Spectate.Active or not UCam.Spectate.ZoomScroll then return end
            if input.UserInputType == Enum.UserInputType.MouseWheel then
                local range = UCam.SPECTATE_DIST_RANGE
                local delta = input.Position.Z > 0 and -1 or 1
                -- v14: mismo rango que el slider Distancia (antes 1.5–60 contra
                -- 4–40 y la rueda dejaba el valor fuera del recorrido del slider).
                UCam.Spectate.Distance = UCam.clamp(UCam.Spectate.Distance + delta * 1.5, range[1], range[2])
            end
        end),
        "spectate.zoomWheel"
    )
end

UCam.enableSpectateZoomScroll()

-- ============================================================
-- DIRECTOR ESPECTADOR: grabar waypoints mientras espectas
-- ============================================================
function UCam.toggleSpectateDirectorRecord(state)
    UCam.Spectate.DirectorRecord = state and true or false
    if state then
        UCam.notify("Espectador", "Grabando waypoints. Mueve la cámara y guarda con el botón del Director.")
    else
        UCam.notify("Espectador", "Grabación de waypoints detenida.")
    end
end

function UCam.spectateAddWaypoint()
    -- Guarda un waypoint en la posición actual de la cámara espectador
    if not UCam.Spectate.Active then
        UCam.notify("Espectador", "Activa el espectador primero.")
        return
    end
    if not UCam.camCFrame then return end
    UCam.directorAddWaypoint(UCam.camCFrame)
end

