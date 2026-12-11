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
            parts = allBodyParts(character)
            log("%s no tiene la parte '%s' ni huesos utiles: se pintan las %d partes del rig",
                character:GetFullName(), tostring(selection), #parts)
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

-- v14.12: moño redondeado. Cada lazo es un elipsoide (no una tabla) y
-- las colas van cortas y detras de la cabeza, asi no parece una antena.
-- Los tamanos van en unidades del radio de la cabeza (M).
local BOW_SPECS = {
    { Name = "LazoIzq", Size = Vector3.new(0.74, 0.52, 0.26), Offset = Vector3.new(-0.38, 0.16, 0),       Roll =  16, Shape = Enum.PartType.Ball },
    { Name = "LazoDer", Size = Vector3.new(0.74, 0.52, 0.26), Offset = Vector3.new( 0.38, 0.16, 0),       Roll = -16, Shape = Enum.PartType.Ball },
    { Name = "Nudo",    Size = Vector3.new(0.32, 0.32, 0.36), Offset = Vector3.new(0, 0.12, 0.05),                          Shape = Enum.PartType.Ball },
    { Name = "ColaIzq", Size = Vector3.new(0.18, 0.56, 0.14), Offset = Vector3.new(-0.17, -0.20, -0.30), Roll =  12 },
    { Name = "ColaDer", Size = Vector3.new(0.18, 0.56, 0.14), Offset = Vector3.new( 0.17, -0.20, -0.30), Roll = -12 },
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

--- Orientacion del cuerpo: el moño gira como el personaje al caminar.
-- Los huesos exportados traen ejes propios (Blender), asi que no se usan
-- para girar el moño.
local function bodyRotation(character)
    local root = character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart
    if root and root:IsA("BasePart") then
        return root.CFrame.Rotation
    end
    return nil
end

-- v14.12: altura y ancho reales de la cabeza, sacados de las partes que
-- cuelgan del hueso Head. Se recalculan una vez por segundo, no por frame.
local headMetrics = setmetatable({}, { __mode = "k" })
local function headBox(character, headPos)
    local entry = headMetrics[character]
    local now = os.clock()
    if entry and (now - entry.time) < 1 then
        return entry.top, entry.half
    end

    local top, half = nil, nil
    local parts = rigGroups(character)["Cabeza"]
    if parts and #parts > 0 then
        local cx = 0
        for _, part in ipairs(parts) do cx += part.Position.X end
        cx = cx / #parts
        for _, part in ipairs(parts) do
            local t = part.Position.Y + part.Size.Y * 0.5 - headPos.Y
            if not top or t > top then top = t end
            local w = math.abs(part.Position.X - cx) + part.Size.X * 0.5
            if not half or w > half then half = w end
        end
    end

    headMetrics[character] = { time = now, top = top, half = half }
    return top, half
end

--- Punto de la cabeza: hueso Head animado o parte Head.
-- Devuelve CFrame (arriba de la cabeza), radio/escala M y origen.
local function bowAnchor(character)
    local bone = headBone(character)
    local rot = bodyRotation(character)
    if bone then
        local ok, cf = pcall(function() return bone.WorldCFrame end)
        if ok and typeof(cf) == "CFrame" then
            local top, half = headBox(character, cf.Position)
            local m = math.clamp(half or headRadius(character) or 1, 0.6, 2)
            local lift = (top or (m * 1.4)) + 0.04 * m
            local turn = rot or cf.Rotation
            return CFrame.new(cf.Position + turn.UpVector * lift) * turn,
                m, "hueso " .. bone.Name
        end
    end

    local part = headPart(character)
    if part then
        local m = math.clamp(part.Size.X * 0.5, 0.6, 3)
        local turn = rot or part.CFrame.Rotation
        return CFrame.new(part.Position + turn.UpVector * (part.Size.Y * 0.5 + m * 0.1)) * turn,
            m, "parte " .. part.Name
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
            return targetCharacter(B._target)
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
            return
        end
        if B._sourceLogged ~= source then
            B._sourceLogged = source
            log("moño anclado a %s (radio de cabeza %.2f)", source, m)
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
