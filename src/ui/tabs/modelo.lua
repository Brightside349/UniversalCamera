-- ============================================================
-- Universal Camera Pro v14 · ui/modelo
-- Pestaña Modelo: vístete con un prop importado, solo para ti.
--
-- Tu personaje se oculta en tu cliente y el modelo lo sigue con una
-- de sus animaciones en bucle. Nada de esto llega al servidor.
-- ============================================================
local UCam = _G.UCam

function UCam.build_modelo(Window)
    local Tab = Window:CreateTab("🧍 Modelo", "user")
    local S = UCam.ModelSwap

    local propDropdown, clipDropdown

    local function refreshClips()
        pcall(function()
            clipDropdown:Refresh(S.ClipLabels)
            if S.ClipLabels[S.Clip] then clipDropdown:Set({ S.ClipLabels[S.Clip] }) end
        end)
    end

    local function refreshProps()
        pcall(function()
            local items = UCam.getPropsList()
            propDropdown:Refresh(items)
            local current = items[S.PropIndex + 1] or items[UCam.Props.Selected + 1]
            if current then propDropdown:Set({ current }) end
        end)
    end

    -- ============================================================
    -- VESTIR
    -- ============================================================
    Tab:CreateSection("Vestir")
    Tab:CreateParagraph({
        Title = "Solo tú lo ves",
        Content = "El cuerpo del objetivo se oculta en tu cliente y el modelo importado sigue sus pasos con la animación que elijas en bucle. El Humanoid y el servidor no se tocan: el jugador sigue moviéndose como siempre y nadie más ve el cambio.",
    })

    -- v14.1: el reemplazo ya no es solo sobre ti. Sigue siendo local: se
    -- oculta el personaje del objetivo en TU cliente y el prop le sigue.
    local targetDropdown
    local function getTargetOptions()
        local labels = UCam.getPlayerLabels()
        table.insert(labels, 1, "Yo mismo")
        return labels
    end
    local function refreshTargets()
        if not targetDropdown then return end
        pcall(function()
            local options = getTargetOptions()
            local current = S.TargetLabel or "Yo mismo"
            local found = false
            for _, label in ipairs(options) do
                if label == current then found = true break end
            end
            if not found then
                current = "Yo mismo"
                S.TargetLabel, S.TargetPlayer = current, nil
            end
            targetDropdown:Refresh(options)
            targetDropdown:Set({ current })
        end)
    end
    targetDropdown = Tab:CreateDropdown({
        Name = "Objetivo (solo visual)",
        Options = getTargetOptions(),
        CurrentOption = { S.TargetLabel or "Yo mismo" },
        MultipleOptions = false,
        Callback = function(options)
            local value = UCam.resolveDropdownValue(options)
            if not value or value == S.TargetLabel then return end
            S.TargetLabel = value
            S.TargetPlayer = (value ~= "Yo mismo") and UCam.findPlayerByLabel(value) or nil
            if value ~= "Yo mismo" and not S.TargetPlayer then
                S.TargetLabel = "Yo mismo"
                UCam.notify("Modelo", "Ese jugador ya no está: objetivo vuelto a ti.", 4)
            end
            if S.Active then
                UCam.modelSwapStop(true)
                UCam.notify("Modelo", "Objetivo cambiado: pulsa Vestir para aplicarlo.", 4)
            end
        end,
    })
    Tab:CreateDropdown({
        Name = "Origen del modelo",
        Options = S.Sources,
        CurrentOption = { S.Source },
        MultipleOptions = false,
        Callback = function(o)
            local v = UCam.resolveDropdownValue(o)
            if v then S.Source = v end
        end,
    })
    propDropdown = Tab:CreateDropdown({
        Name = "Prop colocado",
        Options = UCam.getPropsList(),
        CurrentOption = { "(ninguno)" },
        MultipleOptions = false,
        Callback = function(options)
            local value = UCam.resolveDropdownValue(options)
            if not value then return end
            S.PropIndex = tonumber(value:match("^(%d+)")) or 0
        end,
    })
    Tab:CreateInput({
        Name = "ID del modelo (asset)",
        PlaceholderText = "Ej: 1290033 (o rbxassetid://…)",
        RemoveTextAfterFocusLost = false,
        Callback = function(value) S.AssetId = value or "" end,
    })
    Tab:CreateButton({
        Name = "👕 Vestir al objetivo",
        Callback = function()
            local ok, msg = UCam.modelSwapStart()
            refreshClips()
            UCam.notify("Modelo", msg, ok and 5 or 6, { important = not ok })
        end,
    })
    Tab:CreateButton({
        Name = "↩️ Quitar y restaurar el cuerpo",
        Callback = function()
            if not UCam.modelSwapStop() then
                UCam.notify("Modelo", "No había ningún modelo vestido.", 3)
            end
        end,
    })
    Tab:CreateToggle({
        Name = "Ocultar el cuerpo del objetivo",
        CurrentValue = S.HideBody,
        Callback = function(v)
            S.HideBody = v
            UCam.modelSwapHideBody(v)
        end,
    })
    Tab:CreateButton({
        Name = "🔄 Refrescar lista de props",
        Callback = refreshProps,
    })

    -- ============================================================
    -- ANIMACIÓN EN BUCLE
    -- ============================================================
    Tab:CreateSection("Animación del modelo")
    clipDropdown = Tab:CreateDropdown({
        Name = "Animación",
        Options = S.ClipLabels,
        CurrentOption = { S.ClipLabels[1] },
        MultipleOptions = false,
        Callback = function(options)
            local value = UCam.resolveDropdownValue(options)
            if not value then return end
            S.Clip = tonumber(value:match("^(%d+)")) or 0
        end,
    })
    Tab:CreateButton({
        Name = "🔍 Buscar animaciones del modelo",
        Callback = function()
            local clips = UCam.modelSwapScan()
            refreshClips()
            UCam.notify("Modelo", #clips > 0
                and ("%d animaciones en el modelo vestido."):format(#clips)
                or "El modelo no trae animaciones (o todavía no te lo has puesto).",
                #clips > 0 and 4 or 6, { important = #clips == 0 })
        end,
    })
    Tab:CreateButton({
        Name = "▶ Poner en bucle",
        Callback = function()
            local ok, msg = UCam.modelSwapPlay(S.Clip)
            UCam.notify("Modelo", msg, ok and 4 or 6, { important = not ok })
        end,
    })
    Tab:CreateToggle({
        Name = "Loop (repetir)",
        CurrentValue = S.Loop,
        Callback = function(v)
            S.Loop = v
            UCam.propAnimSetLoop(v)
        end,
    })
    Tab:CreateSlider({
        Name = "Velocidad", Range = { 0.1, 3 }, Increment = 0.1, Suffix = "x",
        CurrentValue = S.Speed,
        Callback = function(v)
            S.Speed = v
            UCam.propAnimSetSpeed(v)
        end,
    })

    -- ============================================================
    -- AJUSTE
    -- ============================================================
    Tab:CreateSection("Ajuste del modelo")
    Tab:CreateSlider({
        Name = "Altura", Range = { -10, 10 }, Increment = 0.1, Suffix = " st",
        CurrentValue = S.Height,
        Callback = function(v) UCam.modelSwapSetHeight(v) end,
    })
    Tab:CreateSlider({
        Name = "Giro", Range = { 0, 359 }, Increment = 1, Suffix = "°",
        CurrentValue = S.Rotation,
        Callback = function(v) UCam.modelSwapSetRotation(v) end,
    })
    Tab:CreateSlider({
        Name = "Escala", Range = { 0.1, 5 }, Increment = 0.05, Suffix = "x",
        CurrentValue = S.Scale,
        Callback = function(v) UCam.modelSwapSetScale(v) end,
    })
    local offsetX, offsetZ = 0, 0
    Tab:CreateSlider({
        Name = "Adelante / atrás", Range = { -10, 10 }, Increment = 0.1, Suffix = " st",
        CurrentValue = 0,
        Callback = function(v)
            offsetZ = v
            UCam.modelSwapSetOffset(offsetX, 0, offsetZ)
        end,
    })
    Tab:CreateSlider({
        Name = "Izquierda / derecha", Range = { -10, 10 }, Increment = 0.1, Suffix = " st",
        CurrentValue = 0,
        Callback = function(v)
            offsetX = v
            UCam.modelSwapSetOffset(offsetX, 0, offsetZ)
        end,
    })

    -- ============================================================
    -- ESTADO
    -- ============================================================
    Tab:CreateSection("Estado")
    Tab:CreateButton({
        Name = "ℹ️ Ver estado",
        Callback = function()
            UCam.notify("Modelo", table.concat(UCam.modelSwapReport(), "\n"), 8)
        end,
    })
    Tab:CreateParagraph({
        Title = "Ten en cuenta",
        Content = "Mientras llevas el modelo puesto, no uses «Mover con la cámara» sobre ese mismo prop en 🪑 Props: las dos cosas pelean por su posición. Si el modelo se ve quieto, mira «Ver estado»: suele ser una animación sin permiso en este juego.",
    })

    UCam.trackConnection(UCam.Players.PlayerAdded:Connect(function()
        task.defer(refreshProps)
        task.defer(refreshTargets)
    end), "ui.modelo.playerAdded")
    UCam.trackConnection(UCam.Players.PlayerRemoving:Connect(function()
        task.defer(refreshTargets)
    end), "ui.modelo.playerRemoving")
end
