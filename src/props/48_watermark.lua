-- ============================================================
-- Universal Camera Pro v14.3 · props/48_watermark
-- Marca de agua en texto: escribe tu firma (ej. @brightside_ins),
-- se genera como texto 3D en el mapa y se mueve, rota y escala
-- igual que un prop. SOLO TÚ LA VES: se crea en tu cliente y no
-- se envía nada al servidor (igual que Props y Clones).
--
-- Dos modos:
--   "Cartel"  la placa gira cada frame para mirar a la cámara. Sirve
--             para firmar una toma desde cualquier ángulo.
--   "Plano"   la placa queda pintada en el mundo y gira con lo que
--             tenga alrededor (pared, valla, suelo).
-- Los dos se pintan con SurfaceGui y TextSize en píxeles exactos: el
-- tamaño en studs es real y no lo topa el raster de 100 px del motor.
--
-- Dependencias: core/00_config.lua, core/10_utils.lua
-- Expone (UCam.*):
--   Watermark (estado en 00_config),
--   spawnWatermark, spawnWatermarksFromData, getWatermarksList,
--   selectWatermark, selectedWatermark, updateWatermark,
--   updateSelectedWatermark, setWatermarkText,
--   attachWatermarkToCamera, placeWatermarkWhereLooking,
--   snapWatermarkToGround, nudgeWatermark, rotateWatermark,
--   scaleWatermark, duplicateWatermark, deleteWatermark, clearWatermarks,
--   copyWatermarkStyleToAll
-- ============================================================
local UCam = _G.UCam
local W = UCam.Watermark

local DEFAULT_FONT = "GothamBlack"
local DEFAULT_TEXT_SIZE = 1   -- alto de la letra, en studs
local MIN_TEXT_SIZE = 0.1     -- una firma pequeña no puede toparse en 2 studs
local MAX_TEXT_SIZE = 40
local DEFAULT_DEPTH = 0.5     -- grosor del relieve 3D, en studs
local MAX_TEXT = 120
local RELIEF_LAYERS = 8
-- El motor rasteriza el texto sin RichText a un máximo de 100 px de alto.
-- Con TextScaled sobre un lienzo grande el ajuste se topa en ese tope: la
-- placa (hitbox) crecía con el slider pero la letra se quedaba diminuta.
-- Por eso el lienzo se dimensiona para que la letra quepa en ~100 px y el
-- TextSize se fija en píxeles exactos: el tamaño en studs sale siempre
-- exacto, sin depender de TextScaled ni del modo.
local MAX_CANVAS_PX = 4096
local MAX_FONT_PX = 100

-- Resolución del lienzo: alto de letra ~100 px (el máximo nítido del motor)
-- y nunca más de 4096 px por lado.
local function pixelsPerStud(item)
    local width = math.max(tonumber(item.width) or 1, 0.5)
    local height = math.max(tonumber(item.height) or 1, 0.5)
    local pps = math.floor(math.min(
        MAX_FONT_PX / height,
        MAX_CANVAS_PX / width,
        MAX_CANVAS_PX / height
    ))
    if pps < 1 then pps = 1 end
    return pps
end

-- TextSize en píxeles del lienzo para que el alto de letra en studs sea
-- exactamente el pedido (el alto medido lleva 8% de aire).
local function fontPixels(item, pps)
    local pxH = math.max(tonumber(item._pxH) or 100, 1)
    local canvasH = math.max(tonumber(item.height) or 1, 0.5) * pps
    return UCam.clamp(math.floor(canvasH * 100 / (1.08 * pxH)), 1, MAX_FONT_PX)
end

local TextService = game:GetService("TextService")

-- ============================================================
-- HELPERS INTERNOS
-- ============================================================

local function pick(value, fallback)
    if value ~= nil then return value end
    return fallback
end

-- Normaliza saltos, espacios repetidos y recorta el texto.
local function cleanText(value)
    local text = tostring(value or ""):gsub("[\r\n\t]", " ")
    text = text:gsub("%s+", " ")
    text = text:gsub("^%s+", "")
    text = text:gsub("%s+$", "")
    return text:sub(1, MAX_TEXT)
