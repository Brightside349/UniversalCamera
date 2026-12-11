-- ============================================================
-- Universal Camera Pro v7 · 32_bodycolor
-- Sistema Avanzado de Coloreo de Cuerpo: coloreo por partes,
-- transparencia por partes, materiales por partes, presets,
-- aplicación a otros jugadores (local).
--
-- Dependencias: 00_config, 10_utils
-- Exposes (UCam.*):
--   initBodyColor, applyBodyColorToPart, applyPreset,
--   applyBodyColorToPlayer, restoreBodyColor, restorePlayerBodyColor,
--   updateBodyColor, stopBodyColor
-- ============================================================
local UCam = _G.UCam

-- ============================================================
-- PART NAME MAPPING
-- ============================================================
local PART_MAP = {
    ["Cabeza"]      = "Head",
    ["Torso"]       = {"Torso", "UpperTorso", "LowerTorso"}, -- R15 compatibility
    ["Brazo Izq."]  = {"Left Arm", "LeftUpperArm", "LeftLowerArm", "LeftHand"},
    ["Brazo Der."]  = {"Right Arm", "RightUpperArm", "RightLowerArm", "RightHand"},
    ["Pierna Izq."] = {"Left Leg", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot"},
    ["Pierna Der."] = {"Right Leg", "RightUpperLeg", "RightLowerLeg", "RightFoot"},
}

-- ============================================================
-- PRESET DEFINITIONS
-- ============================================================
local PRESETS = {
    ["Robot"] = {
        Material = "Metal",
        Color = Color3.fromRGB(180, 180, 190),
        AllParts = true,
    },
    ["Fantasma"] = {
        Material = "Glass",
        Color = Color3.fromRGB(240, 240, 255),
        Transparency = 0.7,
        AllParts = true,
    },
    ["Demonio"] = {
        Material = "Neon",
        Color = Color3.fromRGB(180, 0, 0),
        AllParts = true,
    },
    ["Dorado"] = {
        Material = "Marble",
        Color = Color3.fromRGB(255, 215, 0),
        AllParts = true,
    },
    -- v14.10: rosa plano para rigs EXE. El color se multiplica con la
    -- textura de las pocas partes que la traen (ojos, detalles).
    ["Rosa"] = {
        Material = "SmoothPlastic",
        Color = Color3.fromRGB(255, 105, 180),
        AllParts = true,
    },
    ["Invisible"] = {
        Transparency = 1.0,
        AllParts = true,
    },
    ["Glitch"] = {
        -- Applied procedurally in applyPreset
        RandomColors = true,
        RandomTransparency = true,
        AllParts = true,
    },
}

-- ============================================================
-- HELPERS
-- ============================================================

--- v12.7: un objetivo de "Cuerpo" puede ser un Player (su personaje) o un
-- clon local (una tabla con .model). Devuelve el modelo sobre el que pintar.
local function targetCharacter(target)
    if not target then return nil end
    if type(target) == "table" then
        local model = target.model
        if model and model.Parent then return model end
        return nil
    end
    return target.Character
end

-- v14.10: logs de la pestaña Cuerpo. Sirven para ver cuantas partes se
-- pintan de verdad y si el rig usa nombres R6/R15 o no (los EXE no los usan).
local LOG = "[UCam Cuerpo]"
local function log(fmt, ...)
    print(LOG .. " " .. string.format(fmt, ...))
end

--- Todas las partes visibles del rig (sin la raiz).
local function allBodyParts(character)
    local parts = {}
    for _, part in ipairs(character:GetDescendants()) do
        if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
            table.insert(parts, part)
        end
    end
    return parts
end

--- Primer hueso llamado Head del rig (los EXE usan huesos).
local function headBone(character)
    for _, desc in ipairs(character:GetDescendants()) do
        if desc:IsA("Bone") and desc.Name:lower() == "head" then
            return desc
        end
    end
    return nil
end

--- Cabeza del rig: por nombre R6/R15, por hueso Head o por la parte mas alta.
local function headPart(character)
    local byName = character:FindFirstChild("Head", true)
    if byName and byName:IsA("BasePart") then return byName end

    local bone = headBone(character)
    if bone then
        local node = bone.Parent
        while node and node ~= character do
            if node:IsA("BasePart") then return node end
            node = node.Parent
        end
    end

    local highest = nil
    for _, part in ipairs(character:GetDescendants()) do
        if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
            if not highest or part.Position.Y > highest.Position.Y then
                highest = part
            end
        end
    end
    return highest
end

--- Nombre legible del objetivo (jugador o "Clon 03 · Nombre").
function UCam.bodyTargetName(target)
    if not target then return "?" end
    if type(target) == "table" then
        local index = 0
        local items = (UCam.Clones and UCam.Clones.Items) or {}
        for i, clone in ipairs(items) do
            if clone == target then
                index = i
                break
            end
        end
        local sourceName = target.source and target.source.Name or "?"
        return ("Clon %02d · %s"):format(index, sourceName)
    end
    return target.Name or "?"
end

local function snapshotCharacterAppearance(character)
    local snapshot = {}
    for _, part in ipairs(character:GetDescendants()) do
        if part:IsA("BasePart") then
            snapshot[part] = {
                Color = part.Color,
                Material = part.Material,
                Transparency = part.Transparency,
            }
        end
    end
    return snapshot
end

local function restoreCharacterAppearance(snapshot)
    for part, data in pairs(snapshot) do
        if part and part.Parent then
            pcall(function()
                part.Color = data.Color
                part.Material = data.Material
                part.Transparency = data.Transparency
            end)
        end
    end
end

local function getPartsForSelection(character, selection)
    local parts = {}

    if selection == "Todo" then
        parts = allBodyParts(character)
    elseif selection == "Accesorios" then
        for _, accessory in ipairs(character:GetChildren()) do
            if accessory:IsA("Accessory") then
                local handle = accessory:FindFirstChild("Handle")
                if handle and handle:IsA("BasePart") then
                    table.insert(parts, handle)
                end
            end
        end
    elseif selection == "Cabeza" then
        -- v14.10: los rigs EXE (Kolossos, Tails Doll, Fleetway...) no tienen
        -- una parte llamada Head; se busca por hueso o por la parte mas alta.
        local head = headPart(character)
        if head then table.insert(parts, head) end
    else
        -- Specific body part
        local partNames = PART_MAP[selection]
        if partNames then
            if type(partNames) == "string" then
                partNames = {partNames}
            end
            for _, partName in ipairs(partNames) do
                local part = character:FindFirstChild(partName)
                if part and part:IsA("BasePart") then
                    table.insert(parts, part)
                end
            end
        end
    end

    -- v14.10: rig sin nombres R6/R15 (los EXE son Sphere.001, Cube.014...).
    -- En vez de no pintar nada, se pinta el cuerpo entero. Queda en el log.
    if #parts == 0 and selection ~= "Accesorios" and selection ~= "Todo" then
        parts = allBodyParts(character)
        log("%s no tiene la parte '%s' (rig no R6/R15): se pintan las %d partes del rig",
            character:GetFullName(), tostring(selection), #parts)
    end

    return parts
end

-- ============================================================
-- APPLY COLOR/MATERIAL/TRANSPARENCY TO PART
-- ============================================================
function UCam.applyBodyColorToPart(partSelection, color, material, transparency)
    UCam.refreshCharacterRefs()
    if not UCam.character then return end
    
    -- Snapshot if first time
    if not UCam.BodyColor._originals[UCam.character] then
        UCam.BodyColor._originals[UCam.character] = snapshotCharacterAppearance(UCam.character)
    end
    
    local parts = getPartsForSelection(UCam.character, partSelection)

    local textured = 0
    for _, part in ipairs(parts) do
        if part:IsA("MeshPart") and tostring(part.TextureID) ~= "" then
            textured += 1
        end
    end
    log("pintando %d partes de %s (seleccion '%s'); %d con textura (el color se multiplica)",
        #parts, UCam.character:GetFullName(), tostring(partSelection), textured)

    for _, part in ipairs(parts) do
        pcall(function()
            if color then
                part.Color = color
            end
            if material then
                local enumMat = Enum.Material[material]
                if enumMat then
                    part.Material = enumMat
                end
            end
            if transparency then
                part.Transparency = transparency
            end
        end)
    end
    
    -- Store current config
    local key = partSelection
    if partSelection == "Todo" then
        for k, _ in pairs(UCam.BodyColor.Parts) do
            if color then UCam.BodyColor.Parts[k].Color = color end
            if material then UCam.BodyColor.Parts[k].Material = material end
            if transparency then UCam.BodyColor.Parts[k].Transparency = transparency end
        end
        if color then UCam.BodyColor.Accessories.Color = color end
        if material then UCam.BodyColor.Accessories.Material = material end
        if transparency then UCam.BodyColor.Accessories.Transparency = transparency end
    elseif partSelection == "Accesorios" then
        if color then UCam.BodyColor.Accessories.Color = color end
        if material then UCam.BodyColor.Accessories.Material = material end
        if transparency then UCam.BodyColor.Accessories.Transparency = transparency end
    else
        -- Map display name to internal key
        local internalMap = {
            ["Cabeza"] = "Head",
            ["Torso"] = "Torso",
            ["Brazo Izq."] = "LeftArm",
            ["Brazo Der."] = "RightArm",
            ["Pierna Izq."] = "LeftLeg",
            ["Pierna Der."] = "RightLeg",
        }
        local internalKey = internalMap[partSelection]
        if internalKey and UCam.BodyColor.Parts[internalKey] then
            if color then UCam.BodyColor.Parts[internalKey].Color = color end
            if material then UCam.BodyColor.Parts[internalKey].Material = material end
            if transparency then UCam.BodyColor.Parts[internalKey].Transparency = transparency end
        end
    end
end

-- ============================================================
-- APPLY PRESET
-- ============================================================
function UCam.applyPreset(presetName)
    UCam.refreshCharacterRefs()
    if not UCam.character then return end
    
    local preset = PRESETS[presetName]
    if not preset then
        -- Check custom presets
        preset = UCam.BodyColor.Presets[presetName]
        if not preset then return end
    end
    
    -- Snapshot if first time
    if not UCam.BodyColor._originals[UCam.character] then
        UCam.BodyColor._originals[UCam.character] = snapshotCharacterAppearance(UCam.character)
    end
    
    if presetName == "Glitch" then
        -- Random colors and transparency for each part
        for _, part in ipairs(UCam.character:GetDescendants()) do
            if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
                pcall(function()
                    part.Color = Color3.fromRGB(
                        math.random(0, 255),
                        math.random(0, 255),
                        math.random(0, 255)
                    )
                    part.Transparency = math.random(0, 100) / 100
                end)
            end
        end
    elseif preset.Parts then
        -- v8.1 FIX: los presets CUSTOM tienen formato { Parts = {...},
        -- Accessories = {...} } y NO tienen AllParts → antes no aplicaban nada.
        for k, v in pairs(preset.Parts) do
            local part = UCam.character:FindFirstChild(k, true)
            if part and part:IsA("BasePart") then
                pcall(function()
                    if v.Color then part.Color = v.Color end
                    if v.Material then
                        local enumMat = Enum.Material[v.Material]
                        if enumMat then part.Material = enumMat end
                    end
                    if v.Transparency ~= nil then part.Transparency = v.Transparency end
                end)
            end
        end
        -- Aplicar accesorios guardados
        if preset.Accessories then
            for _, acc in ipairs(UCam.character:GetChildren()) do
                if acc:IsA("Accessory") then
                    local handle = acc:FindFirstChild("Handle")
                    if handle and handle:IsA("BasePart") then
                        pcall(function()
                            if preset.Accessories.Color then handle.Color = preset.Accessories.Color end
                            if preset.Accessories.Material then
                                local em = Enum.Material[preset.Accessories.Material]
                                if em then handle.Material = em end
                            end
                            if preset.Accessories.Transparency ~= nil then
                                handle.Transparency = preset.Accessories.Transparency
                            end
                        end)
                    end
                end
            end
        end
    else
        local parts = {}
        if preset.AllParts then
            for _, part in ipairs(UCam.character:GetDescendants()) do
                if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
                    table.insert(parts, part)
                end
            end
        end
        
        for _, part in ipairs(parts) do
            pcall(function()
                if preset.Color then
                    part.Color = preset.Color
                end
                if preset.Material then
                    local enumMat = Enum.Material[preset.Material]
                    if enumMat then
                        part.Material = enumMat
                    end
                end
                if preset.Transparency then
                    part.Transparency = preset.Transparency
                end
            end)
        end
    end
end

-- ============================================================
-- RAINBOW BY PART (animated)
-- ============================================================
local rainbowTick = 0
function UCam.updateRainbowBodyColor(dt)
    if not UCam.BodyColor.RainbowEnabled then return end
    UCam.refreshCharacterRefs()
    if not UCam.character then return end
    
    rainbowTick = rainbowTick + dt * (UCam.BodyColor.RainbowSpeed or 1.0)
    
    local parts = getPartsForSelection(UCam.character, UCam.BodyColor.RainbowPart or "Todo")
    
    for i, part in ipairs(parts) do
        local hue = ((rainbowTick * 60 + i * 30) % 360) / 360
        local color = Color3.fromHSV(hue, 1, 1)
        pcall(function()
            part.Color = color
        end)
    end
end

-- ============================================================
-- APPLY TO OTHER PLAYER (LOCAL)
-- ============================================================
function UCam.applyBodyColorToPlayer(player, partSelection, color, material, transparency)
    local character = targetCharacter(player)
    if not character then return end
    
    -- Snapshot if first time
    if not UCam.BodyColor._playerTargets[player] then
        UCam.BodyColor._playerTargets[player] = {
            originalAppearance = snapshotCharacterAppearance(character),
            character = character,
        }
    end
    
    local parts = getPartsForSelection(character, partSelection)
    
    for _, part in ipairs(parts) do
        pcall(function()
            if color then part.Color = color end
            if material then
                local enumMat = Enum.Material[material]
                if enumMat then part.Material = enumMat end
            end
            if transparency then part.Transparency = transparency end
        end)
    end
end

function UCam.applyPresetToPlayer(player, presetName)
    local character = targetCharacter(player)
    if not character then return end
    
    local preset = PRESETS[presetName] or UCam.BodyColor.Presets[presetName]
    if not preset then return end
    
    -- Snapshot if first time
    if not UCam.BodyColor._playerTargets[player] then
        UCam.BodyColor._playerTargets[player] = {
            originalAppearance = snapshotCharacterAppearance(character),
            character = character,
        }
    end
    
    if presetName == "Glitch" then
        for _, part in ipairs(character:GetDescendants()) do
            if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
                pcall(function()
                    part.Color = Color3.fromRGB(
                        math.random(0, 255),
                        math.random(0, 255),
                        math.random(0, 255)
                    )
                    part.Transparency = math.random(0, 100) / 100
                end)
            end
        end
    elseif preset.Parts then
        -- v8.1 FIX: presets custom (formato Parts/Accessories) en otros jugadores
        for k, v in pairs(preset.Parts) do
            local part = character:FindFirstChild(k, true)
            if part and part:IsA("BasePart") then
                pcall(function()
                    if v.Color then part.Color = v.Color end
                    if v.Material then
                        local em = Enum.Material[v.Material]
                        if em then part.Material = em end
                    end
                    if v.Transparency ~= nil then part.Transparency = v.Transparency end
                end)
            end
        end
        if preset.Accessories then
            for _, acc in ipairs(character:GetChildren()) do
                if acc:IsA("Accessory") then
                    local handle = acc:FindFirstChild("Handle")
                    if handle and handle:IsA("BasePart") then
                        pcall(function()
                            if preset.Accessories.Color then handle.Color = preset.Accessories.Color end
                            if preset.Accessories.Material then
                                local em = Enum.Material[preset.Accessories.Material]
                                if em then handle.Material = em end
                            end
                            if preset.Accessories.Transparency ~= nil then
                                handle.Transparency = preset.Accessories.Transparency
                            end
                        end)
                    end
                end
            end
        end
    else
        local parts = {}
        if preset.AllParts then
            for _, part in ipairs(character:GetDescendants()) do
                if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
                    table.insert(parts, part)
                end
            end
        end
        
        for _, part in ipairs(parts) do
            pcall(function()
                if preset.Color then part.Color = preset.Color end
                if preset.Material then
                    local enumMat = Enum.Material[preset.Material]
                    if enumMat then part.Material = enumMat end
                end
                if preset.Transparency then part.Transparency = preset.Transparency end
            end)
        end
    end
end

-- ============================================================
-- RESTORE
-- ============================================================
function UCam.restoreBodyColor()
    UCam.refreshCharacterRefs()
    if not UCam.character then return end
    
    if UCam.BodyColor._originals[UCam.character] then
        restoreCharacterAppearance(UCam.BodyColor._originals[UCam.character])
        UCam.BodyColor._originals[UCam.character] = nil
    end
    
    -- Reset config
    for k, _ in pairs(UCam.BodyColor.Parts) do
        UCam.BodyColor.Parts[k].Color = nil
        UCam.BodyColor.Parts[k].Material = nil
        UCam.BodyColor.Parts[k].Transparency = 0
    end
    UCam.BodyColor.Accessories.Color = nil
    UCam.BodyColor.Accessories.Material = nil
    UCam.BodyColor.Accessories.Transparency = 0
end

function UCam.restorePlayerBodyColor(player)
    if not player then return end
    
    if UCam.BodyColor._playerTargets[player] then
        restoreCharacterAppearance(UCam.BodyColor._playerTargets[player].originalAppearance)
        UCam.BodyColor._playerTargets[player] = nil
    end
end

function UCam.restoreAllPlayerBodyColors()
    for target, data in pairs(UCam.BodyColor._playerTargets) do
        if target and targetCharacter(target) then
            restoreCharacterAppearance(data.originalAppearance)
        end
    end
    table.clear(UCam.BodyColor._playerTargets)
end

-- ============================================================
-- SAVE/LOAD CUSTOM PRESETS
-- ============================================================
function UCam.saveBodyColorPreset(name)
    UCam.refreshCharacterRefs()
    if not UCam.character then return false end
    
    local preset = {
        Parts = {},
        Accessories = {},
    }
    
    -- Save current configuration
    for k, v in pairs(UCam.BodyColor.Parts) do
        preset.Parts[k] = {
            Color = v.Color,
            Material = v.Material,
            Transparency = v.Transparency,
        }
    end
    
    preset.Accessories = {
        Color = UCam.BodyColor.Accessories.Color,
        Material = UCam.BodyColor.Accessories.Material,
        Transparency = UCam.BodyColor.Accessories.Transparency,
    }
    
    UCam.BodyColor.Presets[name] = preset
    return true
end

function UCam.loadBodyColorPreset(name)
    local preset = UCam.BodyColor.Presets[name]
    if not preset then return false end
    
    -- Apply saved configuration
    for k, v in pairs(preset.Parts) do
        if UCam.BodyColor.Parts[k] then
            UCam.BodyColor.Parts[k].Color = v.Color
            UCam.BodyColor.Parts[k].Material = v.Material
            UCam.BodyColor.Parts[k].Transparency = v.Transparency
        end
    end
    
    UCam.BodyColor.Accessories.Color = preset.Accessories.Color
    UCam.BodyColor.Accessories.Material = preset.Accessories.Material
    UCam.BodyColor.Accessories.Transparency = preset.Accessories.Transparency
    
    return true
end

-- ============================================================
-- v14.10: MOÑO LOCAL (rigs R6/R15 y rigs EXE con huesos)
-- El juego no trae un accesorio de moño, asi que se arma con 5 partes
-- rosas (dos lazos, el nudo y dos colas). No se suelda: cada frame se
-- coloca sobre la cabeza, que asi sigue la animacion tambien en modelos
-- con huesos como Kolossos. Solo existe en tu cliente.
-- ============================================================
UCam.BodyBow = UCam.BodyBow or {
    Enabled = false,
    Color = Color3.fromRGB(255, 105, 180),
    Scale = 1,
    _parts = {},
    _conn = nil,
    _model = nil,
    _sourceLogged = nil,
    TargetName = nil, -- nil = tu personaje; si no, el Name del jugador
    _target = nil,
}

local BOW_Z = 0.08
local BOW_SPECS = {
    { Name = "LazoIzq", Size = Vector3.new(0.62, 0.42, 0.16), Offset = Vector3.new(-0.40, 0.10, 0), Roll =  22 },
    { Name = "LazoDer", Size = Vector3.new(0.62, 0.42, 0.16), Offset = Vector3.new( 0.40, 0.10, 0), Roll = -22 },
    { Name = "Nudo",    Size = Vector3.new(0.26, 0.26, 0.24), Offset = Vector3.new(0, 0.04, 0.04),  Roll = 0 },
    { Name = "ColaIzq", Size = Vector3.new(0.14, 0.48, 0.10), Offset = Vector3.new(-0.14, -0.34, 0), Roll =  12 },
    { Name = "ColaDer", Size = Vector3.new(0.14, 0.48, 0.10), Offset = Vector3.new( 0.14, -0.34, 0), Roll = -12 },
}

--- Altura maxima del rig sobre el punto del hueso (sin contar la raiz).
-- En Kolossos el hueso Head queda a 7.6 y la cabeza visible llega a ~10.9:
-- sin esto el moño salia en el cuello.
local function rigTopAbove(character, basePos)
    local best = nil
    for _, part in ipairs(character:GetDescendants()) do
        if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
            local dx = part.Position.X - basePos.X
            local dz = part.Position.Z - basePos.Z
            local horiz = math.sqrt(dx * dx + dz * dz)
            if horiz <= math.max(3, part.Size.Y) then
                local top = part.Position.Y + part.Size.Y * 0.5
                if not best or top > best then best = top end
            end
        end
    end
    return best
end

--- Punto de la cabeza: hueso Head animado, parte Head o la parte mas alta.
-- Devuelve CFrame, altura, origen y escala automatica.
local function bowAnchor(character)
    local bone = headBone(character)
    if bone then
        local ok, cf = pcall(function() return bone.TransformedWorldCFrame end)
        if not ok or typeof(cf) ~= "CFrame" then
            ok, cf = pcall(function() return bone.WorldCFrame end)
        end
        if ok and typeof(cf) == "CFrame" then
            local baseY = cf.Position.Y
            local top = rigTopAbove(character, cf.Position)
            local lift = math.clamp((top or (baseY + 1.8)) - baseY + 0.25, 0.5, 12)
            return cf, lift, "hueso " .. bone:GetFullName(), math.clamp(lift / 2, 0.8, 2.5)
        end
    end

    local part = headPart(character)
    if part then
        local lift = part.Size.Y * 0.5 + 0.3
        return part.CFrame, lift, "parte " .. part.Name, math.clamp(part.Size.X / 2, 0.8, 2.5)
    end
    return nil
end

--- Cambia el tamano del moño sin recrearlo (se aplica en el siguiente frame).
function UCam.setHairBowScale(value)
    UCam.BodyBow.Scale = math.clamp(tonumber(value) or 1, 0.3, 3)
end

--- Pone o quita el moño rosa. @param target Player o clon (nil = tu personaje)
function UCam.setHairBow(enabled, target)
    local B = UCam.BodyBow
    enabled = enabled == true
    B.Enabled = enabled

    if B._conn then
        pcall(function() B._conn:Disconnect() end)
        B._conn = nil
    end
    for _, entry in ipairs(B._parts) do
        if entry.part then pcall(function() entry.part:Destroy() end) end
    end
    B._parts = {}
    if B._model then
        pcall(function() B._model:Destroy() end)
        B._model = nil
    end
    B._sourceLogged = nil

    if not enabled then
        log("moño quitado")
        return true, "Moño quitado."
    end

    -- v14.11: el moño tambien se pone a otros jugadores. Con target nil se
    -- usa B.TargetName (dropdown de la pestaña); sin nombre, tu personaje.
    local chosen = target
    if chosen == nil and B.TargetName then
        chosen = UCam.Players:FindFirstChild(B.TargetName)
        if not chosen then
            log("moño: el jugador '%s' ya no esta en la partida", tostring(B.TargetName))
            B.TargetName = nil
        end
    end
    if chosen == UCam.player then chosen = nil end
    B._target = chosen

    local character = chosen and targetCharacter(chosen) or nil
    if not chosen then
        UCam.refreshCharacterRefs()
        character = UCam.character
    end
    if not chosen and not (character and character.Parent) then
        B.Enabled = false
        log("moño: no hay personaje para ponerselo")
        return false, "Sin personaje para poner el moño."
    end

    local model = Instance.new("Model")
    model.Name = "UCamHairBow"
    model.Parent = workspace
    B._model = model

    for _, spec in ipairs(BOW_SPECS) do
        local part = Instance.new("Part")
        part.Name = "UCamBow_" .. spec.Name
        part.Size = spec.Size * B.Scale
        part.Color = B.Color
        part.Material = Enum.Material.SmoothPlastic
        part.Anchored = true
        part.CanCollide = false
        part.CanQuery = false
        part.CanTouch = false
        part.CastShadow = true
        part.TopSurface = Enum.SurfaceType.Smooth
        part.BottomSurface = Enum.SurfaceType.Smooth
        part.CFrame = CFrame.new(0, 500, 0)
        part.Parent = model
        B._parts[#B._parts + 1] = {
            part = part,
            spec = spec,
        }
    end

    local function currentCharacter()
        -- Si hay objetivo, el moño no cae nunca en tu cuerpo: se oculta
        -- hasta que el otro jugador tenga personaje.
        if B._target then
            if type(B._target) ~= "table" and B._target.Parent == nil then
                B._target = nil
                B.TargetName = nil
                return nil
            end
            return targetCharacter(B._target)
        end
        UCam.refreshCharacterRefs()
        return UCam.character
    end

    local function update()
        if not B.Enabled then return end
        local ch = currentCharacter()
        local cf, lift, source, auto = nil, 0, nil, 1
        if ch and ch.Parent then
            cf, lift, source, auto = bowAnchor(ch)
        end
        if not cf then
            for _, entry in ipairs(B._parts) do entry.part.Transparency = 1 end
            return
        end
        if B._sourceLogged ~= source then
            B._sourceLogged = source
            log("moño anclado a %s (altura %.2f, escala auto %.2f)", source, lift, auto)
        end
        local size = B.Scale * auto
        local rootCF = cf * CFrame.new(0, lift, BOW_Z)
        for _, entry in ipairs(B._parts) do
            local spec = entry.spec
            entry.part.Size = spec.Size * size
            entry.part.CFrame = rootCF
                * CFrame.new(spec.Offset * auto)
                * CFrame.Angles(0, 0, math.rad(spec.Roll))
            entry.part.Transparency = 0
        end
    end

    B._conn = UCam.RunService.RenderStepped:Connect(update)
    if UCam.trackConnection then UCam.trackConnection(B._conn, "BodyBow:update") end
    update()

    if chosen then
        log("moño puesto sobre el jugador %s (%d partes)", chosen.Name, #B._parts)
        return true, "Moño rosa puesto sobre " .. chosen.Name .. "."
    end
    log("moño puesto en %s (%d partes)", character:GetFullName(), #B._parts)
    return true, "Moño rosa puesto."
end

-- ============================================================
-- UPDATE / INIT / STOP
-- ============================================================
function UCam.updateBodyColor(dt)
    UCam.updateRainbowBodyColor(dt)
end

function UCam.initBodyColor()
    if UCam.BodyColor._connHeartbeat then return end
    UCam.BodyColor._connHeartbeat = UCam.RunService.Heartbeat:Connect(function(dt)
        UCam.updateBodyColor(dt)
    end)
end

function UCam.stopBodyColor()
    if UCam.BodyColor._connHeartbeat then
        UCam.BodyColor._connHeartbeat:Disconnect()
        UCam.BodyColor._connHeartbeat = nil
    end
    
    if UCam.setHairBow then UCam.setHairBow(false) end
    UCam.restoreBodyColor()
    UCam.restoreAllPlayerBodyColors()
    UCam.BodyColor.RainbowEnabled = false
end
