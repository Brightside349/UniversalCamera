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

--- v14.21: un modelo sirve como rig animado si tiene Motor6D.
local function rigWithMotors(model)
    if not model or not model.Parent then return false end
    for _, desc in ipairs(model:GetDescendants()) do
        if desc:IsA("Motor6D") then return true end
    end
    return false
end

--- v14.21: rig visible de un jugador. En varios juegos (el del panel
-- incluido) el modelo que se ve y se anima vive en Workspace.Players.<Nombre>
-- y no en Player.Character. El moño se anclaba a Player.Character, que no es
-- el modelo que se mueve, y por eso se quedaba quieto. Se prefiere el modelo
-- de Workspace.Players con Motor6D y, si no existe, Player.Character.
local function bowRigFor(player)
    if not player then return nil end
    local folder = workspace:FindFirstChild("Players")
    if folder and folder:IsA("Folder") then
        local byName = folder:FindFirstChild(player.Name)
        if byName and byName:IsA("Model") and rigWithMotors(byName) then
            return byName
        end
        for _, model in ipairs(folder:GetChildren()) do
            if model:IsA("Model") and rigWithMotors(model) then
                local owner = model:GetAttribute("Owner")
                    or model:GetAttribute("Player")
                    or model:GetAttribute("UserId")
                if model.Name == player.Name or owner == player.Name
                    or owner == player.UserId then
                    return model
                end
                local humanoid = model:FindFirstChildOfClass("Humanoid")
                if humanoid and humanoid.DisplayName ~= ""
                    and humanoid.DisplayName == player.DisplayName then
                    return model
                end
            end
        end
    end
    return player.Character
end
UCam.bowRigFor = function(player)
    return bowRigFor(player)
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

-- v14.12: los rigs EXE no usan nombres R6/R15 (Sphere.001, Cube.014...),
-- pero casi todos traen huesos. Con ellos se agrupan las partes del cuerpo:
-- Cabeza, Torso, brazos y piernas. Asi se puede pintar una parte suelta.

--- Grupo del cuerpo segun el nombre del hueso.
local function boneGroup(boneName)
    local n = string.lower(tostring(boneName))
    local side = nil
    if n:find("left") then
        side = "Izq."
    elseif n:find("right") then
        side = "Der."
    elseif n:match("^l(arm|hand|leg|foot|shoulder|thigh|knee|shoe|ear|eye|wing)") then
        side = "Izq."
    elseif n:match("^r(arm|hand|leg|foot|shoulder|thigh|knee|shoe|ear|eye|wing)") then
        side = "Der."
    elseif n:match("[%._%-]l%d*$") then
        side = "Izq."
    elseif n:match("[%._%-]r%d*$") then
        side = "Der."
    end

    if n:find("head") or n:find("eye") or n:find("brow") or n:find("quil")
        or n:find("ear") or n:find("muzzle") or n:find("nose") or n:find("hair")
        or n:find("face") or n:find("jaw") or n:find("tooth") or n:find("mouth") then
        return "Cabeza"
    end
    if n:find("arm") or n:find("hand") or n:find("shoulder") or n:find("finger")
        or n:find("index") or n:find("middle") or n:find("pinky") or n:find("thumb")
        or n:find("sleeve") or n:find("elbow") or n:find("wrist") then
        if side == "Der." then return "Brazo Der." end
        if side == "Izq." then return "Brazo Izq." end
        return nil
    end
    if n:find("leg") or n:find("foot") or n:find("knee") or n:find("shoe")
        or n:find("toe") or n:find("thigh") or n:find("hip") then
        if side == "Der." then return "Pierna Der." end
        if side == "Izq." then return "Pierna Izq." end
        return nil
    end
    if n:find("torso") or n:find("body") or n:find("spine") or n:find("waist")
        or n:find("chest") or n:find("tail") or n:find("root") or n:find("pelvis") then
        return "Torso"
    end
    return nil
end

