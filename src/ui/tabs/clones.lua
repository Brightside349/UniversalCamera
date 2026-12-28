-- ============================================================
-- Universal Camera Pro v12.6 · ui/clones
-- Pestaña Clones: copias locales de un jugador (solo las ves tú)
-- para grabar tomas con más gente que el límite de la partida.
-- Sin lógica de runtime: solo UI que llama a actors/36_clones.lua.
-- ============================================================
local UCam = _G.UCam
local C = UCam.Clones

local function playerOptions()
    local options = { "Yo (" .. UCam.player.Name .. ")" }
    for _, player in ipairs(UCam.Players:GetPlayers()) do
        if player ~= UCam.player then
            options[#options + 1] = player.Name
        end
    end
    return options
end

local function resolvePlayer(value)
    if not value then return UCam.player end
    if value == ("Yo (" .. UCam.player.Name .. ")") then return UCam.player end
    local player = UCam.Players:FindFirstChild(value)
    return player or UCam.player
end

function UCam.build_clones(Window)
    local ClonesTab = Window:CreateTab("👥 Clones", "users")

    ClonesTab:CreateSection("Clones locales (solo tú los ves)")
    ClonesTab:CreateParagraph({
        Title   = "Cómo usar",
        Content = "Clona a cualquier jugador todas las veces que quieras, aunque la partida tenga un límite de 8 jugadores. Los clones existen solo en tu cliente: nadie más los ve y no se envían al servidor, así que no rompen el límite.\n\nCada clon copia el movimiento, los saltos y cualquier emote del original en tiempo real. Elige 'Seguir movimiento' para que se desplacen contigo o 'Fijar en el sitio' para que hagan la pose quietos, ideal para multitudes.",
    })

    ClonesTab:CreateSection("Clonar jugador")
    local playerDropdown
    playerDropdown = ClonesTab:CreateDropdown({
        Name            = "Jugador a clonar",
        Options         = playerOptions(),
        CurrentOption   = { playerOptions()[1] },
        MultipleOptions = false,
        Callback        = function(options)
            local value = UCam.resolveDropdownValue(options)
            if value then
                C.SourcePlayer = resolvePlayer(value)
            end
        end,
    })
    ClonesTab:CreateButton({
        Name     = "🔄 Refrescar jugadores",
        Callback = function()
            pcall(function() playerDropdown:Refresh(playerOptions()) end)
        end,
    })

    ClonesTab:CreateSlider({
        Name         = "Cantidad por clonación",
        Range        = { 1, 30 },
        Increment    = 1,
        Suffix       = "clones",
        CurrentValue = C.Count,
        Callback     = function(v) C.Count = math.floor(v) end,
    })
    ClonesTab:CreateDropdown({
        Name          = "Formación inicial",
        Options       = C.Layouts,
        CurrentOption = { C.Layout },
        MultipleOptions = false,
        Callback      = function(options)
            local value = UCam.resolveDropdownValue(options)
            if value then C.Layout = value end
        end,
    })
    ClonesTab:CreateSlider({
        Name         = "Separación de la formación",
        Range        = { 1, 20 },
        Increment    = 0.5,
        Suffix       = " studs",
        CurrentValue = C.Spacing,
        Callback     = function(v) C.Spacing = v end,
    })
    ClonesTab:CreateDropdown({
        Name          = "Seguimiento",
        Options       = C.Modes,
        CurrentOption = { C.Mode },
        MultipleOptions = false,
        Callback      = function(options)
            local value = UCam.resolveDropdownValue(options)
            if value then UCam.setClonesMode(value) end
        end,
    })
    local refreshCloneDropdown
    ClonesTab:CreateButton({
        Name     = "👥 Clonar jugador",
        Callback = function()
            local placed, err = UCam.spawnClones({
                player = C.SourcePlayer,
                async  = true,
                onDone = function()
                    if refreshCloneDropdown then refreshCloneDropdown() end
                end,
            })
            if placed == 0 then
                UCam.notify("Clones", err or "No se pudo clonar.", 5, { important = true })
            elseif refreshCloneDropdown then
                refreshCloneDropdown()
            end
        end,
    })

    ClonesTab:CreateSection("Clon seleccionado")
    local clonesDropdown
    clonesDropdown = ClonesTab:CreateDropdown({
        Name            = "Clones colocados",
        Options         = UCam.getClonesList(),
        CurrentOption   = { "(ninguno)" },
        MultipleOptions = false,
        Callback        = function(options)
            local value = UCam.resolveDropdownValue(options)
            if not value then return end
            local index = tonumber(value:match("^(%d+)")) or 0
            UCam.selectClone(index)
        end,
    })

    refreshCloneDropdown = function()
        pcall(function()
            local items = UCam.getClonesList()
            clonesDropdown:Refresh(items)
            local selected = C.Selected
            if items[selected + 1] then
                clonesDropdown:Set({ items[selected + 1] })
            end
        end)
        -- v12.7: los clones también se editan desde la pestaña Cuerpo.
        if UCam.refreshBodyTargets then UCam.refreshBodyTargets() end
    end

    ClonesTab:CreateButton({
        Name     = "🔄 Refrescar lista",
        Callback = refreshCloneDropdown,
    })

    ClonesTab:CreateToggle({
        Name         = "🖱 Mover con el mouse (clic / arrastrar)",
        CurrentValue = C.PlaceWithCursor,
        Callback     = function(v) UCam.setClonesPlacement(v) end,
    })
    ClonesTab:CreateToggle({
        Name         = "Apoyar sobre el suelo al colocar (snap)",
        CurrentValue = C.SnapToGround,
        Callback     = function(v) C.SnapToGround = v and true or false end,
    })
    ClonesTab:CreateButton({
        Name     = "🎯 Colocar donde miro (cámara)",
        Callback = function() UCam.placeSelectedCloneWhereLooking() end,
    })
    ClonesTab:CreateButton({
        Name     = "⬇ Apoyar en el suelo",
        Callback = function() UCam.snapSelectedCloneToGround() end,
    })
    ClonesTab:CreateButton({
        Name     = "⬆ Subir +0.5",
        Callback = function() UCam.nudgeSelectedCloneY(0.5) end,
    })
    ClonesTab:CreateButton({
        Name     = "⬇ Bajar -0.5",
        Callback = function() UCam.nudgeSelectedCloneY(-0.5) end,
    })
    ClonesTab:CreateButton({
        Name     = "⬆ Subir fino +0.1",
        Callback = function() UCam.nudgeSelectedCloneY(0.1) end,
    })
    ClonesTab:CreateButton({
        Name     = "⬇ Bajar fino -0.1",
        Callback = function() UCam.nudgeSelectedCloneY(-0.1) end,
    })
    ClonesTab:CreateButton({
        Name     = "↺ Girar -15°",
        Callback = function() UCam.rotateSelectedClone(-15) end,
    })
    ClonesTab:CreateButton({
        Name     = "↻ Girar +15°",
        Callback = function() UCam.rotateSelectedClone(15) end,
    })
    ClonesTab:CreateToggle({
        Name         = "Mostrar números sobre los clones",
        CurrentValue = C.ShowLabels,
        Callback     = function(v) UCam.setCloneLabels(v) end,
    })

    -- ============================================================
    -- v12.7: DISEÑO CAPTURADO
    -- ============================================================
    ClonesTab:CreateSection("Diseño capturado (personajes intercambiables)")
    ClonesTab:CreateParagraph({
        Title   = "Clonar un diseño viejo",
        Content = "El clon guarda el modelo que tenía el jugador en el momento de crearlo. Si el juego te deja cambiar de personaje con su propio panel (por ejemplo 10 diseños y 7 cupos), el clon sigue mostrando el diseño viejo y aun así copia el movimiento del personaje nuevo: las partes se emparejan por rol (cabeza, torso, brazos, piernas) aunque el rig haya cambiado entre R6 y R15.\n\nLas piezas sin equivalente, como accesorios distintos, se quedan quietas junto al cuerpo. Con 'Conservar diseño' desactivado, el clon se reconstruye con la apariencia actual cuando el jugador respawnea o cambia de personaje.\n\nSi cambias a OTRO modelo (Sonic a Tails, por ejemplo) y 'Mantener el modelo anterior' está activado, el clon se queda con el modelo y la pose que tenía: sirve para no perder la toma del emote. Desactívalo para que el clon se rehaga con el modelo nuevo.",
    })
    ClonesTab:CreateToggle({
        Name         = "🧬 Conservar diseño capturado",
        CurrentValue = C.KeepDesign,
        Callback     = function(v) UCam.setClonesKeepDesign(v) end,
    })
    -- v14.14: al cambiar de personaje, guardar la toma vieja.
    ClonesTab:CreateToggle({
        Name         = "🧊 Mantener el modelo anterior al cambiar de personaje",
        CurrentValue = C.KeepOldModel,
        Callback     = function(v) UCam.setClonesKeepOldModel(v) end,
    })
    ClonesTab:CreateButton({
        Name     = "🖼 Recapturar diseño del clon seleccionado",
        Callback = function()
            UCam.recaptureCloneDesign(C.Selected)
            refreshCloneDropdown()
        end,
    })

    -- ============================================================
    -- v12.6: RENDIMIENTO
    -- ============================================================
    ClonesTab:CreateSection("Rendimiento")
    ClonesTab:CreateParagraph({
        Title   = "Cómo se mantienen los FPS",
        Content = "El espejo usa 60 Hz por defecto para emotes fluidos (y los clones congelados siempre reproducen a velocidad real 1.0× sin importar la tasa), salta las partes que no cambiaron, agrupa todas las escrituras en un solo lote (BulkMoveTo con FireCFrameChanged) y actualiza menos a los clones lejanos. Los clones no colisionan, no se pueden rayear, no proyectan sombras si lo desactivas y su Humanoid/Animator están apagados (EvaluateStateMachine = false). Aun así cada clon es un personaje completo: 40 siempre cuestan más que 10, y el resto del coste es dibujarlos.",
    })

    local rateLabels = { [60] = "Alta (60/s)", [30] = "Equilibrada (30/s)", [20] = "Rendimiento (20/s)" }
    ClonesTab:CreateDropdown({
        Name            = "Actualización del espejo",
        Options         = { "Alta (60/s)", "Equilibrada (30/s)", "Rendimiento (20/s)" },
        CurrentOption   = { rateLabels[C.UpdateHz] or "Alta (60/s)" },
        MultipleOptions = false,
        Callback        = function(options)
            local value = UCam.resolveDropdownValue(options)
            if value and value:match("^Alta") then UCam.setCloneUpdateRate(60)
            elseif value and value:match("^Rendimiento") then UCam.setCloneUpdateRate(20)
            else UCam.setCloneUpdateRate(30) end
        end,
    })
    ClonesTab:CreateSlider({
        Name         = "Distancia de detalle",
        Range        = { 80, 800 },
        Increment    = 20,
        Suffix       = "st",
        CurrentValue = C.FarDistance,
        Callback     = function(v)
            C.FarDistance = v
            UCam.notify("Clones", ("Los clones a más de %d st se actualizan 1 de cada %d ticks."):format(v, C.FarSkip or 2), 4)
        end,
    })
    ClonesTab:CreateToggle({
        Name         = "Proyectar sombras",
        CurrentValue = C.CastShadows,
        Callback     = function(v) UCam.setCloneShadows(v) end,
    })
    ClonesTab:CreateToggle({
        Name         = "Apagar Humanoid de los clones (mejor FPS)",
        CurrentValue = C.DisableHumanoid,
        Callback     = function(v) UCam.setCloneHumanoid(v) end,
    })
    ClonesTab:CreateButton({
        Name     = "📊 Ver coste actual",
        Callback = function()
            local s = UCam.getCloneStats()
            UCam.notify("Clones", ("%d clones · %d partes (%d por clon) · %d Hz · ~%d CFrames/s · lote: %s"):format(
                s.clones, s.parts, s.averageParts, s.hz, s.writesPerSecond, s.bulk and "sí" or "no"), 7)
        end,
    })

    ClonesTab:CreateSection("Mantenimiento")
    ClonesTab:CreateButton({
        Name     = "🔄 Recapturar diseño de TODOS los clones",
        Callback = function() UCam.refreshClones() end,
    })
    ClonesTab:CreateButton({
        Name     = "🗑 Eliminar clon seleccionado",
        Callback = function()
            if C.Selected == 0 then
                UCam.notify("Clones", "Nada seleccionado.", 3)
                return
            end
            UCam.deleteClone(C.Selected)
            refreshCloneDropdown()
        end,
    })
    ClonesTab:CreateButton({
        Name     = "🧹 Eliminar TODOS los clones",
        Callback = function()
            UCam.clearClones(false)
            refreshCloneDropdown()
        end,
    })

    ClonesTab:CreateParagraph({
        Title   = "Consejos para la toma",
        Content = "• Los clones no bloquean la cámara ni tus raycasts: puedes colocar a uno encima de otro sin que estorben.\n• Para muchos clones usa 'Rendimiento (20/s)' y baja la distancia de detalle.\n• 'Fijar en el sitio' evita el desplazamiento, pero sigue copiando la pose.\n• Con 'Conservar diseño' activo, los clones sobreviven a los cambios de personaje del juego.\n• Los clones se pueden pintar desde la pestaña Cuerpo: aparecen en la lista como 'Clon 03 · Nombre'.\n• Todo se borra al recargar el script o al pulsar 'Eliminar TODOS'.",
    })

    -- Mantener la lista de jugadores al día.
    UCam.trackConnection(UCam.Players.PlayerAdded:Connect(function()
        task.defer(function() pcall(function() playerDropdown:Refresh(playerOptions()) end) end)
    end), "ui.clones.playerAdded")
    UCam.trackConnection(UCam.Players.PlayerRemoving:Connect(function()
        task.defer(function() pcall(function() playerDropdown:Refresh(playerOptions()) end) end)
    end), "ui.clones.playerRemoving")

end
