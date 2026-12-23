-- ============================================================
-- Universal Camera Pro v8 · 10_utils
-- Utilidades de camara, personaje y visualizador de path.
-- v8: registry central de conexiones/instancias para cleanup
-- seguro al recargar el script.
--
-- Dependencias: 00_config
-- Expone (UCam.*):
--   refreshCharacterRefs, disableControls, enableControls,
--   disableCharacterCollision, restoreCharacterCollision,
--   freezeCharacter, unfreezeCharacter, holdCharacterPosition,
--   isDescendantOf, clamp, getEasingFn,
--   syncFreeLookFromCFrame, buildFreeCameraCFrame,
--   applyCameraRotation, getKeyboardDirection, moveCamera,
--   clearPathVisualizer, drawPathVisualizer,
--   destroyGreenScreen, getActiveSpawnPositions,
--   pickClearDirection, updateGreenScreen,
--   hideGreenScreenMap, restoreGreenScreenMap, applyLightingTweaks,
--   trackConnection, untrackConnection, cleanupConnections,   <- v8
--   trackInstance, untrackInstance, cleanupInstances          <- v8
-- ============================================================
local UCam = _G.UCam

-- ============================================================
-- v8: REGISTRY CENTRAL DE CONEXIONES E INSTANCIAS
-- Problema v7: BindToRenderStep, InputBegan, Heartbeat, etc. se
-- conectaban sin guardarse en variables; al recargar el script
-- se duplicaban los handlers causando fugas y comportamiento
-- inconsistente. Ahora TODO se registra en UCam._connections o
-- UCam._instances, y UCam.Unload() los limpia completamente.
-- ============================================================
UCam._connections = UCam._connections or {}
UCam._instances   = UCam._instances   or {}

--- Registra una conexion RBXScriptConnection para desconectarla luego.
-- @param conn RBXScriptConnection
-- @param tag string opcional para debugging
function UCam.trackConnection(conn, tag)
    if not conn then return end
    table.insert(UCam._connections, { conn = conn, tag = tag or "unknown" })
    return conn
end

--- Desconecta y remueve una conexion especifica del registry.
function UCam.untrackConnection(conn)
    for i = #UCam._connections, 1, -1 do
        local entry = UCam._connections[i]
        if entry.conn == conn then
            pcall(function() entry.conn:Disconnect() end)
            table.remove(UCam._connections, i)
            return true
        end
    end
    return false
end

