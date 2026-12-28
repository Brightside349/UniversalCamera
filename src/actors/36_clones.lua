-- ============================================================
-- Universal Camera Pro v12.6 · actors/36_clones
-- Clones locales de un jugador: copias de su personaje que SOLO
-- existen en tu cliente (nadie más las ve) y que no cuentan para el
-- límite de jugadores de la partida. Sirven para grabar tomas con
-- muchos personajes sin invitar a nadie.
--
-- El clon copia las CFrames de las partes del original en cada frame,
-- así reproduce caminar, correr, saltar y cualquier emote sin enviar
-- nada al servidor. Dos modos:
--   "Seguir movimiento": el clon se desplaza igual que el original
--                        conservando la distancia con la que lo pusiste.
--   "Fijar en el sitio":  reproduce la pose/emote pero se queda donde
--                        lo colocaste (ideal para multitudes).
--
-- Dependencias: core/00_config.lua, core/10_utils.lua
-- Expone (UCam.*):
--   Clones (estado en 00_config),
--   spawnClones, deleteClone, clearClones, selectClone, getClonesList,
--   setClonesMode, setClonesPlacement, setCloneLabels,
--   placeSelectedCloneAtCursor, placeSelectedCloneWhereLooking,
--   snapSelectedCloneToGround, rotateSelectedClone,
--   rebuildClonesFor, refreshClones, stopClones
--
-- v12.7: diseño capturado. Cada clon guarda el modelo con el que se creó
-- (KeepDesign). Si el jugador cambia de personaje con el panel del juego,
-- el clon mantiene ese diseño y sigue copiando el movimiento del personaje
-- nuevo emparejando partes por rol de rig (R6/R15). Expone además
-- setClonesKeepDesign, recaptureCloneDesign, getCloneTargets y
-- getCloneByLabel (este último para pintar clones desde "Cuerpo").
-- ============================================================
local UCam = _G.UCam
local C = UCam.Clones

local MODE_FOLLOW = "Seguir movimiento"
local LAYOUT_GRID = "Cuadricula"
local LAYOUT_ROW  = "Fila"
local LAYOUT_RING = "Circulo"

-- v14.15 / v14.25: el clon guarda sus poses en espacio local con marca de
-- tiempo real (os.clock) para reproducir el emote completo a 1.0x sin importar
-- UpdateHz, los FPS ni el LOD por distancia. Hasta 20 s / 1200 poses a 60 Hz,
-- con asignacion lazy para no gastar memoria innecesaria.
local MAX_POSE_SAMPLES  = 1200
local MAX_POSE_DURATION = 20
local MIN_RECORD_DT     = 1 / 60
local DEFAULT_UPDATE_HZ = 60

-- ============================================================
-- HELPERS INTERNOS
-- ============================================================

--- Devuelve personaje/vida/raíz del jugador si están listos.
local function sourceCharacter(player)
    if not player or not player:IsA("Player") then return nil end
    local char = player.Character
    if not char or not char.Parent then return nil end
    local humanoid = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    if not (humanoid and root) then return nil end
    return char, humanoid, root
end

local function selectedClone()
    local clone = C.Items[C.Selected]
    return clone, C.Selected
end

-- v14.13: logs de clones. Sirven para ver cuando un clon se reengancha al
-- mismo modelo y cuando se rehace porque el jugador cambio de personaje.
local LOG = "[UCam Clones]"
local function log(fmt, ...)
    print(LOG .. " " .. string.format(fmt, ...))
end

