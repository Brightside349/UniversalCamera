-- ============================================================
-- Universal Camera Pro v13.9.1 · ui/emotes
-- Pestaña Emotes: baile local del personaje equipado.
--
-- Todo el estado vive en UCam.Emotes (core/00_config) y la logica en
-- actors/37_emotes. Aqui solo hay controles: nada de runtime.
-- ============================================================
local UCam = _G.UCam
local E = UCam.Emotes

function UCam.build_emotes(Window)
    local Tab = Window:CreateTab("🕺 Emotes", "music")

    -- ============================================================
    -- BAILE LOCAL
    -- ============================================================
    Tab:CreateSection("Baile local (solo tú lo ves)")
    Tab:CreateParagraph({
        Title = "Cómo funciona",
        Content = "El baile viaja empaquetado dentro de UCam: se descarga, se decodifica y tu propio cliente lo escribe articulación por articulación sobre el rig. No se carga ningún asset ni se pide permiso al dueño del juego, así que funciona en cualquier experiencia. No se envía nada al servidor: los demás jugadores te ven en idle. Se corta al morir, al cambiar de personaje y, si lo dejas activo, al moverte o saltar.",
    })

    Tab:CreateToggle({
        Name = "Activar tecla de baile",
        CurrentValue = E.Enabled,
        Flag = "UCamEmoteEnabled",
        Callback = function(value) E.Enabled = value end,
    })

    local keybind = Tab:CreateKeybind({
        Name = "Tecla de baile",
        CurrentKeybind = E.Key or "G",
        HoldToInteract = false,
        Flag = "UCamEmoteKey",
        Callback = function(code)
            -- bindKey entrega el EnumItem de la tecla configurada.
            if typeof(code) == "EnumItem" then
                E.Key = code.Name
            end
            if not E.Enabled then return end
            local _, msg = UCam.toggleEmote()
            UCam.notify("Emotes", msg, 3)
        end,
    })

    Tab:CreateToggle({
        Name = "🧪 Logs de diagnóstico en consola (F9)",
        CurrentValue = E.Debug,
        Flag = "UCamEmoteDebug",
        Callback = function(value)
            E.Debug = value == true
            if E.Debug then
                print("[UCam Emotes] logs activados. Pulsa Bailar ahora o cambia de objetivo para ver el detalle.")
            end
        end,
    })

    Tab:CreateToggle({
        Name = "Bailar al equipar el personaje",
        CurrentValue = E.AutoPlay,
        Flag = "UCamEmoteAutoPlay",
        Callback = function(value)
            E.AutoPlay = value
            if value then
                local status = UCam.playEmote()
                if status == false then
                    UCam.notify("Emotes", "Se reproducirá cuando el personaje tenga baile configurado.", 4)
                end
            end
        end,
    })

    -- ============================================================
    -- OTROS JUGADORES
    -- Motor6D.Transform no se replica: escribir el baile en el rig de otro
    -- jugador solo se ve en tu cliente.
    -- ============================================================
    Tab:CreateSection("Bailar en otro jugador (solo tú lo ves)")
    Tab:CreateParagraph({
        Title = "Baile local sobre otros",
        Content = "Elige a quién le quieres ver el baile: tú o cualquier jugador de la partida. Se escribe en las articulaciones de ese personaje en tu cliente, así que los demás siguen viendo su animación normal. Se reengancha solo si el juego rehace el modelo (por ejemplo al cambiarte de personaje con el panel).",
    })

    local SELF_OPTION = "Yo (mi personaje)"
    -- v14.16: la lista incluye los clones de la pestaña Clones, para poder
    -- ponerles un emote aunque el original haya cambiado de personaje.
    local function playerOptions()
        local options = { SELF_OPTION }
        for _, player in ipairs(game:GetService("Players"):GetPlayers()) do
            if player ~= UCam.player then
                table.insert(options, player.Name)
            end
        end
        if UCam.getCloneTargets then
            for _, entry in ipairs(UCam.getCloneTargets()) do
                table.insert(options, entry.label)
            end
        end
        return options
    end

    local function currentOptionLabel()
        local C = UCam.Clones
        local index = tonumber(E.TargetClone)
        if C and index and C.Items[index] then
            return ("Clon %02d · %s"):format(index, C.Items[index].source and C.Items[index].source.Name or "?")
        end
        if type(E.Target) == "string" and E.Target ~= "" then
            return E.Target
        end
        return SELF_OPTION
    end

    local targetDropdown = Tab:CreateDropdown({
        Name = "Bailar en",
        Options = playerOptions(),
        CurrentOption = { currentOptionLabel() },
        MultipleOptions = false,
        Flag = "UCamEmoteTarget",
        Callback = function(options)
            local value = UCam.resolveDropdownValue(options)
            if not value then return end
            local wasPlaying = UCam.EmoteDriver.isRunning() or E._track ~= nil
            local cloneIndex = tonumber(value:match("^Clon (%d+)"))
            if value == SELF_OPTION then
                E.Target, E.TargetClone = nil, nil
            elseif cloneIndex then
                E.Target, E.TargetClone = nil, cloneIndex
            else
                E.Target, E.TargetClone = value, nil
            end
            if wasPlaying then
                local ok, msg = UCam.playEmote()
                if not ok then
                    UCam.notify("Emotes", msg, 4)
                end
            end
        end,
    })

    Tab:CreateButton({
        Name = "🔄 Actualizar lista de objetivos",
        Callback = function()
            local options = playerOptions()
            if targetDropdown and type(targetDropdown.Refresh) == "function" then
                targetDropdown:Refresh(options)
                targetDropdown:Set(currentOptionLabel())
            end
            UCam.notify("Emotes", ("Objetivos disponibles: %d (jugadores y clones)."):format(#options - 1), 3)
        end,
    })

    -- ============================================================
    -- v14.16: EMOTE POR PERSONAJE
    -- Un personaje puede tener varios bailes (Sonic: Jamal y Sonic Dance).
    -- Se elige el personaje, el emote y el objetivo de arriba.
    -- ============================================================
    Tab:CreateSection("Emote por personaje")
    Tab:CreateParagraph({
        Title = "Varios emotes por personaje",
        Content = "Cada personaje puede tener más de un emote. Elige el personaje y el emote, y ponlo sobre el objetivo de 'Bailar en': tu personaje, otro jugador o un clon. La elección es la que suena con la tecla. Un clon conserva su modelo aunque te cambies de personaje, así que puedes dejarlo parado y darle un emote distinto al tuyo.",
    })

    local characters = {}
    for key in pairs(E.Dances) do characters[#characters + 1] = key end
    table.sort(characters)
    local selectedCharacter = characters[1]

    local function variantNamesOf(key)
        local names = UCam.getEmoteVariants(key)
        return #names > 0 and names or { "(sin emotes)" }
    end

    local emoteDropdown
    Tab:CreateDropdown({
        Name = "Personaje",
        Options = characters,
        CurrentOption = { selectedCharacter },
        MultipleOptions = false,
        Flag = "UCamEmoteCharacter",
        Callback = function(options)
            local value = UCam.resolveDropdownValue(options)
            if not value then return end
            selectedCharacter = value
            if emoteDropdown and type(emoteDropdown.Refresh) == "function" then
                local names = variantNamesOf(value)
                emoteDropdown:Refresh(names)
                local chosen = type(E.Choice) == "table" and E.Choice[value] or nil
                emoteDropdown:Set({ chosen or names[1] })
            end
        end,
    })

    local initialChoice = type(E.Choice) == "table" and E.Choice[selectedCharacter] or nil
    local initialNames = variantNamesOf(selectedCharacter)
    emoteDropdown = Tab:CreateDropdown({
        Name = "Emote",
        Options = initialNames,
        CurrentOption = { initialChoice or initialNames[1] },
        MultipleOptions = false,
        Flag = "UCamEmoteVariant",
        Callback = function(options)
            local value = UCam.resolveDropdownValue(options)
            if not value then return end
            local ok = UCam.setEmoteChoice(selectedCharacter, value)
            if ok then
                UCam.notify("Emotes", ("Emote de %s: %s"):format(selectedCharacter, value), 3)
            end
        end,
    })

    Tab:CreateButton({
        Name = "▶ Poner este emote al objetivo",
        Callback = function()
            local ok, msg = UCam.playEmote(selectedCharacter)
            UCam.notify("Emotes", msg, ok and 4 or 5, { important = not ok })
        end,
    })

    -- ============================================================
    -- COMPORTAMIENTO
    -- ============================================================
    Tab:CreateSection("Comportamiento")
    Tab:CreateToggle({
        Name = "Repetir en bucle",
        CurrentValue = E.Loop,
        Flag = "UCamEmoteLoop",
        Callback = function(value)
            E.Loop = value
            UCam.EmoteDriver.setLoop(value)
            if E._track then
                E._track.Looped = value
            end
        end,
    })
    Tab:CreateToggle({
        Name = "Cortar al moverme o saltar",
        CurrentValue = E.CancelOnMove,
        Flag = "UCamEmoteCancelOnMove",
        Callback = function(value) E.CancelOnMove = value end,
    })
    Tab:CreateSlider({
        Name = "Velocidad del baile",
        Range = { 0.25, 2 },
        Increment = 0.05,
        Suffix = "x",
        CurrentValue = E.Speed or 1,
        Flag = "UCamEmoteSpeed",
        Callback = function(value)
            E.Speed = tonumber(value) or 1
            UCam.EmoteDriver.setSpeed(E.Speed)
        end,
    })

    -- ============================================================
    -- REPRODUCCIÓN
    -- ============================================================
    Tab:CreateSection("Reproducción")
    Tab:CreateButton({
        Name = "▶ Bailar ahora",
        Callback = function()
            local ok, msg = UCam.playEmote()
            UCam.notify("Emotes", msg, ok and 3 or 5, { important = not ok })
        end,
    })
    Tab:CreateButton({
        Name = "⏹ Detener baile",
        Callback = function()
            local wasPlaying = UCam.stopEmote()
            UCam.notify("Emotes", wasPlaying and "Baile detenido." or "No había ningún baile activo.", 3)
        end,
    })
    Tab:CreateButton({
        Name = "ℹ️ Ver estado",
        Callback = function()
            local status = UCam.getEmoteStatus()
            local ready = UCam.EmoteCodec.prepared()
            local joints = "—"
            if status.playing then
                joints = ("%d/%d"):format(status.matched or 0, status.joints or 0)
                if status.missing and #status.missing > 0 then
                    joints = joints .. " (sin: " .. table.concat(status.missing, ", ") .. ")"
                end
            end
            UCam.notify("Emotes", table.concat({
                ("Personaje: %s"):format(status.character or "no detectado"),
                ("Bailando en: %s"):format(status.target or "tu personaje"),
                ("Emote: %s"):format(status.variant or "—"),
                ("Reproduciendo: %s · modo %s"):format(status.playing and "sí" or "no", status.mode or "—"),
                ("Articulaciones: %s"):format(joints),
                ("Clip: %s s · %s fps · %s cuadros"):format(
                    tostring(status.duration or "—"), tostring(status.fps or "—"), tostring(status.frames or "—")),
                ("Velocidad: %sx · Bucle: %s"):format(tostring(status.speed), status.loop and "sí" or "no"),
                ("Animate del juego: %s"):format(status.animateOff and "pausado durante el baile" or "activo"),
                ("Bailes en memoria: %d/%d"):format(ready.prepared, ready.total),
            }, "\n"), 8)
        end,
    })
    Tab:CreateButton({
        Name = "📥 Cargar todos los bailes",
        Callback = function()
            -- La descarga solo ocurre una vez por sesión: se adelanta para
            -- que la tecla suene al primer pulsado en vez de esperar la red.
            if E._preparing then
                UCam.notify("Emotes", "Ya se están preparando los bailes.", 3)
                return
            end
            E._preparing = true
            task.spawn(function()
                local done, failures = 0, {}
                for key, dance in pairs(E.Dances) do
                    if UCam.EmoteCodec.isReady(key) then
                        done += 1
                    elseif dance.Pack then
                        local clip, err = UCam.EmoteCodec.clipFor(key, dance.Pack)
                        if clip then
                            done += 1
                        else
                            table.insert(failures, ("%s: %s"):format(key, tostring(err)))
                        end
                    else
                        table.insert(failures, ("%s: no trae pack"):format(key))
                    end
                end
                E._preparing = false
                if #failures > 0 then
                    UCam.notify("Emotes", ("Bailes listos: %d. Fallos:\n%s"):format(
                        done, table.concat(failures, "\n")), 10, { important = true })
                else
                    UCam.notify("Emotes", ("Bailes listos en tu cliente: %d."):format(done), 5)
                end
            end)
        end,
    })
    Tab:CreateButton({
        Name = "🗑 Restablecer tecla a G",
        Callback = function()
            E.Key = "G"
            if keybind and type(keybind.Set) == "function" then
                pcall(function() keybind:Set("G") end)
            end
            UCam.notify("Emotes", "Tecla de baile restablecida a G.")
        end,
    })

    -- ============================================================
    -- PERSONAJES CONFIGURADOS
    -- ============================================================
    Tab:CreateSection("Personajes con baile")
    Tab:CreateParagraph({
        Title = "Bailes cargados",
        Content = "Amy, Sonic (Jamal Brazil Groove y Sonic Dance), Knuckles, Cream y Metal Sonic. El personaje se detecta por el atributo \"Character\" del modelo (el mismo que usa el Animate del juego); si el juego no lo marca, se acepta el nombre del modelo cuando coincide.",
    })
    Tab:CreateDropdown({
        Name = "Origen del baile",
        Options = { "Empaquetado (UCam, cualquier juego)", "AssetId (requiere permiso del juego)" },
        CurrentOption = { E.Source == "asset" and "AssetId (requiere permiso del juego)" or "Empaquetado (UCam, cualquier juego)" },
        MultipleOptions = false,
        Flag = "UCamEmoteSource",
        Callback = function(options)
            local value = UCam.resolveDropdownValue(options)
            if not value then return end
            local wasPlaying = UCam.stopEmote()
            E.Source = value:find("AssetId", 1, true) and "asset" or "local"
            if wasPlaying then
                UCam.playEmote()
            end
        end,
    })
    Tab:CreateButton({
        Name = "🔎 Ver bailes configurados",
        Callback = function()
            local lines = {}
            for name, dance in pairs(E.Dances) do
                table.insert(lines, ("%s → %s"):format(name, dance.Pack or dance.AnimationId or "—"))
            end
            table.sort(lines)
            UCam.notify("Emotes", #lines > 0 and table.concat(lines, "\n") or "Sin bailes configurados.", 6)
        end,
    })
end
