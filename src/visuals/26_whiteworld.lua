-- ============================================================
-- Universal Camera Pro v14.4 · visuals/26_whiteworld
-- "Mundo blanco": el entorno del mapa se ve blanco y los personajes
-- se ven como siluetas negras, al estilo de los edits de vacio blanco.
--
-- Es un cambio de aspecto LOCAL. Se pintan las instancias en tu cliente
-- (Color/Material/Reflectance, decals, texturas, particulas, luces y
-- colores de terreno) guardando un snapshot para restaurar al apagar.
-- No se envia nada al servidor.
--
-- Dos claves del acabado:
--   · Material Neon: el blanco y el negro salen planos, sin sombras ni
--     degradados, asi que el mapa se convierte en un vacio blanco y los
--     personajes en siluetas recortadas. Con plastico liso se verian los
--     volumenes y la luz del juego.
--   · El fondo infinito es una caja blanca de 2048 studs (tope del motor
--     por eje) hija de CurrentCamera, que es lo que la hace local: no se
--     replica. Los hijos de la camara no heredan su CFrame, asi que se
--     recentra cada RenderStepped y viaja contigo. Tapa el cielo y todo lo
--     que quede mas alla de ~1000 studs. La niebla de Roblox NO pinta el
--     skybox, por eso hace falta la caja.
--
-- Las estructuras que quieras conservar se marcan con clic: el izquierdo
-- las vuelve negras (silueta) y el derecho las devuelve a su aspecto
-- original. Los marcados se guardan tambien por ruta para recuperarse si
-- el streaming del mapa destruye y vuelve a crear el objeto.
--
-- Dependencias: core/00_config.lua, core/10_utils.lua.
-- Expone (UCam.*):
--   WhiteWorld (estado en 00_config),
--   whiteWorldStart, whiteWorldStop, whiteWorldRefresh, whiteWorldStatus,
--   whiteWorldApplyLighting, whiteWorldMark, whiteWorldUnmark,
--   whiteWorldPickTarget, whiteWorldResolveTarget, whiteWorldPick,
--   whiteWorldSetPickMode, getWhiteWorldMarksList, whiteWorldRemoveMark,
--   whiteWorldClearMarks
-- ============================================================
local UCam = _G.UCam
local W  = UCam.WhiteWorld
local CS = UCam.CharSilhouette

local FLAT_MATERIAL  = Enum.Material.Neon
local SKY_BOX_NAME   = "UCam_WhiteVoid"
local HOVER_BOX_NAME = "UCam_WhitePick"
local FLAT_SA_NAME   = "UCam_FlatSA"
local SKY_BOX_SIZE   = 2048
local PICK_DISTANCE  = 2000
local EFFECT_RECHECK = 1
local DETAIL_CLASSES = { "ParticleEmitter", "Beam", "Trail", "Fire", "Smoke", "Sparkles", "SurfaceGui", "BillboardGui", "Highlight" }
local LIGHT_FIELDS   = { "Ambient", "OutdoorAmbient", "Brightness", "GlobalShadows", "ShadowSoftness", "ExposureCompensation", "FogColor", "FogStart", "FogEnd" }
local PART_FIELDS    = { "Color", "Material", "Reflectance", "TextureID", "MaterialVariant", "UsePartColor" }
local ORDERED_PART_RESTORE = { "Material", "UsePartColor", "Color", "Reflectance", "MaterialVariant", "TextureID" }

-- ============================================================
-- SNAPSHOT / RESTAURACION (compartido por Mundo blanco y Siluetas)
-- ============================================================
local function saveOriginalsIn(snapshot, inst, fields)
    local record = snapshot[inst]
    if record then return record end
    record = {}
    for _, field in ipairs(fields) do
        local ok, value = pcall(function() return inst[field] end)
        if ok then record[field] = value end
    end
    snapshot[inst] = record
    return record
end

local function restoreInstanceFrom(snapshot, detachedSA, inst)
    local record = snapshot[inst]
    local restored = false
    if record then
        -- Material debe restaurarse ANTES que MaterialVariant (Neon rechaza
        -- variantes de otros materiales) y UsePartColor junto a Color.
        local handled = {}
        for _, field in ipairs(ORDERED_PART_RESTORE) do
            local value = record[field]
            if value ~= nil then
                pcall(function() inst[field] = value end)
                handled[field] = true
            end
        end
        for field, value in pairs(record) do
            if not handled[field] then
                pcall(function() inst[field] = value end)
            end
        end
        snapshot[inst] = nil
        restored = true
    end
    -- El SurfaceAppearance plano que se le inserta a los meshes con textura
    -- cocida se retira antes de re-enganchar el SurfaceAppearance original.
    if inst and inst:IsA("MeshPart") then
        local flat = inst:FindFirstChild(FLAT_SA_NAME)
        if flat then pcall(function() flat:Destroy() end) end
    end
    if detachedSA then
        if detachedSA[inst] ~= nil then
            local origParent = detachedSA[inst]
            detachedSA[inst] = nil
            if origParent and origParent.Parent then
                local flat = origParent:FindFirstChild(FLAT_SA_NAME)
                if flat then pcall(function() flat:Destroy() end) end
                pcall(function() inst.Parent = origParent end)
            end
            restored = true
        elseif inst and inst:IsA("MeshPart") then
            for sa, origParent in pairs(detachedSA) do
                if origParent == inst then
                    detachedSA[sa] = nil
                    pcall(function() sa.Parent = origParent end)
                    restored = true
                end
            end
        end
    end
    return restored
end

local function saveOriginals(inst, fields)
    return saveOriginalsIn(W._snapshot, inst, fields)
end

local function restoreInstance(inst)
    return restoreInstanceFrom(W._snapshot, W._detachedSA, inst)
end

local function isUCamName(name)
    return type(name) == "string" and name:sub(1, 4) == "UCam"
end

local function isCloneName(name)
    return type(name) == "string" and name:sub(1, 10) == "UCam_Clone"
end