end

local function fontOf(name)
    if type(name) == "string" and name ~= "" then
        -- Un Enum desconocido lanza error al indexar: se comprueba con pcall.
        local ok, font = pcall(function() return Enum.Font[name] end)
        if ok and font then return font end
    end
    return Enum.Font.GothamBold
end

local function alignOf(name)
    if name == "Izquierda" then return Enum.TextXAlignment.Left end
    if name == "Derecha" then return Enum.TextXAlignment.Right end
    return Enum.TextXAlignment.Center
end

local function asColor(value, fallback)
    if typeof(value) == "Color3" then return value end
    return fallback
end

local function asNumber(value, fallback, min, max)
    local number = tonumber(value)
    if not number then number = fallback end
    if min then number = UCam.clamp(number, min, max or min) end
    return number
end

-- Mide el texto a un tamaño de referencia y lo pasa a studs: el cartel
-- mide exactamente lo que ocupa la frase, así que "size" es el alto real
-- de la letra y no se encoge para caber en un ancho fijo.
local function measureText(item)
    local font = fontOf(item.font)
    local size = asNumber(item.textSize, DEFAULT_TEXT_SIZE, MIN_TEXT_SIZE, MAX_TEXT_SIZE)
    local ok, bounds = pcall(function()
        return TextService:GetTextSize(item.text, 100, font, Vector2.new(10000, 10000))
    end)
    local pxW, pxH = 600, 100
    if ok and bounds then
        pxW = math.max(tonumber(bounds.X) or pxW, 1)
        pxH = math.max(tonumber(bounds.Y) or pxH, 1)
    end
    item._pxW, item._pxH = pxW, pxH
    local scale = size / 100
    -- 4% de aire: el contorno nunca se recorta contra el borde.
    return math.max(pxW * scale * 1.04, 1), math.max(pxH * scale * 1.08, 0.5)
end

local function autoSize(item)
    item.width, item.height = measureText(item)
end

local function notifySaved()
    if UCam.scheduleSave then UCam.scheduleSave() end
end

local function selectedItem()
    return W.Items[W.Selected], W.Selected
end

local function itemAt(index)
    return W.Items[math.floor(tonumber(index) or 0)]
end

-- Suelta el arrastre con la cámara. Sin esto, "Colocar donde miro" o
-- "Apoyar en el suelo" duraban un frame: el RenderStepped del arrastre
-- devolvía la marca a delante de la cámara y parecía que la seguía.
local function releaseDrag()
    W.MoveMode = false
    W._attachedIndex = 0
    W.DragOffset = 0
end

local function setItemCF(item, cf)
    if not (item and item.part and item.part.Parent) then return false end
    item.cf = cf
    local ok = pcall(function() item.part.CFrame = cf end)
    return ok
end

-- Obstáculos que nunca deben detener el raycast de la marca.
local function raycastFilter(extra)
    local exclude = { UCam.character, UCam.camera }
    for _, instance in ipairs(extra or {}) do
        if instance then table.insert(exclude, instance) end
    end
    for _, item in ipairs(W.Items) do
        if item.part then table.insert(exclude, item.part) end
    end
    if UCam.Props then
        for _, prop in ipairs(UCam.Props.Items) do
            if prop.model then table.insert(exclude, prop.model) end
        end
    end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = exclude
    return params
end

-- ============================================================
-- ESTILO (etiqueta + contorno + fondo)
-- ============================================================

