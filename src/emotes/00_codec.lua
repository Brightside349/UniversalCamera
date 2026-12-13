-- ============================================================
-- Universal Camera Pro v13.9.1 · emotes/00_codec
-- Convierte un baile empaquetado de UCam en un clip de poses y lo
-- muestrea en el tiempo. No crea instancias ni usa el Animator.
--
-- Por que ya no se registra la KeyframeSequence: la API existe y
-- devuelve un hash, pero el id "cannot be used outside of Studio" y en
-- juego publicado el llamamiento lanza "RegisterKeyframeSequence can only
-- be called in Studio". Comprobado con v13.9.0 en el juego real: la
-- descarga, el base64 y la construccion funcionaban; el muro era esa
-- llamada.
--
-- Lo que si funciona en cualquier juego: el motor de animacion escribe el
-- resultado de cada junta en Motor6D.Transform, y Transform es la propia
-- CFrame LOCAL de la pose en la clip. Medido en Studio sobre el rig de
-- Amy: error 0.00 grados y <=0.007 studs con peso 1.0. Asi que bailar es
-- copiar CFrames, sin asset, sin permiso y sin APIs de Studio.
--
-- Formato del payload (little endian, lo mismo que exporta el place):
--   u8 version (1) | u8 fps | u16 poses | u16 frames
--   por pose: u16 parent (0xFFFF = raiz) | u8 flags (bit0 = tiene
--             posicion) | u8 largo | nombre utf8
--   por frame, por pose: i16 x3 = grados * QUANT
--             y si flags.bit0: i16 x3 = studs * 1000
-- El padre se ignora al leer: la pose local ya es el delta de esa junta.
--
-- Dependencias: UCam.BASE / UCam.FALLBACK_BASE (Loader).
-- ============================================================
local UCam = _G.UCam

local Codec = {}
UCam.EmoteCodec = Codec

local QUANT = 24          -- 1/24 de grado (error maximo 0.042°)
local POS_SCALE = 1000    -- milesimas de stud
local VERSION = 1

-- Cache: ruta del pack -> clip decodificado. v14.16: la clave NO es el
-- personaje. Sonic tiene dos packs y, cacheando por personaje, el segundo
-- emote devolvia el clip del primero (Jamal seguia bailando al elegir
-- Sonic Dance).
Codec._clips = {}
-- Personajes cuyo pack ya esta en memoria, para isReady/prepared.
Codec._ready = {}
-- Cache del payload ya descargado, para no repetir la peticion al cambiar
-- de personaje o reintentar un baile.
Codec._sources = {}

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local INV = {}
for i = 1, #B64 do
    INV[string.byte(B64, i)] = i - 1
end