--- Recolecta BaseParts y su ruta relativa en un solo recorrido DFS (O(N)).
local function collectPartsWithPath(model)
    local byPath = {}
    local list = {}
    local function walk(node, prefix)
        for _, child in ipairs(node:GetChildren()) do
            local path = prefix == "" and child.Name or (prefix .. "/" .. child.Name)
            if child:IsA("BasePart") then
                list[#list + 1] = { part = child, path = path }
                if byPath[path] == nil then
                    byPath[path] = child
                end
            end
            walk(child, path)
        end
    end
    walk(model, "")
    return list, byPath
end

--- Empareja en O(N) las partes de `origRoot` y `cloneRoot` sin generar strings
-- de ruta. Tambien prepara cada BasePart, aplica transparencia guardada,
-- detecta Humanoid/HumanoidRootPart y junta scripts/animators a eliminar.
local function prepareAndPairClone(origRoot, cloneRoot, hiddenSaved, configurePart)
    local pairs_ = {}
    local doomed = {}
    local humanoid = nil
    local rootPart = nil

    local function processMatch(origNode, cloneNode)
        if cloneNode:IsA("BasePart") then
            if configurePart then
                cloneNode.Anchored = true
                cloneNode.CanCollide = false
                cloneNode.CanQuery = false
                cloneNode.CanTouch = false
                cloneNode.Massless = true
                cloneNode.CastShadow = (C.CastShadows ~= false)
            end
            if hiddenSaved and origNode then
                local value = hiddenSaved[origNode]
                cloneNode.Transparency = (value ~= nil) and value or origNode.Transparency
            end
            if origNode and origNode:IsA("BasePart") then
                pairs_[#pairs_ + 1] = { orig = origNode, clone = cloneNode }
            end
            if not rootPart and cloneNode.Name == "HumanoidRootPart" and cloneNode.Parent == cloneRoot then
                rootPart = cloneNode
            end
        elseif hiddenSaved and origNode and cloneNode:IsA("Decal") then
            local value = hiddenSaved[origNode]
            cloneNode.Transparency = (value ~= nil) and value or origNode.Transparency
        elseif configurePart and (cloneNode:IsA("Script") or cloneNode:IsA("LocalScript")) then
            doomed[#doomed + 1] = cloneNode
        elseif not humanoid and cloneNode:IsA("Humanoid") and cloneNode.Parent == cloneRoot then
            humanoid = cloneNode
        end
    end

    local function walk(origNode, cloneNode)
        local origKids = origNode:GetChildren()
        local cloneKids = cloneNode:GetChildren()
        local sameOrder = (#origKids == #cloneKids)
        if sameOrder then
            for i = 1, #origKids do
                local ok = origKids[i]
                local ck = cloneKids[i]
                if ok.Name ~= ck.Name or ok.ClassName ~= ck.ClassName then
                    sameOrder = false
                    break
                end
            end
        end

        if sameOrder then
            for i = 1, #cloneKids do
                local ok = origKids[i]
                local ck = cloneKids[i]
                processMatch(ok, ck)
                walk(ok, ck)
            end
            return
        end

        -- Fallback O(N) por buckets (nombre + clase) cuando algun hijo no es
        -- Archivable o el arbol difiere ligeramente.
        local buckets = {}
        local cursor = {}
        for i = 1, #origKids do
            local ok = origKids[i]
            local key = ok.Name .. "\0" .. ok.ClassName
            local b = buckets[key]
            if b then b[#b + 1] = ok else buckets[key] = { ok } end
        end
        for i = 1, #cloneKids do
            local ck = cloneKids[i]
            local key = ck.Name .. "\0" .. ck.ClassName
            local b = buckets[key]
            local match = nil
            if b then
                local idx = (cursor[key] or 0) + 1
                match = b[idx]
                if match then cursor[key] = idx end
            end
            processMatch(match, ck)
            if match then
                walk(match, ck)
            else
                -- Sin pareja en el original: aun hay que configurar/limpiar el subarbol.
                local function cleanOnly(node)
                    for _, child in ipairs(node:GetChildren()) do
                        processMatch(nil, child)
                        cleanOnly(child)
                    end
                end
                cleanOnly(ck)
            end
        end
    end

    walk(origRoot, cloneRoot)
    return pairs_, doomed, humanoid, rootPart
end

--- Empareja en O(N) un clon recien copiado desde `templateModel` usando
-- `templatePairs` (evita volver a buscar scripts/configurar propiedades).
local function pairFromTemplate(templateModel, templatePairs, cloneModel)
    local origByTemplate = {}
    for i = 1, #templatePairs do
        local p = templatePairs[i]
        origByTemplate[p.clone] = p.orig
    end

    local pairs_ = {}
    local function walk(tNode, cNode)
        local tKids = tNode:GetChildren()
        local cKids = cNode:GetChildren()
        local n = math.min(#tKids, #cKids)
        local aligned = (#tKids == #cKids)
        if aligned then
            for i = 1, n do
                if tKids[i].Name ~= cKids[i].Name or tKids[i].ClassName ~= cKids[i].ClassName then
                    aligned = false
                    break
                end
            end
        end

        if aligned then
            for i = 1, n do
                local tk, ck = tKids[i], cKids[i]
                local orig = origByTemplate[tk]
                if orig and ck:IsA("BasePart") then
                    pairs_[#pairs_ + 1] = { orig = orig, clone = ck }
                end
                walk(tk, ck)
            end
            return
        end

        local buckets = {}
        local cursor = {}
        for i = 1, #tKids do
            local tk = tKids[i]
            local key = tk.Name .. "\0" .. tk.ClassName
            local b = buckets[key]
            if b then b[#b + 1] = tk else buckets[key] = { tk } end
        end
        for i = 1, #cKids do
            local ck = cKids[i]
            local key = ck.Name .. "\0" .. ck.ClassName
            local b = buckets[key]
            local match = nil
            if b then
                local idx = (cursor[key] or 0) + 1
                match = b[idx]
                if match then cursor[key] = idx end
            end
            if match then
                local orig = origByTemplate[match]
                if orig and ck:IsA("BasePart") then
                    pairs_[#pairs_ + 1] = { orig = orig, clone = ck }
                end
                walk(match, ck)
            end
        end
    end

    walk(templateModel, cloneModel)
    return pairs_
end

-- ============================================================
-- v12.7: DISEÑO CAPTURADO Y CAMBIO DE PERSONAJE
-- Un clon se crea a partir del modelo del jugador en ese momento. Si el
-- juego permite cambiar de personaje (paneles de selección, private servers),
-- el clon puede seguir usando el diseño viejo y aun así copiar el movimiento
-- del personaje nuevo: las partes se emparejan por rol de rig (R6/R15) en
-- vez de por ruta exacta.
-- ============================================================

local function normalizeName(name)
    return (name:lower():gsub("[%s_%-]", ""))
end

--- Rol de rig de una parte. Los rigs R6 y R15 usan nombres distintos para
-- el mismo hueso, así que se agrupan por rol equivalente.
local RIG_ROLE = {
    humanoidrootpart = "root",
    head             = "head",
    torso            = "torso",
    uppertorso       = "torso",
    lowertorso       = "torso",
    leftarm          = "larm",
    leftupperarm     = "larm",
    leftlowerarm     = "larm_low",
    lefthand         = "larm_hand",
    rightarm         = "rarm",
    rightupperarm    = "rarm",
    rightlowerarm    = "rarm_low",
    righthand        = "rarm_hand",
    leftleg          = "lleg",
    leftupperleg     = "lleg",
    leftlowerleg     = "lleg_low",
    leftfoot         = "lleg_foot",
    rightleg         = "rleg",
    rightupperleg    = "rleg",
    rightlowerleg    = "rleg_low",
    rightfoot        = "rleg_foot",
}

--- Roles que se prueban, en orden, cuando el rol exacto no existe en el
-- personaje nuevo (por ejemplo clon R6 y original R15).
local ROLE_FALLBACK = {
    torso     = { "torso" },
    larm      = { "larm", "larm_low" },
    larm_low  = { "larm_low", "larm" },
    larm_hand = { "larm_hand", "larm_low", "larm" },
    rarm      = { "rarm", "rarm_low" },
    rarm_low  = { "rarm_low", "rarm" },
    rarm_hand = { "rarm_hand", "rarm_low", "rarm" },
    lleg      = { "lleg", "lleg_low" },
    lleg_low  = { "lleg_low", "lleg" },
    lleg_foot = { "lleg_foot", "lleg_low", "lleg" },
    rleg      = { "rleg", "rleg_low" },
    rleg_low  = { "rleg_low", "rleg" },
    rleg_foot = { "rleg_foot", "rleg_low", "rleg" },
}

--- Parte que sirve de apoyo rígido cuando no hay equivalente directo.
local ROLE_ANCHOR = {
    larm_low = "larm", larm_hand = "larm",
    rarm_low = "rarm", rarm_hand = "rarm",
    lleg_low = "lleg", lleg_foot = "lleg",
    rleg_low = "rleg", rleg_foot = "rleg",
}

--- Firma de una parte para reconocer el mismo diseño. Si cambia la malla
-- (Sonic -> Tails, por ejemplo) la parte es otra aunque se llame igual.
local function partSignature(part)
    if part:IsA("MeshPart") then
        return "m:" .. tostring(part.MeshId)
    end
    return string.format("p:%s:%.2f:%.2f:%.2f",
        part.ClassName, part.Size.X, part.Size.Y, part.Size.Z)
end

--- v14.13: comprueba que el personaje nuevo sea del MISMO diseño que el
-- modelo del clon. Antes se emparejaba por rol (Head, Torso...) y al pasar
-- de Sonic a Tails las piezas de Tails se movian con el rig de Sonic: el
-- clon se veia desarmado y en la pose del emote.
local function designMatches(model, char)
    local _, byPath = collectPartsWithPath(char)
    local modelParts = collectPartsWithPath(model)

    local total, same = 0, 0
    for i = 1, #modelParts do
        local entry = modelParts[i]
        total = total + 1
        local other = byPath[entry.path]
        if other and partSignature(other) == partSignature(entry.part) then
            same = same + 1
        end
    end

    if total == 0 then return false end
    return (same / total) >= 0.6
end

--- Empareja las partes del MODELO DEL CLON (diseño que se conserva) con las
-- partes del personaje actual del jugador. Primero por ruta exacta, luego
-- por rol de rig y, si no hay equivalente, la parte se mueve rígida junto a
-- su parte de apoyo (así un antebrazo no se queda flotando).
-- v14.13: solo si el diseño es el mismo (ver designMatches).
local function buildDesignPairs(model, char)
    local charParts, byPath = collectPartsWithPath(char)
    local byRole = {}
    for i = 1, #charParts do
        local desc = charParts[i].part
        local role = RIG_ROLE[normalizeName(desc.Name)]
        if role then
            local list = byRole[role]
            if list then
                list[#list + 1] = desc
            else
                byRole[role] = { desc }
            end
        end
    end

    local modelParts = collectPartsWithPath(model)
    local pairs_ = {}
    local anchorOf = {}
    local unmatched = {}
    for i = 1, #modelParts do
        local entry = modelParts[i]
        local desc = entry.part
        local role = RIG_ROLE[normalizeName(desc.Name)]
        local orig = byPath[entry.path]
        if not orig and role then
            local candidates = ROLE_FALLBACK[role] or { role }
            for _, candidate in ipairs(candidates) do
                local list = byRole[candidate]
                if list and #list > 0 then
                    orig = table.remove(list, 1)
                    break
                end
            end
        end
        if orig then
            pairs_[#pairs_ + 1] = { orig = orig, clone = desc }
            if role and not anchorOf[role] then anchorOf[role] = pairs_[#pairs_] end
        else
            unmatched[#unmatched + 1] = { clone = desc, role = role }
        end
    end

    for _, entry in ipairs(unmatched) do
        -- Solo se anclan partes de rig. Los accesorios y herramientas sin
        -- equivalente se dejan como están: sus soldaduras los siguen solas.
        -- El apoyo es la parte emparejada más cercana (antebrazo → brazo,
        -- pie → pierna) o la raíz.
        local anchor = nil
        if entry.role then
            anchor = anchorOf[ROLE_ANCHOR[entry.role] or "root"] or anchorOf.root
        end
        if anchor and anchor.clone and anchor.orig then
            local anchorPart = anchor.clone
            local ok, rel = pcall(function()
                return anchorPart.CFrame:ToObjectSpace(entry.clone.CFrame)
            end)
            if ok and rel then
                pairs_[#pairs_ + 1] = {
                    orig  = anchor.orig,
                    clone = entry.clone,
                    rel   = rel,
                }
            end
        end
    end

    return pairs_
end

--- v14.25: guarda la pose del clon en espacio LOCAL del root original
-- (rootCF:Inverse() * partCF) junto con su marca de tiempo real (os.clock).
-- Asi el clon puede moverse, rotarse o apoyarse en el suelo incluso despues
-- de congelarse, y el emote se reproduce siempre a 1.0x sin importar UpdateHz,
-- FPS o LOD por distancia.
local function recordPose(clone, rootCF, now)
    if not (clone and rootCF) then return end
    now = now or os.clock()
    if clone.lastPoseTime and (now - clone.lastPoseTime) + 1e-4 < MIN_RECORD_DT then
        return
    end

    local buffer = clone.poseBuffer
    if not buffer then
        buffer = {}
        clone.poseBuffer = buffer
        clone.poseHead = 0
        clone.poseCount = 0
    end

    local head = (clone.poseHead % MAX_POSE_SAMPLES) + 1
    local sample = buffer[head]
    if not sample then
        sample = { t = now, cfs = {} }
        buffer[head] = sample
    else
        sample.t = now
        table.clear(sample.cfs)
    end

    local rootInv = rootCF:Inverse()
    local cfs = sample.cfs
    local pairs_ = clone.pairs
    for i = 1, #pairs_ do
        local pair = pairs_[i]
        local orig = pair.orig
        if orig and orig.Parent then
            local partCF = pair.rel and (orig.CFrame * pair.rel) or orig.CFrame
            cfs[i] = rootInv * partCF
        end
    end

    clone.poseHead = head
    clone.poseCount = math.min((clone.poseCount or 0) + 1, MAX_POSE_SAMPLES)
    clone.lastPoseTime = now
end

--- Copia las poses guardadas (hasta MAX_POSE_DURATION s) a una secuencia
-- ordenada con tiempos normalizados para repetirla en bucle a 1.0x.
local function captureEmoteSequence(clone)
    local buffer = clone.poseBuffer
    local count = math.min(clone.poseCount or 0, MAX_POSE_SAMPLES)
    if not buffer or count == 0 then return 0 end

    local head = clone.poseHead or 0
    local newest = buffer[head]
    if not newest then return 0 end

    local sequence = {}
    local t0 = nil
    for i = 1, count do
        local index = ((head - count + i - 1) % MAX_POSE_SAMPLES) + 1
        local sample = buffer[index]
        if sample and (newest.t - sample.t) <= MAX_POSE_DURATION then
            if not t0 then t0 = sample.t end
            sequence[#sequence + 1] = {
                t = sample.t - t0,
                cfs = sample.cfs,
            }
        end
    end

    local seqLen = #sequence
    if seqLen == 0 then return 0 end

    local rawDuration = sequence[seqLen].t
    local stepDt = (seqLen > 1)
        and math.clamp(rawDuration / (seqLen - 1), MIN_RECORD_DT, 0.25)
        or 0
    local duration = (seqLen > 1) and (rawDuration + stepDt) or 0

    clone.emoteSequence = sequence
    clone.emoteDuration = duration
    -- Arranca en la ultima pose para evitar saltos al congelar.
    clone.emoteTime = (seqLen > 1) and math.max(0, rawDuration) or 0
    clone.emoteCursor = seqLen

    -- Liberar el ring buffer: un clon congelado ya no vuelve a grabar.
    clone.poseBuffer = nil
    clone.poseHead = 0
    clone.poseCount = 0
    return seqLen
end

--- Calcula y aplica la pose actual de un clon congelado respecto a su
-- `clone.anchorCF` actual (siempre movible/rotable/ajustable).
local function applyFrozenPose(clone, useBulk, bulkParts, bulkCFrames)
    local sequence = clone.emoteSequence
    if not sequence or #sequence == 0 then return end
    local anchor = clone.anchorCF
    if not anchor then return end

    local seqLen = #sequence
    local s1, s2, alpha = sequence[1], nil, 0
    if seqLen > 1 and (clone.emoteDuration or 0) > 0 then
        local t = (clone.emoteTime or 0) % clone.emoteDuration
        local cursor = clone.emoteCursor or 1
        if cursor < 1 or cursor > seqLen then cursor = 1 end

        -- Busqueda con cursor O(1) amortizado.
        if sequence[cursor].t > t then
            cursor = 1
        end
        while cursor < seqLen and sequence[cursor + 1].t <= t do
            cursor = cursor + 1
        end
        clone.emoteCursor = cursor

        s1 = sequence[cursor]
        if cursor < seqLen then
            s2 = sequence[cursor + 1]
            local span = s2.t - s1.t
            if span > 1e-5 then
                alpha = math.clamp((t - s1.t) / span, 0, 1)
            end
        else
            -- Ultima muestra -> vuelta suave a la primera muestra.
            s2 = sequence[1]
            local span = clone.emoteDuration - s1.t
            if span > 1e-5 then
                alpha = math.clamp((t - s1.t) / span, 0, 1)
            end
        end
    end

    local cfs1 = s1 and s1.cfs
    local cfs2 = s2 and s2.cfs
    if not cfs1 then return end

    local pairs_ = clone.pairs
    local canLerp = (alpha > 0.001 and alpha < 0.999 and cfs2 ~= nil)
    for i = 1, #pairs_ do
        local rel1 = cfs1[i]
        if rel1 then
            local rel = rel1
            if canLerp then
                local rel2 = cfs2[i]
                if rel2 and type(rel1.Lerp) == "function" then
                    rel = rel1:Lerp(rel2, alpha)
                end
            end
            local target = anchor * rel
            local part = pairs_[i].clone
            if part and part.Parent then
                if useBulk and bulkParts and bulkCFrames then
                    bulkParts[#bulkParts + 1] = part
                    bulkCFrames[#bulkCFrames + 1] = target
                else
                    part.CFrame = target
                end
            end
        end
    end
end

--- Repite el emote guardado en un clon congelado avanzando por dt real.
local function playFrozenEmote(clone, dt, useBulk, bulkParts, bulkCFrames)
    local sequence = clone.emoteSequence
    if not sequence or #sequence == 0 then return end
    local duration = clone.emoteDuration or 0
    if #sequence > 1 and duration > 0 then
        local adv = math.clamp(tonumber(dt) or 0, 0, 0.25)
        clone.emoteTime = ((clone.emoteTime or 0) + adv) % duration
    end
    applyFrozenPose(clone, useBulk, bulkParts, bulkCFrames)
end

--- v14.14: deja el clon congelado con el modelo y la pose que tenia.
-- Se usa cuando el jugador cambia a otro modelo (Sonic -> Tails) y el
-- usuario quiere guardar la toma vieja: el clon se queda como estaba en
-- vez de rehacerse con el modelo nuevo y desarmarse.
-- v14.15 / v14.25: ademas repite las poses guardadas a 1.0x real y conserva
-- su posicion visual exacta si venia en modo "Seguir movimiento".
local function freezeClone(clone, why)
    if not clone or clone.frozen then return end
    clone.frozen = true

    if C.Mode == MODE_FOLLOW and clone.baseRoot and clone.lastRootCF then
        clone.anchorCF = clone.anchorCF * (clone.baseRoot:Inverse() * clone.lastRootCF)
        clone.baseRoot = nil
        clone._baseRootCached = nil
        clone._baseRootInv = nil
    end

    local poses = captureEmoteSequence(clone)
    clone._lastBase = nil
    if poses > 0 then
        log("clon %02d congelado con el modelo anterior (%s); sigue el emote guardado (%d poses, %.2fs)",
            clone.index or 0, tostring(why or "cambio de modelo"), poses, clone.emoteDuration or 0)
    else
        log("clon %02d congelado con el modelo anterior (%s); sin poses guardadas, queda quieto",
            clone.index or 0, tostring(why or "cambio de modelo"))
    end
end

--- Reengancha un clon al personaje actual de su jugador SIN tocar su modelo.
local function rebindDesign(clone, char, root)
    if not (clone and clone.model and clone.model.Parent and char and root) then return false end
    if not designMatches(clone.model, char) then return false end
    clone._lastRebind = char
    local newPairs = buildDesignPairs(clone.model, char)
    if #newPairs == 0 then return false end
    log("clon %02d: sigue el movimiento del mismo modelo (%d partes)",
        clone.index or 0, #newPairs)
    clone.pairs         = newPairs
    clone.sourceChar    = char
    clone.sourceRoot    = root
    clone.baseRoot      = (C.Mode == MODE_FOLLOW) and root.CFrame or nil
    clone._baseRootInv  = nil
    clone._baseRootCached = nil
    clone.lastRootPos   = root.Position
    clone.lastRootCF    = root.CFrame
    clone._lastBase     = nil
    return true
end

--- Altura de la raíz sobre los pies, para apoyar el clon en el suelo.
-- Ignora partes invisibles/hitboxes gigantes y usa HipHeight en rigs R15.
local function computeFootOffset(char, root, humanoid)
    humanoid = humanoid or char:FindFirstChildOfClass("Humanoid")
    if humanoid then
        local ok, offset = pcall(function()
            if humanoid.RigType == Enum.HumanoidRigType.R15 and humanoid.HipHeight > 0.1 then
                return humanoid.HipHeight + root.Size.Y * 0.5
            end
            return nil
        end)
        if ok and offset then
            return math.clamp(offset, 0.5, 12)
        end
    end

    local lowest = math.huge
    local fallbackLowest = math.huge
    for _, desc in ipairs(char:GetDescendants()) do
        if desc:IsA("BasePart") then
            local s = desc.Size
            local cf = desc.CFrame
            local halfY = (math.abs(cf.RightVector.Y) * s.X
                + math.abs(cf.UpVector.Y) * s.Y
                + math.abs(cf.LookVector.Y) * s.Z) * 0.5
            local bottom = desc.Position.Y - halfY
            if bottom < fallbackLowest then fallbackLowest = bottom end
            if desc ~= root and desc.Transparency < 0.99 and s.Magnitude <= 16 then
                if bottom < lowest then lowest = bottom end
            end
        end
    end
    local picked = (lowest ~= math.huge) and lowest or fallbackLowest
    if picked == math.huge then return root.Size.Y * 0.5 end
    return math.clamp(root.Position.Y - picked, 0.5, 12)
end

--- Apaga de forma segura el Humanoid y destruye su Animator si procede.
-- Nota: Humanoid.Enabled NO existe en Roblox; el error previo dentro de pcall
-- impedia que se ejecutara EvaluateStateMachine = false.
local function disableCloneHumanoid(humanoid, disabled)
    if not humanoid then return end
    if disabled then
        pcall(function() humanoid:ChangeState(Enum.HumanoidStateType.Physics) end)
        pcall(function() humanoid.EvaluateStateMachine = false end)
        for _, state in ipairs({
            Enum.HumanoidStateType.Running,
            Enum.HumanoidStateType.Climbing,
            Enum.HumanoidStateType.Swimming,
            Enum.HumanoidStateType.Freefall,
            Enum.HumanoidStateType.Jumping,
            Enum.HumanoidStateType.Ragdoll,
            Enum.HumanoidStateType.GettingUp,
        }) do
            pcall(function() humanoid:SetStateEnabled(state, false) end)
        end
    else
        pcall(function() humanoid.EvaluateStateMachine = true end)
    end
end

--- Configura el Humanoid del clon y destruye los scripts/Animator recolectados.
local function finalizeCloneModel(model, doomed, humanoid, rootPart)
    if doomed then
        for i = 1, #doomed do
            pcall(function() doomed[i]:Destroy() end)
        end
    end

    if humanoid then
        pcall(function()
            humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
            humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
            humanoid.BreakJointsOnDeath = false
            humanoid.WalkSpeed = 0
            humanoid.JumpPower = 0
            humanoid.AutoRotate = false
        end)
        if C.DisableHumanoid ~= false then
            disableCloneHumanoid(humanoid, true)
            local animator = humanoid:FindFirstChildOfClass("Animator")
            if animator then
                pcall(function() animator:Destroy() end)
            end
        end
    end

    if rootPart then
        model.PrimaryPart = rootPart
    else
        local root = model:FindFirstChild("HumanoidRootPart")
        if root then model.PrimaryPart = root end
    end
end

--- Etiqueta opcional con el número del clon (ayuda a ubicarlo).
local function applyLabel(clone)
    local root = clone.model and clone.model:FindFirstChild("HumanoidRootPart")
    if not root then return end
    local old = root:FindFirstChild("UCamCloneTag")
    if old then old:Destroy() end
    if not C.ShowLabels then return end

    local gui = Instance.new("BillboardGui")
    gui.Name = "UCamCloneTag"
    gui.Size = UDim2.fromOffset(36, 20)
    gui.StudsOffset = Vector3.new(0, 2.4, 0)
    gui.AlwaysOnTop = true
    gui.LightInfluence = 0

    local label = Instance.new("TextLabel")
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 1
    label.Font = Enum.Font.SourceSansBold
    label.TextSize = 14
    label.TextColor3 = Color3.fromRGB(255, 210, 90)
    label.TextStrokeColor3 = Color3.new(0, 0, 0)
    label.TextStrokeTransparency = 0
    label.Text = string.format("%02d", clone.index or 0)
    label.Parent = gui
    gui.Parent = root
end

local function renumberClones()
    for i, clone in ipairs(C.Items) do
        clone.index = i
        applyLabel(clone)
    end
end

--- Parámetros de raycast que ignoran personajes y clones (cacheado).
local function invalidateRaycastCache()
    C._rayParams = nil
end

local function buildRaycastParams()
    if C._rayParams then return C._rayParams end
    local exclude = {}
    if UCam.character then exclude[#exclude + 1] = UCam.character end
    for _, player in ipairs(UCam.Players:GetPlayers()) do
        if player.Character then exclude[#exclude + 1] = player.Character end
    end
    for _, clone in ipairs(C.Items) do
        if clone.model then exclude[#exclude + 1] = clone.model end
    end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = exclude
    params.IgnoreWater = true
    C._rayParams = params
    return params
end

--- Posición del cursor proyectada sobre el mapa (nil si mira al cielo).
local function cursorWorldPoint()
    local cam = workspace.CurrentCamera
    if not cam then return nil end

    local origin, direction
    local loc = UCam.UserInputService:GetMouseLocation()
    if loc and cam.ViewportPointToRay then
        local ray = cam:ViewportPointToRay(loc.X, loc.Y)
        origin, direction = ray.Origin, ray.Direction
    else
        local playerMouse = UCam.player and UCam.player:GetMouse()
        if playerMouse and playerMouse.UnitRay then
            origin = playerMouse.UnitRay.Origin
            direction = playerMouse.UnitRay.Direction
        end
    end
    if not origin or not direction then return nil end

    local result = workspace:Raycast(origin, direction * 4000, buildRaycastParams())
    if not result then return nil end
    return result.Position
end

--- Punto del mapa donde mira el centro de la cámara.
local function cameraWorldPoint()
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    local result = workspace:Raycast(
        cam.CFrame.Position,
        cam.CFrame.LookVector * 4000,
        buildRaycastParams()
    )
    if not result then return nil end
    return result.Position
end

--- Suelo justo debajo de un punto (para snap vertical).
local function groundPointBelow(point, dropHeight, topMargin)
    local margin = topMargin or 1.5
    local result = workspace:Raycast(
        point + Vector3.new(0, margin, 0),
        Vector3.new(0, -(margin + (dropHeight or 500)), 0),
        buildRaycastParams()
    )
    if result then return result.Position end
    return nil
end

--- Aplica inmediatamente el cambio de `anchorCF` si el clon esta congelado.
local function syncCloneAnchor(clone)
    clone._lastBase = nil
    if clone.frozen then
        applyFrozenPose(clone, false)
    end
end

local function positionCloneAt(clone, worldPoint)
    if not (clone and worldPoint) then return false end
    local point = worldPoint
    if C.SnapToGround then
        local ground = groundPointBelow(worldPoint, 500, 1.5)
        if ground then point = ground end
    end
    local anchor = CFrame.new(point + Vector3.new(0, clone.footOffset + 0.05, 0))
        * clone.anchorCF.Rotation
    clone.anchorCF = anchor

    -- En modo "Seguir", fijar la referencia actual para que el clon
    -- aparezca justo donde acabas de hacer clic.
    if not clone.frozen and C.Mode == MODE_FOLLOW then
        local _, _, root = sourceCharacter(clone.source)
        clone.baseRoot = root and root.CFrame or nil
        clone._baseRootCached = nil
        clone._baseRootInv = nil
    end
    syncCloneAnchor(clone)
    return true
end

-- ============================================================
-- CREACIÓN DE MODELOS
-- ============================================================

--- Posiciona las partes del clon antes de parentarlo al workspace.
local function applyInitialPose(clone, root)
    local base
    if C.Mode == MODE_FOLLOW and clone.baseRoot then
        base = clone.anchorCF * clone.baseRoot:Inverse()
    else
        base = clone.anchorCF * root.CFrame:Inverse()
    end
    local pairs_ = clone.pairs
    for i = 1, #pairs_ do
        pairs_[i].clone.CFrame = base * pairs_[i].orig.CFrame
    end
end

--- Crea el modelo clonado y lo posiciona en su anclaje.
-- Si `template` se proporciona, clona desde el primer clon ya limpio en vez de
-- volver a clonar scripts/animators del personaje original.
local function instantiateClone(char, root, anchorCF, baseRoot, footOffset, template)
    local hiddenSaved = (UCam.Hud and UCam.Hud.CharacterHidden)
        and (UCam.Hud.Transparencies or {}) or nil

    local model, partPairs
    if template and template.model then
        local ok, m = pcall(function() return template.model:Clone() end)
        if not ok or not m then return nil end
        model = m
        partPairs = pairFromTemplate(template.model, template.pairs, model)
        if #partPairs == 0 then
            pcall(function() model:Destroy() end)
            return nil
        end
        local cloneRoot = model:FindFirstChild("HumanoidRootPart")
        if cloneRoot then model.PrimaryPart = cloneRoot end
    else
        local ok, m = pcall(function() return char:Clone() end)
        if not ok or not m then return nil end
        model = m
        model.Name = "UCam_Clone"
        local doomed, humanoid, rootPart
        partPairs, doomed, humanoid, rootPart = prepareAndPairClone(char, model, hiddenSaved, true)
        if #partPairs == 0 then
            pcall(function() model:Destroy() end)
            return nil
        end
        finalizeCloneModel(model, doomed, humanoid, rootPart)
    end

    local clone = {
        model       = model,
        pairs       = partPairs,
        sourceChar  = char,
        sourceRoot  = root,
        anchorCF    = anchorCF,
        baseRoot    = (C.Mode == MODE_FOLLOW) and (baseRoot or root.CFrame) or nil,
        footOffset  = footOffset,
        lastRootCF  = root.CFrame,
        lastRootPos = root.Position,
    }

    -- Posicionar antes de entrar al workspace: evita un frame en el
    -- sitio original con todos los clones amontonados.
    applyInitialPose(clone, root)
    -- Registrar la pose inicial por si el jugador cambia de modelo al instante.
    recordPose(clone, root.CFrame, os.clock())

    model.Parent = workspace
    UCam.trackInstance(model, "Clones:model")
    return clone
end

--- Rehace el modelo de un clon (respawn o cambio de apariencia).
local function rebuildOne(clone, char, root)
    local hiddenSaved = (UCam.Hud and UCam.Hud.CharacterHidden)
        and (UCam.Hud.Transparencies or {}) or nil

    local ok, model = pcall(function() return char:Clone() end)
    if not ok or not model then return false end

    model.Name = "UCam_Clone"
    local partPairs, doomed, humanoid, rootPart = prepareAndPairClone(char, model, hiddenSaved, true)
    if #partPairs == 0 then
        pcall(function() model:Destroy() end)
        return false
    end
    finalizeCloneModel(model, doomed, humanoid, rootPart)

    local oldModel = clone.model
    clone.model = model
    clone.pairs = partPairs
    clone.sourceChar = char
    clone.sourceRoot = root
    clone.footOffset = computeFootOffset(char, root, humanoid)
    clone.frozen = false
    clone.poseBuffer = nil
    clone.poseCount = 0
    clone.poseHead = 0
    clone.lastPoseTime = nil
    clone.emoteSequence = nil
    clone.emoteDuration = nil
    clone.emoteTime = nil
    clone.emoteCursor = nil
    clone.baseRoot = (C.Mode == MODE_FOLLOW) and root.CFrame or nil
    clone.lastRootCF = root.CFrame
    clone.lastRootPos = root.Position
    -- v12.7: el modelo cambió, así que el espejo debe reescribir todo.
    clone._lastBase = nil
    clone._lastRebind = char
    clone._baseRootCached = nil
    clone._baseRootInv = nil

    applyInitialPose(clone, root)
    recordPose(clone, root.CFrame, os.clock())

    model.Parent = workspace
    UCam.trackInstance(model, "Clones:model")
    if oldModel then
        UCam.untrackInstance(oldModel)
        pcall(function() oldModel:Destroy() end)
    end
    invalidateRaycastCache()
    applyLabel(clone)
    return true
end

--- Si el jugador respawnea, reconstruye sus clones en el mismo sitio.
local function ensureSourceTracking(player)
    if not player or C._charConns[player] then return end
    local conn = player.CharacterAdded:Connect(function(char)
        -- CharacterAdded llega antes de que el personaje termine de
        -- ensamblarse: esperar la raíz evita reconstruir dos veces.
        invalidateRaycastCache()
        task.spawn(function()
            if char and char.Parent then
                char:WaitForChild("HumanoidRootPart", 5)
                task.wait()
            end
            invalidateRaycastCache()
            if UCam.rebuildClonesFor then UCam.rebuildClonesFor(player) end
        end)
    end)
    C._charConns[player] = UCam.trackConnection(conn, "Clones:CharacterAdded")
end

local function releaseSourceTracking(player)
    for _, clone in ipairs(C.Items) do
        if clone.source == player then return end
    end
    local conn = C._charConns[player]
    if conn then
        UCam.untrackConnection(conn)
        C._charConns[player] = nil
    end
end

-- ============================================================
-- LOOP DE ESPEJO
-- ============================================================

--- Copia las poses a todos los clones.
-- Optimizaciones v12.6:
--   1) limite de tasa (UpdateHz): no hace falta copiar a 60 Hz.
--   2) LOD por distancia: los clones lejanos se actualizan 1 de cada N ticks.
--   3) solo se escribe la parte si su CFrame de origen o la base cambiaron.
--   4) una sola llamada a BulkMoveTo por tick en vez de cientos de escrituras.
local function updateClones(dt)
    if #C.Items == 0 then return end

    local rate = math.clamp(tonumber(C.UpdateHz) or DEFAULT_UPDATE_HZ, 10, 60)
    C._accum = (C._accum or 0) + (dt or 0)
    if C._accum + 1e-4 < (1 / rate) then return end
    local stepDt = math.min(C._accum, 0.25)
    C._accum = 0
    local now = os.clock()
    -- Solo para diagnostico: escrituras del ultimo tick (no cuesta nada).
    C._lastWrites = 0

    local cam = workspace.CurrentCamera
    local camPos = cam and cam.CFrame.Position
    C._tick = (C._tick or 0) + 1

    -- BulkMoveTo mueve partes ancladas y sin colision en un solo lote.
    local useBulk = C._bulkSupported
    if useBulk == nil then
        useBulk = type(workspace.BulkMoveTo) == "function"
        C._bulkSupported = useBulk
    end

    local bulkParts, bulkCFrames
    if useBulk then
        bulkParts = C._bulkParts
        bulkCFrames = C._bulkCFrames
        if not bulkParts then
            bulkParts = {}
            bulkCFrames = {}
            C._bulkParts = bulkParts
            C._bulkCFrames = bulkCFrames
        else
            table.clear(bulkParts)
            table.clear(bulkCFrames)
        end
    end

    local follow = (C.Mode == MODE_FOLLOW)
    local invCache = C._invCache
    if not invCache then
        invCache = {}
        C._invCache = invCache
    else
        table.clear(invCache)
    end

    local farDistance = tonumber(C.FarDistance) or 0
    local farSkip = math.max(1, math.floor(tonumber(C.FarSkip) or 2))

    for _, clone in ipairs(C.Items) do
        if clone.frozen then
            playFrozenEmote(clone, stepDt, useBulk, bulkParts, bulkCFrames)
            continue
        end
        local model = clone.model
        local player = clone.source
        local char = clone.sourceChar

        -- v12.7: el jugador cambió de personaje (panel de selección del juego).
        -- Si se conserva el diseño, el clon mantiene su modelo y solo cambia
        -- la fuente de movimiento. Si no, CharacterAdded lo reconstruye.
        if C.KeepDesign and player and char and player.Character ~= char
                and clone._lastRebind ~= player.Character then
            local newChar, _, newRoot = sourceCharacter(player)
            if newChar and newRoot then
                local rebound = rebindDesign(clone, newChar, newRoot)
                if not rebound and C.KeepDesign then
                    if C.KeepOldModel then
                        -- Otro modelo (Sonic -> Amy) y el usuario quiere
                        -- conservar la toma: el clon se queda como estaba.
                        freezeClone(clone, "el jugador usa otro modelo")
                        clone._lastRebind = newChar
                        playFrozenEmote(clone, stepDt, useBulk, bulkParts, bulkCFrames)
                        continue
                    end
                    -- Sin "conservar": se rehace el clon con el diseño nuevo.
                    log("clon %02d: el jugador usa otro modelo; se rehace el clon",
                        clone.index or 0)
                    rebuildOne(clone, newChar, newRoot)
                    model = clone.model
                end
                clone._lastRebind = newChar
                char = clone.sourceChar
            else
                clone._lastRebind = player.Character
            end
        end

        local root = clone.sourceRoot
        if root and not root.Parent then root = nil end
        if not (char and char.Parent and root) then
            local c, _, r = sourceCharacter(player)
            if c and r then
                char, root = c, r
                clone.sourceChar = c
                clone.sourceRoot = r
            end
        end

        if model and model.Parent and char and char.Parent and root then
            clone.sourceRoot = root
            local rootCF = root.CFrame

            -- Si el original se teletransporta, reanclar la base.
            if follow then
                if clone.lastRootPos and (root.Position - clone.lastRootPos).Magnitude > 60 then
                    clone.baseRoot = rootCF
                end
                clone.lastRootPos = root.Position
            end
            clone.lastRootCF = rootCF

            -- LOD: lejos de la camara se actualiza menos a menudo.
            local far = camPos and farDistance > 0
                and (root.Position - camPos).Magnitude > farDistance
            if not (far and (C._tick % farSkip ~= 0)) then
                local base
                if follow and clone.baseRoot then
                    if clone._baseRootCached ~= clone.baseRoot or not clone._baseRootInv then
                        clone._baseRootCached = clone.baseRoot
                        clone._baseRootInv = clone.baseRoot:Inverse()
                    end
                    base = clone.anchorCF * clone._baseRootInv
                else
                    -- Cacheados por jugador: muchos clones comparten original.
                    -- Se reutiliza la tabla para no generar basura cada tick.
                    local key = clone.source
                    if key == nil then
                        -- Defensivo: un clon nunca puede quedar sin origen.
                        clone.source = clone.source or C.SourcePlayer
                        key = clone.source
                    end
                    local entry = key and invCache[key]
                    if not entry then
                        entry = {}
                        if key ~= nil then invCache[key] = entry end
                    end
                    if entry.cf ~= rootCF then
                        entry.cf = rootCF
                        entry.inv = rootCF:Inverse()
                    end
                    base = clone.anchorCF * entry.inv
                end

                local baseChanged = (clone._lastBase ~= base)
                local pairs_ = clone.pairs
                local writes = 0
                for i = 1, #pairs_ do
                    local pair = pairs_[i]
                    local orig = pair.orig
                    if orig.Parent then
                        local origCF = orig.CFrame
                        if baseChanged or pair._lastOrig ~= origCF then
                            -- pair.rel: parte sin equivalente exacto en el modelo
                            -- nuevo; se mueve rígida junto a su parte de apoyo.
                            local target
                            if pair.rel then
                                target = base * origCF * pair.rel
                            else
                                target = base * origCF
                            end
                            if useBulk then
                                bulkParts[#bulkParts + 1] = pair.clone
                                bulkCFrames[#bulkCFrames + 1] = target
                            else
                                pair.clone.CFrame = target
                            end
                            pair._lastOrig = origCF
                            writes = writes + 1
                        end
                    end
                end
                clone._lastBase = base
                if writes > 0 then recordPose(clone, rootCF, now) end
                C._lastWrites = (C._lastWrites or 0) + writes
            end
        end
    end

    if useBulk and #bulkParts > 0 then
        local mode = Enum.BulkMoveMode and Enum.BulkMoveMode.FireCFrameChanged
        local ok = pcall(function()
            workspace:BulkMoveTo(bulkParts, bulkCFrames, mode)
        end)
        if not ok then
            -- Fallback defensivo: escribir una a una y no volver a intentarlo.
            C._bulkSupported = false
            for i = 1, #bulkParts do
                pcall(function() bulkParts[i].CFrame = bulkCFrames[i] end)
            end
        end
    end

    -- Media suavizada para el diagnostico (evita valores de 0 en un tick
    -- en el que todo estaba quieto).
    C._avgWrites = (C._avgWrites or 0) * 0.9 + (C._lastWrites or 0) * 0.1
end

local function ensureRenderLoop()
    if C._renderConn then return end
    C._renderConn = UCam.trackConnection(
        UCam.RunService.RenderStepped:Connect(updateClones),
        "Clones:Render"
    )
end

local function stopRenderLoop()
    if C._renderConn then
        UCam.untrackConnection(C._renderConn)
        C._renderConn = nil
    end
end

-- ============================================================
-- POSICIÓN INICIAL / FORMACIÓN
-- ============================================================

--- CF de raíz frente a la cámara (o sobre el primer suelo que mire).
local function defaultAnchor(sourceRoot, footOffset)
    local pos
    local point = cameraWorldPoint()
    if point then
        pos = point
    else
        local cam = workspace.CurrentCamera
        if cam then
            pos = cam.CFrame.Position + cam.CFrame.LookVector * 20
        else
            local char = UCam.character
            local root = char and char:FindFirstChild("HumanoidRootPart")
            pos = root and (root.Position + Vector3.new(0, 0, -12)) or Vector3.new(0, 8, 0)
        end
    end
    if C.SnapToGround then
        local ground = groundPointBelow(pos)
        if ground then pos = ground end
    end
    return CFrame.new(pos + Vector3.new(0, footOffset + 0.05, 0)) * sourceRoot.CFrame.Rotation
end

--- Distribuye N anclajes alrededor del punto base.
local function formationAnchor(baseCF, index, count, layout, spacing)
    if layout == LAYOUT_ROW then
        local offset = (index - (count + 1) / 2) * spacing
        return baseCF * CFrame.new(offset, 0, 0)
    elseif layout == LAYOUT_RING then
        local radius = math.max(spacing, spacing * count / (2 * math.pi))
        local angle = ((index - 1) / count) * math.pi * 2
        return baseCF * CFrame.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
    end
    -- Cuadricula
    local cols = math.max(1, math.ceil(math.sqrt(count)))
    local rows = math.max(1, math.ceil(count / cols))
    local col = (index - 1) % cols
    local row = math.floor((index - 1) / cols)
    local x = (col - (cols - 1) / 2) * spacing
    local z = (row - (rows - 1) / 2) * spacing
    return baseCF * CFrame.new(x, 0, z)
end

-- ============================================================
-- API PÚBLICA
-- ============================================================

--- Clona a un jugador N veces de forma local.
-- @param opts table { player, count, layout, spacing, cf }
-- @return placed number, err string|nil
function UCam.spawnClones(opts)
    opts = opts or {}
    local player = opts.player or C.SourcePlayer or UCam.player
    if not player or not player:IsA("Player") or not player.Parent then
        player = UCam.player
    end

    local char, humanoid, root = sourceCharacter(player)
    if not char then
        return 0, "Ese jugador todavía no tiene personaje. Inténtalo en un momento."
    end

    local remaining = C.MaxClones - #C.Items
    if remaining <= 0 then
        return 0, ("Tope de %d clones alcanzado. Elimina alguno primero."):format(C.MaxClones)
    end

    local count = math.floor(tonumber(opts.count) or C.Count or 1)
    count = math.clamp(count, 1, remaining)

    local layout = opts.layout or C.Layout or LAYOUT_GRID
    local spacing = math.clamp(tonumber(opts.spacing) or C.Spacing or 3.5, 1, 30)
    local footOffset = computeFootOffset(char, root, humanoid)

    local baseCF = opts.cf
    if typeof(baseCF) ~= "CFrame" then
        baseCF = defaultAnchor(root, footOffset)
    end

    C.SourcePlayer = player

    -- Clonar #1 siempre como plantilla limpia: los siguientes se copian desde
    -- este modelo ya sin scripts ni Animator y con las propiedades listas.
    local firstAnchor = formationAnchor(baseCF, 1, count, layout, spacing)
    local template = instantiateClone(char, root, firstAnchor, root.CFrame, footOffset, nil)
    if not template then
        return 0, "No se pudo clonar el personaje."
    end
    template.source = player
    table.insert(C.Items, template)
    ensureSourceTracking(player)
    invalidateRaycastCache()

    local placed = 1
    C.Selected = #C.Items
    renumberClones()
    ensureRenderLoop()

    if count > 1 then
        if opts.async then
            local token = (C._spawnToken or 0) + 1
            C._spawnToken = token
            task.spawn(function()
                local budgetStart = os.clock()
                for i = 2, count do
                    if C._spawnToken ~= token or not (char.Parent and root.Parent) then
                        break
                    end
                    if #C.Items >= C.MaxClones then break end
                    local anchor = formationAnchor(baseCF, i, count, layout, spacing)
                    local clone = instantiateClone(char, root, anchor, root.CFrame, footOffset, template)
                    if clone then
                        clone.source = player
                        table.insert(C.Items, clone)
                        placed = placed + 1
                    end
                    if (os.clock() - budgetStart) > 0.010 then
                        invalidateRaycastCache()
                        renumberClones()
                        task.wait()
                        budgetStart = os.clock()
                    end
                end
                C.Selected = #C.Items
                invalidateRaycastCache()
                renumberClones()
                if opts.onDone then opts.onDone(placed) end
                if not opts.silent then
                    UCam.notify("Clones", ("%d clones de %s colocados (%d en total). Arrastra con 'Colocar con clic' para moverlos."):format(
                        placed, player.Name, #C.Items), 5)
                end
            end)
            return placed
        else
            for i = 2, count do
                local anchor = formationAnchor(baseCF, i, count, layout, spacing)
                local clone = instantiateClone(char, root, anchor, root.CFrame, footOffset, template)
                if clone then
                    clone.source = player
                    table.insert(C.Items, clone)
                    placed = placed + 1
                end
            end
            C.Selected = #C.Items
            invalidateRaycastCache()
            renumberClones()
        end
    end

    if not opts.silent then
        UCam.notify("Clones", ("%d clon(es) de %s colocados (%d en total). Arrastra con 'Colocar con clic' para moverlos."):format(
            placed, player.Name, #C.Items), 5)
    end
    return placed
end

function UCam.getClonesList()
    local options = { "(ninguno)" }
    for i, clone in ipairs(C.Items) do
        local sourceName = clone.source and clone.source.Name or "?"
        options[#options + 1] = string.format("%02d · %s", i, sourceName)
    end
    return options
end

function UCam.selectClone(index)
    index = math.floor(tonumber(index) or 0)
    if index < 0 or index > #C.Items then return false end
    C.Selected = index
    return true
end

function UCam.deleteClone(index)
    index = math.floor(tonumber(index) or C.Selected)
    local clone = C.Items[index]
    if not clone then return false end

    if clone.model then
        UCam.untrackInstance(clone.model)
        pcall(function() clone.model:Destroy() end)
    end
    table.remove(C.Items, index)

    if C.Selected >= index then
        C.Selected = math.max(0, C.Selected - 1)
    end
    if C.Selected > #C.Items then C.Selected = #C.Items end

    renumberClones()
    invalidateRaycastCache()
    releaseSourceTracking(clone.source)
    if #C.Items == 0 then stopRenderLoop() end
    return true
end

--- Borra todos los clones. `silent` evita la notificación (Unload).
function UCam.clearClones(silent)
    C._spawnToken = (C._spawnToken or 0) + 1
    C._dragging = false
    for i = #C.Items, 1, -1 do
        local clone = C.Items[i]
        if clone.model then
            UCam.untrackInstance(clone.model)
            pcall(function() clone.model:Destroy() end)
        end
    end
    table.clear(C.Items)
    C.Selected = 0
    invalidateRaycastCache()

    for player, conn in pairs(C._charConns) do
        UCam.untrackConnection(conn)
        C._charConns[player] = nil
    end
    table.clear(C._charConns)
    stopRenderLoop()

    if not silent then
        UCam.notify("Clones", "Todos los clones eliminados.", 3)
    end
    return true
end

function UCam.setClonesMode(mode)
    if mode ~= MODE_FOLLOW and mode ~= "Fijar en el sitio" then return false end
    C.Mode = mode
    local follow = (mode == MODE_FOLLOW)
    for _, clone in ipairs(C.Items) do
        local _, _, root = sourceCharacter(clone.source)
        clone.baseRoot = follow and root and root.CFrame or nil
    end
    return true
end

function UCam.setClonesPlacement(enabled)
    C.PlaceWithCursor = enabled and true or false
    if not C.PlaceWithCursor then
        C._dragging = false
    elseif C.Selected == 0 then
        UCam.notify("Clones", "Modo mover activo: selecciona un clon y haz clic o arrastra en el mapa.", 5)
    else
        UCam.notify("Clones", "Haz clic o arrastra en el mapa para mover el clon seleccionado.", 4)
    end
    return true
end

function UCam.setCloneLabels(enabled)
    C.ShowLabels = enabled and true or false
    for _, clone in ipairs(C.Items) do
        applyLabel(clone)
    end
    return true
end

-- ============================================================
-- v12.6: AJUSTES DE RENDIMIENTO
-- ============================================================

--- Cambia la frecuencia del espejo (10-60 Hz).
function UCam.setCloneUpdateRate(hz)
    C.UpdateHz = math.clamp(tonumber(hz) or DEFAULT_UPDATE_HZ, 10, 60)
    C._accum = 0
    return true
end

--- Activa/desactiva las sombras de todos los clones.
function UCam.setCloneShadows(enabled)
    C.CastShadows = enabled ~= false
    for _, clone in ipairs(C.Items) do
        if clone.model then
            for _, desc in ipairs(clone.model:GetDescendants()) do
                if desc:IsA("BasePart") then desc.CastShadow = C.CastShadows end
            end
        end
    end
    return true
end

--- Apaga o reactiva el Humanoid de los clones ya creados.
function UCam.setCloneHumanoid(enabled)
    C.DisableHumanoid = enabled ~= false
    for _, clone in ipairs(C.Items) do
        if clone.model then
            local hum = clone.model:FindFirstChildOfClass("Humanoid")
            disableCloneHumanoid(hum, C.DisableHumanoid)
        end
    end
    return true
end

--- Datos para mostrar el coste actual (clones activos y partes espejadas).
function UCam.getCloneStats()
    local active, parts = 0, 0
    for _, clone in ipairs(C.Items) do
        if clone.model and clone.model.Parent then
            active = active + 1
            parts = parts + #clone.pairs
        end
    end
    local hz = C.UpdateHz or DEFAULT_UPDATE_HZ
    local writesPerTick = C._avgWrites or C._lastWrites or 0
    return {
        clones = active,
        parts = parts,
        averageParts = active > 0 and math.floor(parts / active + 0.5) or 0,
        hz = hz,
        writesPerSecond = math.floor(writesPerTick * hz + 0.5),
        bulk = C._bulkSupported == true,
    }
end

function UCam.placeSelectedCloneAtCursor()
    local clone = selectedClone()
    if not clone then
        UCam.notify("Clones", "Selecciona un clon primero.", 4)
        return false
    end
    local point = cursorWorldPoint()
    if not point then
        UCam.notify("Clones", "El cursor no apunta al mapa. Apunta a una superficie.", 4)
        return false
    end
    return positionCloneAt(clone, point)
end

function UCam.placeSelectedCloneWhereLooking()
    local clone = selectedClone()
    if not clone then
        UCam.notify("Clones", "Selecciona un clon primero.", 4)
        return false
    end
    local point = cameraWorldPoint()
    if not point then
        UCam.notify("Clones", "La cámara no apunta al mapa.", 4)
        return false
    end
    return positionCloneAt(clone, point)
end

function UCam.snapSelectedCloneToGround()
    local clone = selectedClone()
    if not clone then return false end
    local ground = groundPointBelow(clone.anchorCF.Position, 2000, 4)
    if not ground then
        UCam.notify("Clones", "No hay suelo debajo del clon.", 3)
        return false
    end
    clone.anchorCF = CFrame.new(ground + Vector3.new(0, clone.footOffset + 0.05, 0))
        * clone.anchorCF.Rotation
    if not clone.frozen and C.Mode == MODE_FOLLOW then
        local _, _, root = sourceCharacter(clone.source)
        clone.baseRoot = root and root.CFrame or nil
        clone._baseRootCached = nil
        clone._baseRootInv = nil
    end
    syncCloneAnchor(clone)
    return true
end

--- Sube o baja verticalmente el clon seleccionado (ajuste fino si flota o se hunde).
function UCam.nudgeSelectedCloneY(delta)
    local clone = selectedClone()
    if not clone then
        UCam.notify("Clones", "Selecciona un clon primero.", 4)
        return false
    end
    local dy = tonumber(delta) or 0
    clone.anchorCF = clone.anchorCF + Vector3.new(0, dy, 0)
    syncCloneAnchor(clone)
    return true
end

function UCam.rotateSelectedClone(degrees)
    local clone = selectedClone()
    if not clone then
        UCam.notify("Clones", "Selecciona un clon primero.", 4)
        return false
    end
    local pos = clone.anchorCF.Position
    clone.anchorCF = CFrame.new(pos)
        * clone.anchorCF.Rotation
        * CFrame.Angles(0, math.rad(tonumber(degrees) or 15), 0)
    syncCloneAnchor(clone)
    return true
end

--- Reconstruye todos los clones de un jugador (respawn/apariencia).
-- v12.7: con KeepDesign activo no se toca el modelo: el clon conserva el
-- diseño con el que se creó y solo se reengancha al personaje actual.
-- @param force true = recapturar siempre la apariencia (botón de la UI)
function UCam.rebuildClonesFor(player, force)
    local char, _, root = sourceCharacter(player)
    if not char then return 0 end
    local rebuilt = 0
    for _, clone in ipairs(C.Items) do
        if clone.source == player then
            if clone.frozen and C.KeepOldModel and not force then
                continue
            end
            local ok
            if C.KeepDesign and not force then
                ok = rebindDesign(clone, char, root)
                if not ok then
                    if C.KeepOldModel then
                        freezeClone(clone, "otro modelo o rig distinto")
                        ok = true
                    else
                        log("clon %02d: otro modelo o rig distinto; se rehace el clon",
                            clone.index or 0)
                        ok = rebuildOne(clone, char, root)
                    end
                end
            else
                ok = rebuildOne(clone, char, root)
            end
            if ok then rebuilt = rebuilt + 1 end
        end
    end
    return rebuilt
end

--- Rehace todos los clones con la apariencia actual de su original.
function UCam.refreshClones()
    local sources = {}
    for _, clone in ipairs(C.Items) do
        sources[clone.source] = true
    end
    local rebuilt = 0
    for player in pairs(sources) do
        rebuilt = rebuilt + UCam.rebuildClonesFor(player, true)
    end
    if rebuilt == 0 then
        UCam.notify("Clones", "No se pudo actualizar ningún clon.", 4)
    else
        UCam.notify("Clones", ("%d clones ahora usan la apariencia actual."):format(rebuilt), 4)
    end
    return rebuilt
end

-- ============================================================
-- v12.7: DISEÑO Y OBJETIVOS DE "CUERPO"
-- ============================================================

--- Activa/desactiva conservar el diseño capturado al cambiar de personaje.
function UCam.setClonesKeepDesign(enabled)
    C.KeepDesign = enabled ~= false
    if C.KeepDesign then
        for _, clone in ipairs(C.Items) do
            local char, _, root = sourceCharacter(clone.source)
            if char and char ~= clone.sourceChar then
                if not rebindDesign(clone, char, root) then
                    rebuildOne(clone, char, root)
                end
            end
        end
    end
    return true
end

--- v14.14: al cambiar de personaje, conservar el modelo anterior del clon
-- (congelado, con la pose que tenia) en vez de rehacerlo con el nuevo.
function UCam.setClonesKeepOldModel(enabled)
    C.KeepOldModel = enabled ~= false
    if not C.KeepOldModel then
        -- Al apagarlo, los clones congelados vuelven a seguir al personaje
        -- actual, con su modelo actual.
        for _, clone in ipairs(C.Items) do
            if clone.frozen then
                local char, _, root = sourceCharacter(clone.source)
                if char and root then
                    log("clon %02d descongelado (%s)", clone.index or 0, char.Name)
                    rebuildOne(clone, char, root)
                end
            end
        end
    end
    return true
end

--- Recaptura la apariencia actual del original para el clon seleccionado.
function UCam.recaptureCloneDesign(index)
    index = math.floor(tonumber(index) or C.Selected)
    local clone = C.Items[index]
    if not clone then
        UCam.notify("Clones", "Selecciona un clon primero.", 4)
        return false
    end
    local char, _, root = sourceCharacter(clone.source)
    if not char then
        UCam.notify("Clones", "Ese jugador no tiene personaje ahora mismo.", 4)
        return false
    end
    local ok = rebuildOne(clone, char, root)
    if ok then
        UCam.notify("Clones", ("Clon %02d actualizado al diseño actual."):format(index), 4)
    end
    return ok
end

--- Lista de clones como objetivos de la pestaña Cuerpo.
function UCam.getCloneTargets()
    local list = {}
    for i, clone in ipairs(C.Items) do
        list[i] = {
            label = ("Clon %02d · %s"):format(i, clone.source and clone.source.Name or "?"),
            clone = clone,
        }
    end
    return list
end

function UCam.getCloneByLabel(label)
    if not label then return nil end
    for _, entry in ipairs(UCam.getCloneTargets()) do
        if entry.label == label then return entry.clone end
    end
    return nil
end

--- Apagado limpio: usado por Unload().
function UCam.stopClones()
    C.PlaceWithCursor = false
    C._dragging = false
    UCam.clearClones(true)
end

-- ============================================================
-- MOVER CON CLIC Y ARRASTRE (MOUSE)
-- ============================================================
UCam.trackConnection(
    UCam.UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then return end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
        if not C.PlaceWithCursor then return end
        if not selectedClone() then
            UCam.notify("Clones", "Selecciona un clon primero.", 4)
            return
        end
        C._dragging = true
        invalidateRaycastCache()
        UCam.placeSelectedCloneAtCursor()
    end),
    "Clones:PlaceClick"
)

UCam.trackConnection(
    UCam.UserInputService.InputChanged:Connect(function(input)
        if not C._dragging or not C.PlaceWithCursor then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement then return end
        local clone = selectedClone()
        if not clone then
            C._dragging = false
            return
        end
        local point = cursorWorldPoint()
        if point then
            positionCloneAt(clone, point)
        end
    end),
    "Clones:PlaceDrag"
)

UCam.trackConnection(
    UCam.UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            C._dragging = false
        end
    end),
    "Clones:PlaceRelease"
)
