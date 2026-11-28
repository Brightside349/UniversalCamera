-- ============================================================
-- Universal Camera Pro v12.5 · ui/espectador
-- Pestaña Espectador: elegir jugador, navegar, auto-ciclo y estilo.
--
-- v12.5: se eliminaron favoritos y el "Director Espectador" (duplicaba
-- Cinematográfico). El encuadre solo aparece cuando el estilo lo usa y
-- las opciones avanzadas quedaron agrupadas.
-- ============================================================
local UCam = _G.UCam

local TAB_NAME = "👁️ Espectador"

function UCam.build_espectador(Window)
    local SpectateTab = Window:CreateTab(TAB_NAME, "users")

    local function getDropdownOptions()
        local labels = UCam.getPlayerLabels()
        if #labels == 0 then return { "(Sin otros jugadores)" } end
        table.insert(labels, 1, "(Selecciona uno)")
        return labels
    end

    local function refreshPlayerList()
        local dd = UCam.UIRefs.PlayerDropdown
        if dd then pcall(function() dd:Refresh(getDropdownOptions()) end) end
    end

    SpectateTab:CreateSection("Jugadores")
    UCam.UIRefs.PlayerDropdown = SpectateTab:CreateDropdown({
        Name            = "Espectar a",
        Options         = getDropdownOptions(),
        CurrentOption   = { "(Selecciona uno)" },
        MultipleOptions = false,
        Callback        = function(options)
            local value = UCam.resolveDropdownValue(options)
            if not value or value == "(Sin otros jugadores)" or value == "(Selecciona uno)" then return end
            local target = UCam.findPlayerByLabel(value)
            if target then
                UCam.startSpectate(target)
            else
                UCam.notify("Espectador", "Jugador no encontrado. Actualiza la lista.")
            end
        end,
    })

    SpectateTab:CreateButton({
        Name     = "🔄 Actualizar lista",
        Callback = function()
            refreshPlayerList()
            UCam.notify("Espectador", "Lista actualizada (" .. #UCam.getPlayerLabels() .. " jugadores).")
        end,
    })
    SpectateTab:CreateButton({
        Name     = "Siguiente jugador (E)",
        Callback = UCam.spectateNextPlayer,
    })
    SpectateTab:CreateButton({
        Name     = "Anterior jugador (Q)",
        Callback = UCam.spectatePrevPlayer,
    })
    SpectateTab:CreateButton({
        Name     = "Dejar de espectar (X)",
        Callback = function()
            if UCam.Spectate.Active then
                UCam.stopSpectate()
                UCam.notify("Espectador", "Espectador desactivado.")
            else
                UCam.notify("Espectador", "No estás espectando a nadie.")
            end
        end,
    })

    SpectateTab:CreateSection("Auto-ciclo")
    SpectateTab:CreateToggle({
        Name         = "Activar auto-ciclo",
        CurrentValue = UCam.AutoCycle.Enabled,
        Flag         = "SpectateAutoCycle",
        Callback     = function(v) UCam.AutoCycle.Enabled = v end,
    })
    SpectateTab:CreateSlider({
        Name         = "Intervalo", Range = { 3, 30 }, Increment = 1, Suffix = "s",
        CurrentValue = UCam.AutoCycle.Interval,
        Callback     = function(v) UCam.AutoCycle.Interval = v end,
    })

    SpectateTab:CreateSection("Estilo de cámara")
    SpectateTab:CreateDropdown({
        Name = "Estilo",
        Options = UCam.Spectate.Modes,
        CurrentOption = { UCam.Spectate.Mode },
        MultipleOptions = false,
        Callback = function(options)
            local value = UCam.resolveDropdownValue(options)
            if not value then return end
            UCam.Spectate.Mode  = value
            -- v14: Yaw/Pitch son desplazamientos sobre la orientación base de
            -- cada estilo, así que basta con ponerlos a cero al cambiar de
            -- estilo (antes "Tercera persona" exigía reinicializar el Yaw).
            UCam.Spectate.Yaw   = 0
            UCam.Spectate.Pitch = 0
            if UCam.SpectateFrame then
                UCam.SpectateFrame.setVisible(value ~= "Primera persona")
            end
            if UCam.SpectateShoulderFrame then
                UCam.SpectateShoulderFrame.setVisible(value == "Sobre hombro")
            end
        end,
    })

    -- Panel condicional: solo tiene sentido cuando el estilo se aleja del jugador.
    -- v14: estos tres controles valen para TODOS los estilos (antes "Sobre
    -- hombro" ignoraba Distancia/Altura y cuatro estilos ignoraban Suavizado).
    local framing = UCam.createUIGroup(TAB_NAME)
    framing.begin()
    SpectateTab:CreateSlider({
        Name = "Distancia", Range = UCam.SPECTATE_DIST_RANGE, Increment = 1, Suffix = "st",
        CurrentValue = UCam.clamp(UCam.Spectate.Distance, UCam.SPECTATE_DIST_RANGE[1], UCam.SPECTATE_DIST_RANGE[2]),
        Callback = function(v) UCam.Spectate.Distance = v end,
    })
    SpectateTab:CreateSlider({
        Name = "Altura de cámara", Range = { -5, 20 }, Increment = 1, Suffix = "st",
        CurrentValue = UCam.Spectate.Height,
        Callback = function(v) UCam.Spectate.Height = v end,
    })
    SpectateTab:CreateSlider({
        Name = "Suavizado", Range = { 1, 25 }, Increment = 1,
        CurrentValue = UCam.Spectate.Smoothing,
        Callback = function(v) UCam.Spectate.Smoothing = v end,
    })
    framing.finish()
    UCam.SpectateFrame = framing

    -- v14: ajustes del estilo "Sobre hombro", antes escritos a mano dentro del
    -- cálculo de la cámara (distancia 4, altura 1.8, lado derecho fijo).
    local shoulder = UCam.createUIGroup(TAB_NAME)
    shoulder.begin()
    SpectateTab:CreateDropdown({
        Name = "Lado del hombro",
        Options = UCam.Spectate.Shoulder.Sides,
        CurrentOption = { UCam.Spectate.Shoulder.Side },
        MultipleOptions = false,
        Callback = function(options)
            local value = UCam.resolveDropdownValue(options)
            if value then UCam.Spectate.Shoulder.Side = value end
        end,
    })
    SpectateTab:CreateSlider({
        Name = "Desplazamiento lateral", Range = { 0, 4 }, Increment = 0.1, Suffix = "st",
        CurrentValue = UCam.Spectate.Shoulder.Offset,
        Callback = function(v) UCam.Spectate.Shoulder.Offset = v end,
    })
    shoulder.finish()
    UCam.SpectateShoulderFrame = shoulder

    SpectateTab:CreateSection("Lente y visibilidad")
    SpectateTab:CreateToggle({
        Name = "Usar FOV personalizado", CurrentValue = UCam.Spectate.UseCustomFOV,
        -- v14: al desactivarlo se restaura el FOV guardado en el acto (antes el
        -- FOV personalizado se quedaba pegado hasta dejar de espectar).
        Callback = function(v) UCam.setSpectateUseCustomFOV(v) end,
    })
    SpectateTab:CreateSlider({
        Name = "FOV", Range = { UCam.MIN_FOV, UCam.MAX_FOV }, Increment = 1, Suffix = " grados",
        CurrentValue = UCam.Spectate.FOV,
        Callback = function(v) UCam.setSpectateFOV(v) end,
    })
    SpectateTab:CreateToggle({
        Name = "Ocultar mi personaje al espectar", CurrentValue = UCam.Spectate.HideSelf,
        Callback = function(v) UCam.Spectate.HideSelf = v end,
    })

    SpectateTab:CreateSection("Avanzado")
    SpectateTab:CreateToggle({
        Name = "Anti-clip (evitar paredes)", CurrentValue = UCam.Spectate.AntiClip,
        Callback = function(v) UCam.Spectate.AntiClip = v end,
    })
    SpectateTab:CreateToggle({
        Name = "Zoom con la rueda", CurrentValue = UCam.Spectate.ZoomScroll,
        Callback = function(v) UCam.Spectate.ZoomScroll = v end,
    })
    SpectateTab:CreateToggle({
        Name = "Saltar solo si el objetivo cae", CurrentValue = UCam.Spectate.AutoJump,
        Callback = function(v) UCam.Spectate.AutoJump = v end,
    })

    framing.setVisible(UCam.Spectate.Mode ~= "Primera persona")
    shoulder.setVisible(UCam.Spectate.Mode == "Sobre hombro")

    -- Mantener la lista al día
    UCam.trackConnection(UCam.Players.PlayerAdded:Connect(function()
        task.defer(refreshPlayerList)
    end), "ui.spectate.playerAdded")
    UCam.trackConnection(UCam.Players.PlayerRemoving:Connect(function(p)
        task.defer(function()
            if UCam.Spectate.Active and UCam.Spectate.Target == p then
                UCam.notify("Espectador", p.DisplayName .. " salió del juego.")
                if UCam.Spectate.AutoJump then
                    UCam.spectateAutoJump()
                else
                    UCam.stopSpectate()
                end
            end
            refreshPlayerList()
        end)
    end), "ui.spectate.playerRemoving")
end