--- Desconecta TODAS las conexiones registradas. Llamado desde Unload().
function UCam.cleanupConnections()
    local report = { total = #UCam._connections, failed = 0, failures = {} }
    -- Iterar en reversa para evitar problemas al remover
    for i = #UCam._connections, 1, -1 do
        local entry = UCam._connections[i]
        local ok, err = pcall(function() entry.conn:Disconnect() end)
        if not ok then
            report.failed = report.failed + 1
            table.insert(report.failures, { tag = entry.tag, error = tostring(err) })
        end
    end
    table.clear(UCam._connections)
    UCam.LastCleanupReport = UCam.LastCleanupReport or {}
    UCam.LastCleanupReport.connections = report
    return report
end

--- Registra una instancia (part, gui, etc.) para destruirla luego.
function UCam.trackInstance(obj, tag)
    if not obj then return end
    table.insert(UCam._instances, { obj = obj, tag = tag or "unknown" })
    return obj
end

--- Remueve una instancia del registry SIN destruirla (ya destruida o se quiere preservar).
function UCam.untrackInstance(obj)
    for i = #UCam._instances, 1, -1 do
        if UCam._instances[i].obj == obj then
            table.remove(UCam._instances, i)
            return true
        end
    end
    return false
end

--- Destruye TODAS las instancias registradas. Llamado desde Unload().
function UCam.cleanupInstances()
    local report = { total = #UCam._instances, failed = 0, failures = {} }
    for i = #UCam._instances, 1, -1 do
        local entry = UCam._instances[i]
        local ok, err = pcall(function() entry.obj:Destroy() end)
        if not ok then
            report.failed = report.failed + 1
            table.insert(report.failures, { tag = entry.tag, error = tostring(err) })
        end
    end
    table.clear(UCam._instances)
    UCam.LastCleanupReport = UCam.LastCleanupReport or {}
    UCam.LastCleanupReport.instances = report
    return report
end

function UCam.getCleanupReport()
    local report = UCam.LastCleanupReport or {}
    report.connections = report.connections or { total = #UCam._connections, failed = 0, failures = {} }
    report.instances = report.instances or { total = #UCam._instances, failed = 0, failures = {} }
    return report
end

-- ============================================================
-- HUD DEL JUEGO: RAGEUI (ragemode del exe)
-- ============================================================
-- Al ocultar el HUD (camara libre, Clean Shot o secuencia de tomas)
-- tambien hay que apagar PlayerGui.RageUI. El exe puede crearla despues
-- de entrar en camara libre, asi que el HUD queda vigilando PlayerGui.

local function hudKindOf(instance)
    if instance:IsA("GuiObject") then
        return "Visible", instance.Visible
    elseif instance:IsA("LayerCollector") then
        return "Enabled", instance.Enabled
    end
    return nil
end

function UCam.hideHudInstance(instance)
    if not instance or not instance.Parent then return false end
    local kind, value = hudKindOf(instance)
    if not kind then return false end
    local states = UCam.Hud.CustomStates
    if states[instance] == nil then
        states[instance] = { Kind = kind, Value = value }
    end
    if kind == "Visible" then
        instance.Visible = false
    else
        instance.Enabled = false
    end
    return true
end

--- Oculta una instancia GUI; si es un contenedor (Folder), baja por sus hijos.
function UCam.hideHudTree(instance)
    if not instance then return end
    if UCam.hideHudInstance(instance) then return end
    for _, child in ipairs(instance:GetChildren()) do
        UCam.hideHudTree(child)
    end
end

function UCam.restoreHudInstances()
    local states = UCam.Hud.CustomStates
    if not states then return end
    for instance, state in pairs(states) do
        if instance and instance.Parent then
            if state.Kind == "Visible" and instance:IsA("GuiObject") then
                instance.Visible = state.Value
            elseif state.Kind == "Enabled" and instance:IsA("LayerCollector") then
                instance.Enabled = state.Value
            end
        end
    end
    table.clear(states)
end

local function guardRageUi(instance)
    if not instance then return end
    if UCam.Hud.Hidden then UCam.hideHudTree(instance) end

    if instance:IsA("LayerCollector") then
        -- El juego puede volver a abrirla mientras sigues en camara libre.
        UCam.trackConnection(instance:GetPropertyChangedSignal("Enabled"):Connect(function()
            if UCam.Hud.Hidden and instance.Enabled then
                UCam.hideHudTree(instance)
            end
        end), "Hud:RageUI:Enabled")
    elseif instance:IsA("GuiObject") then
        UCam.trackConnection(instance:GetPropertyChangedSignal("Visible"):Connect(function()
            if UCam.Hud.Hidden and instance.Visible then
                UCam.hideHudTree(instance)
            end
        end), "Hud:RageUI:Visible")
    else
        for _, child in ipairs(instance:GetChildren()) do
            guardRageUi(child)
        end
        -- RageUI puede ser un Folder que se llena despues de aparecer.
        UCam.trackConnection(instance.ChildAdded:Connect(function(child)
            guardRageUi(child)
        end), "Hud:RageUI:Child")
    end
end

local function watchRageUiOn(playerGui)
    if not playerGui or playerGui == UCam.Hud._ragePlayerGui then return end
    UCam.Hud._ragePlayerGui = playerGui

    if UCam.Hud._rageConn then
        UCam.untrackConnection(UCam.Hud._rageConn)
        UCam.Hud._rageConn = nil
    end
    UCam.Hud._rageConn = UCam.trackConnection(
        playerGui.ChildAdded:Connect(function(child)
            if child.Name == "RageUI" then guardRageUi(child) end
        end),
        "Hud:RageUI"
    )

    local existing = playerGui:FindFirstChild("RageUI")
    if existing then guardRageUi(existing) end
end

local function watchPlayerGui()
    local player = UCam.player
    if not player then return end
    local playerGui = player:FindFirstChild("PlayerGui")
    if playerGui then watchRageUiOn(playerGui) end
    UCam.trackConnection(player.ChildAdded:Connect(function(child)
        if child.Name == "PlayerGui" then watchRageUiOn(child) end
    end), "Hud:PlayerGui")
end

watchPlayerGui()

-- ============================================================
-- REFRESCAR REFERENCIAS AL PERSONAJE
-- v8: Esta función YA NO debe llamarse cada frame. Se llama
-- una vez aquí y desde CharacterAdded / CharacterRemoving.
-- ============================================================
-- v14.22: el spawn de CharacterAdded tambien limpia las refs al empezar.
function UCam.refreshCharacterRefs()
    UCam.character = UCam.player.Character
    if UCam.character then
        UCam.humanoid = UCam.character:FindFirstChildOfClass("Humanoid")
        UCam.rootPart = UCam.character:FindFirstChild("HumanoidRootPart")
    else
        UCam.humanoid = nil
        UCam.rootPart = nil
    end
end
UCam.refreshCharacterRefs()

-- Registrar el listener central que mantiene refs actualizadas.
-- 70_camcore ya no necesita llamar refreshCharacterRefs() en cada modo.
-- v14.22: las dos esperas van en su propio hilo y con comprobacion de que
-- el personaje sigue siendo el actual (antes bloqueaban hasta 10 s y podian
-- escribir refs de un personaje viejo).
UCam.trackConnection(UCam.player.CharacterAdded:Connect(function(char)
    UCam.character = char
    task.spawn(function()
        local humanoid = char:WaitForChild("Humanoid", 5)
        if UCam.character ~= char then return end
        UCam.humanoid = humanoid
        local rootPart = char:WaitForChild("HumanoidRootPart", 5)
        if UCam.character ~= char then return end
        UCam.rootPart = rootPart
    end)
end), "CharacterAdded")

UCam.trackConnection(UCam.player.CharacterRemoving:Connect(function()
    UCam.character = nil
    UCam.humanoid  = nil
    UCam.rootPart  = nil
end), "CharacterRemoving")

-- ============================================================
-- CONTROLES DEL PERSONAJE
-- ============================================================
function UCam.disableControls()
    if UCam.controls then
        pcall(function() UCam.controls:Disable() end)
    end
    if UCam.character then
        for _, s in ipairs(UCam.character:GetDescendants()) do
            if s:IsA("LocalScript") and (s.Name == "Animate" or s.Name == "RbxCharacterSounds") then
                s.Disabled = true
            end
        end
    end
end

function UCam.enableControls()
    if UCam.controls then
        pcall(function() UCam.controls:Enable() end)
    end
    if UCam.character then
        for _, s in ipairs(UCam.character:GetDescendants()) do
            if s:IsA("LocalScript") and (s.Name == "Animate" or s.Name == "RbxCharacterSounds") then
                s.Disabled = false
            end
        end
    end
end

-- ============================================================
-- COLISIONES
-- ============================================================
function UCam.disableCharacterCollision()
    table.clear(UCam.Saved.Collide)
    UCam.refreshCharacterRefs()
    if not UCam.character then return end
    for _, part in ipairs(UCam.character:GetDescendants()) do
        if part:IsA("BasePart") then
            UCam.Saved.Collide[part] = part.CanCollide
            part.CanCollide = false
        end
    end
end

function UCam.restoreCharacterCollision()
    for part, state in pairs(UCam.Saved.Collide) do
        if part and part.Parent then
            part.CanCollide = state
        end
    end
    table.clear(UCam.Saved.Collide)
end

-- ============================================================
-- CONGELAR / DESCONGELAR PERSONAJE
-- ============================================================
local function zeroRootMotion()
    if not UCam.rootPart then return end
    pcall(function()
        UCam.rootPart.AssemblyLinearVelocity  = Vector3.zero
        UCam.rootPart.AssemblyAngularVelocity = Vector3.zero
    end)
end

function UCam.freezeCharacter()
    UCam.refreshCharacterRefs()
    if not UCam.rootPart or not UCam.humanoid then return end
    UCam.Saved.RootAnchored  = UCam.rootPart.Anchored
    UCam.Saved.AutoRotate    = UCam.humanoid.AutoRotate
    UCam.Saved.RootCFrame    = UCam.rootPart.CFrame
    UCam.rootPart.Anchored   = true
    UCam.humanoid.AutoRotate = false
    zeroRootMotion()
    UCam.disableCharacterCollision()
    UCam.disableControls()
end

function UCam.unfreezeCharacter()
    UCam.refreshCharacterRefs()
    if UCam.rootPart then
        if UCam.Saved.RootCFrame then
            pcall(function() UCam.rootPart.CFrame = UCam.Saved.RootCFrame end)
        end
        zeroRootMotion()
        UCam.rootPart.Anchored = UCam.Saved.RootAnchored
    end
    if UCam.humanoid then
        UCam.humanoid.AutoRotate = UCam.Saved.AutoRotate
    end
    UCam.restoreCharacterCollision()
    task.delay(0.05, function() UCam.enableControls() end)
    UCam.Saved.RootCFrame   = nil
    UCam.Saved.RootAnchored = false
    -- No inventar un valor al limpiar el snapshot: el siguiente ciclo debe
    -- capturar el AutoRotate real del personaje actual.
    UCam.Saved.AutoRotate   = nil
end

function UCam.holdCharacterPosition()
    UCam.refreshCharacterRefs()
    if not UCam.rootPart or not UCam.Saved.RootCFrame then return end
    -- v4.2: no pisar la posición si los efectos de diversion estan
    -- moviendo al personaje (montar sobre jugador, giro, etc.)
    if UCam.Fun.Mount.Enabled or UCam.Fun.BodySpin.Enabled then return end
    pcall(function()
        UCam.rootPart.CFrame = UCam.Saved.RootCFrame
        zeroRootMotion()
    end)
end

-- ============================================================
-- UTILIDADES GENERALES
-- ============================================================
function UCam.isDescendantOf(inst, target)
    if not inst or not target then return false end
    local p = inst.Parent
    while p do
        if p == target then return true end
        p = p.Parent
    end
    return false
end

function UCam.clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

-- v7: helper de interpación lineal compartido entre módulos
function UCam.lerpNum(a, b, t)
    t = UCam.clamp(t, 0, 1)
    return a + (b - a) * t
end

function UCam.getEasingFn(name)
    if name == "Linear" then
        return function(t) return t end
    elseif name == "Sin" then
        return function(t) return 0.5 - 0.5 * math.cos(t * math.pi) end
    elseif name == "Expo" then
        -- easeInOutExpo: arranque y frenada muy lentos, centro veloz
        return function(t)
            t = UCam.clamp(t, 0, 1)
            if t <= 0.5 then return 0.5 * 2 ^ (10 * (t - 1)) end
            return 0.5 * (2 - 2 ^ (-10 * (t - 0.5)))
        end
    elseif name == "Bounce" then
        -- easeOutBounce: rebote físico al final
        return function(t)
            t = UCam.clamp(t, 0, 1)
            local n1, d1 = 7.5625, 2.75
            if t < 1 / d1 then
                return n1 * t * t
            elseif t < 2 / d1 then
                t = t - 1.5 / d1
                return n1 * t * t + 0.75
            elseif t < 2.5 / d1 then
                t = t - 2.25 / d1
                return n1 * t * t + 0.9375
            else
                t = t - 2.625 / d1
                return n1 * t * t + 0.984375
            end
        end
    elseif name == "Elastic" then
        -- easeOutElastic: oscilación elástica con overshoot
        return function(t)
            t = UCam.clamp(t, 0, 1)
            if t == 0 or t == 1 then return t end
            local c4 = (2 * math.pi) / 3
            return 2 ^ (-10 * t) * math.sin((t * 10 - 0.75) * c4) + 1
        end
    elseif name == "Back" then
        -- easeOutBack: overshoot con retroceso suave
        return function(t)
            t = UCam.clamp(t, 0, 1)
            local c1, c3 = 1.70158, 2.70158
            local u = t - 1
            return 1 + c3 * u ^ 3 + c1 * u ^ 2
        end
    else
        -- Smooth (smoothstep por defecto, retrocompatibilidad)
        return function(t) return t * t * (3 - 2 * t) end
    end
end

-- ============================================================
-- CAMARA: ROTACION Y MOVIMIENTO
-- ============================================================
function UCam.syncFreeLookFromCFrame(cf)
    local look  = cf.LookVector
    UCam.cameraPitch = UCam.clamp(math.asin(UCam.clamp(look.Y, -1, 1)), math.rad(-89), math.rad(89))
    UCam.cameraYaw   = math.atan2(-look.X, -look.Z)
end

function UCam.buildFreeCameraCFrame(position)
    return CFrame.new(position) * CFrame.fromOrientation(UCam.cameraPitch, UCam.cameraYaw, 0)
end

function UCam.applyCameraRotation(delta)
    local sens = UCam.MOUSE_SENSITIVITY * 0.005
    if UCam.camMode == "Orbita" or UCam.camMode == "Dron" or UCam.camMode == "Cenital" or UCam.camMode == "Vertigo" then
        UCam.Orbit.ManualYaw   = UCam.Orbit.ManualYaw - delta.X * sens
        UCam.Orbit.ManualPitch = UCam.clamp(UCam.Orbit.ManualPitch - delta.Y * sens, math.rad(-75), math.rad(75))
        return
    end
    if UCam.camMode == "Crane" or UCam.camMode == "Roll Axis" then
        UCam.Orbit.ManualYaw   = UCam.Orbit.ManualYaw - delta.X * sens
        UCam.Orbit.ManualPitch = UCam.clamp(UCam.Orbit.ManualPitch - delta.Y * sens, math.rad(-75), math.rad(75))
        return
    end
    UCam.cameraYaw   = UCam.cameraYaw - delta.X * sens
    UCam.cameraPitch = UCam.clamp(UCam.cameraPitch - delta.Y * sens, math.rad(-89), math.rad(89))
    if UCam.camCFrame then
        UCam.camCFrame = UCam.buildFreeCameraCFrame(UCam.camCFrame.Position)
    end
end

    function UCam.getKeyboardDirection()
        if not UCam.camCFrame then return Vector3.new() end
        local direction = Vector3.new()
        -- v7: usa teclas personalizables desde UCam.Keybinds
        if UCam.isKeybindDown("Forward")  then direction = direction + UCam.camCFrame.LookVector end
        if UCam.isKeybindDown("Backward") then direction = direction - UCam.camCFrame.LookVector end
        if UCam.isKeybindDown("Left")     then direction = direction - UCam.camCFrame.RightVector end
        if UCam.isKeybindDown("Right")    then direction = direction + UCam.camCFrame.RightVector end
        if UCam.isKeybindDown("Up")       then direction = direction + Vector3.new(0, 1, 0) end
        if UCam.isKeybindDown("Down")     then direction = direction - Vector3.new(0, 1, 0) end
        return direction
    end

function UCam.moveCamera(deltaTime)
    if UCam.camMode == "Tripode" or UCam.camMode == "Cenital" or UCam.camMode == "Lateral"
        or UCam.camMode == "Dron" or UCam.camMode == "Follow" or UCam.camMode == "CrashZoom"
        or UCam.camMode == "Director" or UCam.camMode == "Crane" or UCam.camMode == "Dolly Glide"
        or UCam.camMode == "Roll Axis" or UCam.camMode == "Vertigo" then
        UCam.currentVelocity = Vector3.new()
        return
    end
    local direction = UCam.getKeyboardDirection()
    if direction.Magnitude > 0 then direction = direction.Unit end
    local speed = UCam.currentSpeed
    if UCam.isKeybindDown("Sprint")
        or UCam.UserInputService:IsKeyDown(Enum.KeyCode.RightShift) then
        speed = speed * UCam.SPRINT_MULTIPLIER
    end
    local desiredVelocity = direction * speed
    local alpha = UCam.clamp(deltaTime * UCam.MOVEMENT_SMOOTHING, 0, 1)
    UCam.currentVelocity = UCam.currentVelocity:Lerp(desiredVelocity, alpha)
    UCam.camCFrame = UCam.camCFrame + UCam.currentVelocity * deltaTime
end

-- ============================================================
-- VISUALIZADOR DE PATH (3D) del Director
-- ============================================================
function UCam.clearPathVisualizer()
    for _, part in ipairs(UCam.PathVisualizer.VisualParts) do
        pcall(function() part:Destroy() end)
    end
    table.clear(UCam.PathVisualizer.VisualParts)
end

function UCam.drawPathVisualizer()
    UCam.clearPathVisualizer()
    if not UCam.PathVisualizer.Enabled then return end

    local wps = UCam.Waypoint.List
    if #wps == 0 then return end

    -- Normaliza cada waypoint a CFrame (soporta CFrame puro o tabla v7)
    local function wpCF(wp)
        if typeof(wp) == "CFrame" then return wp end
        if type(wp) == "table" then return wp.cf end
        return nil
    end

    for i, wp in ipairs(wps) do
        local cf = wpCF(wp)
        if cf then
            local sphere = Instance.new("Part")
            sphere.Name = "UCamWaypointVisual_" .. i
            sphere.Shape = Enum.PartType.Ball
            sphere.Size = Vector3.new(1.2, 1.2, 1.2)
            sphere.Color = Color3.fromRGB(0, 255, 255)
            sphere.Material = Enum.Material.Neon
            sphere.Anchored = true
            sphere.CanCollide = false
            sphere.CanQuery = false
            sphere.CanTouch = false
            sphere.CFrame = CFrame.new(cf.Position)
            sphere.Parent = UCam.camera
            table.insert(UCam.PathVisualizer.VisualParts, sphere)

            local bg = Instance.new("BillboardGui")
            bg.Size = UDim2.fromOffset(40, 40)
            bg.AlwaysOnTop = true
            bg.Parent = sphere

            local lbl = Instance.new("TextLabel")
            lbl.Size = UDim2.fromScale(1, 1)
            lbl.BackgroundTransparency = 1
            lbl.Text = tostring(i)
            lbl.TextColor3 = Color3.new(1, 1, 1)
            lbl.TextStrokeColor3 = Color3.new(0, 0, 0)
            lbl.TextStrokeTransparency = 0
            lbl.Font = Enum.Font.SourceSansBold
            lbl.TextSize = 14
            lbl.Parent = bg
        end
    end

    for i = 1, #wps - 1 do
        local cfA = wpCF(wps[i])
        local cfB = wpCF(wps[i + 1])
        if cfA and cfB then
            local posA = cfA.Position
            local posB = cfB.Position
            local distance = (posA - posB).Magnitude

            local cylinder = Instance.new("Part")
            cylinder.Name = "UCamWaypointLine_" .. i
            cylinder.Shape = Enum.PartType.Cylinder
            cylinder.Size = Vector3.new(distance, 0.15, 0.15)
            cylinder.Color = Color3.fromRGB(0, 200, 255)
            cylinder.Material = Enum.Material.Neon
            cylinder.Anchored = true
            cylinder.CanCollide = false
            cylinder.CanQuery = false
            cylinder.CanTouch = false
            cylinder.CFrame = CFrame.lookAt(posA, posB) * CFrame.new(0, 0, -distance / 2) * CFrame.Angles(0, math.pi / 2, 0)
            cylinder.Parent = UCam.camera
            table.insert(UCam.PathVisualizer.VisualParts, cylinder)

            -- v7: flechas de dirección opcionales (preview de la ruta)
            if UCam.Waypoint.PreviewArrows then
                local mid = (posA + posB) * 0.5
                local arrow = Instance.new("Part")
                arrow.Name = "UCamWaypointArrow_" .. i
                arrow.Shape = Enum.PartType.Ball
                arrow.Size = Vector3.new(0.6, 0.6, 0.6)
                arrow.Color = Color3.fromRGB(255, 170, 0)
                arrow.Material = Enum.Material.Neon
                arrow.Anchored = true
                arrow.CanCollide = false
                arrow.CanQuery = false
                arrow.CanTouch = false
                -- Orientar la flecha hacia posB usando el LookVector del segmento
                arrow.CFrame = CFrame.lookAt(mid, posB)
                arrow.Parent = UCam.camera
                table.insert(UCam.PathVisualizer.VisualParts, arrow)
            end
        end
    end
end

-- ============================================================
-- PANTALLA VERDE / CHROMA
-- v14.5: la caja ya se puede habitar de verdad. Un Part de Roblox solo
-- dibuja su cara frontal: si te metes dentro de un cubo sólido, ves el
-- mapa porque estás mirando el reverso de las caras. Por eso la caja se
-- arma con 6 paredes y cada una lleva DOS paneles finos, uno mirando
-- hacia adentro y otro hacia afuera. Así el croma cubre el interior y el
-- exterior sin depender de caras de doble lado (que un Part no tiene).
-- ============================================================
local GREEN_SCREEN_NAME = "UCam_GreenScreen"
local GREEN_SCREEN_THICKNESS = 1
local GREEN_SCREEN_FOLLOW_STEP = 2
local GREEN_SCREEN_EFFECT_MARGIN = Vector3.new(200, 200, 200)
local GREEN_SCREEN_HIDE_BATCH = 1500

-- ============================================================
-- v14.5.1 / v14.6: OCULTAR EL MAPA DENTRO DE LA CAJA
-- Las paredes tapan lo que queda fuera, pero un edificio, una columna,
-- lluvia o una lampara dentro (o cerca) de la caja se sigue viendo o
-- iluminando a los jugadores. Se usa BruteForceAllSlow = true porque
-- muchas lamparas/efectos tienen CanQuery = false, y se apagan luces y
-- particulas en un margen amplio alrededor de la caja.
-- Los jugadores, clones y props de UCam se conservan siempre.
-- ============================================================
local function greenScreenProtectedSet(folder)
    local set = {}
    local players = UCam.Players
    local list = players and players:GetPlayers() or {}
    for _, player in ipairs(list) do
        local char = player.Character
        if char then
            set[char] = true
        end
    end
    -- Por si el personaje local aun no aparece en Players (rigs propios).
    if UCam.character then
        set[UCam.character] = true
    end
    if folder then set[folder] = true end
    if UCam.camera then set[UCam.camera] = true end
    return set
end

local function greenScreenIsProtected(inst, set)
    local node = inst
    while node and node ~= workspace do
        if set and set[node] then return true end
        -- Los clones, props y ayudas visuales de UCam se quedan visibles:
        -- son parte de la grabacion, no del mapa.
        local name = node.Name
        if type(name) == "string" and name:sub(1, 4) == "UCam" then return true end
        node = node.Parent
    end
    return false
end

local function greenScreenPartsInBox(cf, size, protected)
    local parts = {}
    local ok, result = pcall(function()
        local opOk, params = pcall(function()
            local op = OverlapParams.new()
            op.BruteForceAllSlow = true
            return op
        end)
        if opOk and params then
            return workspace:GetPartBoundsInBox(cf, size, params)
        end
        return workspace:GetPartBoundsInBox(cf, size)
    end)
    if ok and type(result) == "table" then
        for _, part in ipairs(result) do
            if not greenScreenIsProtected(part, protected) then
                table.insert(parts, part)
            end
        end
        return parts
    end

    -- Fallback para entornos sin GetPartBoundsInBox (pruebas): recorrer el
    -- mapa y quedarse con las partes cuyo centro cae dentro de la caja.
    local half = size * 0.5
    local center = cf.Position
    for _, inst in ipairs(workspace:GetDescendants()) do
        if inst:IsA("BasePart") and inst ~= workspace.Terrain
            and inst.Position ~= nil
            and not greenScreenIsProtected(inst, protected) then
            local partHalf = (inst.Size or Vector3.new()) * 0.5
            local delta = inst.Position - center
            if math.abs(delta.X) <= half.X + partHalf.X
                and math.abs(delta.Y) <= half.Y + partHalf.Y
                and math.abs(delta.Z) <= half.Z + partHalf.Z then
                table.insert(parts, inst)
            end
        end
    end
    return parts
end

local function greenScreenHideField(hidden, inst, field, hiddenValue, defaultValue)
    local record = hidden[inst]
    if not record then
        record = {}
        hidden[inst] = record
    end
    if record[field] ~= nil then return end

    local ok, current = pcall(function() return inst[field] end)
    if not ok then return end
    if current == nil then current = defaultValue end
    if current == hiddenValue then return end

    record[field] = current
    pcall(function() inst[field] = hiddenValue end)
end

local function greenScreenHideSingleEffect(inst, hidden)
    if inst:IsA("Decal") or inst:IsA("Texture") then
        local okDecal, decalTransparency = pcall(function() return inst.Transparency end)
        if okDecal and (decalTransparency == nil or decalTransparency < 1) then
            greenScreenHideField(hidden, inst, "LocalTransparencyModifier", 1, 0)
        end
    elseif inst:IsA("SurfaceGui") or inst:IsA("BillboardGui")
        or inst:IsA("ParticleEmitter") or inst:IsA("Beam") or inst:IsA("Trail")
        or inst:IsA("Fire") or inst:IsA("Smoke") or inst:IsA("Sparkles")
        or inst:IsA("PointLight") or inst:IsA("SpotLight") or inst:IsA("SurfaceLight")
        or inst:IsA("Highlight") then
        greenScreenHideField(hidden, inst, "Enabled", false, true)
    elseif inst:IsA("SelectionBox") then
        greenScreenHideField(hidden, inst, "Visible", false, true)
    end
end

local function greenScreenHidePart(part, hidden)
    if part == workspace.Terrain then return end
    local ok, transparency = pcall(function() return part.Transparency end)
    if ok and transparency ~= nil and transparency < 1 then
        greenScreenHideField(hidden, part, "LocalTransparencyModifier", 1, 0)
    end

    for _, inst in ipairs(part:GetDescendants()) do
        greenScreenHideSingleEffect(inst, hidden)
    end
end

local function greenScreenHideInstance(inst, hidden)
    if inst:IsA("BasePart") then
        if inst == workspace.Terrain then return end
        local ok, transparency = pcall(function() return inst.Transparency end)
        if ok and transparency ~= nil and transparency < 1 then
            greenScreenHideField(hidden, inst, "LocalTransparencyModifier", 1, 0)
        end
    else
        greenScreenHideSingleEffect(inst, hidden)
    end
end

local function disconnectGreenScreenHideConn(G)
    if G._hideConn then
        pcall(function() G._hideConn:Disconnect() end)
        if UCam.untrackConnection then pcall(UCam.untrackConnection, G._hideConn) end
        G._hideConn = nil
    end
end

local function findAncestorBasePart(inst)
    local node = inst and inst.Parent
    while node and node ~= workspace do
        if node:IsA("BasePart") then return node end
        node = node.Parent
    end
    return nil
end

local function ensureGreenScreenHideWatch(G)
    if G._hideConn or not workspace.DescendantAdded then return end
    G._hideConn = UCam.trackConnection(workspace.DescendantAdded:Connect(function(inst)
        if not G.Enabled or not G.BoxMode or G.HideMap == false then return end
        local hidden = G._hiddenMap
        if not hidden then return end
        local protected = greenScreenProtectedSet(G.Folder)
        if greenScreenIsProtected(inst, protected) then return end

        local useAll = G.HideAllMap and (G.Transparency or 0) <= 0.01
        if useAll then
            greenScreenHideInstance(inst, hidden)
            return
        end

        if G.Position and G.Size then
            local width = math.max(tonumber(G.Size.X) or 60, 1)
            local height = math.max(tonumber(G.Size.Y) or 40, 1)
            local depth = math.max(tonumber(G.BoxDepth) or 60, 1)
            local half = Vector3.new(width, height, depth) * 0.5
            local effectHalf = half + GREEN_SCREEN_EFFECT_MARGIN * 0.5

            local basePart = inst:IsA("BasePart") and inst or findAncestorBasePart(inst)
            if basePart and basePart.Position then
                local delta = basePart.Position - G.Position
                local partHalf = (basePart.Size or Vector3.new()) * 0.5
                if math.abs(delta.X) <= half.X + partHalf.X
                    and math.abs(delta.Y) <= half.Y + partHalf.Y
                    and math.abs(delta.Z) <= half.Z + partHalf.Z then
                    greenScreenHideInstance(inst, hidden)
                elseif not inst:IsA("BasePart")
                    and math.abs(delta.X) <= effectHalf.X + partHalf.X
                    and math.abs(delta.Y) <= effectHalf.Y + partHalf.Y
                    and math.abs(delta.Z) <= effectHalf.Z + partHalf.Z then
                    greenScreenHideSingleEffect(inst, hidden)
                end
            else
                greenScreenHideSingleEffect(inst, hidden)
            end
        end
    end), "greenScreenHideWatch")
end

--- Oculta el mapa que cae dentro de la caja (y luces/efectos cercanos).
-- Se puede llamar varias veces: solo guarda el original la primera vez
-- y no toca lo que ya esta oculto.
function UCam.hideGreenScreenMap(cf, size)
    local G = UCam.GreenScreen
    if not G.Enabled or not G.BoxMode or G.HideMap == false then return end
    if not cf or not size then return end

    G._hiddenMap = G._hiddenMap or {}
    local hidden = G._hiddenMap
    local protected = greenScreenProtectedSet(G.Folder)

    -- 1) Ocultado inmediato de partes dentro de la caja (con BruteForceAllSlow).
    for _, part in ipairs(greenScreenPartsInBox(cf, size, protected)) do
        greenScreenHidePart(part, hidden)
    end

    -- 2) Apagar luces, particulas y beams en un margen amplio alrededor de la
    -- caja para que ninguna lampara exterior ilumine dentro ni caiga lluvia.
    for _, part in ipairs(greenScreenPartsInBox(cf, size + GREEN_SCREEN_EFFECT_MARGIN, protected)) do
        for _, desc in ipairs(part:GetDescendants()) do
            if not desc:IsA("Decal") and not desc:IsA("Texture") then
                greenScreenHideSingleEffect(desc, hidden)
            end
        end
    end
    if workspace.Terrain then
        for _, desc in ipairs(workspace.Terrain:GetDescendants()) do
            greenScreenHideSingleEffect(desc, hidden)
        end
    end

    G._hidePivot = cf.Position
    ensureGreenScreenHideWatch(G)

    -- 3) Modo total (opcional, solo si la caja es opaca): oculta el resto del
    -- mapa por lotes para que nada lejano pueda aparecer al moverse rapido.
    if G.HideAllMap and (G.Transparency or 0) <= 0.01 then
        G._hideToken = (G._hideToken or 0) + 1
        local token = G._hideToken
        task.spawn(function()
            local list = workspace:GetDescendants()
            local prot = greenScreenProtectedSet(G.Folder)
            for i = 1, #list do
                if token ~= G._hideToken or not G.Enabled or not G.BoxMode or G.HideMap == false then
                    return
                end
                local inst = list[i]
                if inst and inst.Parent and not greenScreenIsProtected(inst, prot) then
                    greenScreenHideInstance(inst, hidden)
                end
                if i % GREEN_SCREEN_HIDE_BATCH == 0 then
                    task.wait()
                end
            end
        end)
    end
end

--- Devuelve el mapa a su aspecto original y olvida lo oculto.
function UCam.restoreGreenScreenMap()
    local G = UCam.GreenScreen
    G._hideToken = (G._hideToken or 0) + 1
    disconnectGreenScreenHideConn(G)

    local hidden = G._hiddenMap
    if hidden then
        local keys = {}
        for inst in pairs(hidden) do
            keys[#keys + 1] = inst
        end
        for i = 1, #keys do
            local inst = keys[i]
            local record = hidden[inst]
            if record then
                for field, value in pairs(record) do
                    pcall(function() inst[field] = value end)
                end
            end
        end
    end
    G._hiddenMap = nil
    G._hidePivot = nil
end

local function newGreenScreenPart(parent, cf, size, color, transparency)
    local part = Instance.new("Part")
    part.Name         = GREEN_SCREEN_NAME
    part.Anchored     = true
    part.CanCollide   = false
    part.CanQuery     = false
    part.CanTouch     = false
    part.Massless     = true
    part.CastShadow   = false
    part.CFrame       = cf
    part.Size         = size
    part.Color        = color
    part.Material     = Enum.Material.Neon
    part.Transparency = transparency
    part.Parent       = parent
    return part
end

--- Offsets locales de las 6 paredes. Cada una se dibuja dos veces:
--- una con su cara frontal hacia adentro y otra girada 180° (hacia afuera).
local function greenScreenShell(width, height, depth)
    local t = GREEN_SCREEN_THICKNESS
    local halfW, halfH, halfD = width / 2, height / 2, depth / 2
    return {
        -- Pared de atrás (+Z)
        { offset = CFrame.new(0, 0, halfD + t / 2), size = Vector3.new(width + 2 * t, height + 2 * t, t) },
        -- Pared de adelante (-Z)
        { offset = CFrame.new(0, 0, -halfD - t / 2) * CFrame.Angles(0, math.pi, 0), size = Vector3.new(width + 2 * t, height + 2 * t, t) },
        -- Pared derecha (+X)
        { offset = CFrame.new(halfW + t / 2, 0, 0) * CFrame.Angles(0, math.pi / 2, 0), size = Vector3.new(depth + 2 * t, height + 2 * t, t) },
        -- Pared izquierda (-X)
        { offset = CFrame.new(-halfW - t / 2, 0, 0) * CFrame.Angles(0, -math.pi / 2, 0), size = Vector3.new(depth + 2 * t, height + 2 * t, t) },
        -- Techo (+Y)
        { offset = CFrame.new(0, halfH + t / 2, 0) * CFrame.Angles(-math.pi / 2, 0, 0), size = Vector3.new(width + 2 * t, depth + 2 * t, t) },
        -- Piso (-Y)
        { offset = CFrame.new(0, -halfH - t / 2, 0) * CFrame.Angles(math.pi / 2, 0, 0), size = Vector3.new(width + 2 * t, depth + 2 * t, t) },
    }
end

function UCam.destroyGreenScreen(keepMap)
    local G = UCam.GreenScreen

    if not keepMap then
        UCam.restoreGreenScreenMap()
    end

    if G._followConn then
        pcall(function() G._followConn:Disconnect() end)
        if UCam.untrackConnection then pcall(UCam.untrackConnection, G._followConn) end
        G._followConn = nil
    end

    -- La carpeta se lleva los 12 paneles de la caja; el Part suelto cubre
    -- configuraciones viejas y el modo panel.
    local oldPart = G.Part
    local folder = G.Folder
    if folder then
        pcall(function() folder:Destroy() end)
    end
    G.Folder = nil
    if oldPart and oldPart.Parent ~= nil then
        pcall(function() oldPart:Destroy() end)
    end

    G.Part    = nil
    G.Parts   = {}
    G._shell  = nil
    G._followPivot = nil
end

function UCam.getActiveSpawnPositions()
    local now = os.clock()
    if UCam.GreenScreen._spawnCache and (now - UCam.GreenScreen._spawnCacheAt) < 5 then
        return UCam.GreenScreen._spawnCache
    end
    local list = {}
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("SpawnLocation") or d.Name == "SpawnLocation" then
            table.insert(list, d.Position)
        end
    end
    UCam.GreenScreen._spawnCache   = list
    UCam.GreenScreen._spawnCacheAt = now
    return list
end

function UCam.pickClearDirection(pivot, preferred)
    if not UCam.GreenScreen.AvoidSpawns then return preferred end
    local spawns = UCam.getActiveSpawnPositions()
    if #spawns == 0 then return preferred end

    local size = UCam.GreenScreen.Size
    local function wouldCover(dir)
        local center
        if dir == "Detras"   then center = pivot + Vector3.new(0, 0, -UCam.GreenScreen.Distance) end
        if dir == "Enfrente" then center = pivot + Vector3.new(0, 0,  UCam.GreenScreen.Distance) end
        if dir == "Arriba"   then center = pivot + Vector3.new(0,  UCam.GreenScreen.VerticalOffset + size.Y/2, 0) end
        if dir == "Abajo"    then center = pivot + Vector3.new(0, -UCam.GreenScreen.VerticalOffset - size.Y/2, 0) end
        for _, s in ipairs(spawns) do
            if (s - center).Magnitude < (math.max(size.X, size.Z) / 2) + 6 then
                return true
            end
        end
        return false
    end

    if not wouldCover(preferred) then return preferred end

    local fallbacks
    if preferred == "Detras" or preferred == "Enfrente" then
        fallbacks = { "Arriba", "Abajo", preferred == "Detras" and "Enfrente" or "Detras" }
    else
        fallbacks = { "Detras", "Enfrente" }
    end
    for _, alt in ipairs(fallbacks) do
        if not wouldCover(alt) then return alt end
    end
    return preferred
end

function UCam.updateGreenScreen()
    local G = UCam.GreenScreen
    -- Al recolocar o cambiar el tamano de una caja ya oculta, el mapa puede
    -- quedarse oculto: se restaura solo al salir del modo caja o al apagar.
    local keepMap = G.Enabled and G.BoxMode and G.HideMap ~= false
    UCam.destroyGreenScreen(keepMap)
    if not G.Enabled then return end

    UCam.refreshCharacterRefs()
    local pivot = UCam.rootPart and UCam.rootPart.Position or Vector3.new(0, 0, 0)
    local rot = math.rad(G.Rotation or 0)

    local folder = Instance.new("Folder")
    folder.Name = GREEN_SCREEN_NAME
    folder.Parent = workspace
    G.Folder = folder
    G.Parts = {}

    local function addPart(cf, size)
        local part = newGreenScreenPart(folder, cf, size, G.Color, G.Transparency)
        table.insert(G.Parts, part)
        return part
    end

    if G.BoxMode then
        -- v14.5: caja 360°. El piso queda a la altura de los pies (el root
        -- del personaje está unos 3 st por encima del suelo) con 0.02 st de
        -- margen para no pelear con el piso del mapa.
        local width = math.max(tonumber(G.Size.X) or 60, 1)
        local height = math.max(tonumber(G.Size.Y) or 40, 1)
        local depth = math.max(tonumber(G.BoxDepth) or 60, 1)
        local base = CFrame.new(pivot + Vector3.new(0, height / 2 - 2.98, 0)) * CFrame.Angles(0, rot, 0)

        G._shell = {}
        for _, wall in ipairs(greenScreenShell(width, height, depth)) do
            local inwardCF = base * wall.offset
            addPart(inwardCF, wall.size)
            table.insert(G._shell, { offset = wall.offset, flip = false })

            addPart(inwardCF * CFrame.Angles(0, math.pi, 0), wall.size)
            table.insert(G._shell, { offset = wall.offset, flip = true })
        end

        G.Part = G.Parts[1]
        G.Position = base.Position

        if G.HideMap ~= false then
            UCam.hideGreenScreenMap(base, Vector3.new(width, height, depth))
        end

        if G.Follow then
            G._followPivot = pivot
            G._followConn = UCam.trackConnection(UCam.RunService.Heartbeat:Connect(function()
                local root = UCam.rootPart
                if not root or not root.Parent then
                    if UCam.refreshCharacterRefs then UCam.refreshCharacterRefs() end
                    root = UCam.rootPart
                end
                if not root then return end

                local current = root.Position
                if G._followPivot and (current - G._followPivot).Magnitude < 0.02 then
                    return
                end
                G._followPivot = current

                local followBase = CFrame.new(current + Vector3.new(0, height / 2 - 2.98, 0)) * CFrame.Angles(0, rot, 0)
                for index, entry in ipairs(G._shell) do
                    local part = G.Parts[index]
                    if part then
                        local cf = followBase * entry.offset
                        if entry.flip then
                            cf = cf * CFrame.Angles(0, math.pi, 0)
                        end
                        part.CFrame = cf
                    end
                end
                G.Position = followBase.Position

                -- v14.5.1: al caminar, la caja va descubriendo mapa nuevo.
                -- Se oculta a saltos de 8 st para no recorrer el mapa cada frame.
                if G.HideMap ~= false
                    and (not G._hidePivot or (followBase.Position - G._hidePivot).Magnitude >= GREEN_SCREEN_FOLLOW_STEP) then
                    UCam.hideGreenScreenMap(followBase, Vector3.new(width, height, depth))
                end
            end), "greenScreenFollow")
        end
    else
        -- El panel plano no oculta el mapa; si venimos de una caja, se restaura.
        UCam.restoreGreenScreenMap()

        local vertical = UCam.pickClearDirection(pivot, G.Vertical)
        G.Position = pivot

        if vertical == "Arriba" then
            G.Position = pivot + Vector3.new(0, G.VerticalOffset + G.Size.Y / 2, 0)
        elseif vertical == "Abajo" then
            G.Position = pivot + Vector3.new(0, -(G.VerticalOffset + G.Size.Y / 2), 0)
        elseif vertical == "Enfrente" then
            G.Position = pivot + Vector3.new(0, G.Size.Y / 2 - 2, G.Distance)
        else
            G.Position = pivot + Vector3.new(0, G.Size.Y / 2 - 2, -G.Distance)
        end

        -- v12.5: giro configurable para encuadrar la pantalla a la camara
        local cf = CFrame.new(G.Position) * CFrame.Angles(0, rot, 0)
        G.Part = addPart(cf, Vector3.new(G.Size.X, G.Size.Y, 1))
    end
end

-- ============================================================
-- ILUMINACION / CLIMA (mezclador local)
-- ============================================================
function UCam.applyLightingTweaks()
    if not UCam.LightingTweaks.Enabled then
        pcall(function()
            UCam.Lighting.ClockTime            = UCam.OriginalLighting.ClockTime
            UCam.Lighting.ExposureCompensation = UCam.OriginalLighting.ExposureCompensation
            UCam.Lighting.FogColor             = UCam.OriginalLighting.FogColor
            UCam.Lighting.FogEnd               = UCam.OriginalLighting.FogEnd
            UCam.Lighting.FogStart             = UCam.OriginalLighting.FogStart
            UCam.Lighting.OutdoorAmbient       = UCam.OriginalLighting.OutdoorAmbient
            UCam.Lighting.Ambient              = UCam.OriginalLighting.Ambient
            UCam.Lighting.Brightness           = UCam.OriginalLighting.Brightness
            -- v7: restaurar sombras y skybox
            UCam.Lighting.GlobalShadows        = UCam.OriginalLighting.GlobalShadows
            pcall(function()
                if UCam.OriginalLighting.ShadowSoftness ~= nil then
                    UCam.Lighting.ShadowSoftness = UCam.OriginalLighting.ShadowSoftness
                end
            end)
            UCam.destroyCustomSky()
        end)
        return
    end

    pcall(function()
        UCam.Lighting.ClockTime            = UCam.LightingTweaks.ClockTime
        UCam.Lighting.ExposureCompensation = UCam.LightingTweaks.ExposureCompensation
        UCam.Lighting.FogColor             = UCam.LightingTweaks.FogColor
        UCam.Lighting.FogEnd               = UCam.LightingTweaks.FogEnd
        UCam.Lighting.FogStart             = UCam.LightingTweaks.FogStart or 0
        UCam.Lighting.OutdoorAmbient       = UCam.LightingTweaks.OutdoorAmbient
        UCam.Lighting.Ambient              = UCam.LightingTweaks.Ambient
        UCam.Lighting.Brightness           = UCam.LightingTweaks.Brightness
        -- v7/v8 FIX: GlobalShadows es BOOLEAN (asignar un número como
        -- ShadowIntensity triggeraba warnings y sanity-checks anti-cheat).
        -- El slider de intensidad se mapea a ShadowSoftness (0..1).
        if UCam.LightingTweaks.ShadowsEnabled ~= nil then
            UCam.Lighting.GlobalShadows = UCam.LightingTweaks.ShadowsEnabled
            pcall(function()
                if UCam.LightingTweaks.ShadowsEnabled
                    and UCam.LightingTweaks.ShadowIntensity ~= nil then
                    UCam.Lighting.ShadowSoftness = UCam.clamp(UCam.LightingTweaks.ShadowIntensity, 0, 1)
                end
            end)
        end
        -- v7: skybox override
        UCam.applyCustomSky()
    end)
end

-- ============================================================
-- v7: SKYBOX OVERRIDE (instancia un Sky con asset o lo destruye)
-- ============================================================
function UCam.destroyCustomSky()
    local sky = UCam.Lighting:FindFirstChild("UCam_SkyOverride")
    if sky then pcall(function() sky:Destroy() end) end
end

function UCam.applyCustomSky()
    UCam.destroyCustomSky()
    local assetId = UCam.LightingTweaks.SkyboxAssetId
    if not assetId or assetId == "" or assetId == 0 then return end

    local sky = Instance.new("Sky")
    sky.Name = "UCam_SkyOverride"
    -- Aplicar el mismo asset a las 6 caras (típico de skyboxes completos de RBX)
    local ok = pcall(function()
        sky.SkyboxBk = ("rbxassetid://%d"):format(assetId)
        sky.SkyboxDn = ("rbxassetid://%d"):format(assetId)
        sky.SkyboxFt = ("rbxassetid://%d"):format(assetId)
        sky.SkyboxLf = ("rbxassetid://%d"):format(assetId)
        sky.SkyboxRt = ("rbxassetid://%d"):format(assetId)
        sky.SkyboxUp = ("rbxassetid://%d"):format(assetId)
    end)
    if ok then sky.Parent = UCam.Lighting end
end

-- ============================================================
-- COLOR HELPER: HEX -> Color3
-- Acepta "#RRGGBB", "RRGGBB", "#RGB" o "RGB". Case-insensitive.
-- Devuelve Color3 o nil si el string no es válido.
-- ============================================================
function UCam.hexToColor(hex)
    if type(hex) ~= "string" then return nil end
    local s = hex:match("^#?(%x+)$")
    if not s then return nil end
    local r, g, b
    if #s == 6 then
        r = tonumber(s:sub(1, 2), 16)
        g = tonumber(s:sub(3, 4), 16)
        b = tonumber(s:sub(5, 6), 16)
    elseif #s == 3 then
        r = tonumber(s:sub(1, 1), 16) * 17
        g = tonumber(s:sub(2, 2), 16) * 17
        b = tonumber(s:sub(3, 3), 16) * 17
    else
        return nil
    end
    if not (r and g and b) then return nil end
    return Color3.fromRGB(r, g, b)
end