--- Ruta completa de una instancia (Workspace.Ciudad.Edificio).
-- Se construye a mano: GetFullName no esta en todos los entornos y la
-- ruta es lo que permite recuperar un marcado tras el streaming.
local function instancePath(inst)
    local names = {}
    local node = inst
    while node and node.Parent do
        names[#names + 1] = node.Name
        node = node.Parent
    end
    local out = {}
    for i = #names, 1, -1 do out[#out + 1] = names[i] end
    return table.concat(out, ".")
end

-- ============================================================
-- CLASIFICACION: que le toca a cada instancia
-- ============================================================
local function refreshCharacters()
    local chars = setmetatable({}, { __mode = "k" })
    local mine = UCam.player and UCam.player.Character
    if mine then chars[mine] = "local" end
    for _, player in ipairs(UCam.Players:GetPlayers()) do
        if player ~= UCam.player and player.Character then
            chars[player.Character] = "other"
        end
    end
    W._characters = chars
    if CS then CS._characters = chars end
end

local function charSilhouetteOwnsModel(model)
    if not CS or not CS.Enabled or not model then return false end
    if isCloneName(model.Name) then
        return CS.IncludeClones == true
    end
    local mine = UCam.player and UCam.player.Character
    if model == mine then
        return CS.IncludeLocal == true
    end
    if not CS.IncludeOthers then return false end
    for _, player in ipairs(UCam.Players:GetPlayers()) do
        if player ~= UCam.player and player.Character == model then
            local targetName = CS.TargetPlayer
            if not targetName or targetName == "Todos" then return true end
            return player.Name == targetName
        end
    end
    return false
end

--- Devuelve "world" (blanco), "silhouette" (negro) o "skip" (no tocar).
-- Sube por la jerarquia: gana el marcado mas cercano, luego las reglas de
-- personajes y clones, y por defecto todo es mundo.
function UCam.whiteWorldResolveTarget(inst)
    local camera = workspace.CurrentCamera
    local node = inst
    while node and node ~= workspace do
        if node == W._box or node == camera then return "skip" end
        if isUCamName(node.Name) then
            -- Los clones son copias de jugadores: silueta como ellos.
            -- Props, marca de agua y pantalla de croma se quedan intactos.
            if isCloneName(node.Name) then
                if charSilhouetteOwnsModel(node) then return "skip" end
                return W.IncludeClones and "silhouette" or "skip"
            end
            return "skip"
        end
        local mark = W._marksByInst[node]
        if mark then
            return mark.mode == "Negro" and "silhouette" or "skip"
        end
        local kind = W._characters[node]
        if kind then
            if charSilhouetteOwnsModel(node) then return "skip" end
            if kind == "local" then return W.IncludeLocal and "silhouette" or "skip" end
            return W.IncludeOthers and "silhouette" or "skip"
        end
        node = node.Parent
    end
    return "world"
end

--- Decide si un decal es la cara de una silueta (para conservar los ojos).
local function isFace(decal)
    local name = tostring(decal.Name):lower()
    if name:find("face", 1, true) or name:find("cara", 1, true)
        or name:find("eye", 1, true) or name:find("ojo", 1, true)
        or name:find("pupil", 1, true) then
        return true
    end
    local holder = decal.Parent
    return holder ~= nil and holder.Name == "Head"
end

--- Las caras dinamicas (FaceControls) dibujan los ojos con el ColorMap del
-- SurfaceAppearance: borrarlo dejaria la cabeza lisa sin ojos.
local function isDynamicHeadFace(inst)
    local holder = inst.Parent
    if not holder then return false end
    if holder.Name == "Head" then return true end
    local ok, controls = pcall(function() return holder:FindFirstChildOfClass("FaceControls") end)
    return ok and controls ~= nil
end

--- En los modelos tipo Sonic/Knuckles/MetalSonic/Blaze los ojos pueden ser
-- partes sueltas (eye1, eye2, REye, LEye...) o un sub-modelo (eyes, pupils)
-- dentro del personaje. Se sube hasta el modelo raiz del personaje para no
-- confundir el nombre de usuario del jugador con una parte de ojo.
local function isEyeOrChild(inst)
    local node = inst
    while node and node ~= workspace do
        if W._characters[node] ~= nil or isUCamName(node.Name) then
            break
        end
        if node:IsA("Model") and node:FindFirstChildOfClass("Humanoid") then
            break
        end
        local name = tostring(node.Name):lower()
        if name:find("eye", 1, true) or name:find("ojo", 1, true)
            or name:find("pupil", 1, true) or name:find("iris", 1, true)
            or name:find("sclera", 1, true) or name:find("blink", 1, true) then
            return true
        end
        node = node.Parent
    end
    return false
end

local function setEnabled(inst, value, snapshot)
    local record = saveOriginalsIn(snapshot or W._snapshot, inst, { "Enabled" })
    if record.Enabled == value then return false end
    inst.Enabled = value
    return true
end

local function hideDecal(inst, snapshot)
    local record = saveOriginalsIn(snapshot or W._snapshot, inst, { "Transparency" })
    if record.Transparency == 1 then return false end
    inst.Transparency = 1
    return true
end

--- Los MeshPart suelen traer la textura cocida en el propio mesh (sin
-- SurfaceAppearance): en ese caso el motor ignora el Color y la parte
-- seguiria viendose con su aspecto original. Un SurfaceAppearance vacio
-- gana sobre la textura cocida y deja pintar con el color plano del modo.
local function ensureFlatSurface(part)
    if not part or not part:IsA("MeshPart") then return end
    local ok, meshId = pcall(function() return part.MeshId end)
    if not ok or not meshId or meshId == "" then
        -- Si tiene TextureID aunque MeshId no este expuesto, igualmente vale
        -- cubrirlo si no trae otro SurfaceAppearance.
        local okTex, texId = pcall(function() return part.TextureID end)
        if not okTex or not texId or texId == "" then return end
    end
    if part:FindFirstChildOfClass("SurfaceAppearance") then return end
    local sa = Instance.new("SurfaceAppearance")
    sa.Name = FLAT_SA_NAME
    sa.Parent = part
end

local function paintPartWith(snapshot, part, color, material, forceFlatSA)
    -- Las partes invisibles del juego (hitboxes, triggers) no se pintan:
    -- volverlas opacas revelaria geometria que el mapa esconde a proposito.
    if (part.Transparency or 0) >= 1 then return false end
    local record = saveOriginalsIn(snapshot, part, PART_FIELDS)
    -- En UnionOperation / IntersectOperation con UsePartColor = false, Roblox
    -- ignora part.Color hasta activar UsePartColor = true.
    if record.UsePartColor ~= nil and not record.UsePartColor then
        pcall(function() part.UsePartColor = true end)
    end
    part.Color = color
    if material then
        part.Material = material
    elseif record.Material then
        part.Material = record.Material
    end
    if record.Reflectance and record.Reflectance ~= 0 then part.Reflectance = 0 end
    -- El MaterialVariant pinta por encima del Color/Material normales y la
    -- textura del MeshPart por encima de todo: sin vaciarlos, la parte
    -- conserva el aspecto del mapa aunque Color diga blanco.
    if record.MaterialVariant and record.MaterialVariant ~= "" then
        pcall(function() part.MaterialVariant = "" end)
    end
    if record.TextureID and record.TextureID ~= "" then
        pcall(function() part.TextureID = "" end)
    end
    if forceFlatSA ~= false then
        ensureFlatSurface(part)
    end
    return true
end

local function paintPart(part, color)
    return paintPartWith(W._snapshot, part, color, FLAT_MATERIAL, true)
end

--- En clientes reales de Roblox, SurfaceAppearance.ColorMap es de solo lectura
-- (requiere permiso Plugin). Para quitar su textura sin lanzar error ni perder
-- el objeto, se desengancha temporalmente (Parent = nil) guardando una
-- referencia fuerte en detachedSA, y se inserta UCam_FlatSA en el MeshPart.
local function detachSurfaceAppearance(detachedSA, inst)
    if isUCamName(inst.Name) then return false end
    local parent = inst.Parent
    if not parent then return false end
    if detachedSA[inst] == nil then
        detachedSA[inst] = parent
    end
    pcall(function() inst.Parent = nil end)
    if parent:IsA("MeshPart") then
        ensureFlatSurface(parent)
    end
    return true
end

local function clearMeshTexturesIn(snapshot, detachedSA, inst)
    if inst:IsA("SurfaceAppearance") then
        return detachSurfaceAppearance(detachedSA, inst)
    end
    local record = saveOriginalsIn(snapshot, inst, { "TextureId", "VertexColor" })
    local changed = false
    if record.TextureId and record.TextureId ~= "" then
        pcall(function() inst.TextureId = "" end)
        changed = true
    end
    if record.VertexColor ~= nil then
        pcall(function() inst.VertexColor = Vector3.new(1, 1, 1) end)
    end
    return changed
end

-- La ropa dibuja su plantilla encima del color de la parte: si no se vacía,
-- la silueta negra seguiría mostrando la camisa y los pantalones del jugador.
local CLOTHING_FIELDS = { Shirt = "ShirtTemplate", Pants = "PantsTemplate", ShirtGraphic = "Graphic" }

local function clearClothingIn(snapshot, inst)
    local field = CLOTHING_FIELDS[inst.ClassName]
    if not field then return false end
    local record = saveOriginalsIn(snapshot, inst, { field })
    if not record[field] or record[field] == "" then return false end
    pcall(function() inst[field] = "" end)
    return true
end

local function hideNamesIn(snapshot, inst)
    local record = saveOriginalsIn(snapshot, inst, { "DisplayDistanceType", "HealthDisplayType" })
    local changed = false
    if record.DisplayDistanceType ~= Enum.HumanoidDisplayDistanceType.None then
        inst.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
        changed = true
    end
    if record.HealthDisplayType ~= Enum.HumanoidHealthDisplayType.AlwaysOff then
        inst.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
        changed = true
    end
    return changed
end

-- Declaradas antes de applyTo (que las usa) y definidas en su sección.
local paintTerrain
local setPostEffectState

--- Aplica el aspecto que corresponde a una instancia. Devuelve true si
-- escribio algo. Con "skip" devuelve la instancia a su estado original,
-- que es lo que necesita un marcado "Normal" sobre algo ya pintado.
local function applyTo(inst)
    if not inst or not inst.Parent then return false end
    local target = UCam.whiteWorldResolveTarget(inst)
    if target == "skip" then
        -- Si la instancia pertenece a Siluetas independientes, no tocarla.
        if CS and CS.Enabled then
            local node = inst
            while node and node ~= workspace do
                if charSilhouetteOwnsModel(node) then return false end
                node = node.Parent
            end
        end
        return restoreInstance(inst)
    end

    local color = (target == "silhouette") and W.SilhouetteColor or W.WorldColor

    -- Los ojos de los personajes (decal, malla o parte suelta) se conservan
    -- intactos con "Conservar la cara" para que se vean las pupilas.
    if target == "silhouette" and W.KeepFaces and isEyeOrChild(inst) then
        return restoreInstance(inst)
    end

    if inst:IsA("LightingEffect") or inst:IsA("Atmosphere") then
        if isUCamName(inst.Name) then return false end
        return setPostEffectState(inst, not W.FlatLight)
    end

    if inst:IsA("BasePart") then
        return paintPart(inst, color)
    end
    if inst:IsA("Decal") or inst:IsA("Texture") then
        if W.KeepFaces and target == "silhouette" and isFace(inst) then
            return restoreInstance(inst)
        end
        if not W.HideDetails then return restoreInstance(inst) end
        return hideDecal(inst)
    end
    if inst:IsA("SurfaceAppearance") or inst:IsA("SpecialMesh") then
        if W.KeepFaces and target == "silhouette" and inst:IsA("SurfaceAppearance")
            and isDynamicHeadFace(inst) then
            return restoreInstance(inst)
        end
        -- El ColorMap/TextureId es la pintura de la parte, no un "detalle":
        -- se retira siempre, si no el mapa seguiria con su color original
        -- aunque el Color diga blanco. "Ocultar detalles" solo gobierna
        -- decals, particulas y letreros.
        return clearMeshTexturesIn(W._snapshot, W._detachedSA, inst)
    end
    if CLOTHING_FIELDS[inst.ClassName] then
        -- La ropa dibuja su plantilla encima del cuerpo: una silueta negra
        -- con camisa visible no es silueta, asi que se vacia siempre.
        return clearClothingIn(W._snapshot, inst)
    end
    if inst:IsA("Humanoid") then
        if not W.HideNames then return restoreInstance(inst) end
        return hideNamesIn(W._snapshot, inst)
    end
    if inst:IsA("PointLight") or inst:IsA("SpotLight") or inst:IsA("SurfaceLight") then
        if not W.FlatLight then return restoreInstance(inst) end
        return setEnabled(inst, false)
    end
    for _, className in ipairs(DETAIL_CLASSES) do
        if inst:IsA(className) then
            if not W.HideDetails then return restoreInstance(inst) end
            return setEnabled(inst, false)
        end
    end
    if inst:IsA("Terrain") then
        return paintTerrain(color)
    end
    return false
end

-- ============================================================
-- TERRENO
-- ============================================================
-- SetMaterialColor lanza con Air y Water (no admiten color propio) y con
-- materiales que no son de terreno, asi que se prueba cada uno y se queda
-- solo con los que responden.
paintTerrain = function(color)
    local terrain = workspace.Terrain
    if not terrain then return false end

    local painted = false
    W._terrain = W._terrain or {}
    for _, item in ipairs(Enum.Material:GetEnumItems()) do
        if item.Name ~= "Air" and item.Name ~= "Water" then
            local ok = pcall(function()
                if W._terrain[item] == nil then
                    W._terrain[item] = terrain:GetMaterialColor(item)
                end
                terrain:SetMaterialColor(item, color)
            end)
            if ok then painted = true end
        end
    end
    pcall(function()
        if W._terrainWater == nil then W._terrainWater = terrain.WaterColor end
        terrain.WaterColor = color
    end)
    return painted
end

local function restoreTerrain()
    local terrain = workspace.Terrain
    if terrain and W._terrain then
        for item, original in pairs(W._terrain) do
            pcall(function() terrain:SetMaterialColor(item, original) end)
        end
    end
    if terrain and W._terrainWater ~= nil then
        pcall(function() terrain.WaterColor = W._terrainWater end)
    end
    W._terrain = nil
    W._terrainWater = nil
end

-- ============================================================
-- LUZ Y EFECTOS DEL JUEGO
-- ============================================================
-- Los efectos viven en W._postEffects (no en W._snapshot) porque el juego
-- puede agregarlos o moverlos en cualquier momento (mapa, calidad
-- grafica) y setPostEffects debe poder restaurarlos aunque ya no esten
-- donde los encontro.
function setPostEffectState(inst, enabled)
    if inst:IsA("LightingEffect") then
        if enabled then
            local original = W._postEffects[inst]
            if original == nil then return false end
            pcall(function() inst.Enabled = original end)
            W._postEffects[inst] = nil
            return true
        end
        if W._postEffects[inst] == nil then
            local ok, value = pcall(function() return inst.Enabled end)
            if not ok then return false end
            W._postEffects[inst] = value
        end
        pcall(function() inst.Enabled = false end)
        return true
    end
    if inst:IsA("Atmosphere") then
        if enabled then
            local original = W._postEffects[inst]
            if original == nil then return false end
            pcall(function() inst.Density = original end)
            W._postEffects[inst] = nil
            return true
        end
        if W._postEffects[inst] == nil then
            local ok, value = pcall(function() return inst.Density end)
            if not ok then return false end
            W._postEffects[inst] = value
        end
        pcall(function() inst.Density = 0 end)
        return true
    end
    return false
end

local function setPostEffects(enabled)
    local holders = { UCam.Lighting, workspace.CurrentCamera }
    for _, holder in ipairs(holders) do
        if holder then
            for _, child in ipairs(holder:GetChildren()) do
                if not isUCamName(child.Name) then
                    setPostEffectState(child, enabled)
                end
            end
        end
    end
end

local function applyLighting()
    if not W._lightSnapshot then
        local snapshot = {}
        for _, field in ipairs(LIGHT_FIELDS) do
            local ok, value = pcall(function() return UCam.Lighting[field] end)
            if ok then snapshot[field] = value end
        end
        W._lightSnapshot = snapshot
    end

    local lighting = UCam.Lighting
    local snapshot = W._lightSnapshot
    if W.FlatLight then
        pcall(function()
            lighting.Ambient        = Color3.new(1, 1, 1)
            lighting.OutdoorAmbient = Color3.new(1, 1, 1)
            lighting.Brightness     = 2
            lighting.GlobalShadows  = false
            lighting.ExposureCompensation = 0
        end)
        setPostEffects(false)
    else
        -- Con la luz plana apagada vuelve la luz del juego: el blanco y el
        -- negro siguen siendo Neon (no les afecta), pero el mapa marcado
        -- "Normal" se ve con su iluminacion original.
        pcall(function()
            lighting.Ambient        = snapshot.Ambient
            lighting.OutdoorAmbient = snapshot.OutdoorAmbient
            lighting.Brightness     = snapshot.Brightness
            lighting.GlobalShadows  = snapshot.GlobalShadows
            lighting.ExposureCompensation = snapshot.ExposureCompensation
        end)
        setPostEffects(true)
    end
    -- La niebla blanca tapa los bordes del mapa; con 0 se deja la del juego.
    pcall(function()
        if W.FogDistance > 0 then
            lighting.FogColor = W.WorldColor
            lighting.FogStart = 0
            lighting.FogEnd   = W.FogDistance
        else
            lighting.FogColor = snapshot.FogColor
            lighting.FogStart = snapshot.FogStart
            lighting.FogEnd   = snapshot.FogEnd
        end
    end)
end

local function restoreLighting()
    setPostEffects(true)
    local snapshot = W._lightSnapshot
    if not snapshot then return end
    for field, value in pairs(snapshot) do
        pcall(function() UCam.Lighting[field] = value end)
    end
    W._lightSnapshot = nil
end

-- ============================================================
-- FONDO BLANCO INFINITO
-- ============================================================
local function destroySkyBox()
    if W._box then
        pcall(function() W._box:Destroy() end)
        W._box = nil
    end
end

local function ensureSkyBox()
    if not W.Sky then
        destroySkyBox()
        return
    end
    local camera = workspace.CurrentCamera
    if not camera then return end

    local box = W._box
    if not box or not box.Parent then
        box = Instance.new("Part")
        box.Name        = SKY_BOX_NAME
        box.Anchored    = true
        box.Massless    = true
        box.CanCollide  = false
        box.CanQuery    = false
        box.CanTouch    = false
        box.CastShadow  = false
        box.Transparency = 0
        box.Material    = FLAT_MATERIAL
        box.Size        = Vector3.new(SKY_BOX_SIZE, SKY_BOX_SIZE, SKY_BOX_SIZE)
        W._box = box
    end
    box.Color = W.WorldColor
    -- Hija de la camara para que solo exista en tu cliente. Ojo: los hijos de
    -- la camara NO heredan su transform, asi que RenderStepped la recentra
    -- cada frame (conexion "WhiteWorld:Hover").
    box.CFrame = CFrame.new(camera.CFrame.Position)
    box.Parent = camera
end

-- ============================================================
-- BARRIDOS POR LOTES
-- ============================================================
-- Un mapa grande tiene decenas de miles de instancias: pintarlas de golpe
-- congela el cliente. Se hacen por lotes cediendo el hilo cada BatchSize,
-- y un token permite abortar si el usuario apaga el modo a mitad.
local function runSweep(list)
    local token = W._token
    local painted = 0
    for i = 1, #list do
        if token ~= W._token then return painted, true end
        if applyTo(list[i]) then painted = painted + 1 end
        if i % W.BatchSize == 0 then
            W._painted = painted
            task.wait()
            if token ~= W._token then return painted, true end
        end
    end
    return painted, false
end

local function pump()
    if W._sweeping then return end
    local job = table.remove(W._queue, 1)
    if not job then return end
    W._sweeping = true
    task.spawn(function()
        local ok, err = pcall(job)
        W._sweeping = false
        if not ok then warn("[UCam] Mundo blanco: barrido fallo: " .. tostring(err)) end
        pump()
    end)
end

local function enqueue(job)
    table.insert(W._queue, job)
    pump()
end

local function shouldRestoreDetachedWW(sa, origParent)
    local target = UCam.whiteWorldResolveTarget(origParent)
    if target == "skip" then return true end
    if target == "silhouette" and W.KeepFaces and (isEyeOrChild(origParent) or isDynamicHeadFace(sa)) then
        return true
    end
    return false
end

local function reattachWWDetached(root)
    if not W._detachedSA then return end
    local toRestore = {}
    for sa, origParent in pairs(W._detachedSA) do
        if origParent and origParent.Parent then
            local matchRoot = (root == nil) or (origParent == root) or origParent:IsDescendantOf(root)
            if matchRoot and shouldRestoreDetachedWW(sa, origParent) then
                toRestore[#toRestore + 1] = sa
            end
        end
    end
    for _, sa in ipairs(toRestore) do
        restoreInstanceFrom(W._snapshot, W._detachedSA, sa)
    end
end

local function enqueueSubtree(root)
    enqueue(function()
        if not W.Enabled or not root.Parent then return end
        reattachWWDetached(root)
        local list = { root }
        for _, desc in ipairs(root:GetDescendants()) do list[#list + 1] = desc end
        runSweep(list)
    end)
end

--- Vuelve a pintar todo el mapa (por si el juego cambio colores o porque
-- el streaming cargo otra zona).
function UCam.whiteWorldRefresh()
    if not W.Enabled then return false end
    refreshCharacters()
    applyLighting()
    ensureSkyBox()
    enqueue(function()
        reattachWWDetached(nil)
        local list = workspace:GetDescendants()
        W._total = #list
        local painted = runSweep(list)
        W._painted = painted
    end)
    return true
end

-- ============================================================
-- MARCADOS (estructuras que se conservan)
-- ============================================================
local function pruneMarks()
    for _, mark in ipairs(W.Marks) do
        if mark.inst and not mark.inst.Parent then
            W._marksByInst[mark.inst] = nil
            mark.inst = nil
        end
    end
end

--- La pestaña Estudio refresca su lista de marcados con este gancho: los
--- cambios llegan desde el clic en el mundo, no desde la propia lista.
local function marksChanged()
    if type(W._onMarksChanged) == "function" then
        pcall(W._onMarksChanged)
    end
end

--- Si el streaming destruyo un objeto marcado, se vuelve a atar en cuanto
--- aparece otro con la misma ruta.
local function rebindOrphanMarks(inst)
    if #W.Marks == 0 or not inst:IsA("Model") then return end
    pruneMarks()
    local path = instancePath(inst)
    for _, mark in ipairs(W.Marks) do
        if not mark.inst and mark.path == path then
            mark.inst = inst
            W._marksByInst[inst] = mark
            return mark
        end
    end
    return nil
end

--- Objeto que recibe el clic segun el alcance elegido.
function UCam.whiteWorldPickTarget(inst, scope)
    if not inst then return nil end
    if scope == "Solo la parte" then return inst end
    local firstModel, rootModel = nil, nil
    local node = inst
    while node and node ~= workspace do
        if node:IsA("Model") then
            if not firstModel then firstModel = node end
            rootModel = node
        end
        node = node.Parent
    end
    if scope == "Modelo raiz" then return rootModel or firstModel or inst end
    return firstModel or inst
end

--- Marca un objeto. "Negro" lo vuelve silueta, "Normal" lo deja como está
--- y nil quita el marcado. Volver a marcar con el mismo modo lo deshace.
function UCam.whiteWorldMark(inst, mode)
    if not inst or not inst.Parent then return false, "Objeto invalido." end
    mode = mode or "Negro"
    if mode ~= "Negro" and mode ~= "Normal" then mode = "Negro" end

    local record = W._marksByInst[inst]
    if record and record.mode == mode then
        return UCam.whiteWorldUnmark(inst)
    end

    if record then
        record.mode = mode
    else
        record = { inst = inst, path = instancePath(inst), mode = mode, label = inst.Name }
        table.insert(W.Marks, record)
        W._marksByInst[inst] = record
    end
    if W.Enabled then enqueueSubtree(inst) end
    marksChanged()
    return true, record.label
end

function UCam.whiteWorldUnmark(inst)
    local record = W._marksByInst[inst]
    if not record then return false, "Ese objeto no esta marcado." end
    W._marksByInst[inst] = nil
    for i, mark in ipairs(W.Marks) do
        if mark == record then
            table.remove(W.Marks, i)
            break
        end
    end
    if W.Enabled and inst.Parent then enqueueSubtree(inst) end
    marksChanged()
    return true, record.label
end

function UCam.whiteWorldRemoveMark(index)
    local mark = W.Marks[tonumber(index) or 0]
    if not mark then return false, "No hay marcado en esa posicion." end
    if mark.inst then return UCam.whiteWorldUnmark(mark.inst) end
    for i, candidate in ipairs(W.Marks) do
        if candidate == mark then
            table.remove(W.Marks, i)
            break
        end
    end
    marksChanged()
    return true, mark.label
end

function UCam.whiteWorldClearMarks()
    local marks = W.Marks
    W.Marks = {}
    table.clear(W._marksByInst)
    if W.Enabled then
        for _, mark in ipairs(marks) do
            if mark.inst and mark.inst.Parent then enqueueSubtree(mark.inst) end
        end
    end
    marksChanged()
    return #marks
end

function UCam.getWhiteWorldMarksList()
    pruneMarks()
    local out = {}
    for i, mark in ipairs(W.Marks) do
        out[i] = ("%d. %s · %s"):format(i, mark.label or "?", mark.mode)
    end
    if #out == 0 then out[1] = "(ninguno)" end
    return out
end

-- ============================================================
-- SELECCION CON CLIC
-- ============================================================
local function raycastFromCursor()
    local camera = workspace.CurrentCamera
    if not camera then return nil end

    local origin, direction
    local mouse = UCam.player and UCam.player.GetMouse and UCam.player:GetMouse()
    if mouse and mouse.UnitRay then
        origin, direction = mouse.UnitRay.Origin, mouse.UnitRay.Direction
    else
        local loc = UCam.UserInputService:GetMouseLocation()
        local ray = camera:ViewportPointToRay(loc.X, loc.Y)
        origin, direction = ray.Origin, ray.Direction
    end

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.IgnoreWater = true
    -- Los mapas estan llenos de partes invisibles (hitboxes, triggers,
    -- zonas): si el rayo se detiene en la primera, el clic "marca" algo
    -- que no se ve y parece que la estructura no se detecta. Se vuelve a
    -- lanzar excluyendo cada golpe invisible hasta dar con geometria real.
    local filter = { camera }
    params.FilterDescendantsInstances = filter
    for _ = 1, 8 do
        local result = workspace:Raycast(origin, direction * PICK_DISTANCE, params)
        if not result or not result.Instance then return nil end
        local hit = result.Instance
        local transparency
        if hit:IsA("BasePart") then
            transparency = hit.Transparency
        elseif hit:IsA("Terrain") then
            return result
        end
        if not transparency or transparency < 1 then return result end
        table.insert(filter, hit)
        params.FilterDescendantsInstances = filter
    end
    return nil
end

function UCam.whiteWorldPick(mode)
    local result = raycastFromCursor()
    if not result or not result.Instance then
        return false, "No hay nada donde apuntas."
    end
    local target = UCam.whiteWorldPickTarget(result.Instance, W.PickScope)
    if not target then return false, "No hay nada donde apuntas." end
    return UCam.whiteWorldMark(target, mode)
end

local function destroyHoverBox()
    if W._hoverBox then
        pcall(function() W._hoverBox:Destroy() end)
        W._hoverBox = nil
    end
    W._hoverTarget = nil
end

--- Caja de seleccion sobre lo que estas apuntando, para ver que se va a
--- marcar antes de hacer clic.
local function updateHoverBox()
    if not W.PickMode then
        destroyHoverBox()
        return
    end
    local result = raycastFromCursor()
    local target = result and UCam.whiteWorldPickTarget(result.Instance, W.PickScope) or nil
    if target == W._hoverTarget then return end
    W._hoverTarget = target
    if not target then
        destroyHoverBox()
        return
    end

    local box = W._hoverBox
    if not box or not box.Parent then
        box = Instance.new("SelectionBox")
        box.Name = HOVER_BOX_NAME
        box.LineThickness = 0.05
        box.SurfaceTransparency = 1
        W._hoverBox = box
    end
    local mark = W._marksByInst[target]
    if mark then
        box.Color3 = mark.mode == "Negro" and Color3.fromRGB(255, 90, 60) or Color3.fromRGB(60, 200, 255)
    else
        box.Color3 = Color3.fromRGB(255, 170, 0)
    end
    box.Adornee = target
    -- En workspace y no en la camara: CurrentCamera se reemplaza al
    -- respawnear y la caja moriria con el.
    box.Parent = workspace
end

function UCam.whiteWorldSetPickMode(enabled)
    W.PickMode = enabled == true
    if not W.PickMode then destroyHoverBox() end
    return W.PickMode
end

-- ============================================================
-- API
-- ============================================================
function UCam.whiteWorldStart()
    if W.Enabled then
        UCam.whiteWorldRefresh()
        return true
    end
    -- Si se apago hace un instante, la restauracion puede seguir en marcha.
    local waited = 0
    while W._restoring and waited < 5 do
        task.wait(0.05)
        waited = waited + 0.05
    end

    W.Enabled = true
    refreshCharacters()
    applyLighting()
    ensureSkyBox()
    UCam.notify("Estudio", "Pintando el mapa en blanco…", 3)
    enqueue(function()
        local list = workspace:GetDescendants()
        W._total = #list
        local painted, aborted = runSweep(list)
        W._painted = painted
        if not aborted then
            UCam.notify("Estudio",
                ("Mundo blanco activo: %d instancias pintadas de %d."):format(painted, #list),
                5, { important = true })
        end
    end)
    return true
end

function UCam.whiteWorldStop()
    local wasEnabled = W.Enabled
    W.Enabled = false
    W.PickMode = false
    destroyHoverBox()
    destroySkyBox()
    if not wasEnabled and next(W._snapshot) == nil and next(W._detachedSA) == nil then
        return false
    end

    W._token = W._token + 1
    table.clear(W._queue)
    W._restoring = true

    -- Copiar las claves ANTES de ceder con task.wait(): borrar claves de una
    -- tabla debil mientras se itera con pairs() + GC corta el bucle en 400
    -- items y deja el resto del mapa blanco.
    local keys = {}
    for inst in pairs(W._snapshot) do
        keys[#keys + 1] = inst
    end
    local saKeys = {}
    if W._detachedSA then
        for sa in pairs(W._detachedSA) do
            saKeys[#saKeys + 1] = sa
        end
    end

    task.spawn(function()
        local count = 0
        local ok, err = pcall(function()
            local step = 0
            for i = 1, #saKeys do
                if restoreInstance(saKeys[i]) then
                    count = count + 1
                end
                step = step + 1
                if step >= W.BatchSize then
                    step = 0
                    task.wait()
                end
            end
            for i = 1, #keys do
                if restoreInstance(keys[i]) then
                    count = count + 1
                end
                step = step + 1
                if step >= W.BatchSize then
                    step = 0
                    task.wait()
                end
            end
            restoreTerrain()
            restoreLighting()
        end)
        W._painted = 0
        W._restoring = false
        if not ok then
            warn("[UCam] Mundo blanco: restauracion fallo: " .. tostring(err))
        end
        if CS and CS.Enabled and UCam.charSilhouetteRefresh then
            pcall(UCam.charSilhouetteRefresh)
        end
        UCam.notify("Estudio", ("Mapa restaurado (%d instancias)."):format(count), 4)
    end)
    return true
end

--- Reaplica luz y fondo sin repintar el mapa (niebla, fondo infinito).
function UCam.whiteWorldApplyLighting()
    if not W.Enabled then return false end
    applyLighting()
    ensureSkyBox()
    return true
end

function UCam.whiteWorldStatus()
    pruneMarks()
    return {
        enabled  = W.Enabled,
        painted  = W._painted,
        total    = W._total,
        marks    = #W.Marks,
        busy     = W._sweeping or W._restoring,
        pickMode = W.PickMode,
    }
end

-- ============================================================
-- v14.6: SILUETAS DE PERSONAJES INDEPENDIENTES
-- ============================================================
local function charSilhouetteFindOwnerModel(inst)
    local node = inst
    while node and node ~= workspace do
        if isCloneName(node.Name) then return node end
        if W._characters[node] ~= nil then return node end
        node = node.Parent
    end
    return nil
end

local function charSilhouetteShouldKeepSA(sa, origParent)
    local owner = charSilhouetteFindOwnerModel(origParent)
    if not owner or not charSilhouetteOwnsModel(owner) then return true end
    if CS.KeepFaces and (isEyeOrChild(origParent) or isDynamicHeadFace(sa)) then
        return true
    end
    return false
end

local function charSilhouetteRestoreInst(inst)
    return restoreInstanceFrom(CS._snapshot, CS._detachedSA, inst)
end

local function charSilhouetteApplyInst(inst)
    if not inst or not inst.Parent then return false end
    if isUCamName(inst.Name) and not isCloneName(inst.Name) then return false end

    local owner = charSilhouetteFindOwnerModel(inst)
    if not owner or not charSilhouetteOwnsModel(owner) then
        return charSilhouetteRestoreInst(inst)
    end

    if CS.KeepFaces and isEyeOrChild(inst) then
        return charSilhouetteRestoreInst(inst)
    end

    if inst:IsA("BasePart") then
        local mat = CS.Flat and FLAT_MATERIAL or nil
        return paintPartWith(CS._snapshot, inst, CS.Color, mat, true)
    end
    if inst:IsA("Decal") or inst:IsA("Texture") then
        if CS.KeepFaces and isFace(inst) then
            return charSilhouetteRestoreInst(inst)
        end
        return hideDecal(inst, CS._snapshot)
    end
    if inst:IsA("SurfaceAppearance") or inst:IsA("SpecialMesh") then
        if CS.KeepFaces and inst:IsA("SurfaceAppearance") and isDynamicHeadFace(inst) then
            return charSilhouetteRestoreInst(inst)
        end
        return clearMeshTexturesIn(CS._snapshot, CS._detachedSA, inst)
    end
    if CLOTHING_FIELDS[inst.ClassName] then
        return clearClothingIn(CS._snapshot, inst)
    end
    if inst:IsA("Humanoid") then
        if not CS.HideNames then return charSilhouetteRestoreInst(inst) end
        return hideNamesIn(CS._snapshot, inst)
    end
    return false
end

local function collectTargetModels()
    local models = {}
    local seen = {}
    local function addModel(m)
        if m and m.Parent and not seen[m] then
            seen[m] = true
            models[#models + 1] = m
        end
    end
    if UCam.player and UCam.player.Character then
        addModel(UCam.player.Character)
    end
    for _, player in ipairs(UCam.Players:GetPlayers()) do
        if player.Character then addModel(player.Character) end
    end
    for _, inst in ipairs(workspace:GetDescendants()) do
        if inst:IsA("Model") and isCloneName(inst.Name) then
            addModel(inst)
        end
    end
    return models
end

local function releaseWhiteWorldOwnedChars()
    if not W.Enabled then return end
    for _, model in ipairs(collectTargetModels()) do
        if charSilhouetteOwnsModel(model) then
            local items = { model }
            for _, d in ipairs(model:GetDescendants()) do items[#items + 1] = d end
            for _, item in ipairs(items) do
                restoreInstance(item)
            end
            for sa, origParent in pairs(W._detachedSA) do
                if origParent == model or (origParent and origParent:IsDescendantOf(model)) then
                    restoreInstance(sa)
                end
            end
        end
    end
end

local function charSilhouetteRestoreAll()
    local saKeys = {}
    for sa in pairs(CS._detachedSA) do
        saKeys[#saKeys + 1] = sa
    end
    for i = 1, #saKeys do
        charSilhouetteRestoreInst(saKeys[i])
    end

    local keys = {}
    for inst in pairs(CS._snapshot) do
        keys[#keys + 1] = inst
    end
    for i = 1, #keys do
        charSilhouetteRestoreInst(keys[i])
    end
end

function UCam.getCharSilhouettePlayerList()
    local names = {}
    for _, player in ipairs(UCam.Players:GetPlayers()) do
        if player ~= UCam.player and player.Name then
            names[#names + 1] = player.Name
        end
    end
    table.sort(names)
    table.insert(names, 1, "Todos")
    return names
end

local function notifyCSPlayersChanged()
    if type(CS._onPlayersChanged) == "function" then
        pcall(CS._onPlayersChanged)
    end
end

function UCam.charSilhouetteRefresh()
    if not CS or not CS.Enabled then return false end
    refreshCharacters()

    -- Si Mundo blanco tambien esta activo, soltar primero los personajes que
    -- ahora controla Siluetas para capturar sus propiedades reales.
    releaseWhiteWorldOwnedChars()

    -- Re-enganchar SurfaceAppearance que ahora deban conservarse (ej. KeepFaces = true
    -- o jugador desmarcado).
    local reattach = {}
    for sa, origParent in pairs(CS._detachedSA) do
        if not origParent or not origParent.Parent or charSilhouetteShouldKeepSA(sa, origParent) then
            reattach[#reattach + 1] = sa
        end
    end
    for _, sa in ipairs(reattach) do
        charSilhouetteRestoreInst(sa)
    end

    -- Restaurar instancias previamente pintadas cuyo dueño ya no aplica.
    local stale = {}
    for inst in pairs(CS._snapshot) do
        local owner = charSilhouetteFindOwnerModel(inst)
        if not owner or not charSilhouetteOwnsModel(owner) then
            stale[#stale + 1] = inst
        end
    end
    for _, inst in ipairs(stale) do
        charSilhouetteRestoreInst(inst)
    end

    -- Pintar todos los personajes/clones seleccionados.
    local painted = 0
    for _, model in ipairs(collectTargetModels()) do
        if charSilhouetteOwnsModel(model) then
            if charSilhouetteApplyInst(model) then painted = painted + 1 end
            for _, desc in ipairs(model:GetDescendants()) do
                if charSilhouetteApplyInst(desc) then painted = painted + 1 end
            end
        end
    end

    -- Si Mundo blanco esta activo y algun personaje dejo de pertenecer a CS,
    -- devolverlo al barrido de Mundo blanco.
    if W.Enabled then
        for _, model in ipairs(collectTargetModels()) do
            if not charSilhouetteOwnsModel(model) then
                enqueueSubtree(model)
            end
        end
    end
    return true, painted
end

function UCam.charSilhouetteStart()
    CS.Enabled = true
    UCam.charSilhouetteRefresh()
    return true
end

function UCam.charSilhouetteStop()
    local hadWork = CS.Enabled or next(CS._snapshot) ~= nil or next(CS._detachedSA) ~= nil
    if not hadWork then return false end
    CS.Enabled = false
    charSilhouetteRestoreAll()
    if W.Enabled then
        for _, model in ipairs(collectTargetModels()) do
            enqueueSubtree(model)
        end
    end
    return true
end

function UCam.charSilhouetteStatus()
    local count = 0
    for _ in pairs(CS._snapshot) do count = count + 1 end
    return {
        enabled = CS.Enabled,
        painted = count,
    }
end

-- ============================================================
-- CONEXIONES
-- ============================================================
local playerConns = {}
local function hookPlayer(player)
    if playerConns[player] then return end
    playerConns[player] = UCam.trackConnection(
        player.CharacterAdded:Connect(function()
            refreshCharacters()
            if W.Enabled or (CS and CS.Enabled) then
                -- El rig llega por piezas: se repinta cuando ya está armado.
                task.delay(0.3, function()
                    local char = player.Character
                    if not char then return end
                    if CS and CS.Enabled then
                        refreshCharacters()
                        if charSilhouetteOwnsModel(char) then
                            for _, desc in ipairs(char:GetDescendants()) do
                                charSilhouetteApplyInst(desc)
                            end
                        end
                    end
                    if W.Enabled then enqueueSubtree(char) end
                end)
            end
        end),
        "WhiteWorld:CharacterAdded"
    )
end

for _, player in ipairs(UCam.Players:GetPlayers()) do hookPlayer(player) end

UCam.trackConnection(
    UCam.Players.PlayerAdded:Connect(function(player)
        hookPlayer(player)
        refreshCharacters()
        notifyCSPlayersChanged()
    end),
    "WhiteWorld:PlayerAdded"
)

if UCam.Players.PlayerRemoving then
    UCam.trackConnection(
        UCam.Players.PlayerRemoving:Connect(function(player)
            -- v14.18: al irse un jugador se suelta su CharacterAdded; antes
            -- quedaba en el registry con el modelo viejo retenido.
            local conn = playerConns[player]
            if conn then
                playerConns[player] = nil
                if UCam.untrackConnection then
                    pcall(UCam.untrackConnection, conn)
                else
                    pcall(function() conn:Disconnect() end)
                end
            end
            refreshCharacters()
            notifyCSPlayersChanged()
        end),
        "WhiteWorld:PlayerRemoving"
    )
end

-- Lo que entra por streaming o aparece durante la partida se pinta al vuelo.
UCam.trackConnection(
    workspace.DescendantAdded:Connect(function(inst)
        if CS and CS.Enabled then
            local owner = charSilhouetteFindOwnerModel(inst)
            if owner and charSilhouetteOwnsModel(owner) then
                charSilhouetteApplyInst(inst)
                return
            end
        end
        if not W.Enabled then return end
        if rebindOrphanMarks(inst) then
            enqueueSubtree(inst)
            return
        end
        applyTo(inst)
    end),
    "WhiteWorld:DescendantAdded"
)

-- La caja del fondo cuelga de CurrentCamera; si el juego la reemplaza
-- (respawn, cinemática propia) hay que volver a colgarla.
UCam.trackConnection(
    workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
        if W.Enabled then ensureSkyBox() end
    end),
    "WhiteWorld:CameraChanged"
)

UCam.trackConnection(
    UCam.UserInputService.InputBegan:Connect(function(input, processed)
        if not W.PickMode or processed then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            local ok, info = UCam.whiteWorldPick("Negro")
            if ok then
                UCam.notify("Estudio", ("%s marcado en negro."):format(info), 3)
            else
                UCam.notify("Estudio", tostring(info), 3)
            end
        elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
            local ok, info = UCam.whiteWorldPick("Normal")
            if ok then
                UCam.notify("Estudio", ("%s con su aspecto normal."):format(info), 3)
            end
        end
    end),
    "WhiteWorld:Pick"
)

-- El juego agrega o reactiva efectos al cambiar de mapa o de calidad
-- grafica (Atmosphere, Bloom, blur...): con la luz plana activa se vuelven
-- a apagar cada tanto sin esperar a que el usuario toque nada.
local lastEffectCheck = 0
UCam.trackConnection(
    UCam.RunService.RenderStepped:Connect(function()
        -- La caja del fondo no sigue sola a la camara (los hijos de la camara
        -- no heredan su CFrame): se recentra aqui, una escritura por frame.
        if W.Enabled and W.Sky and W._box then
            local camera = workspace.CurrentCamera
            if camera then
                W._box.CFrame = CFrame.new(camera.CFrame.Position)
            end
        end
        if W.Enabled and W.FlatLight then
            local now = os.clock()
            if now - lastEffectCheck >= EFFECT_RECHECK then
                lastEffectCheck = now
                setPostEffects(false)
            end
        end
        if not W.PickMode then return end
        updateHoverBox()
    end),
    "WhiteWorld:Hover"
)

-- Los efectos del juego cuelgan de Lighting (no del workspace): sin esta
-- conexion, un Atmosphere o Bloom movido ahi a mitad de partida se colaria.
UCam.trackConnection(
    UCam.Lighting.DescendantAdded:Connect(function(inst)
        if not W.Enabled then return end
        applyTo(inst)
    end),
    "WhiteWorld:LightingAdded"
)
