-- ============================================================
-- Universal Camera Pro v14.4 · ui/estudio
-- Pestaña Estudio: pantalla de croma local y mundo blanco.
--
-- v12.5: se unificó el croma (color, tamaño, posición y acciones),
-- se agregó rotación y ajuste automático al encuadre de la cámara.
-- v14.4: mundo blanco (siluetas) — mapa blanco y personajes negros,
-- con marcado por clic de lo que debe seguir viéndose. El runtime vive
-- en visuals/26_whiteworld.lua.
-- ============================================================
local UCam = _G.UCam

function UCam.build_estudio(Window)
    local Tab = Window:CreateTab("🟩 Estudio", "tv")
    local G = UCam.GreenScreen

    -- v12.5: normaliza el grosor de configuraciones antiguas (60st).
    if (G.Size.Z or 1) > 2 then
        G.Size = Vector3.new(G.Size.X, G.Size.Y, 1)
        if G.Enabled then pcall(UCam.updateGreenScreen) end
    end

    Tab:CreateSection("Pantalla de croma")
    Tab:CreateParagraph({
        Title = "Fondo uniforme para grabar",
        Content = "Crea un panel sólido detrás de tu personaje para hacer chroma key en edición. Solo lo ves tú y nunca se envía al servidor.",
    })
    Tab:CreateToggle({
        Name = "Activar pantalla",
        CurrentValue = G.Enabled,
        Callback = function(v)
            G.Enabled = v
            UCam.updateGreenScreen()
            UCam.notify("Estudio", v and "Pantalla creada." or "Pantalla eliminada.")
        end,
    })

    -- ------------------------------------------------------------
    -- COLOR
    -- ------------------------------------------------------------
    Tab:CreateSection("Color")
    local colorPresets = {
        ["Verde croma"]    = Color3.fromRGB(0, 255, 0),
        ["Azul croma"]     = Color3.fromRGB(0, 0, 255),
        ["Blanco estudio"] = Color3.fromRGB(255, 255, 255),
        ["Negro estudio"]  = Color3.fromRGB(0, 0, 0),
        ["Gris neutro"]    = Color3.fromRGB(128, 128, 128),
    }
    Tab:CreateDropdown({
        Name = "Preajuste",
        Options = { "Verde croma", "Azul croma", "Blanco estudio", "Negro estudio", "Gris neutro", "Personalizado" },
        CurrentOption = { "Verde croma" },
        MultipleOptions = false,
        Callback = function(o)
            local v = UCam.resolveDropdownValue(o)
            local color = v and colorPresets[v]
            if color then
                G.Color = color
                if G.Enabled then UCam.updateGreenScreen() end
                UCam.notify("Estudio", "Color: " .. v)
            end
        end,
    })
    Tab:CreateSlider({
        Name = "Rojo", Range = { 0, 255 }, Increment = 1,
        CurrentValue = math.floor(G.Color.R * 255),
        Callback = function(v)
            G.Color = Color3.fromRGB(math.floor(v), math.floor(G.Color.G * 255), math.floor(G.Color.B * 255))
            if G.Enabled then UCam.updateGreenScreen() end
        end,
    })
    Tab:CreateSlider({
        Name = "Verde", Range = { 0, 255 }, Increment = 1,
        CurrentValue = math.floor(G.Color.G * 255),
        Callback = function(v)
            G.Color = Color3.fromRGB(math.floor(G.Color.R * 255), math.floor(v), math.floor(G.Color.B * 255))
            if G.Enabled then UCam.updateGreenScreen() end
        end,
    })
    Tab:CreateSlider({
        Name = "Azul", Range = { 0, 255 }, Increment = 1,
        CurrentValue = math.floor(G.Color.B * 255),
        Callback = function(v)
            G.Color = Color3.fromRGB(math.floor(G.Color.R * 255), math.floor(G.Color.G * 255), math.floor(v))
            if G.Enabled then UCam.updateGreenScreen() end
        end,
    })
    Tab:CreateButton({
        Name = "Usar el color del cielo",
        Callback = function()
            G.Color = UCam.Lighting.OutdoorAmbient
            if G.Enabled then UCam.updateGreenScreen() end
            UCam.notify("Estudio", "Color tomado de la luz ambiental del juego.")
        end,
    })

    -- ------------------------------------------------------------
    -- TAMAÑO
    -- ------------------------------------------------------------
    Tab:CreateSection("Tamaño")
    Tab:CreateSlider({
        Name = "Ancho", Range = { 10, 300 }, Increment = 5, Suffix = "st",
        CurrentValue = G.Size.X,
        Callback = function(v)
            -- v12.5: el panel siempre es fino; el grosor viejo (60st) se
            -- veía como un bloque desde los lados.
            G.Size = Vector3.new(v, G.Size.Y, 1)
            if G.Enabled then UCam.updateGreenScreen() end
        end,
    })
    Tab:CreateSlider({
        Name = "Alto", Range = { 5, 200 }, Increment = 5, Suffix = "st",
        CurrentValue = G.Size.Y,
        Callback = function(v)
            G.Size = Vector3.new(G.Size.X, v, 1)
            if G.Enabled then UCam.updateGreenScreen() end
        end,
    })
    Tab:CreateSlider({
        Name = "Opacidad (0 = sólido)", Range = { 0, 0.95 }, Increment = 0.05,
        CurrentValue = G.Transparency,
        Callback = function(v)
            G.Transparency = v
            if G.Enabled and G.Part then
                pcall(function() G.Part.Transparency = v end)
            end
        end,
    })
    Tab:CreateButton({
        Name = "📐 Ajustar al encuadre de la cámara",
        Callback = function()
            local cam = workspace.CurrentCamera
            if not cam then return end
            local dist = math.max(G.Distance, 2)
            local halfV = math.rad(cam.FieldOfView * 0.5)
            local aspect = cam.ViewportSize.X / math.max(cam.ViewportSize.Y, 1)
            local height = 2 * dist * math.tan(halfV) * 1.25
            local width = height * aspect * 1.25
            G.Size = Vector3.new(UCam.clamp(width, 10, 300), UCam.clamp(height, 5, 200), 1)
            G.AutoFit = true
            if G.Enabled then UCam.updateGreenScreen() end
            UCam.notify("Estudio", "Pantalla ajustada al encuadre.")
        end,
    })

    -- ------------------------------------------------------------
    -- POSICIÓN
    -- ------------------------------------------------------------
    Tab:CreateSection("Posición")
    Tab:CreateDropdown({
        Name = "Colocación",
        Options = G.VerticalModes,
        CurrentOption = { G.Vertical },
        MultipleOptions = false,
        Callback = function(o)
            local v = UCam.resolveDropdownValue(o) or "Detras"
            G.Vertical = v
            if G.Enabled then UCam.updateGreenScreen() end
        end,
    })
    Tab:CreateSlider({
        Name = "Distancia horizontal", Range = { 4, 80 }, Increment = 1, Suffix = "st",
        CurrentValue = G.Distance,
        Callback = function(v)
            G.Distance = v
            if G.Enabled then UCam.updateGreenScreen() end
        end,
    })
    Tab:CreateSlider({
        Name = "Separación vertical", Range = { 2, 80 }, Increment = 1, Suffix = "st",
        CurrentValue = G.VerticalOffset,
        Callback = function(v)
            G.VerticalOffset = v
            if G.Enabled then UCam.updateGreenScreen() end
        end,
    })
    Tab:CreateSlider({
        Name = "Rotación", Range = { -180, 180 }, Increment = 5, Suffix = "°",
        CurrentValue = G.Rotation or 0,
        Callback = function(v)
            G.Rotation = v
            if G.Enabled then UCam.updateGreenScreen() end
        end,
    })
    Tab:CreateToggle({
        Name = "Evitar puntos de spawn",
        CurrentValue = G.AvoidSpawns,
        Callback = function(v)
            G.AvoidSpawns = v
            G._spawnCache = nil
            if G.Enabled then UCam.updateGreenScreen() end
        end,
    })

    -- ------------------------------------------------------------
    -- ACCIONES
    -- ------------------------------------------------------------
    Tab:CreateSection("Acciones")
    Tab:CreateButton({
        Name = "🔄 Recentrar en el personaje",
        Callback = function()
            if not G.Enabled then
                UCam.notify("Estudio", "Activa la pantalla primero.")
                return
            end
            UCam.updateGreenScreen()
            UCam.notify("Estudio", "Pantalla recolocada.")
        end,
    })
    Tab:CreateButton({
        Name = "🗑 Eliminar pantalla",
        Callback = function()
            G.Enabled = false
            UCam.destroyGreenScreen()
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
        Name = "Ocultar detalles (texturas, partículas, carteles)",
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
end
