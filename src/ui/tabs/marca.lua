-- ============================================================
-- Universal Camera Pro v14.3 · ui/marca
-- Pestaña Marca: escribe tu firma (@brightside_ins) y colócala en
-- el mapa como texto 3D. Mover, rotar, escalar y personalizar
-- (modo, fuente, color, transparencia, contorno, fondo, alineación)
-- se hace aquí; el runtime vive en props/48_watermark.lua.
-- ============================================================
local UCam = _G.UCam

function UCam.build_marca(Window)
    local Tab = Window:CreateTab("💧 Marca", "type")
    local W = UCam.Watermark

    local listDropdown
    local moveToggle
    -- El runtime suelta el arrastre al colocar/empujar/girar: el toggle
    -- debe reflejarlo o queda encendido y la marca parece perseguirte.
    local function syncMoveToggle()
        pcall(function() moveToggle:Set(W.MoveMode) end)
    end
    local function refreshList()
        pcall(function()
            local items = UCam.getWatermarksList()
            listDropdown:Refresh(items)
            if items[W.Selected + 1] then listDropdown:Set({ items[W.Selected + 1] }) end
        end)
    end

    -- Los controles de estilo actúan sobre la marca seleccionada y, si no
    -- hay ninguna, avisan en vez de fallar en silencio.
    local function style(changes)
        if not UCam.updateSelectedWatermark(changes) then
            UCam.notify("Marca", "Selecciona o coloca una marca primero.", 3)
        end
    end

    -- ============================================================
    -- CREAR
    -- ============================================================
    Tab:CreateSection("Marca de agua en texto")
    Tab:CreateParagraph({
        Title = "Tu firma dentro del mapa",
        Content = "Escribe el texto (ej: @brightside_ins), elige el tamaño en studs y colócalo frente a la cámara o donde miras. En Personalización tienes color, relieve 3D y contorno. Se crea en tu cliente: solo tú la ves y nunca se envía al servidor.",
    })
    local textInput = W.Text
    Tab:CreateInput({
        Name = "Texto de la marca",
        PlaceholderText = "Ej: @brightside_ins",
        CurrentValue = W.Text,
        RemoveTextAfterFocusLost = false,
        Callback = function(value) textInput = tostring(value or "") end,
    })
    -- El tamaño vive aquí arriba, junto a los botones de colocar: es lo
    -- primero que se toca y antes había que bajar hasta Personalización.
    local function applyTextSize(value)
        local size = UCam.clamp(tonumber(value) or W.TextSize or 1, 0.1, 40)
        W.TextSize = size
        if W.Selected > 0 then
            UCam.updateSelectedWatermark({ textSize = size })
        end
    end
    local sizeSlider = Tab:CreateSlider({
        Name = "Tamaño del texto (studs)",
        Range = { 0.1, 30 }, Increment = 0.1, Suffix = "st",
        CurrentValue = W.TextSize,
        Callback = applyTextSize,
    })
    Tab:CreateButton({
        Name = "＋ Texto más grande (x2)",
        Callback = function()
            UCam.scaleWatermark(2)
            pcall(function() sizeSlider:Set(W.TextSize) end)
        end,
    })
    Tab:CreateButton({
        Name = "－ Texto más pequeño (/2)",
        Callback = function()
            UCam.scaleWatermark(0.5)
            pcall(function() sizeSlider:Set(W.TextSize) end)
        end,
    })
    Tab:CreateButton({
        Name = "✨ Colocar frente a la cámara",
        Callback = function()
            local ok, msg = UCam.spawnWatermark(textInput)
            if not ok then
                UCam.notify("Marca", msg, 5, { important = true })
            else
                refreshList()
                syncMoveToggle()
            end
        end,
    })
    Tab:CreateButton({
        Name = "🎯 Colocar donde miro (pared o suelo)",
        Callback = function()
            local ok, msg = UCam.spawnWatermark(textInput)
            if not ok then
                UCam.notify("Marca", msg, 5, { important = true })
                return
            end
            UCam.placeWatermarkWhereLooking()
            refreshList()
            syncMoveToggle()
        end,
    })

    -- ============================================================
    -- LISTA
    -- ============================================================
    Tab:CreateSection("Marcas colocadas")
    listDropdown = Tab:CreateDropdown({
        Name = "Marcas",
        Options = UCam.getWatermarksList(),
        CurrentOption = { "(ninguna)" },
        MultipleOptions = false,
        Callback = function(options)
            local value = UCam.resolveDropdownValue(options)
            if not value then return end
            UCam.selectWatermark(tonumber(value:match("^(%d+)")) or 0)
            syncMoveToggle()
        end,
    })
    Tab:CreateButton({
        Name = "🔄 Refrescar lista",
        Callback = refreshList,
    })
    Tab:CreateButton({
        Name = "✏️ Escribir este texto en la marca seleccionada",
        Callback = function()
            local ok, msg = UCam.setWatermarkText(W.Selected, textInput)
            if not ok then
                UCam.notify("Marca", msg or "Escribe un texto primero.", 4)
            else
                refreshList()
            end
        end,
    })

    -- ============================================================
    -- MOVER
    -- ============================================================
    Tab:CreateSection("Mover")
    moveToggle = Tab:CreateToggle({
        Name = "🖐 Mover con la cámara",
        CurrentValue = W.MoveMode,
        Callback = function(v)
            if v and W.Selected == 0 then
                UCam.notify("Marca", "Selecciona una marca primero.", 4)
                syncMoveToggle()
                return
            end
            UCam.attachWatermarkToCamera(v)
        end,
    })
    Tab:CreateSlider({
        Name = "Distancia de arrastre", Range = { 2, 200 }, Increment = 1, Suffix = "st",
        CurrentValue = W.MoveDistance,
        Callback = function(v) W.MoveDistance = v end,
    })
    Tab:CreateButton({
        Name = "🎯 Colocar donde miro",
        Callback = function()
            UCam.placeWatermarkWhereLooking()
            syncMoveToggle()
        end,
    })
    Tab:CreateButton({
        Name = "⬇ Apoyar en el suelo",
        Callback = function()
            if not UCam.snapWatermarkToGround() then
                UCam.notify("Marca", "No hay suelo debajo de la marca.", 3)
            end
            syncMoveToggle()
        end,
    })
    Tab:CreateToggle({
        Name = "Apoyar en el suelo al colocar (snap)",
        CurrentValue = W.SnapToGround,
        Callback = function(v) W.SnapToGround = v and true or false end,
    })
    local step = 2
    Tab:CreateSlider({
        Name = "Paso de empuje", Range = { 0.5, 10 }, Increment = 0.5, Suffix = "st",
        CurrentValue = step,
        Callback = function(v) step = v end,
    })
    Tab:CreateButton({
        Name = "← Izquierda",
        Callback = function()
            UCam.nudgeWatermark(Vector3.new(-step, 0, 0))
            syncMoveToggle()
        end,
    })
    Tab:CreateButton({
        Name = "→ Derecha",
        Callback = function()
            UCam.nudgeWatermark(Vector3.new(step, 0, 0))
            syncMoveToggle()
        end,
    })
    Tab:CreateButton({
        Name = "↑ Subir",
        Callback = function()
            UCam.nudgeWatermark(Vector3.new(0, step, 0))
            syncMoveToggle()
        end,
    })
    Tab:CreateButton({
        Name = "↓ Bajar",
        Callback = function()
            UCam.nudgeWatermark(Vector3.new(0, -step, 0))
            syncMoveToggle()
        end,
    })

    -- ============================================================
    -- ROTAR
    -- ============================================================
    Tab:CreateSection("Rotar")
    local axis = "yaw"
    Tab:CreateDropdown({
        Name = "Eje",
        Options = { "Yaw (horizontal)", "Pitch (vertical)", "Roll (lateral)" },
        CurrentOption = { "Yaw (horizontal)" },
        MultipleOptions = false,
        Callback = function(o)
            local v = UCam.resolveDropdownValue(o)
            if v and v:match("^Pitch") then axis = "pitch"
            elseif v and v:match("^Roll") then axis = "roll"
            else axis = "yaw" end
        end,
    })
    local degrees = 15
    Tab:CreateSlider({
        Name = "Grados por giro", Range = { 1, 90 }, Increment = 1, Suffix = "°",
        CurrentValue = degrees,
        Callback = function(v) degrees = v end,
    })
    Tab:CreateButton({
        Name = "↺ Girar izquierda",
        Callback = function()
            UCam.rotateWatermark(axis, -degrees)
            syncMoveToggle()
        end,
    })
    Tab:CreateButton({
        Name = "↻ Girar derecha",
        Callback = function()
            UCam.rotateWatermark(axis, degrees)
            syncMoveToggle()
        end,
    })

    -- ============================================================
    -- PERSONALIZACIÓN
    -- ============================================================
    Tab:CreateSection("Personalización")
    Tab:CreateDropdown({
        Name = "Modo",
        Options = W.Modes,
        CurrentOption = { W.Mode },
        MultipleOptions = false,
        Callback = function(o)
            local mode = UCam.resolveDropdownValue(o)
            if mode then style({ mode = mode }) end
        end,
    })
    Tab:CreateParagraph({
        Title = "Cartel o plano",
        Content = "Cartel siempre mira a la cámara (marca flotante). Plano queda pintada en el mundo: úsalo para firmar una pared, una valla o el suelo.",
    })
    Tab:CreateDropdown({
        Name = "Fuente",
        Options = W.Fonts,
        CurrentOption = { W.Font },
        MultipleOptions = false,
        Callback = function(o)
            local font = UCam.resolveDropdownValue(o)
            if font then style({ font = font }) end
        end,
    })
    Tab:CreateParagraph({
        Title = "Tamaño",
        Content = "El tamaño de letra (en studs) está arriba, en la sección de creación: cambia ahí y la marca seleccionada se redimensiona al momento.",
    })
    Tab:CreateSlider({
        Name = "Grosor 3D (relieve)", Range = { 0, 3 }, Increment = 0.1, Suffix = "st",
        CurrentValue = W.Depth,
        Callback = function(v) style({ depth = v }) end,
    })
    Tab:CreateColorPicker({
        Name = "Color del relieve (3D)",
        Color = W.DepthColor,
        Callback = function(color) style({ depthColor = color }) end,
    })
    Tab:CreateDropdown({
        Name = "Alineación",
        Options = W.Aligns,
        CurrentOption = { W.Align },
        MultipleOptions = false,
        Callback = function(o)
            local align = UCam.resolveDropdownValue(o)
            if align then style({ align = align }) end
        end,
    })
    Tab:CreateColorPicker({
        Name = "Color del texto",
        Color = W.TextColor,
        Callback = function(color) style({ color = color }) end,
    })
    Tab:CreateSlider({
        Name = "Transparencia del texto", Range = { 0, 1 }, Increment = 0.05,
        CurrentValue = W.TextTransparency,
        Callback = function(v) style({ textTransparency = v }) end,
    })
    Tab:CreateToggle({
        Name = "Contorno del texto",
        CurrentValue = W.Stroke,
        Callback = function(v) style({ stroke = v and true or false }) end,
    })
    Tab:CreateSlider({
        Name = "Grosor del contorno", Range = { 0.5, 6 }, Increment = 0.5,
        CurrentValue = W.StrokeThickness,
        Callback = function(v) style({ strokeThickness = v }) end,
    })
    Tab:CreateColorPicker({
        Name = "Color del contorno",
        Color = W.StrokeColor,
        Callback = function(color) style({ strokeColor = color }) end,
    })
    Tab:CreateSlider({
        Name = "Transparencia del contorno", Range = { 0, 1 }, Increment = 0.05,
        CurrentValue = W.StrokeTransparency,
        Callback = function(v) style({ strokeTransparency = v }) end,
    })
    Tab:CreateToggle({
        Name = "Fondo detrás del texto",
        CurrentValue = W.Background,
        Callback = function(v) style({ background = v and true or false }) end,
    })
    Tab:CreateColorPicker({
        Name = "Color del fondo",
        Color = W.BackgroundColor,
        Callback = function(color) style({ backgroundColor = color }) end,
    })
    Tab:CreateSlider({
        Name = "Transparencia del fondo", Range = { 0, 1 }, Increment = 0.05,
        CurrentValue = W.BackgroundTransparency,
        Callback = function(v) style({ backgroundTransparency = v }) end,
    })
    Tab:CreateToggle({
        Name = "Siempre visible (encima de todo)",
        CurrentValue = W.AlwaysOnTop,
        Callback = function(v) style({ alwaysOnTop = v and true or false }) end,
    })
    Tab:CreateButton({
        Name = "🎨 Aplicar este estilo a todas las marcas",
        Callback = function()
            if UCam.copyWatermarkStyleToAll() then
                UCam.notify("Marca", "Estilo aplicado a todas las marcas.", 3)
            else
                UCam.notify("Marca", "Selecciona una marca primero.", 3)
            end
        end,
    })

    -- ============================================================
    -- COPIAR / BORRAR
    -- ============================================================
    Tab:CreateSection("Copiar y eliminar")
    Tab:CreateButton({
        Name = "⧉ Duplicar marca seleccionada",
        Callback = function()
            if UCam.duplicateWatermark() then refreshList() end
        end,
    })
    Tab:CreateButton({
        Name = "🗑 Eliminar marca seleccionada",
        Callback = function()
            if W.Selected == 0 then
                UCam.notify("Marca", "Nada seleccionado.", 3)
                return
            end
            UCam.deleteWatermark(W.Selected)
            refreshList()
            syncMoveToggle()
        end,
    })
    Tab:CreateButton({
        Name = "🧹 Eliminar TODAS las marcas",
        Callback = function()
            UCam.clearWatermarks()
            refreshList()
            syncMoveToggle()
        end,
    })

    Tab:CreateParagraph({
        Title = "Solo en tu cliente",
        Content = "Las marcas son solo de esta sesión: al recargar el script el mapa empieza sin marcas. Si el juego cambia de mapa, vuelve a colocarlas donde quieras.",
    })
end