--- Posicion world de un hueso, si el rig la expone.
local function bonePosition(bone)
    local ok, cf = pcall(function() return bone.WorldCFrame end)
    if not ok or typeof(cf) ~= "CFrame" then
        ok, cf = pcall(function() return bone.TransformedWorldCFrame end)
    end
    if ok and typeof(cf) == "CFrame" then return cf.Position end
    return nil
end

--- Lista de huesos con posicion (para asignar cada parte a un grupo).
local function rigBones(character)
    local bones = {}
    for _, desc in ipairs(character:GetDescendants()) do
        if desc:IsA("Bone") then
            local pos = bonePosition(desc)
            if pos then
                bones[#bones + 1] = { bone = desc, name = desc.Name, pos = pos }
            end
        end
    end
    return bones
end

--- Mapa grupo -> partes, usando el hueso de cada parte o el hueso mas
-- cercano. Es lo que permite pintar "Cabeza" o "Brazo Izq." en un EXE.
local function rigGroups(character)
    local groups = {}
    local bones = rigBones(character)

    local centerX = nil
    for _, entry in ipairs(bones) do
        local n = string.lower(entry.name)
        if n:find("torso") or n:find("body") or n:find("root") or n:find("spine") then
            centerX = entry.pos.X
            break
        end
    end

    for _, part in ipairs(allBodyParts(character)) do
        local group = nil
        -- 1) hueso dentro de la parte (rigs con huesos por pieza)
        for _, desc in ipairs(part:GetDescendants()) do
            if desc:IsA("Bone") then
                local guess = boneGroup(desc.Name)
                if guess then
                    group = guess
                    break
                end
            end
        end
        -- 2) hueso mas cercano (rigs con todos los huesos aparte)
        if not group and #bones > 0 then
            local best, bestDist = nil, nil
            for _, entry in ipairs(bones) do
                local d = (entry.pos - part.Position).Magnitude
                if not bestDist or d < bestDist then
                    best, bestDist = entry, d
                end
            end
            if best then
                group = boneGroup(best.name)
                if not group then
                    group = "Torso"
                else
                    -- hueso con lado (p. ej. "Arm") pero sin .L/.R: usar la X
                    local n = string.lower(best.name)
                    if n:find("arm") or n:find("hand") or n:find("leg") or n:find("foot") then
                        local fromCenter = part.Position.X - (centerX or best.pos.X)
                        if math.abs(fromCenter) > 0.01 then
                            local tail = (group:find("Brazo") and "Brazo " or "Pierna ")
                            group = tail .. (fromCenter < 0 and "Izq." or "Der.")
                        end
                    end
                end
            end
        end
        if group then
            local list = groups[group]
            if not list then
                list = {}
                groups[group] = list
            end
            list[#list + 1] = part
        end
    end
    return groups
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
        -- v14.12: si el rig trae huesos, se pinta toda la cabeza (ojos,
        -- orejas, pelo), no solo una parte.
        local byName = character:FindFirstChild("Head")
        if byName and byName:IsA("BasePart") then
            table.insert(parts, byName)
        else
            local group = rigGroups(character)["Cabeza"]
            if group and #group > 0 then
                parts = group
                log("%s: la cabeza tiene %d partes segun los huesos",
                    character:GetFullName(), #parts)
            else
                local head = headPart(character)
                if head then table.insert(parts, head) end
            end
        end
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

    -- v14.12: rig sin nombres R6/R15 (los EXE son Sphere.001, Cube.014...).
    -- Se agrupan las partes por hueso para pintar solo esa parte del cuerpo.
    -- Si el rig no tiene huesos utiles, se pinta todo y queda en el log.
    if #parts == 0 and selection ~= "Accesorios" and selection ~= "Todo" then
        local group = rigGroups(character)[selection]
        if group and #group > 0 then
            parts = group
            log("%s: '%s' tiene %d partes segun los huesos del rig",
                character:GetFullName(), tostring(selection), #parts)
        else
            -- v14.13: si no hay grupo no se pinta TODO el cuerpo. Pintar
            -- todo con una seleccion suelta fue lo que hacia que Kolossos
            -- se viera entero de rosa al elegir una sola parte.
            log("%s no tiene la parte '%s' ni huesos utiles: no se pinta nada",
                character:GetFullName(), tostring(selection))
        end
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
-- v14.14: MOÑO LOCAL (rigs R6/R15 y rigs EXE con huesos)
-- Por defecto usa el modelo "Cute Ribbon" de la Marketplace (10438234580)
-- escalado al ancho de la cabeza y hundido en el craneo.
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
    -- v14.14: moño de la Marketplace que viene puesto por defecto
    -- ("Cute Ribbon"). 0 = moño hecho con partes rosas.
    AssetId = 10438234580,
    _asset = nil,
    -- v14.20: pieza del modelo donde se ancla el moño (nil = automatico:
    -- craneo). En Kolossos cada pieza se mueve con su propio Motor6D, asi
    -- que el usuario puede elegir la pieza que de verdad sigue a la cabeza.
    AnchorPart = nil,
    -- v14.20: ajuste fino en studs, en ejes de la pieza ancla.
    -- X = lateral (+ derecha), Y = vertical (+ arriba), Z = frontal (+ adelante).
    Offset = Vector3.new(0, 0, 0),
}

-- v14.14: tamano real de la malla del moño, medido en Studio con
-- AssetService:CreateMeshPartAsync. Un accesorio trae el Handle en 1x1x1 y
-- SpecialMesh dibuja la malla a su tamano natural: por eso el moño salia
-- diminuto o del tamano equivocado al cambiar el tamano del Handle.
local BOW_MESH_SIZE = Vector3.new(0.874, 0.761, 0.298)

-- v14.12: moño redondeado. Cada lazo es un elipsoide (no una tabla) y
-- las colas van cortas y detras de la cabeza, asi no parece una antena.
-- Los tamanos van en unidades del radio de la cabeza (M).
local BOW_SPECS = {
    { Name = "LazoIzq", Size = Vector3.new(0.66, 0.42, 0.20), Offset = Vector3.new(-0.34, 0.10, 0.02), Roll =  24, Shape = Enum.PartType.Ball },
    { Name = "LazoDer", Size = Vector3.new(0.66, 0.42, 0.20), Offset = Vector3.new( 0.34, 0.10, 0.02), Roll = -24, Shape = Enum.PartType.Ball },
    { Name = "Nudo",    Size = Vector3.new(0.26, 0.26, 0.28), Offset = Vector3.new(0, 0.08, 0.09),                          Shape = Enum.PartType.Ball },
    { Name = "ColaIzq", Size = Vector3.new(0.13, 0.30, 0.10), Offset = Vector3.new(-0.13, -0.10, -0.10), Roll =  10 },
    { Name = "ColaDer", Size = Vector3.new(0.13, 0.30, 0.10), Offset = Vector3.new( 0.13, -0.10, -0.10), Roll = -10 },
}

--- Radio de la cabeza a partir de los huesos: distancia del hueso Head al
-- hueso del cuello/torso. En Kolossos eso da ~1.1 y el moño queda sobre el
-- craneo, no flotando sobre las puntas del pelo.
local function headRadius(character)
    local head = headBone(character)
    if not head then return nil end
    local headPos = bonePosition(head)
    if not headPos then return nil end

    local best = nil
    local node = head.Parent
    while node do
        if node:IsA("Bone") then
            local pos = bonePosition(node)
            if pos then
                local d = (pos - headPos).Magnitude
                if not best or d < best then best = d end
            end
        end
        node = node.Parent
    end
    if not best then
        for _, desc in ipairs(character:GetDescendants()) do
            if desc:IsA("Bone") and desc ~= head then
                local pos = bonePosition(desc)
                if pos then
                    local d = (pos - headPos).Magnitude
                    if d > 0.05 and (not best or d < best) then best = d end
                end
            end
        end
    end
    if not best then return nil end
    return math.clamp(best * 1.15, 0.6, 3)
end

-- v14.12: altura y ancho reales de la cabeza, sacados de las partes que
-- cuelgan del hueso Head. Se recalculan una vez por segundo, no por frame.
local headMetrics = setmetatable({}, { __mode = "k" })

--- Valor de la lista que deja fuera el N% mas alto. Sirve para medir la
-- cabeza sin contar las puas grandes del pelo (en Kolossos una pua llega
-- muy por encima del craneo y ponia el moño flotando sobre las antenas).
local function percentile(values, p)
    if #values == 0 then return nil end
    table.sort(values)
    local index = math.clamp(math.floor(#values * p + 0.5), 1, #values)
    return values[index]
end

--- v14.19: primera BasePart llamada Head (R6/R15, Sonic y casi todos los
-- EXE). En Kolossos solo existe el hueso Head, no una pieza con ese nombre.
local function namedHeadPart(character)
    for _, desc in ipairs(character:GetDescendants()) do
        if desc:IsA("BasePart") and desc.Name == "Head" then
            return desc
        end
    end
    return nil
end

--- v14.19: pieza visible que hace de craneo cuando el rig no tiene una
-- pieza "Head" (Kolossos). Los huesos de Kolossos se quedan en la pose
-- inicial: la cabeza visible se mueve con sus Motor6D, no con el hueso
-- Head. Por eso el moño se ancla a la pieza del craneo. Se elige la pieza
-- grande y cerca del hueso Head; el umbral de volumen deja fuera el pelo
-- y las puntas gigantes (Sphere.007 en Kolossos).
local function craniumPart(character, parts)
    if not parts or #parts == 0 then return nil end
    local volumes, maxVolume = {}, 0
    for _, part in ipairs(parts) do
        local v = part.Size.X * part.Size.Y * part.Size.Z
        volumes[part] = v
        if v > maxVolume then maxVolume = v end
    end
    if maxVolume <= 0 then return nil end

    local bone = headBone(character)
    local bonePos = bone and bonePosition(bone)
    local best, bestDist = nil, nil
    for _, part in ipairs(parts) do
        if volumes[part] >= maxVolume * 0.15 then
            local d = bonePos and (part.Position - bonePos).Magnitude or 0
            -- Cerca del hueso Head y, a igualdad, la pieza mas grande.
            if not best or d < bestDist - 0.05
                or (math.abs(d - bestDist) <= 0.05 and volumes[part] > volumes[best]) then
                best, bestDist = part, d
            end
        end
    end
    return best or parts[1]
end

-- v14.15 / v14.19 / v14.20: alto y ancho medidos EN EL ESPACIO DE LA
-- PIEZA ANCLA (la parte Head, o el craneo en Kolossos). Esa pieza sigue la
-- animacion por su Motor6D, asi que el moño acompaña la inclinacion y el
-- vaiven de la cabeza. v14.20: se usa solo el tamaño de la pieza ancla,
-- no el de todas las piezas de la cabeza. Antes se median tambien el pelo
-- alto (Sphere.007) y las puas, y el moño quedaba flotando sobre la cabeza.
local function headShape(character)
    local entry = headMetrics[character]
    local now = os.clock()
    if entry and entry.anchor and entry.anchor.Parent
        and (now - entry.time) < 1 then
        return entry.top, entry.half, entry.forward, entry.anchor
    end

    local anchor = namedHeadPart(character)
    if not anchor then
        local parts = rigGroups(character)["Cabeza"]
        anchor = craniumPart(character, parts)
    end
    if not anchor or not anchor.Parent then
        headMetrics[character] = { time = now }
        return nil, nil, nil, nil
    end

    local s = anchor.Size
    local top = s.Y * 0.5
    local half = math.max(s.X * 0.5, 0.3)
    headMetrics[character] = { time = now, top = top, half = half,
        forward = 0, anchor = anchor }
    return top, half, 0, anchor
end

--- v14.20: pieza del modelo elegida por el usuario para anclar el moño.
local function selectedAnchorPart(character)
    local B = UCam.BodyBow
    local name = B and B.AnchorPart
    if not name or name == "" then return nil end
    local part = character:FindFirstChild(name, true)
    if part and part:IsA("BasePart") then return part end
    return nil
end

--- Punto de la cabeza: pieza visible animada (parte Head o craneo), con
-- el hueso Head como respaldo. Devuelve CFrame (arriba de la cabeza),
-- radio/escala M y origen.
local function bowAnchor(character)
    -- v14.20: pieza elegida a mano en la pestana Cuerpo. El moño se apoya
    -- en la cara de arriba de esa pieza y la sigue con su CFrame.
    local chosen = selectedAnchorPart(character)
    if chosen then
        local s = chosen.Size
        local m = math.clamp(s.X * 0.5, 0.3, 3)
        return chosen.CFrame * CFrame.new(0, s.Y * 0.5, 0), m,
            ("pieza elegida %s"):format(chosen.Name)
    end

    local bone = headBone(character)
    if bone then
        local top, half, forward, anchor = headShape(character)
        if anchor and anchor.Parent then
            local m = math.clamp(half or headRadius(character) or 1, 0.3, 3)
            -- El ancla sale de la pieza de la cabeza, asi que sigue su
            -- inclinacion y su movimiento. Queda en el tope del craneo.
            local lift = top or (m * 1.2)
            local z = forward or 0
            return anchor.CFrame * CFrame.new(0, lift, z), m,
                ("pieza %s (arriba %.2f)"):format(anchor.Name, lift)
        end

        -- Respaldo: hueso Head en rigs deformados por huesos o sin piezas
        -- de cabeza utiles.
        local ok, cf = pcall(function() return bone.WorldCFrame end)
        if ok and typeof(cf) == "CFrame" then
            local m = math.clamp(headRadius(character) or 1, 0.6, 2)
            local lift = m * 1.2
            return cf * CFrame.new(0, lift, 0), m,
                ("hueso %s"):format(bone.Name)
        end
    end

    local part = namedHeadPart(character) or headPart(character)
    if part then
        local m = math.clamp(part.Size.X * 0.5, 0.3, 3)
        local lift = part.Size.Y * 0.5 + m * 0.05
        return part.CFrame * CFrame.new(0, lift, 0), m, "parte " .. part.Name
    end
    return nil
end

-- ============================================================
-- v14.13: MOÑO DE LA MARKETPLACE
-- El modulo de props ya trae modelos con game:GetObjects, asi que el moño
-- tambien puede ser un modelo real de la Marketplace. Se ancla al hueso
-- Head igual que el moño incluido: el modelo queda anclado y se mueve con
-- PivotTo cada frame, asi que no se desarma al caminar.
-- ============================================================

--- Tamano con el que SpecialMesh dibuja una parte. Un Handle de accesorio
-- viene en 1x1x1 y la malla se dibuja a su tamano natural (BOW_MESH_SIZE),
-- asi que hay que escalar la malla, no la parte.
local function partVisualSize(part)
    if part:IsA("MeshPart") then return part.Size end
    local mesh = part:FindFirstChildOfClass("SpecialMesh")
    if mesh then
        if math.abs(part.Size.X - 1) < 0.06 and math.abs(part.Size.Y - 1) < 0.06 then
            return BOW_MESH_SIZE
        end
    end
    return part.Size
end

local function loadBowAsset(assetId)
    local id = math.floor(tonumber(assetId) or 0)
    if id <= 0 then return nil end

    local ok, results = pcall(function()
        return game:GetObjects("rbxassetid://" .. id)
    end)
    if not ok or type(results) ~= "table" or #results == 0 then
        log("moño: no se pudo descargar el asset %d", id)
        return nil
    end

    local root = results[1]
    if not root then return nil end

    local doomed = {}
    local function prepare(obj)
        if obj:IsA("BasePart") then
            obj.Anchored = true
            obj.CanCollide = false
            obj.CanQuery = false
            obj.CanTouch = false
            obj.Massless = true
            -- El accesorio trae soldaduras y attachments: si se quedan,
            -- el modelo se mueve solo y el moño se sale de la cabeza.
            for _, child in ipairs(obj:GetChildren()) do
                if child:IsA("JointInstance") or child:IsA("Attachment") then
                    doomed[#doomed + 1] = child
                end
            end
        elseif obj:IsA("Script") or obj:IsA("LocalScript") then
            doomed[#doomed + 1] = obj
        end
    end
    prepare(root)
    for _, desc in ipairs(root:GetDescendants()) do
        prepare(desc)
    end
    for _, desc in ipairs(doomed) do
        pcall(function() desc:Destroy() end)
    end

    local entries = {}
    local mainSize = nil
    local function addPart(part)
        local base = partVisualSize(part)
        local mesh = part:FindFirstChildOfClass("SpecialMesh")
        entries[#entries + 1] = {
            part = part,
            base = base,
            transparency = part.Transparency,
            mesh = mesh,
            meshScale = mesh and mesh.Scale or nil,
        }
        local volume = base.X * base.Y * base.Z
        if not mainSize or volume > mainSize.X * mainSize.Y * mainSize.Z then
            mainSize = base
        end
    end
    if root:IsA("BasePart") then addPart(root) end
    for _, desc in ipairs(root:GetDescendants()) do
        if desc:IsA("BasePart") then addPart(desc) end
    end

    if #entries == 0 or not mainSize or mainSize.X <= 0 then
        pcall(function() root:Destroy() end)
        log("moño: el asset %d no tiene una pieza util", id)
        return nil
    end

    local container = root
    if not container:IsA("Model") then
        container = Instance.new("Model")
        container.Name = "UCamHairBowAsset"
        root.Parent = container
    end
    container.Name = "UCamHairBowAsset"
    container.Parent = workspace
    log("moño: asset %d cargado (malla %.2f x %.2f studs, %d piezas)",
        id, mainSize.X, mainSize.Y, #entries)
    return { model = container, entries = entries, base = mainSize, factor = nil }
end

--- v14.21: oculta o muestra el moño descargado (cuando el rig aun no existe).
local function setAssetBowVisible(asset, visible)
    local model = asset and asset.model
    if not (model and model.Parent) then return end
    if asset.visible == visible then return end
    asset.visible = visible
    for _, entry in ipairs(asset.entries) do
        if entry.part.Parent then
            pcall(function()
                entry.part.Transparency = visible and entry.transparency or 1
            end)
        end
    end
end

--- Coloca el modelo del moño en el tope del craneo. El ancla cf ya viene
-- en la superficie de la cabeza y gira con el cuerpo. El centro del moño
-- se hunde bajo esa linea para que quede apoyado y no flotando.
local function updateAssetBow(asset, cf, m, userScale)
    local model = asset.model
    if not (model and model.Parent) then return end
    local base = asset.base
    if not base or base.X <= 0 then return end
    setAssetBowVisible(asset, true)

    -- Ancho del moño: algo mas que el ancho de la cabeza (m es el medio
    -- ancho). El slider "Tamaño del moño" multiplica este valor.
    local targetWidth = (1.2 * m) * (userScale or 1)
    local factor = math.clamp(targetWidth / base.X, 0.01, 60)
    if not asset.factor or math.abs(factor - asset.factor) > asset.factor * 0.01 then
        asset.factor = factor
        for _, entry in ipairs(asset.entries) do
            if entry.part.Parent then
                if entry.mesh then
                    entry.mesh.Scale = entry.meshScale * factor
                elseif entry.part:IsA("MeshPart") then
                    entry.part.Size = entry.base * factor
                end
            end
        end
    end

    -- v14.15: solo se hunde un poco (12 %) para que quede pegado a las
    -- puas de arriba. Antes se hundia 28 % y quedaba casi todo en la cabeza.
    local height = base.Y * factor
    local center = cf.Position - cf.UpVector * (height * 0.12)
    local target = CFrame.new(center) * cf.Rotation
    pcall(function()
        if model:IsA("BasePart") then
            model.CFrame = target
        else
            model:PivotTo(target)
        end
    end)
end

--- Usa un moño de la Marketplace por ID. 0 vuelve al moño incluido.
function UCam.setHairBowAsset(assetId)
    local B = UCam.BodyBow
    B.AssetId = math.floor(tonumber(assetId) or 0)
    if B.AssetId < 0 then B.AssetId = 0 end
    log("moño: asset configurado en %d", B.AssetId)
    if B.Enabled then
        return UCam.setHairBow(true)
    end
    return true, B.AssetId > 0 and "Moño de Marketplace listo." or "Moño incluido listo."
end

--- Cambia el tamano del moño sin recrearlo (se aplica en el siguiente frame).
function UCam.setHairBowScale(value)
    UCam.BodyBow.Scale = math.clamp(tonumber(value) or 1, 0.2, 4)
end

--- v14.20: elige la pieza del modelo donde se ancla el moño.
-- nil, "" o "Automático (cráneo)" vuelven al anclaje automatico.
function UCam.setHairBowAnchor(partName)
    local B = UCam.BodyBow
    if partName == nil or partName == "" or partName == "Automático"
        or partName == "Automático (cráneo)" then
        B.AnchorPart = nil
        B._sourceLogged = nil
        log("moño: anclaje automatico (craneo)")
        return true, "Moño anclado automáticamente al cráneo."
    end
    B.AnchorPart = tostring(partName)
    B._sourceLogged = nil
    log("moño: pieza de anclaje elegida = %s", B.AnchorPart)
    return true, "Moño anclado a " .. B.AnchorPart .. "."
end

--- v14.20: ajuste fino del moño en studs, en ejes de la pieza ancla.
-- kind = "x" (derecha +), "y" (arriba +) o "z" (adelante +).
function UCam.setHairBowAdjust(kind, value)
    local B = UCam.BodyBow
    local v = math.clamp(tonumber(value) or 0, -6, 6)
    local o = B.Offset or Vector3.new(0, 0, 0)
    if kind == "x" then
        B.Offset = Vector3.new(v, o.Y, o.Z)
    elseif kind == "z" then
        B.Offset = Vector3.new(o.X, o.Y, v)
    else
        B.Offset = Vector3.new(o.X, v, o.Z)
    end
end

--- v14.20: nombres de las piezas del modelo del objetivo del moño, para
-- el desplegable de la pestana Cuerpo (ordenados y sin raices ni repetidos).
function UCam.bowBodyParts()
    local B = UCam.BodyBow
    local character = nil
    if B.TargetName then
        local chosen = UCam.Players:FindFirstChild(B.TargetName)
        if chosen then character = bowRigFor(chosen) end
    end
    if not character then
        character = UCam.player and bowRigFor(UCam.player) or nil
    end
    if not character then
        if UCam.refreshCharacterRefs then UCam.refreshCharacterRefs() end
        character = UCam.character
    end
    local names, seen = {}, {}
    if character then
        for _, desc in ipairs(character:GetDescendants()) do
            if desc:IsA("BasePart") and desc.Name ~= "HumanoidRootPart"
                and desc.Name ~= "RootPart" and not seen[desc.Name] then
                seen[desc.Name] = true
                names[#names + 1] = desc.Name
            end
        end
    end
    table.sort(names)
    return names
end

--- Pone o quita el moño rosa. @param target Player o clon (nil = tu personaje)
function UCam.setHairBow(enabled, target)
    local B = UCam.BodyBow
    enabled = enabled == true
    B.Enabled = enabled

    if B._conn then
        local conn = B._conn
        B._conn = nil
        -- v14.18: tambien sale del registry; antes cada vez que se ponia o
        -- quitaba el moño quedaba una entrada muerta en UCam._connections.
        if UCam.untrackConnection then
            pcall(UCam.untrackConnection, conn)
        else
            pcall(function() conn:Disconnect() end)
        end
    end
    for _, entry in ipairs(B._parts) do
        if entry.part then pcall(function() entry.part:Destroy() end) end
    end
    B._parts = {}
    if B._model then
        pcall(function() B._model:Destroy() end)
        B._model = nil
    end
    if B._asset then
        if B._asset.model then pcall(function() B._asset.model:Destroy() end) end
        B._asset = nil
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

    local character = nil
    if chosen then
        if type(chosen) == "table" then
            character = targetCharacter(chosen)
        else
            character = bowRigFor(chosen)
        end
    else
        character = UCam.player and bowRigFor(UCam.player) or nil
        if not character then
            UCam.refreshCharacterRefs()
            character = UCam.character
        end
    end
    if not chosen and not (character and character.Parent) then
        B.Enabled = false
        log("moño: no hay personaje para ponerselo")
        return false, "Sin personaje para poner el moño."
    end

    -- v14.13: si hay un ID de Marketplace se usa ese modelo. Si la descarga
    -- falla, se arma el moño incluido y queda en el log.
    if (tonumber(B.AssetId) or 0) > 0 then
        local asset = loadBowAsset(B.AssetId)
        if asset then
            B._asset = asset
        else
            log("moño: se usa el moño incluido en vez del asset %d", B.AssetId)
        end
    end

    local model = nil
    if not B._asset then
        model = Instance.new("Model")
        model.Name = "UCamHairBow"
        model.Parent = workspace
        B._model = model
    end

    for _, spec in ipairs(BOW_SPECS) do
        -- Con el moño de la Marketplace no se crean las partes rosas.
        if B._asset then break end
        local part = Instance.new("Part")
        part.Name = "UCamBow_" .. spec.Name
        part.Size = spec.Size * B.Scale
        part.Color = B.Color
        part.Material = Enum.Material.SmoothPlastic
        part.Shape = spec.Shape or Enum.PartType.Block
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
            if type(B._target) == "table" then return targetCharacter(B._target) end
            return bowRigFor(B._target)
        end
        -- v14.21: el rig que se ve y se anima (Workspace.Players) manda
        -- sobre Player.Character.
        if UCam.player then
            local rig = bowRigFor(UCam.player)
            if rig and rig.Parent then return rig end
        end
        UCam.refreshCharacterRefs()
        return UCam.character
    end

    local function update()
        if not B.Enabled then return end
        local ch = currentCharacter()
        local cf, m, source = nil, 1, nil
        if ch and ch.Parent then
            cf, m, source = bowAnchor(ch)
        end
        if not cf then
            for _, entry in ipairs(B._parts) do entry.part.Transparency = 1 end
            if B._asset then setAssetBowVisible(B._asset, false) end
            return
        end
        if B._sourceLogged ~= source then
            B._sourceLogged = source
            log("moño anclado a %s en %s (radio de cabeza %.2f)", source,
                ch:GetFullName(), m)
        end
        -- v14.20: ajuste fino en ejes de la pieza ancla. Z positivo es
        -- adelante, por eso se invierte al pasarlo a CFrame.
        local off = B.Offset
        if off and off.Magnitude > 0.0001 then
            cf = cf * CFrame.new(off.X, off.Y, -off.Z)
        end
        if B._asset then
            updateAssetBow(B._asset, cf, m, B.Scale)
            return
        end
        local size = m * B.Scale
        for _, entry in ipairs(B._parts) do
            local spec = entry.spec
            entry.part.Size = spec.Size * size
            entry.part.CFrame = cf
                * CFrame.new(spec.Offset * size)
                * CFrame.Angles(0, 0, math.rad(spec.Roll or 0))
            entry.part.Transparency = 0
        end
    end

    -- v14.21: PreRender corre despues de la animacion del juego (Heartbeat,
    -- fisica y juntas), asi que el moño lee el CFrame ya movido del rig en el
    -- mismo cuadro que se dibuja. Si el executor no lo expone, RenderStepped.
    local rs = UCam.RunService
    local signal = nil
    pcall(function() signal = rs.PreRender end)
    if not signal then signal = rs.RenderStepped end
    B._conn = signal:Connect(function() update() end)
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