--- Decodifica base64 a string binario.
function Codec.base64Decode(text)
    if type(text) ~= "string" then return nil end
    text = text:gsub("%s", "")
    local n = #text
    local bytes = table.create(math.floor(n * 3 / 4) + 3)

    local count = 0
    local i = 1
    while i <= n do
        local a = INV[text:byte(i)] or 0
        local b = INV[text:byte(i + 1)] or 0
        local cChar = text:byte(i + 2)
        local dChar = text:byte(i + 3)
        local c = cChar and INV[cChar]
        local d = dChar and INV[dChar]

        local value = a * 262144 + b * 4096 + (c or 0) * 64 + (d or 0)
        count += 1
        bytes[count] = math.floor(value / 65536) % 256
        if c then
            count += 1
            bytes[count] = math.floor(value / 256) % 256
        end
        if d then
            count += 1
            bytes[count] = value % 256
        end
        i += 4
    end

    -- string.char no acepta miles de argumentos de golpe.
    local parts = {}
    for start = 1, count, 4000 do
        parts[#parts + 1] = string.char(table.unpack(bytes, start, math.min(start + 3999, count)))
    end
    return table.concat(parts)
end

--- Decodifica el payload en un clip listo para muestrear.
-- No hace yield y no crea instancias: solo se queda con el binario y el
-- desplazamiento de cada cuadro, y las CFrames se arman al pedirlas.
function Codec.decode(data)
    if type(data) ~= "string" or #data < 8 then return nil, "payload vacio" end

    local ok, version, fps, poseCount, frameCount = pcall(string.unpack, "<BBI2I2", data, 1)
    if not ok or version ~= VERSION then
        return nil, "version de empaquetado no soportada"
    end
    if fps <= 0 or poseCount <= 0 or frameCount <= 0 then
        return nil, "cabecera invalida"
    end

    -- Cabecera: u8 + u8 + u16 + u16 = 6 bytes, asi que el primer registro
    -- empieza en la posicion 7 (string.unpack es 1-based).
    local pos = 7
    local names = table.create(poseCount)
    local hasPos = table.create(poseCount)
    local stride = 0
    for i = 1, poseCount do
        local _, flags, nameLen, nextPos = string.unpack("<I2BB", data, pos)
        pos = nextPos
        names[i] = string.sub(data, pos, pos + nameLen - 1)
        pos = pos + nameLen
        hasPos[i] = bit32.band(flags, 1) == 1
        stride += 6 + (hasPos[i] and 6 or 0)
    end

    return {
        fps = fps,
        count = poseCount,
        frameCount = frameCount,
        names = names,
        hasPos = hasPos,
        stride = stride,
        framesAt = pos,
        duration = (frameCount - 1) / fps,
        data = data,
    }
end

--- Escribe en `out` la CFrame de cada junta en el tiempo t (segundos).
function Codec.sample(clip, t, out)
    local last = clip.frameCount - 1
    local position = t * clip.fps
    if position < 0 then position = 0 elseif position > last then position = last end
    local i0 = math.floor(position)
    local i1 = i0 < last and i0 + 1 or last
    local alpha = position - i0

    local data = clip.data
    local cursor0 = clip.framesAt + i0 * clip.stride
    local cursor1 = clip.framesAt + i1 * clip.stride

    for j = 1, clip.count do
        local r0x, r0y, r0z, after0 = string.unpack("<i2i2i2", data, cursor0)
        local r1x, r1y, r1z, after1 = string.unpack("<i2i2i2", data, cursor1)

        local cf0 = CFrame.fromEulerAnglesXYZ(
            math.rad(r0x / QUANT), math.rad(r0y / QUANT), math.rad(r0z / QUANT))
        local cf1 = CFrame.fromEulerAnglesXYZ(
            math.rad(r1x / QUANT), math.rad(r1y / QUANT), math.rad(r1z / QUANT))

        if clip.hasPos[j] then
            local p0x, p0y, p0z, end0 = string.unpack("<i2i2i2", data, after0)
            local p1x, p1y, p1z, end1 = string.unpack("<i2i2i2", data, after1)
            cf0 = CFrame.new(p0x / POS_SCALE, p0y / POS_SCALE, p0z / POS_SCALE) * cf0
            cf1 = CFrame.new(p1x / POS_SCALE, p1y / POS_SCALE, p1z / POS_SCALE) * cf1
            cursor0, cursor1 = end0, end1
        else
            cursor0, cursor1 = after0, after1
        end

        out[j] = (alpha > 0 and i1 ~= i0) and cf0:Lerp(cf1, alpha) or cf0
    end
end

--- Descarga (y cachea) un modulo de baile del repo.
-- Devuelve porque no lo descargo: sin el motivo, la UI solo puede anunciar
-- "0 bailes listos" y no se sabe si fue la red, el 404 o el modulo.
-- @return payload | nil, motivo
function Codec.fetch(relPath)
    if Codec._sources[relPath] then
        return Codec._sources[relPath]
    end

    local bases = { UCam.BASE, UCam.FALLBACK_BASE }
    local reason = "sin URL base del Loader"
    for attempt = 1, 2 do
        for _, base in ipairs(bases) do
            if base then
                local url = base .. relPath
                local ok, body = pcall(function()
                    return game:HttpGet(url)
                end)
                if not ok then
                    reason = ("HttpGet fallo: %s"):format(tostring(body))
                elseif type(body) ~= "string" then
                    reason = "la respuesta no es texto"
                elseif body:find("404: Not Found", 1, true) then
                    reason = "404 en " .. url
                elseif #body <= 32 then
                    reason = ("respuesta corta (%d bytes)"):format(#body)
                else
                    local chunk, loadErr = loadstring(body, relPath)
                    if not chunk then
                        reason = ("no compila: %s"):format(tostring(loadErr))
                    else
                        local okRun, payload = pcall(chunk)
                        if okRun and type(payload) == "string" and #payload > 32 then
                            Codec._sources[relPath] = payload
                            return payload
                        elseif not okRun then
                            reason = ("el modulo erro: %s"):format(tostring(payload))
                        else
                            reason = "el modulo devolvio un payload vacio"
                        end
                    end
                end
            end
        end
        if attempt < 2 then
            task.wait(0.2)
        end
    end
    return nil, reason
end

--- Devuelve el clip del baile, descargandolo y decodificandolo la primera vez.
-- Puede hacer yield (descarga). La decodificacion no cede el frame.
-- @return clip | nil, error
function Codec.clipFor(key, relPath)
    local cacheKey = relPath or key
    local cached = Codec._clips[cacheKey]
    if cached then
        if key then Codec._ready[key] = true end
        return cached
    end

    local payload, fetchErr = Codec.fetch(relPath)
    if not payload then
        return nil, ("no se pudo descargar %s (%s)"):format(tostring(relPath), tostring(fetchErr))
    end

    local clip, decodeErr = Codec.decode(Codec.base64Decode(payload))
    if not clip then
        return nil, decodeErr
    end
    Codec._clips[cacheKey] = clip
    if key then Codec._ready[key] = true end
    return clip
end

--- Suelta los clips (al descargar UCam).
function Codec.release()
    Codec._clips = {}
    Codec._sources = {}
    Codec._ready = {}
end

--- Dice si el baile ya esta en memoria.
function Codec.isReady(key)
    return Codec._ready[key] == true or Codec._clips[key] ~= nil
end

--- Cuantos bailes configurados estan ya cargados, para la UI.
function Codec.prepared()
    local prepared, total = 0, 0
    for key, dance in pairs((UCam.Emotes or {}).Dances or {}) do
        if dance.Pack then
            total += 1
            if Codec.isReady(key) then
                prepared += 1
            end
        end
    end
    return { prepared = prepared, total = total }
end
