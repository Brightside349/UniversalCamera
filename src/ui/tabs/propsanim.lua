-- ============================================================
-- Universal Camera Pro v14 · ui/propsanim
-- Pestaña Animador: reproduce las animaciones que trae cada prop.
--
-- Sustituye a la timeline de keyframes: ahora se escanea el modelo
-- importado, se listan sus animaciones y se ponen en bucle (una por
-- prop, o la misma en todos). También acepta un ID pegado a mano.
-- ============================================================
local UCam = _G.UCam

function UCam.build_propsanim(Window)
    local Tab = Window:CreateTab("🎬 Animador", "film")
    local A = UCam.PropAnim

    local propDropdown, clipDropdown

    local function refreshClips()
        pcall(function()
            local labels = UCam.propAnimClipLabels()
            clipDropdown:Refresh(labels)
            if labels[A.SelectedClip] then clipDropdown:Set({ labels[A.SelectedClip] }) end
        end)
    end

    local function refreshProps()
        pcall(function()
            local items = UCam.getPropsList()
            propDropdown:Refresh(items)
            if items[UCam.Props.Selected + 1] then
                propDropdown:Set({ items[UCam.Props.Selected + 1] })
            end
        end)
    end

    -- ============================================================
    -- ANIMACIONES DEL MODELO
    -- ============================================================
    Tab:CreateSection("Animaciones del modelo")
    Tab:CreateParagraph({
        Title = "Cómo funciona",
        Content = "Coloca el modelo en 🪑 Props, pulsa «Buscar animaciones» y elige una: se reproduce en bucle sobre ese prop. Cada prop puede tener la suya, así que puedes montar una escena con varios personajes animados a la vez.",
    })
    Tab:CreateParagraph({
        Title = "Si una no se mueve",
        Content = "Roblox solo deja cargar animaciones del creador del juego o animaciones libres. Las demás cargan vacías y el Animador te avisa; no es un fallo del módulo. Usa «Ver estado» para saber cuál falló.",
    })

    propDropdown = Tab:CreateDropdown({
        Name = "Prop",
        Options = UCam.getPropsList(),
        CurrentOption = { "(ninguno)" },
        MultipleOptions = false,
        Callback = function(options)
            local value = UCam.resolveDropdownValue(options)
            if not value then return end
            UCam.selectProp(tonumber(value:match("^(%d+)")) or 0)
            A.SelectedClip = 0
            refreshClips()
        end,
    })
    Tab:CreateButton({
        Name = "🔍 Buscar animaciones del prop",
        Callback = function()
            local clips, message = UCam.propAnimScanProp(UCam.Props.Selected)
            refreshClips()
            UCam.notify("Animador", message, #clips > 0 and 4 or 6, { important = #clips == 0 })
        end,
    })
    clipDropdown = Tab:CreateDropdown({
        Name = "Animación",
        Options = A.ClipLabels,
        CurrentOption = { A.ClipLabels[1] },
        MultipleOptions = false,
        Callback = function(options)
            local value = UCam.resolveDropdownValue(options)
            if not value then return end
            A.SelectedClip = tonumber(value:match("^(%d+)")) or 0
        end,
    })
    Tab:CreateButton({
        Name = "🔄 Refrescar lista de props",
        Callback = refreshProps,
    })

    -- ============================================================
    -- REPRODUCCIÓN
    -- ============================================================
    Tab:CreateSection("Reproducción")
    Tab:CreateDropdown({
        Name = "Aplicar a",
        Options = A.Scopes,
        CurrentOption = { A.Scope },
        MultipleOptions = false,
        Callback = function(o)
            local v = UCam.resolveDropdownValue(o)
            if v then A.Scope = v end
        end,
    })
    Tab:CreateToggle({
        Name = "Loop (repetir)",
        CurrentValue = A.Loop,
        Callback = function(v) UCam.propAnimSetLoop(v) end,
    })
    Tab:CreateSlider({
        Name = "Velocidad", Range = { 0.1, 3 }, Increment = 0.1, Suffix = "x",
        CurrentValue = A.Speed,
        Callback = function(v) UCam.propAnimSetSpeed(v) end,
    })
    Tab:CreateDropdown({
        Name = "Prioridad",
        Options = A.Priorities,
        CurrentOption = { A.Priority },
        MultipleOptions = false,
        Callback = function(o)
            local v = UCam.resolveDropdownValue(o)
            if v then UCam.propAnimSetPriority(v) end
        end,
    })
    Tab:CreateButton({
        Name = "▶ Reproducir animación",
        Callback = function()
            local ok, msg = UCam.propAnimPlaySelected()
            UCam.notify("Animador", msg, ok and 3 or 6, { important = not ok })
        end,
    })
    Tab:CreateButton({
        Name = "⏹ Detener",
        Callback = function()
            if not UCam.propAnimStopAll() then
                UCam.notify("Animador", "No había nada sonando.", 3)
            end
        end,
    })
    Tab:CreateKeybind({
        Name = "Tecla para reproducir",
        CurrentKeybind = "P",
        HoldToInteract = false,
        Callback = function()
            local ok, msg = UCam.propAnimPlaySelected()
            if not ok then UCam.notify("Animador", msg, 4, { important = true }) end
        end,
    })

    -- ============================================================
    -- ID MANUAL
    -- ============================================================
    Tab:CreateSection("Animación por ID")
    Tab:CreateParagraph({
        Title = "Cuando el modelo no trae ninguna",
        Content = "Pega el ID de una animación (libre o tuya) y se reproduce sobre el prop seleccionado con el mismo bucle y velocidad.",
    })
    Tab:CreateInput({
        Name = "ID de animación",
        PlaceholderText = "Ej: 100087556277798 (o rbxassetid://…)",
        RemoveTextAfterFocusLost = false,
        Callback = function(value) A.ManualId = value or "" end,
    })
    Tab:CreateButton({
        Name = "▶ Reproducir ese ID",
        Callback = function()
            if A.ManualId == "" then
                UCam.notify("Animador", "Pega primero un ID de animación.", 4)
                return
            end
            local ok, msg = UCam.propAnimPlay(UCam.Props.Selected, A.ManualId)
            UCam.notify("Animador", msg, ok and 3 or 6, { important = not ok })
        end,
    })
    Tab:CreateToggle({
        Name = "Preparar el rig automáticamente",
        CurrentValue = A.PrepareRig,
        Callback = function(v) A.PrepareRig = v end,
    })

    -- ============================================================
    -- DIAGNÓSTICO
    -- ============================================================
    Tab:CreateSection("Estado")
    Tab:CreateButton({
        Name = "ℹ️ Ver estado de los props",
        Callback = function()
            UCam.notify("Animador", table.concat(UCam.propAnimReport(), "\n"), 8)
        end,
    })
    Tab:CreateButton({
        Name = "🦴 Volver a anclar el prop",
        Callback = function()
            if UCam.propAnimRestoreRig(UCam.Props.Selected) then
                UCam.notify("Animador", "Prop anclado como estaba antes de animarlo.", 3)
            else
                UCam.notify("Animador", "Ese prop no se llegó a preparar.", 4)
            end
        end,
    })

    Tab:CreateParagraph({
        Title = "¿Quieres ser tú el modelo?",
        Content = "En la pestaña 🧍 Modelo puedes ocultar tu personaje y vestir un prop importado con una de sus animaciones en bucle, mientras sigues caminando.",
    })

    UCam.trackConnection(UCam.Players.PlayerAdded:Connect(function()
        task.defer(refreshProps)
    end), "ui.propsanim.playerAdded")
end
