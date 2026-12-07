-- ============================================================
-- Universal Camera Pro v14.5.1 · ui/estudio
-- Pestaña Estudio: pantalla de croma local y mundo blanco.
--
-- v14.5: la caja de croma ya se puede habitar de verdad. El runtime
-- construye un caparazón de paneles hacia adentro y hacia afuera, así
-- que el interior se ve del color elegido en todas direcciones. La
-- interfaz separa Panel y Caja 360°, quita controles duplicados y añade
-- tamaños rápidos y descripciones para que no haya que adivinar.
-- v14.5.1: toggle para ocultar el mapa que quede dentro de la caja.
-- ============================================================
local UCam = _G.UCam

function UCam.build_estudio(Window)
    local TAB_NAME = "🟩 Estudio"
    local Tab = Window:CreateTab(TAB_NAME, "tv")
    local G = UCam.GreenScreen

    -- v12.5: normaliza el grosor de configuraciones antiguas (60st).
    if (G.Size.Z or 1) > 2 then
        G.Size = Vector3.new(G.Size.X, G.Size.Y, 1)
        if G.Enabled then pcall(UCam.updateGreenScreen) end
    end
    G.Parts = G.Parts or {}
    if G.Follow == nil then G.Follow = true end
    if G.HideMap == nil then G.HideMap = true end

    local function applyGreenScreen()
        if G.Enabled then
            pcall(UCam.updateGreenScreen)
        end
    end

    -- ------------------------------------------------------------
    -- ESTADO DE LOS CONTROLES DE TAMAÑO
    -- Se declaran antes para que los presets puedan mover los sliders.
    -- ------------------------------------------------------------
    local widthSlider, heightSlider, depthSlider
    local sizePresetDropdown
    local enabledToggle
    local deletingScreen = false

    local sizePresets = {
        ["Pequeña · 30 × 20"]  = { 30, 20 },
        ["Mediana · 60 × 40"]  = { 60, 40 },
        ["Grande · 120 × 80"]  = { 120, 80 },
        ["Muy grande · 240 × 160"] = { 240, 160 },
        ["Vertical 9:16 · 45 × 80"] = { 45, 80 },
        ["Cuadrada 1:1 · 80 × 80"]  = { 80, 80 },
    }
    local sizeOptions = {
        "Pequeña · 30 × 20",
        "Mediana · 60 × 40",
        "Grande · 120 × 80",
        "Muy grande · 240 × 160",
        "Vertical 9:16 · 45 × 80",
        "Cuadrada 1:1 · 80 × 80",
        "Personalizado",
    }

    local function sizePresetName(width, height)
        for name, preset in pairs(sizePresets) do
            if math.abs(preset[1] - width) < 0.5 and math.abs(preset[2] - height) < 0.5 then
                return name
            end
        end
        return "Personalizado"
    end

    local function setSizeControls(width, height)
        if widthSlider and widthSlider.CurrentValue ~= width then widthSlider:Set(width) end
        if heightSlider and heightSlider.CurrentValue ~= height then heightSlider:Set(height) end
    end

    -- Al mover un slider a mano el tamaño deja de coincidir con el preset.
    local function markCustomSize()
        if sizePresetDropdown and sizePresetDropdown.CurrentOption ~= "Personalizado" then
            sizePresetDropdown:Set("Personalizado")
        end
    end

    local function sizeText(width, height)
        return ("%d × %d st"):format(math.floor(width + 0.5), math.floor(height + 0.5))
    end

    -- ============================================================
    -- PANTALLA DE CROMA
    -- ============================================================
    Tab:CreateSection("Pantalla de croma")
    Tab:CreateParagraph({
        Title = "Cómo se usa (4 pasos)",
        Content = "1) Activa la pantalla. 2) Elige Panel o Caja 360°. 3) Ajusta Ancho y Alto con los sliders o con Aplicar tamaño rápido. 4) En Caja 360°, entra con la cámara: paredes, piso y techo se ven del color elegido. Solo lo ves tú.",
    })

    enabledToggle = Tab:CreateToggle({
        Name = "Activar pantalla",
        CurrentValue = G.Enabled,
        Callback = function(v)
            if deletingScreen then return end
            G.Enabled = v
            if v then
                UCam.updateGreenScreen()
                UCam.notify("Estudio", "Pantalla creada. Ajusta el tamaño en la sección Tamaño.")
            else
                UCam.destroyGreenScreen()
                UCam.notify("Estudio", "Pantalla eliminada.")
            end
        end,
    })

    local PANEL_MODE = "Panel plano (detrás)"
    local BOX_MODE   = "Caja 360° (te rodea)"
    local applyModeVisibility

    Tab:CreateDropdown({
        Name = "Modo de pantalla",
        Desc = "Panel: una pared plana para chroma. Caja 360°: una habitación de color que te rodea por completo.",
        Options = { PANEL_MODE, BOX_MODE },
        CurrentOption = { G.BoxMode and BOX_MODE or PANEL_MODE },
        MultipleOptions = false,
        Callback = function(o)
            local v = UCam.resolveDropdownValue(o)
            local wantBox = (v == BOX_MODE)
            if wantBox == G.BoxMode then return end
            G.BoxMode = wantBox
            if applyModeVisibility then applyModeVisibility() end
            applyGreenScreen()
            if wantBox then
                UCam.notify("Estudio", "Caja 360° activa: entra con la cámara. El mapa de dentro se oculta; los jugadores siguen visibles.")
            else
                UCam.notify("Estudio", "Panel plano activo: colócalo detrás de tu personaje.")
            end
        end,
    })

    -- ============================================================
    -- COLOR
    -- ============================================================
    Tab:CreateSection("Color")
    local colorPresets = {
        ["Verde croma"]    = Color3.fromRGB(0, 255, 0),
        ["Azul croma"]     = Color3.fromRGB(0, 0, 255),
        ["Blanco estudio"] = Color3.fromRGB(255, 255, 255),
        ["Negro estudio"]  = Color3.fromRGB(0, 0, 0),
        ["Gris neutro"]    = Color3.fromRGB(128, 128, 128),
    }
    local colorPresetDropdown, colorPicker

    local function colorPresetName(color)
        for name, preset in pairs(colorPresets) do
            -- Tolerancia por si el ColorPicker redondea los componentes.
            if math.abs(preset.R - color.R) < 0.01
                and math.abs(preset.G - color.G) < 0.01
                and math.abs(preset.B - color.B) < 0.01 then
                return name
            end
        end
        return "Personalizado"
    end

    local function setColorControls(color, presetName)
        if colorPicker and colorPicker.Color ~= color then
            colorPicker:Set(color)
        end
        if colorPresetDropdown and colorPresetDropdown.CurrentOption ~= presetName then
            colorPresetDropdown:Set(presetName)
        end
    end

    colorPresetDropdown = Tab:CreateDropdown({
        Name = "Color rápido",
        Desc = "Verde croma es el estándar. Azul funciona mejor si llevas ropa verde.",
        Options = { "Verde croma", "Azul croma", "Blanco estudio", "Negro estudio", "Gris neutro", "Personalizado" },
        CurrentOption = { colorPresetName(G.Color) },
        MultipleOptions = false,
        Callback = function(o)
            local v = UCam.resolveDropdownValue(o)
            local color = v and colorPresets[v]
            if not color then return end
            G.Color = color
            setColorControls(color, v)
            applyGreenScreen()
            UCam.notify("Estudio", "Color: " .. v)
        end,
    })
    colorPicker = Tab:CreateColorPicker({
        Name = "Color personalizado",
        Desc = "Elige cualquier color para el fondo del croma.",
        Color = G.Color,
        Callback = function(c)
            G.Color = c
            if colorPresetDropdown then
                local preset = colorPresetName(c)
                if colorPresetDropdown.CurrentOption ~= preset then
                    colorPresetDropdown:Set(preset)
                end
            end
            applyGreenScreen()
        end,
    })
    Tab:CreateButton({
        Name = "🎨 Usar el color de la luz ambiental",
        Desc = "Toma el color del ambiente del mapa para que el fondo combine con la escena.",
        Callback = function()
            G.Color = UCam.Lighting.OutdoorAmbient
            setColorControls(G.Color, colorPresetName(G.Color))
            applyGreenScreen()
            UCam.notify("Estudio", "Color tomado de la luz ambiental del juego.")
        end,
    })
    Tab:CreateSlider({
        Name = "Transparencia (0 = sólido)",
        Desc = "0 deja el color sólido. Súbelo si quieres ver el mapa a través del croma.",
        Range = { 0, 0.95 }, Increment = 0.05,
        CurrentValue = G.Transparency,
        Callback = function(v)
            local wasOpaque = (G.Transparency or 0) <= 0.01
            G.Transparency = v
            if G.Enabled then
                for _, part in ipairs(G.Parts or {}) do
                    pcall(function() part.Transparency = v end)
                end
                local isOpaque = v <= 0.01
                if G.BoxMode and G.HideMap ~= false and G.HideAllMap and wasOpaque ~= isOpaque then
                    UCam.restoreGreenScreenMap()
                    applyGreenScreen()
                end
            end
        end,
    })

    -- ============================================================
    -- TAMAÑO
    -- ============================================================
    Tab:CreateSection("Tamaño")
    Tab:CreateParagraph({
        Title = "Ancho y Alto en studs",
        Content = "Usa Aplicar tamaño rápido para empezar y afina con los sliders. Ancho es de lado a lado; Alto es de arriba a abajo. En la caja, Fondo es la profundidad (cuánto entra hacia atrás).",
    })

    sizePresetDropdown = Tab:CreateDropdown({
        Name = "Aplicar tamaño rápido",
        Desc = "Elige un tamaño para aplicarlo al instante. Después puedes afinarlo con los sliders.",
        Options = sizeOptions,
        CurrentOption = { sizePresetName(G.Size.X, G.Size.Y) },
        MultipleOptions = false,
        Callback = function(o)
            local v = UCam.resolveDropdownValue(o)
            local preset = v and sizePresets[v]
            if not preset then return end
            G.Size = Vector3.new(preset[1], preset[2], 1)
            setSizeControls(preset[1], preset[2])
            applyGreenScreen()
            UCam.notify("Estudio", "Tamaño: " .. sizeText(preset[1], preset[2]))
        end,
    })

    widthSlider = Tab:CreateSlider({
        Name = "Ancho (horizontal)",
        Desc = "De lado a lado. 60 st equivale a unos 4 personajes parados juntos.",
        Range = { 10, 500 }, Increment = 5, Suffix = "st",
        CurrentValue = G.Size.X,
        Callback = function(v)
            G.Size = Vector3.new(v, G.Size.Y, 1)
            markCustomSize()
            applyGreenScreen()
        end,
    })
    heightSlider = Tab:CreateSlider({
        Name = "Alto (vertical)",
        Desc = "De arriba a abajo. Súbelo si la cámara enfoca el cuerpo completo.",
        Range = { 10, 300 }, Increment = 5, Suffix = "st",
        CurrentValue = G.Size.Y,
        Callback = function(v)
            G.Size = Vector3.new(G.Size.X, v, 1)
            markCustomSize()
            applyGreenScreen()
        end,
    })
    Tab:CreateButton({
        Name = "📐 Ajustar al encuadre de la cámara",
        Desc = "Calcula Ancho y Alto para que la pantalla cubra lo que ve la cámara.",
        Callback = function()
            local cam = workspace.CurrentCamera
            if not cam then return end
            local dist = math.max(G.Distance, 2)
            local halfV = math.rad(cam.FieldOfView * 0.5)
            local aspect = cam.ViewportSize.X / math.max(cam.ViewportSize.Y, 1)
            local height = 2 * dist * math.tan(halfV) * 1.25
            local width = height * aspect * 1.25
            local w = UCam.clamp(width, 10, 500)
            local h = UCam.clamp(height, 10, 300)
            G.Size = Vector3.new(w, h, 1)
            G.AutoFit = true
            setSizeControls(w, h)
            markCustomSize()
            applyGreenScreen()
            UCam.notify("Estudio", "Pantalla ajustada: " .. sizeText(w, h))
        end,
    })

    -- ============================================================
    -- AJUSTES DE LA CAJA 360° (solo visibles en modo caja)
    -- ============================================================
    local boxGroup = UCam.createUIGroup(TAB_NAME)
    boxGroup.begin()
    Tab:CreateSection("Caja 360°")
    Tab:CreateParagraph({
        Title = "Habitación de color (solo visual)",
        Content = "La caja no bloquea el paso: puedes entrar y salir caminando o con la cámara libre. Sirve para grabar chroma, no para construir. Si te mueves, activa Seguir al personaje para no quedarte fuera. Si hay edificios o props dentro, activa Ocultar el mapa dentro de la caja.",
    })
    depthSlider = Tab:CreateSlider({
        Name = "Fondo de la caja (profundidad)",
        Desc = "Cuánto entra la caja hacia adelante y hacia atrás. 60 st es una habitación amplia para la cámara.",
        Range = { 20, 300 }, Increment = 5, Suffix = "st",
        CurrentValue = G.BoxDepth or 60,
        Callback = function(v)
            G.BoxDepth = v
            if G.BoxMode then applyGreenScreen() end
        end,
    })
    Tab:CreateToggle({
        Name = "Ocultar el mapa dentro de la caja",
        Desc = "Quita edificios, columnas, lámparas y carteles que queden dentro para que el croma salga limpio. Los jugadores siguen visibles y el mapa vuelve al apagar la caja.",
        CurrentValue = G.HideMap ~= false,
        Callback = function(v)
            G.HideMap = v
            if not G.BoxMode then return end
            if v then
                applyGreenScreen()
                UCam.notify("Estudio", "Mapa oculto dentro de la caja. Los jugadores siguen visibles.")
            else
                UCam.restoreGreenScreenMap()
                UCam.notify("Estudio", "Mapa visible de nuevo dentro de la caja.")
            end
        end,
    })
    Tab:CreateToggle({
        Name = "Ocultar todo el mapa (modo total)",
        Desc = "Oculta todo el mapa alrededor aunque te muevas rápido o haya luces lejanas (solo con transparencia en 0).",
        CurrentValue = G.HideAllMap == true,
        Callback = function(v)
            G.HideAllMap = v
            if not G.BoxMode or not G.Enabled or G.HideMap == false then return end
            UCam.restoreGreenScreenMap()
            applyGreenScreen()
        end,
    })
    Tab:CreateToggle({
        Name = "Seguir al personaje",
        Desc = "La caja se mueve contigo para que no te quedes fuera al caminar. Apágalo para grabar una zona fija.",
        CurrentValue = G.Follow ~= false,
        Callback = function(v)
            G.Follow = v
            if G.BoxMode then applyGreenScreen() end
        end,
    })
    boxGroup.finish()

    -- ============================================================
    -- POSICIÓN DEL PANEL (solo visible en modo panel)
    -- ============================================================
    local panelGroup = UCam.createUIGroup(TAB_NAME)
    panelGroup.begin()
    Tab:CreateSection("Posición del panel")
    Tab:CreateDropdown({
        Name = "Colocación",
        Desc = "Dónde queda el panel respecto a tu personaje. Detrás es lo normal para chroma.",
        Options = G.VerticalModes,
        CurrentOption = { G.Vertical },
        MultipleOptions = false,
        Callback = function(o)
            local v = UCam.resolveDropdownValue(o) or "Detras"
            G.Vertical = v
            applyGreenScreen()
        end,
    })
    Tab:CreateSlider({
        Name = "Distancia al panel",
        Desc = "Separación entre el panel y tu personaje. Solo se usa con Detrás o Enfrente.",
        Range = { 4, 120 }, Increment = 1, Suffix = "st",
        CurrentValue = G.Distance,
        Callback = function(v)
            G.Distance = v
            applyGreenScreen()
        end,
    })
    Tab:CreateSlider({
        Name = "Altura extra (Arriba/Abajo)",
        Desc = "Cuánto se separa el panel cuando eliges Arriba o Abajo.",
        Range = { 2, 120 }, Increment = 1, Suffix = "st",
        CurrentValue = G.VerticalOffset,
        Callback = function(v)
            G.VerticalOffset = v
            applyGreenScreen()
        end,
    })
    Tab:CreateSlider({
        Name = "Rotación del panel",
        Desc = "Gíralo para que encuadre con la cámara. 0° = de frente.",
        Range = { -180, 180 }, Increment = 5, Suffix = "°",
        CurrentValue = G.Rotation or 0,
        Callback = function(v)
            G.Rotation = v
            applyGreenScreen()
        end,
    })
    Tab:CreateToggle({
        Name = "Evitar puntos de spawn",
        Desc = "Si el panel tapa un spawn, se mueve a otra colocación.",
        CurrentValue = G.AvoidSpawns,
        Callback = function(v)
            G.AvoidSpawns = v
            G._spawnCache = nil
            applyGreenScreen()
        end,
    })
    panelGroup.finish()

    applyModeVisibility = function()
        if boxGroup then boxGroup.setVisible(G.BoxMode == true) end
        if panelGroup then panelGroup.setVisible(G.BoxMode ~= true) end
    end
    applyModeVisibility()

    -- ============================================================
    -- ACCIONES
    -- ============================================================
    Tab:CreateSection("Acciones")
    Tab:CreateButton({
        Name = "🔄 Recentrar en el personaje",
        Desc = "Vuelve a colocar la pantalla o la caja alrededor de tu personaje.",
        Callback = function()
            if not G.Enabled then
                UCam.notify("Estudio", "Activa la pantalla primero.")
                return
            end
            UCam.updateGreenScreen()
            UCam.notify("Estudio", G.BoxMode and "Caja recolocada." or "Panel recolocado.")
        end,
    })
    Tab:CreateButton({
        Name = "❓ ¿No ves la pantalla?",
        Desc = "Muestra una explicación rápida de los motivos más comunes.",
        Callback = function()
            UCam.notify("Estudio",
                "Revisa: 1) 'Activar pantalla' encendido. 2) En Caja 360°, la cámara debe estar DENTRO. 3) Si es muy pequeña, sube Ancho y Alto. 4) La transparencia debe estar en 0.",
                8, { important = true })
        end,
    })
    Tab:CreateButton({
        Name = "🗑 Eliminar pantalla",
        Callback = function()
            deletingScreen = true
            G.Enabled = false
            UCam.destroyGreenScreen()
            if enabledToggle and enabledToggle.CurrentValue ~= false then
                enabledToggle:Set(false)
            end
            deletingScreen = false
            UCam.notify("Estudio", "Pantalla eliminada.")
        end,
    })

    -- ============================================================
    -- v14.4: MUNDO BLANCO (siluetas)
    -- ============================================================
    local WW = UCam.WhiteWorld

    local marksDropdown
    local selectedMark = 0
    local function refreshMarks()
        if not marksDropdown then return end
        pcall(function() marksDropdown:Refresh(UCam.getWhiteWorldMarksList()) end)
    end
    -- Los marcados cambian con el clic en el mapa, no desde esta lista:
    -- el runtime avisa por este gancho.
    WW._onMarksChanged = refreshMarks

    local function repaint()
        if WW.Enabled then UCam.whiteWorldRefresh() end
    end

    Tab:CreateSection("Mundo blanco (siluetas)")
    Tab:CreateParagraph({
        Title = "Vacío blanco, personajes negros",
        Content = "Pinta todo el mapa de blanco plano y convierte a los personajes en siluetas negras, al estilo de los edits de vacío blanco. Es solo visual y local: se restaura al apagar. En 'Marcar estructuras' eliges lo que debe seguir viéndose.",
    })
    Tab:CreateToggle({
        Name = "Activar mundo blanco",
        CurrentValue = WW.Enabled,
        Callback = function(v)
            if v then UCam.whiteWorldStart() else UCam.whiteWorldStop() end
        end,
    })
    Tab:CreateColorPicker({
        Name = "Color del mundo",
        Color = WW.WorldColor,
        Callback = function(c) WW.WorldColor = c; repaint() end,
    })
    Tab:CreateColorPicker({
        Name = "Color de las siluetas",
        Color = WW.SilhouetteColor,
        Callback = function(c) WW.SilhouetteColor = c; repaint() end,
    })
    Tab:CreateToggle({
        Name = "Conservar la cara (ojos)",
        CurrentValue = WW.KeepFaces,
        Callback = function(v) WW.KeepFaces = v; repaint() end,
    })
    Tab:CreateToggle({
        Name = "Ocultar detalles (partículas, carteles)",
        CurrentValue = WW.HideDetails,
        Callback = function(v) WW.HideDetails = v; repaint() end,
    })
    Tab:CreateToggle({
        Name = "Luz plana y efectos del juego apagados",
        CurrentValue = WW.FlatLight,
        Callback = function(v) WW.FlatLight = v; repaint() end,
    })
    Tab:CreateToggle({
        Name = "Ocultar nombres y barras de vida",
        CurrentValue = WW.HideNames,
        Callback = function(v) WW.HideNames = v; repaint() end,
    })
    Tab:CreateToggle({
        Name = "Fondo blanco infinito",
        Desc = "Caja blanca que sigue a la cámara: tapa el cielo y lo que quede muy lejos.",
        CurrentValue = WW.Sky,
        Callback = function(v) WW.Sky = v; UCam.whiteWorldApplyLighting() end,
    })
    Tab:CreateSlider({
        Name = "Niebla blanca (0 = apagada)", Range = { 0, 3000 }, Increment = 100, Suffix = "st",
        CurrentValue = WW.FogDistance,
        Callback = function(v) WW.FogDistance = v; UCam.whiteWorldApplyLighting() end,
    })
    Tab:CreateToggle({
        Name = "Mi personaje en negro",
        CurrentValue = WW.IncludeLocal,
        Callback = function(v) WW.IncludeLocal = v; repaint() end,
    })
    Tab:CreateToggle({
        Name = "Otros jugadores en negro",
        CurrentValue = WW.IncludeOthers,
        Callback = function(v) WW.IncludeOthers = v; repaint() end,
    })
    Tab:CreateToggle({
        Name = "Clones de UCam en negro",
        CurrentValue = WW.IncludeClones,
        Callback = function(v) WW.IncludeClones = v; repaint() end,
    })

    -- ------------------------------------------------------------
    -- MARCAR ESTRUCTURAS
    -- ------------------------------------------------------------
    Tab:CreateSection("Marcar estructuras")
    Tab:CreateParagraph({
        Title = "Clic izquierdo negro, clic derecho normal",
        Content = "Activa el modo selección y apunta al mapa: el clic izquierdo vuelve el objeto negro (silueta) y el derecho lo deja con su aspecto original. Los props y la marca de agua de UCam nunca se pintan. Los marcados duran lo que la sesión.",
    })
    Tab:CreateToggle({
        Name = "Modo selección (clic en el mapa)",
        CurrentValue = WW.PickMode,
        Callback = function(v)
            UCam.whiteWorldSetPickMode(v)
            if v then
                UCam.notify("Estudio", "Clic izquierdo: negro. Clic derecho: aspecto normal.", 5)
            end
        end,
    })
    Tab:CreateDropdown({
        Name = "Qué selecciona el clic",
        Desc = "Primer modelo: el edificio o grupo al que pertenece la parte.",
        Options = WW.PickScopes,
        CurrentOption = { WW.PickScope },
        MultipleOptions = false,
        Callback = function(o)
            WW.PickScope = UCam.resolveDropdownValue(o) or WW.PickScope
        end,
    })
    marksDropdown = Tab:CreateDropdown({
        Name = "Marcados",
        Options = UCam.getWhiteWorldMarksList(),
        CurrentOption = { "(ninguno)" },
        MultipleOptions = false,
        Callback = function(o)
            local value = UCam.resolveDropdownValue(o)
            selectedMark = value and tonumber(value:match("^(%d+)")) or 0
        end,
    })
    Tab:CreateButton({
        Name = "🗑 Quitar el marcado seleccionado",
        Callback = function()
            local ok, info = UCam.whiteWorldRemoveMark(selectedMark)
            UCam.notify("Estudio", ok and ("Sin marcar: " .. tostring(info)) or tostring(info), 3)
        end,
    })
    Tab:CreateButton({
        Name = "🧹 Quitar todos los marcados",
        Callback = function()
            local count = UCam.whiteWorldClearMarks()
            UCam.notify("Estudio", ("Se quitaron %d marcados."):format(count), 3)
        end,
    })
    Tab:CreateButton({
        Name = "🔄 Repintar el mapa",
        Desc = "Útil si el juego cambió colores o si cargó otra zona.",
        Callback = function()
            if not UCam.whiteWorldRefresh() then
                UCam.notify("Estudio", "Activa el mundo blanco primero.", 3)
            end
        end,
    })
    Tab:CreateButton({
        Name = "📊 Estado del pintado",
        Callback = function()
            local s = UCam.whiteWorldStatus()
            UCam.notify("Estudio",
                ("Activo: %s · pintadas %d de %d · marcados %d · trabajando: %s"):format(
                    tostring(s.enabled), s.painted, s.total, s.marks, tostring(s.busy)),
                6, { important = true })
        end,
    })
    refreshMarks()

    -- ============================================================
    -- v14.6: SILUETAS DE PERSONAJES (INDEPENDIENTE)
    -- ============================================================
    local CS = UCam.CharSilhouette
    local csColorPresets = {
        ["Negro"]   = Color3.fromRGB(0, 0, 0),
        ["Blanco"]  = Color3.fromRGB(255, 255, 255),
        ["Rojo"]    = Color3.fromRGB(220, 40, 40),
        ["Azul"]    = Color3.fromRGB(40, 120, 255),
        ["Verde"]   = Color3.fromRGB(40, 210, 100),
        ["Morado"]  = Color3.fromRGB(160, 60, 240),
    }
    local csPresetDropdown, csColorPicker, csPlayersDropdown

    local function csPresetName(color)
        for name, preset in pairs(csColorPresets) do
            if math.abs(preset.R - color.R) < 0.01
                and math.abs(preset.G - color.G) < 0.01
                and math.abs(preset.B - color.B) < 0.01 then
                return name
            end
        end
        return "Personalizado"
    end

    local function repaintCS()
        if CS.Enabled then UCam.charSilhouetteRefresh() end
    end

    local function refreshCSPlayers()
        if not csPlayersDropdown or not UCam.getCharSilhouettePlayerList then return end
        pcall(function() csPlayersDropdown:Refresh(UCam.getCharSilhouettePlayerList()) end)
    end
    CS._onPlayersChanged = refreshCSPlayers

    Tab:CreateSection("Siluetas de personajes (independiente)")
    Tab:CreateParagraph({
        Title = "Personajes negros o de color sin Mundo blanco",
        Content = "Pinta tu personaje, otros jugadores o clones de negro o cualquier color, eligiendo si conservar sus ojos y pupilas, sin cambiar ni ocultar el mapa.",
    })
    Tab:CreateToggle({
        Name = "Activar siluetas de personajes",
        CurrentValue = CS.Enabled,
        Callback = function(v)
            if v then
                UCam.charSilhouetteStart()
                UCam.notify("Estudio", "Siluetas de personajes activas.")
            else
                UCam.charSilhouetteStop()
                UCam.notify("Estudio", "Personajes restaurados a su aspecto normal.")
            end
        end,
    })
    csPresetDropdown = Tab:CreateDropdown({
        Name = "Color rápido",
        Options = { "Negro", "Blanco", "Rojo", "Azul", "Verde", "Morado", "Personalizado" },
        CurrentOption = { csPresetName(CS.Color) },
        MultipleOptions = false,
        Callback = function(o)
            local v = UCam.resolveDropdownValue(o)
            local color = v and csColorPresets[v]
            if not color then return end
            CS.Color = color
            if csColorPicker and csColorPicker.Color ~= color then
                csColorPicker:Set(color)
            end
            repaintCS()
        end,
    })
    csColorPicker = Tab:CreateColorPicker({
        Name = "Color de la silueta",
        Color = CS.Color,
        Callback = function(c)
            CS.Color = c
            if csPresetDropdown then
                local preset = csPresetName(c)
                if csPresetDropdown.CurrentOption ~= preset then
                    csPresetDropdown:Set(preset)
                end
            end
            repaintCS()
        end,
    })
    Tab:CreateToggle({
        Name = "Acabado plano sin sombras (Neon)",
        Desc = "Activo = silueta plana (Neon). Apagado = conserva el sombreado del mapa.",
        CurrentValue = CS.Flat ~= false,
        Callback = function(v) CS.Flat = v; repaintCS() end,
    })
    Tab:CreateToggle({
        Name = "Ver ojos y pupilas (cara)",
        Desc = "Conserva los ojos y pupilas visibles sobre la silueta. Apágalo para silueta completa sin ojos.",
        CurrentValue = CS.KeepFaces ~= false,
        Callback = function(v) CS.KeepFaces = v; repaintCS() end,
    })
    Tab:CreateToggle({
        Name = "Ocultar nombres y barras de vida",
        CurrentValue = CS.HideNames == true,
        Callback = function(v) CS.HideNames = v; repaintCS() end,
    })
    Tab:CreateToggle({
        Name = "Mi personaje",
        CurrentValue = CS.IncludeLocal ~= false,
        Callback = function(v) CS.IncludeLocal = v; repaintCS() end,
    })
    Tab:CreateToggle({
        Name = "Otros jugadores",
        CurrentValue = CS.IncludeOthers ~= false,
        Callback = function(v) CS.IncludeOthers = v; repaintCS() end,
    })
    csPlayersDropdown = Tab:CreateDropdown({
        Name = "Qué otros jugadores",
        Desc = "Elige 'Todos' para pintar a todos los demás o selecciona un jugador específico.",
        Options = UCam.getCharSilhouettePlayerList(),
        CurrentOption = { CS.TargetPlayer or "Todos" },
        MultipleOptions = false,
        Callback = function(o)
            local v = UCam.resolveDropdownValue(o) or "Todos"
            CS.TargetPlayer = v
            repaintCS()
        end,
    })
    Tab:CreateButton({
        Name = "🔄 Actualizar lista de jugadores",
        Callback = function()
            refreshCSPlayers()
            UCam.notify("Estudio", "Lista de jugadores actualizada.")
        end,
    })
    Tab:CreateToggle({
        Name = "Clones de UCam",
        CurrentValue = CS.IncludeClones ~= false,
        Callback = function(v) CS.IncludeClones = v; repaintCS() end,
    })
    Tab:CreateButton({
        Name = "🔄 Reaplicar siluetas",
        Desc = "Útil si algún jugador cambió de personaje o skin.",
        Callback = function()
            if not UCam.charSilhouetteRefresh() then
                UCam.notify("Estudio", "Activa 'Activar siluetas de personajes' primero.", 3)
            else
                UCam.notify("Estudio", "Siluetas reaplicadas.", 3)
            end
        end,
    })
end