-- Relieve 3D: Roblox no tiene texto con extrusión real, así que el grosor
-- se simula con copias del texto desplazadas detrás (una por capa), de
-- color plano y sin contorno. "depth" es el grosor total en studs.
local function applyRelief(item)
    local layers = item.relief
    if not layers or #layers == 0 then return end
    local thickness = asNumber(item.depth, DEFAULT_DEPTH, 0, 3)
    local show = thickness > 0.01
    local color = asColor(item.depthColor, Color3.fromRGB(15, 15, 15))
    local width = math.max(tonumber(item.width) or 1, 0.5)
    local height = math.max(tonumber(item.height) or 1, 0.5)
    local step = show and (thickness / #layers) or 0
    for i, layer in ipairs(layers) do
        layer.Visible = show
        layer.Text = item.text
        layer.Font = fontOf(item.font)
        layer.TextColor3 = color
        layer.TextTransparency = asNumber(item.textTransparency, 0, 0, 1)
        layer.TextXAlignment = alignOf(item.align)
        layer.TextScaled = false
        layer.TextSize = item._fontPx or MAX_FONT_PX
        layer.Position = UDim2.fromScale(step / width * i, step / height * i)
    end
end

local function applyLabel(item)
    local label = item.label
    if not (label and label.Parent) then return end

    label.Text = item.text
    label.Font = fontOf(item.font)
    label.TextColor3 = asColor(item.color, Color3.fromRGB(255, 255, 255))
    label.TextTransparency = asNumber(item.textTransparency, 0, 0, 1)
    label.TextXAlignment = alignOf(item.align)
    label.TextYAlignment = Enum.TextYAlignment.Center

    -- TextSize fijo en píxeles del lienzo (calculado desde los studs): con
    -- TextScaled el motor topa el raster en 100 px y la letra dejaba de
    -- crecer aunque la placa sí creciera.
    item._fontPx = fontPixels(item, item._pps or pixelsPerStud(item))
    label.TextScaled = false
    label.TextSize = item._fontPx
    label.TextWrapped = false
    label.RichText = false

    -- El contorno con grosor real se hace con UIStroke (TextLabel no
    -- expone grosor). TextStroke queda apagado para no duplicarlo.
    label.TextStrokeTransparency = 1

    label.BackgroundColor3 = asColor(item.backgroundColor, Color3.fromRGB(0, 0, 0))
    label.BackgroundTransparency = item.background
        and asNumber(item.backgroundTransparency, 0.45, 0, 1)
        or 1

    local stroke = item.strokeObject
    if not (stroke and stroke.Parent == label) then
        stroke = label:FindFirstChild("UCam_MarcaContorno")
        if not stroke then
            stroke = Instance.new("UIStroke")
            stroke.Name = "UCam_MarcaContorno"
            stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
            stroke.LineJoinMode = Enum.LineJoinMode.Round
            stroke.Parent = label
        end
        item.strokeObject = stroke
    end
    stroke.Thickness = asNumber(item.strokeThickness, 2, 0.5, 6)
    stroke.Color = asColor(item.strokeColor, Color3.fromRGB(0, 0, 0))
    stroke.Transparency = item.stroke
        and asNumber(item.strokeTransparency, 0.15, 0, 1)
        or 1

    applyRelief(item)
end

local function destroyGui(item)
    if item.gui then
        pcall(function() item.gui:Destroy() end)
        item.gui, item.label, item.strokeObject, item.relief = nil, nil, nil, nil
    end
end

local function buildGui(item)
    destroyGui(item)
    if not (item.part and item.part.Parent) then return end

    item._pps = pixelsPerStud(item)

    local label = Instance.new("TextLabel")
    label.Name = "UCam_MarcaTexto"
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 1
    label.BorderSizePixel = 0
    label.TextScaled = false
    label.TextWrapped = false
    label.RichText = false
    item.label = label

    -- Un solo camino de render para los dos modos: SurfaceGui con el
    -- TextSize en píxeles exactos. "Cartel" gira la placa hacia la cámara
    -- cada frame (faceCartelMarks) en vez de usar BillboardGui, cuyo
    -- TextScaled también se topa en el raster de 100 px.
    local gui = Instance.new("SurfaceGui")
    gui.Name = "UCam_MarcaGui"
    gui.Face = Enum.NormalId.Front
    gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
    gui.PixelsPerStud = item._pps
    pcall(function() gui.LightInfluence = 0 end)
    pcall(function() gui.AlwaysOnTop = item.alwaysOnTop == true end)
    pcall(function() gui.MaxDistance = 5000 end)
    label.Parent = gui
    gui.Adornee = item.part
    gui.Parent = item.part

    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    label.ZIndex = 10

    -- Capas del relieve: van detrás del texto principal (ZIndex menor).
    local relief = {}
    for i = 1, RELIEF_LAYERS do
        local layer = Instance.new("TextLabel")
        layer.Name = "UCam_MarcaRelieve" .. i
        layer.Size = UDim2.fromScale(1, 1)
        layer.BackgroundTransparency = 1
        layer.BorderSizePixel = 0
        layer.TextScaled = false
        layer.TextWrapped = false
        layer.RichText = false
        layer.TextStrokeTransparency = 1
        layer.ZIndex = i
        layer.Parent = gui
        relief[i] = layer
    end
    item.relief = relief

    item.gui = gui
    applyLabel(item)
end

-- Aplica tamaño de placa, resolución del lienzo y estilo.
local function refreshItem(item)
    if not (item and item.part and item.part.Parent) then return end

    autoSize(item)
    item._pps = pixelsPerStud(item)

    pcall(function()
        item.part.Size = Vector3.new(item.width, item.height, 0.15)
    end)
    -- La orientación guardada manda; en Cartel el render loop la sobrescribe
    -- cada frame para mirar a la cámara.
    pcall(function() item.part.CFrame = item.cf end)

    if not item.gui then
        buildGui(item)
        return
    end

    pcall(function() item.gui.PixelsPerStud = item._pps end)
    pcall(function() item.gui.AlwaysOnTop = item.alwaysOnTop == true end)
    applyLabel(item)
end

local function refreshSelectionBox()
    if W._box then
        UCam.untrackInstance(W._box)
        pcall(function() W._box:Destroy() end)
        W._box = nil
    end
    local item = W.Items[W.Selected]
    if not (item and item.part and item.part.Parent) then return end
    pcall(function()
        local box = Instance.new("SelectionBox")
        box.Name = "UCam_MarcaSelection"
        box.Adornee = item.part
        box.LineThickness = 0.02
        box.Color3 = Color3.fromRGB(0, 200, 255)
        box.SurfaceTransparency = 1
        box.Parent = workspace
        W._box = box
        UCam.trackInstance(box, "Watermark:SelectionBox")
    end)
end

-- ============================================================
-- CREAR
-- ============================================================

--- Coloca una marca de agua con el texto dado.
-- @param text string (ej. "@brightside_ins")
-- @param options table { cf, mode, font, width, height, color,
--   textTransparency, stroke, strokeThickness, strokeColor,
--   strokeTransparency, background, backgroundColor,
--   backgroundTransparency, align, alwaysOnTop, silent }
-- @return ok boolean, resultado (item | mensaje)
function UCam.spawnWatermark(text, options)
    options = options or {}

    if #W.Items >= (W.MaxMarks or 20) then
        return false, ("Tope de %d marcas alcanzado. Elimina alguna primero."):format(W.MaxMarks)
    end

    local body = cleanText(text or options.text or W.Text)
    if body == "" then
        return false, "Escribe un texto para la marca (ej: @brightside_ins)."
    end

    -- Una marca nueva nace quieta: si había otra arrastrándose con la
    -- cámara, se suelta para que no siga persiguiendo al jugador.
    releaseDrag()

    local cf = options.cf
    if typeof(cf) ~= "CFrame" then
        local cam = workspace.CurrentCamera
        local camCF = cam and cam.CFrame or CFrame.new(0, 50, 0)
        local distance = UCam.clamp(tonumber(W.MoveDistance) or 14, 2, 500)
        local position = camCF.Position + camCF.LookVector * distance
        if cam then
            -- La cara frontal (-Z) mira a la cámara: se lee de frente.
            cf = CFrame.lookAt(position, camCF.Position)
        else
            cf = CFrame.new(position)
        end
    end

    local mode = pick(options.mode, W.Mode)
    if mode ~= "Plano" then mode = "Cartel" end

    local item = {
        text               = body,
        cf                 = cf,
        mode               = mode,
        font               = tostring(pick(options.font, W.Font) or DEFAULT_FONT),
        textSize           = asNumber(pick(options.textSize, W.TextSize), DEFAULT_TEXT_SIZE, MIN_TEXT_SIZE, MAX_TEXT_SIZE),
        depth              = asNumber(pick(options.depth, W.Depth), DEFAULT_DEPTH, 0, 3),
        depthColor         = asColor(pick(options.depthColor, W.DepthColor), Color3.fromRGB(15, 15, 15)),
        color              = asColor(pick(options.color, W.TextColor), Color3.fromRGB(255, 255, 255)),
        textTransparency   = asNumber(pick(options.textTransparency, W.TextTransparency), 0, 0, 1),
        stroke             = pick(options.stroke, W.Stroke) ~= false,
        strokeThickness    = asNumber(pick(options.strokeThickness, W.StrokeThickness), 2, 0.5, 6),
        strokeColor        = asColor(pick(options.strokeColor, W.StrokeColor), Color3.fromRGB(0, 0, 0)),
        strokeTransparency = asNumber(pick(options.strokeTransparency, W.StrokeTransparency), 0.15, 0, 1),
        background         = pick(options.background, W.Background) == true,
        backgroundColor    = asColor(pick(options.backgroundColor, W.BackgroundColor), Color3.fromRGB(0, 0, 0)),
        backgroundTransparency = asNumber(pick(options.backgroundTransparency, W.BackgroundTransparency), 0.45, 0, 1),
        align              = tostring(pick(options.align, W.Align) or "Centro"),
        alwaysOnTop        = pick(options.alwaysOnTop, W.AlwaysOnTop) ~= false,
    }

    autoSize(item)

    local part = Instance.new("Part")
    part.Name = "UCam_Marca"
    part.Anchored = true
    part.CanCollide = false
    part.CanQuery = false
    part.CanTouch = false
    part.CastShadow = false
    part.Massless = true
    part.Transparency = 1
    part.TopSurface = Enum.SurfaceType.Smooth
    part.BottomSurface = Enum.SurfaceType.Smooth
    part.Size = Vector3.new(item.width, item.height, 0.15)
    pcall(function() part.CFrame = cf end)
    part.Parent = workspace
    item.part = part
    UCam.trackInstance(part, "Watermark:UCam_Marca")

    buildGui(item)

    table.insert(W.Items, item)
    W.Selected = #W.Items
    W.Text = body
    refreshSelectionBox()
    notifySaved()

    if not options.silent then
        UCam.notify("Marca", ("Marca #%d colocada: %s"):format(#W.Items, body), 4)
    end
    return true, item
end

--- Restaura las marcas persistidas (loadConfig / importConfig).
function UCam.spawnWatermarksFromData(dataList)
    if type(dataList) ~= "table" then return 0 end
    local placed = 0
    for _, data in ipairs(dataList) do
        if type(data) == "table" then
            local ok = UCam.spawnWatermark(data.text, {
                cf                     = data.cf,
                mode                   = data.mode,
                font                   = data.font,
                textSize               = data.textSize,
                depth                  = data.depth,
                depthColor             = data.depthColor,
                color                  = data.color,
                textTransparency       = data.textTransparency,
                stroke                 = data.stroke,
                strokeThickness        = data.strokeThickness,
                strokeColor            = data.strokeColor,
                strokeTransparency     = data.strokeTransparency,
                background             = data.background,
                backgroundColor        = data.backgroundColor,
                backgroundTransparency = data.backgroundTransparency,
                align                  = data.align,
                alwaysOnTop            = data.alwaysOnTop,
                silent                 = true,
            })
            if ok then placed = placed + 1 end
        end
    end
    if placed > 0 then
        UCam.notify("Marca", ("%d marcas restauradas de tu sesión anterior."):format(placed), 5)
    end
    return placed
end

-- ============================================================
-- LISTA / SELECCIÓN
-- ============================================================

function UCam.getWatermarksList()
    local options = { "(ninguna)" }
    for i, item in ipairs(W.Items) do
        local text = item.text or "?"
        if #text > 22 then text = text:sub(1, 22) .. "…" end
        options[#options + 1] = string.format("%02d · %s", i, text)
    end
    return options
end

function UCam.selectWatermark(index)
    index = math.floor(tonumber(index) or 0)
    if index < 0 or index > #W.Items then return false end
    W.Selected = index
    if index == 0 and W.MoveMode then
        W.MoveMode = false
        W._attachedIndex = 0
    end
    refreshSelectionBox()
    return true
end

function UCam.selectedWatermark()
    return selectedItem()
end

-- ============================================================
-- EDITAR
-- ============================================================

--- Cambia campos de una marca (o de la seleccionada).
-- Los cambios de estilo también pasan a ser el valor por defecto de las
-- marcas nuevas; con options.keepDefault = true solo afectan a esa.
function UCam.updateWatermark(index, changes, options)
    local item = itemAt(index) or selectedItem()
    if not (item and item.part and item.part.Parent) then return false end
    for key, value in pairs(changes or {}) do
        item[key] = value
        if not (options and options.keepDefault) then W[key] = value end
    end
    refreshItem(item)
    notifySaved()
    return true
end

function UCam.updateSelectedWatermark(changes)
    return UCam.updateWatermark(W.Selected, changes)
end

function UCam.setWatermarkText(index, text)
    local body = cleanText(text)
    if body == "" then return false, "El texto no puede quedar vacío." end
    local item = itemAt(index) or selectedItem()
    if not item then return false, "No hay ninguna marca colocada." end
    item.text = body
    W.Text = body
    refreshItem(item)
    notifySaved()
    return true
end

--- Multiplica el tamaño de letra de la marca seleccionada (o el valor por
-- defecto si no hay ninguna). Pensado para los botones + / − de la pestaña.
function UCam.scaleWatermark(factor)
    factor = tonumber(factor) or 1
    if factor <= 0 then factor = 1 end
    local item = selectedItem()
    if item and item.part and item.part.Parent then
        item.textSize = UCam.clamp((tonumber(item.textSize) or DEFAULT_TEXT_SIZE) * factor, MIN_TEXT_SIZE, MAX_TEXT_SIZE)
        W.TextSize = item.textSize
        refreshItem(item)
        notifySaved()
        return true
    end
    W.TextSize = UCam.clamp((tonumber(W.TextSize) or DEFAULT_TEXT_SIZE) * factor, MIN_TEXT_SIZE, MAX_TEXT_SIZE)
    return true
end

--- Copia el estilo de la marca seleccionada al resto.
function UCam.copyWatermarkStyleToAll()
    local source = W.Items[W.Selected]
    if not source then return false end
    local keys = {
        "mode", "font", "textSize", "depth", "depthColor", "color", "textTransparency",
        "stroke", "strokeThickness", "strokeColor", "strokeTransparency",
        "background", "backgroundColor", "backgroundTransparency",
        "align", "alwaysOnTop",
    }
    for _, item in ipairs(W.Items) do
        if item ~= source then
            for _, key in ipairs(keys) do item[key] = source[key] end
            refreshItem(item)
        end
    end
    notifySaved()
    return true
end

-- ============================================================
-- MOVER
-- ============================================================

function UCam.attachWatermarkToCamera(enabled)
    local item, index = selectedItem()
    if enabled then
        if not (item and item.part and item.part.Parent) then
            UCam.notify("Marca", "Coloca o selecciona una marca primero.", 4)
            return false
        end
        W.MoveMode = true
        W._attachedIndex = index
        W.DragOffset = 0
        UCam.notify("Marca", ("Arrastrando '%s'. Rueda = acercar/alejar."):format(item.text), 4)
    else
        W.MoveMode = false
        W._attachedIndex = 0
        if item and item.part then item.cf = item.part.CFrame end
        notifySaved()
        UCam.notify("Marca", "Marca soltada en su posición actual.", 3)
    end
    return true
end

--- Coloca la marca seleccionada donde mira la cámara, pegada a la pared.
function UCam.placeWatermarkWhereLooking()
    local item = selectedItem()
    if not (item and item.part) then
        UCam.notify("Marca", "Selecciona una marca primero.", 4)
        return false
    end
    local cam = workspace.CurrentCamera
    if not cam then return false end

    releaseDrag()
    local camCF = cam.CFrame
    local result = workspace:Raycast(camCF.Position, camCF.LookVector * 1000, raycastFilter({ item.part }))
    local cf
    if result then
        -- CFrame.lookAt pone la cara Front (-Z) mirando hacia +normal,
        -- así el texto queda sobre la superficie y se lee de frente.
        cf = CFrame.lookAt(result.Position + result.Normal * 0.08, result.Position + result.Normal * 5)
    else
        local distance = UCam.clamp(tonumber(W.MoveDistance) or 14, 2, 500)
        cf = CFrame.lookAt(camCF.Position + camCF.LookVector * distance, camCF.Position)
    end
    setItemCF(item, cf)
    if item.mode == "Cartel" and W.SnapToGround then
        UCam.snapWatermarkToGround()
    end
    notifySaved()
    return true
end

--- Apoya la marca en la superficie de abajo. En modo Plano queda
-- pintada sobre el suelo mirando hacia arriba.
function UCam.snapWatermarkToGround()
    local item = selectedItem()
    if not (item and item.part and item.part.Parent) then return false end

    releaseDrag()
    local origin = item.part.Position + Vector3.new(0, 5, 0)
    local result = workspace:Raycast(origin, Vector3.new(0, -1000, 0), raycastFilter({ item.part }))
    if not result then return false end

    local cf
    if item.mode == "Plano" then
        cf = CFrame.new(result.Position + result.Normal * 0.08) * CFrame.Angles(math.rad(90), 0, 0)
    else
        -- La cara frontal es -Z: el yaw que la deja mirando donde miraba.
        local look = item.part.CFrame.LookVector
        local yaw = math.atan2(-look.X, -look.Z)
        cf = CFrame.new(result.Position + Vector3.new(0, item.height / 2 + 0.05, 0))
            * CFrame.Angles(0, yaw, 0)
    end
    setItemCF(item, cf)
    notifySaved()
    return true
end

function UCam.nudgeWatermark(offset)
    local item = selectedItem()
    if not (item and item.part and item.part.Parent) then return false end
    if typeof(offset) ~= "Vector3" then return false end
    releaseDrag()
    local ok = setItemCF(item, item.part.CFrame + offset)
    if ok then notifySaved() end
    return ok
end

function UCam.rotateWatermark(axis, degrees)
    local item = selectedItem()
    if not (item and item.part and item.part.Parent) then return false end
    releaseDrag()
    local rad = math.rad(tonumber(degrees) or 15)
    local rot
    if axis == "pitch" then
        rot = CFrame.Angles(rad, 0, 0)
    elseif axis == "roll" then
        rot = CFrame.Angles(0, 0, rad)
    else
        rot = CFrame.Angles(0, rad, 0)
    end
    local pivot = item.part.CFrame
    local ok = setItemCF(item, CFrame.new(pivot.Position) * pivot.Rotation * rot)
    if ok then notifySaved() end
    return ok
end

-- ============================================================
-- DUPLICAR / BORRAR
-- ============================================================

function UCam.duplicateWatermark(index)
    local item = itemAt(index) or selectedItem()
    if not (item and item.part) then
        UCam.notify("Marca", "Selecciona una marca para duplicarla.", 4)
        return false
    end
    local ok = UCam.spawnWatermark(item.text, {
        cf                     = item.part.CFrame + Vector3.new(4, 0, 0),
        mode                   = item.mode,
        font                   = item.font,
        textSize               = item.textSize,
        depth                  = item.depth,
        depthColor             = item.depthColor,
        color                  = item.color,
        textTransparency       = item.textTransparency,
        stroke                 = item.stroke,
        strokeThickness        = item.strokeThickness,
        strokeColor            = item.strokeColor,
        strokeTransparency     = item.strokeTransparency,
        background             = item.background,
        backgroundColor        = item.backgroundColor,
        backgroundTransparency = item.backgroundTransparency,
        align                  = item.align,
        alwaysOnTop            = item.alwaysOnTop,
        silent                 = true,
    })
    if ok then
        UCam.notify("Marca", "Marca duplicada.", 3)
    end
    return ok
end

function UCam.deleteWatermark(index)
    index = math.floor(tonumber(index) or W.Selected)
    local item = W.Items[index]
    if not item then return false end
    if W._attachedIndex == index then
        W.MoveMode = false
        W._attachedIndex = 0
    end
    if item.part then
        UCam.untrackInstance(item.part)
        if W._box then
            UCam.untrackInstance(W._box)
            pcall(function() W._box:Destroy() end)
            W._box = nil
        end
        pcall(function() item.part:Destroy() end)
    end
    table.remove(W.Items, index)
    if W.Selected >= index then W.Selected = W.Selected - 1 end
    if W.Selected < 1 and #W.Items > 0 then W.Selected = 1 end
    if W._attachedIndex > index then W._attachedIndex = W._attachedIndex - 1 end
    refreshSelectionBox()
    notifySaved()
    return true
end

function UCam.clearWatermarks()
    for i = #W.Items, 1, -1 do
        local item = W.Items[i]
        if item.part then
            UCam.untrackInstance(item.part)
            pcall(function() item.part:Destroy() end)
        end
    end
    table.clear(W.Items)
    W.Selected = 0
    W.MoveMode = false
    W._attachedIndex = 0
    refreshSelectionBox()
    notifySaved()
    UCam.notify("Marca", "Todas las marcas eliminadas.", 3)
    return true
end

-- ============================================================
-- RENDER LOOP: arrastre con la cámara + zoom con la rueda
-- ============================================================

-- Cartel: la placa mira a la cámara cada frame (sustituye al BillboardGui).
-- Solo se toca la rotación renderizada; item.cf guarda la colocación.
local function faceCartelMarks()
    local cam = workspace.CurrentCamera
    if not cam then return end
    local camPos = cam.CFrame.Position
    for _, item in ipairs(W.Items) do
        if item.mode == "Cartel" and item.cf and item.part and item.part.Parent then
            local pos = item.cf.Position
            if (camPos - pos).Magnitude > 0.05 then
                pcall(function() item.part.CFrame = CFrame.lookAt(pos, camPos) end)
            end
        end
    end
end

local function updateWatermarkDrag()
    if not W.MoveMode or W._attachedIndex == 0 then return end
    local item = W.Items[W._attachedIndex]
    if not (item and item.part and item.part.Parent) then
        W.MoveMode = false
        W._attachedIndex = 0
        return
    end
    local cam = workspace.CurrentCamera
    if not cam then return end
    local camCF = cam.CFrame
    local distance = UCam.clamp(
        (tonumber(W.MoveDistance) or 14) + (tonumber(W.DragOffset) or 0),
        1,
        500
    )
    local cf = CFrame.new(camCF.Position + camCF.LookVector * distance)
        * (item.cf and item.cf.Rotation or CFrame.new())
    pcall(function() item.part.CFrame = cf end)
    item.cf = cf
end

UCam.trackConnection(
    UCam.UserInputService.InputChanged:Connect(function(input, gameProcessed)
        if gameProcessed then return end
        if not W.MoveMode or W._attachedIndex == 0 then return end
        if input.UserInputType == Enum.UserInputType.MouseWheel then
            local delta = input.Position.Z > 0 and -1 or 1
            W.DragOffset = (tonumber(W.DragOffset) or 0) + delta * 1.5
        end
    end),
    "Watermark:Wheel"
)

UCam.trackConnection(
    UCam.RunService.RenderStepped:Connect(function()
        updateWatermarkDrag()
        faceCartelMarks()
    end),
    "Watermark:Drag"
)
