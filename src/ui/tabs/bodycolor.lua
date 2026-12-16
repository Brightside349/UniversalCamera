-- ============================================================
-- Universal Camera Pro v12.5 · ui/bodycolor
-- Pestaña Cuerpo: color, material y transparencia por partes, presets,
-- arcoíris y aplicación local a otros jugadores.
--
-- v12.5: se unificaron las acciones (un solo botón de aplicar por
-- bloque), los presets pasaron a un selector y se retiró la duplicación
-- de controles del módulo Mod Jugadores.
-- ============================================================
local UCam = _G.UCam
local B = UCam.BodyColor

function UCam.build_bodycolor(Window)
    local Tab = Window:CreateTab("🎨 Cuerpo", 4483362458)

    -- ============================================================
    -- MI PERSONAJE
    -- ============================================================
    Tab:CreateSection("Mi personaje")
    Tab:CreateParagraph({
        Title = "Control por partes",
        Content = "Elige una parte (o Todo), ajusta color, material y transparencia, y aplica. En los EXE (Kolossos y los demás) cada parte del cuerpo se localiza por los huesos del modelo, así que también puedes pintar solo la cabeza, un brazo o una pierna. Los cambios son locales.",
    })
    Tab:CreateDropdown({
        Name = "Parte",
        Options = B.PartOptions,
        CurrentOption = { B.SelectedPart },
        MultipleOptions = false,
        Flag = "BodyPartSelection",
        Callback = function(opt)
            local part = UCam.resolveDropdownValue(opt)
            if part then B.SelectedPart = part end
        end,
    })
    local colorPicker = Tab:CreateColorPicker({
        Name = "Color",
        Color = Color3.fromRGB(255, 255, 255),
        Flag = "BodyPartColor",
        Callback = function() end,
    })
    local materialDropdown = Tab:CreateDropdown({
        Name = "Material",
        Options = { "Plastic", "Neon", "Metal", "Glass", "Wood", "Slate", "Marble", "Granite", "Ice", "ForceField" },
        CurrentOption = { "Plastic" },
        MultipleOptions = false,
        Flag = "BodyPartMaterial",
        Callback = function() end,
    })
    local transparencySlider = Tab:CreateSlider({
        Name = "Transparencia", Range = { 0, 1 }, Increment = 0.05,
        CurrentValue = 0,
        Flag = "BodyPartTransparency",
        Callback = function() end,
    })

    local function selectedMaterial()
        return UCam.resolveDropdownValue(materialDropdown.CurrentOption) or "Plastic"
    end

    Tab:CreateButton({
        Name = "✅ Aplicar a la parte seleccionada",
        Callback = function()
            if not B.SelectedPart then
                UCam.notify("Cuerpo", "Selecciona una parte primero.", 3)
                return
            end
            UCam.applyBodyColorToPart(B.SelectedPart, colorPicker.Color, selectedMaterial(), transparencySlider.CurrentValue)
            UCam.notify("Cuerpo", "Aplicado a " .. B.SelectedPart)
        end,
    })
    Tab:CreateButton({
        Name = "✅ Aplicar a TODO el cuerpo",
        Callback = function()
            UCam.applyBodyColorToPart("Todo", colorPicker.Color, selectedMaterial(), transparencySlider.CurrentValue)
            UCam.notify("Cuerpo", "Aplicado a todo el cuerpo")
        end,
    })
    Tab:CreateButton({
        Name = "↩ Restaurar colores originales",
        Callback = function()
            UCam.restoreBodyColor()
            UCam.notify("Cuerpo", "Colores restaurados")
        end,
    })

    Tab:CreateSection("Color por código HEX")
    local lastHex = nil
    Tab:CreateInput({
        Name = "HEX (#RRGGBB)",
        PlaceholderText = "Ej: #FF5500",
        RemoveTextAfterFocusLost = false,
        Flag = "BodyPartHexColor",
        Callback = function(text)
            if text and text ~= "" then lastHex = text end
        end,
    })
    local function applyHex(targetAll)
        if not lastHex then
            UCam.notify("Cuerpo", "Escribe un HEX primero.", 3)
            return
        end
        local color = UCam.hexToColor(lastHex)
        if not color then
            UCam.notify("Cuerpo", "HEX inválido: " .. lastHex, 4)
            return
        end
        UCam.applyBodyColorToPart(targetAll and "Todo" or B.SelectedPart, color, nil, nil)
        UCam.notify("Cuerpo", string.format("HEX %s aplicado", lastHex))
    end
    Tab:CreateButton({
        Name = "Aplicar HEX a la parte",
        Callback = function() applyHex(false) end,
    })
    Tab:CreateButton({
        Name = "Aplicar HEX a todo el cuerpo",
        Callback = function() applyHex(true) end,
    })

    Tab:CreateSection("Presets de aspecto")
    Tab:CreateDropdown({
        Name = "Elegir y aplicar",
        Options = B.PresetOptions,
        CurrentOption = { B.PresetOptions[1] },
        MultipleOptions = false,
        Callback = function(o)
            local v = UCam.resolveDropdownValue(o)
            if v then
                UCam.applyPreset(v)
                UCam.notify("Cuerpo", "Preset aplicado: " .. v)
            end
        end,
    })

    -- ============================================================
    -- v14.10: MOÑO LOCAL
    -- Sirve tambien en rigs EXE (Kolossos, Tails Doll, Fleetway) que no
    -- tienen una parte "Head": se ancla a la pieza visible de la cabeza
    -- (o al hueso Head como respaldo).
    -- ============================================================
    Tab:CreateSection("Moño (accesorio local)")
    Tab:CreateParagraph({
        Title = "Moño rosa",
        Content = "Pone un moño sobre la cabeza. Por defecto usa el modelo de la Marketplace «Cute Ribbon» (ID 10438234580): se descarga como modelo, se escala al ancho de la pieza de anclaje y se apoya en ella. Elige a quién en «Jugador del moño»: tu personaje u otro jugador. En «Pieza donde se ancla el moño» puedes elegir cualquier pieza del modelo (por ejemplo Sphere.013, Sphere.012 o Sphere.007 en Kolossos): el moño queda pegado a esa pieza y la sigue en cada cuadro, también con las animaciones de caminar, atacar, habilidades e idle. El moño usa el modelo visible del jugador (Workspace.Players) cuando existe; si no, el personaje normal. Pulsa «Cargar piezas del modelo» para actualizar la lista. Con «Automático (cráneo)» elige solo la pieza de la cabeza. Usa «Tamaño del moño» y los tres ajustes (vertical, lateral y frontal) para colocarlo y darle el tamaño que quieras. Puedes pegar otro ID y pulsar «Usar ese moño»; con 0 vuelve al moño de partes rosas. Solo lo ves tú y se quita al desactivar el interruptor.",
    })
    -- v14.11: el moño se puede poner a otro jugador (solo lo ves tu).
    local function bowPlayerNames()
        local names = { "Yo mismo" }
        for _, p in ipairs(UCam.Players:GetPlayers()) do
            if p ~= UCam.player then table.insert(names, p.Name) end
        end
        return names
    end
    local refreshBowPartList = function() end
    local bowTargetDropdown
    bowTargetDropdown = Tab:CreateDropdown({
        Name = "Jugador del moño",
        Options = bowPlayerNames(),
        CurrentOption = { UCam.BodyBow.TargetName or "Yo mismo" },
        MultipleOptions = false,
        Flag = "BodyHairBowTarget",
        Callback = function(opt)
            local name = UCam.resolveDropdownValue(opt)
            UCam.BodyBow.TargetName = (name and name ~= "Yo mismo") and name or nil
            refreshBowPartList()
            if UCam.BodyBow.Enabled then
                local ok, msg = UCam.setHairBow(true)
                UCam.notify("Cuerpo", msg, 4, { important = not ok })
            end
        end,
    })
    UCam.refreshBowTargets = function()
        pcall(function() bowTargetDropdown:Refresh(bowPlayerNames()) end)
    end
    Tab:CreateButton({
        Name = "🔄 Actualizar jugadores del moño",
        Callback = function() UCam.refreshBowTargets() end,
    })
    Tab:CreateToggle({
        Name = "🎀 Poner moño rosa",
        CurrentValue = UCam.BodyBow.Enabled,
        Flag = "BodyHairBow",
        Callback = function(value)
            local ok, msg = UCam.setHairBow(value)
            UCam.notify("Cuerpo", msg, 4, { important = not ok })
        end,
    })
    -- v14.20: pieza del modelo donde se ancla el moño. En Kolossos cada
    -- pieza se mueve con su propio Motor6D, asi que se puede elegir la que
    -- siga a la cabeza en el juego.
    local BOW_AUTO = "Automático (cráneo)"
    local function bowPartOptions()
        local names = { BOW_AUTO }
        for _, name in ipairs(UCam.bowBodyParts()) do
            names[#names + 1] = name
        end
        return names
    end
    local bowAnchorDropdown
    bowAnchorDropdown = Tab:CreateDropdown({
        Name = "Pieza donde se ancla el moño",
        Options = bowPartOptions(),
        CurrentOption = { UCam.BodyBow.AnchorPart or BOW_AUTO },
        MultipleOptions = false,
        Flag = "BodyHairBowAnchorPart",
        Callback = function(opt)
            local name = UCam.resolveDropdownValue(opt)
            local _, msg = UCam.setHairBowAnchor(name)
            UCam.notify("Cuerpo", msg, 3)
        end,
    })
    refreshBowPartList = function()
        pcall(function() bowAnchorDropdown:Refresh(bowPartOptions()) end)
    end
    Tab:CreateButton({
        Name = "🔄 Cargar piezas del modelo",
        Callback = function()
            refreshBowPartList()
            UCam.notify("Cuerpo", "Lista de piezas actualizada.", 3)
        end,
    })
    Tab:CreateSlider({
        Name = "Tamaño del moño", Range = { 0.2, 4 }, Increment = 0.05,
        CurrentValue = UCam.BodyBow.Scale,
        Flag = "BodyHairBowScale",
        Callback = function(value)
            UCam.setHairBowScale(value)
        end,
    })
    Tab:CreateSlider({
        Name = "Moño: subir / bajar", Range = { -6, 6 }, Increment = 0.05,
        CurrentValue = (UCam.BodyBow.Offset and UCam.BodyBow.Offset.Y) or 0,
        Flag = "BodyHairBowOffsetY",
        Callback = function(value)
            UCam.setHairBowAdjust("y", value)
        end,
    })
    Tab:CreateSlider({
        Name = "Moño: izquierda / derecha", Range = { -6, 6 }, Increment = 0.05,
        CurrentValue = (UCam.BodyBow.Offset and UCam.BodyBow.Offset.X) or 0,
        Flag = "BodyHairBowOffsetX",
        Callback = function(value)
            UCam.setHairBowAdjust("x", value)
        end,
    })
    Tab:CreateSlider({
        Name = "Moño: atrás / adelante", Range = { -6, 6 }, Increment = 0.05,
        CurrentValue = (UCam.BodyBow.Offset and UCam.BodyBow.Offset.Z) or 0,
        Flag = "BodyHairBowOffsetZ",
        Callback = function(value)
            UCam.setHairBowAdjust("z", value)
        end,
    })
    -- v14.13: moño real de la Marketplace. Se descarga como modelo (igual
    -- que los props) y se ancla al hueso Head. 0 = moño incluido.
    local bowAssetInput = ""
    Tab:CreateInput({
        Name = "ID del moño (Marketplace)",
        PlaceholderText = "10438234580 (Cute Ribbon) · 0 = moño de partes",
        RemoveTextAfterFocusLost = false,
        Flag = "BodyHairBowAsset",
        Callback = function(text)
            bowAssetInput = tostring(text or "")
        end,
    })
    Tab:CreateButton({
        Name = "🎀 Usar ese moño",
        Callback = function()
            local ok, msg = UCam.setHairBowAsset(bowAssetInput)
            UCam.notify("Cuerpo", msg, 5, { important = not ok })
        end,
    })
    Tab:CreateButton({
        Name = "🎀 Quitar moño",
        Callback = function()
            UCam.setHairBow(false)
            UCam.notify("Cuerpo", "Moño quitado.", 3)
        end,
    })

    Tab:CreateSection("Arcoíris animado")
    Tab:CreateToggle({
        Name = "Activar arcoíris",
        CurrentValue = B.RainbowEnabled,
        Flag = "BodyRainbowEnabled",
        Callback = function(v)
            B.RainbowEnabled = v
            if v then UCam.initBodyColor() end
        end,
    })
    Tab:CreateSlider({
        Name = "Velocidad", Range = { 0.1, 5 }, Increment = 0.1,
        CurrentValue = B.RainbowSpeed,
        Flag = "BodyRainbowSpeed",
        Callback = function(v) B.RainbowSpeed = v end,
    })
    Tab:CreateDropdown({
        Name = "Parte con arcoíris",
        Options = B.PartOptions,
        CurrentOption = { B.RainbowPart },
        MultipleOptions = false,
        Flag = "BodyRainbowPart",
        Callback = function(o)
            local part = UCam.resolveDropdownValue(o)
            if part then B.RainbowPart = part end
        end,
    })

    -- ============================================================
    -- OTROS JUGADORES
    -- ============================================================
    Tab:CreateSection("Otros jugadores y clones (solo local)")

    -- v12.7: los clones locales también son objetivos editables, igual que
    -- cualquier otro jugador. Se listan como "Clon 03 · Nombre".
    local function getPlayerNames()
        local names = {}
        for _, p in ipairs(UCam.Players:GetPlayers()) do
            if p ~= UCam.player then table.insert(names, p.Name) end
        end
        for _, entry in ipairs(UCam.getCloneTargets and UCam.getCloneTargets() or {}) do
            table.insert(names, entry.label)
        end
        if #names == 0 then names[1] = "(Sin otros jugadores)" end
        return names
    end

    local function resolveBodyTarget(label)
        if not label then return nil end
        local player = UCam.Players:FindFirstChild(label)
        if player then return player end
        return UCam.getCloneByLabel and UCam.getCloneByLabel(label) or nil
    end

    local targetDropdown = UCam.registerTargetPlayerDropdown(Tab:CreateDropdown({
        Name = "Jugador o clon objetivo",
        Options = getPlayerNames(),
        CurrentOption = { "(Sin otros jugadores)" },
        MultipleOptions = false,
        Flag = "TargetPlayerBodyColor",
        Callback = function(opt)
            local name = UCam.resolveDropdownValue(opt)
            if not name or name == "(Sin otros jugadores)" then return end
            local target = resolveBodyTarget(name)
            if target then UCam.setBodyTarget(target) end
        end,
    }))
    -- v12.7: la pestaña Clones llama a este hook al crear o borrar clones.
    UCam.refreshBodyTargets = function()
        pcall(function() targetDropdown:Refresh(getPlayerNames()) end)
        pcall(function()
            if UCam.refreshBowTargets then UCam.refreshBowTargets() end
        end)
    end
    Tab:CreateButton({
        Name = "🔄 Actualizar lista de jugadores y clones",
        Callback = function() UCam.refreshBodyTargets() end,
    })

    Tab:CreateDropdown({
        Name = "Parte del objetivo",
        Options = B.PartOptions,
        CurrentOption = { B.TargetSelectedPart or "Todo" },
        MultipleOptions = false,
        Flag = "TargetPlayerBodyPart",
        Callback = function(opt)
            local part = UCam.resolveDropdownValue(opt)
            if part then B.TargetSelectedPart = part end
        end,
    })
    local targetColor = Tab:CreateColorPicker({
        Name = "Color del objetivo",
        Color = Color3.fromRGB(255, 255, 255),
        Flag = "TargetPlayerPartColor",
        Callback = function() end,
    })
    local targetMaterial = Tab:CreateDropdown({
        Name = "Material del objetivo",
        Options = { "Plastic", "Neon", "Metal", "Glass", "Wood", "Slate", "Marble", "Granite", "Ice", "ForceField" },
        CurrentOption = { "Plastic" },
        MultipleOptions = false,
        Flag = "TargetPlayerMaterial",
        Callback = function() end,
    })
    Tab:CreateButton({
        Name = "🎨 Aplicar color y material al objetivo",
        Callback = function()
            local target = B.TargetPlayer
            if not target then
                UCam.notify("Cuerpo", "Selecciona un objetivo.", 3)
                return
            end
            local part = B.TargetSelectedPart or "Todo"
            local mat = UCam.resolveDropdownValue(targetMaterial.CurrentOption) or "Plastic"
            UCam.applyBodyColorToPlayer(target, part, targetColor.Color, mat, nil)
            UCam.notify("Cuerpo", string.format("%s → %s de %s", mat, part, UCam.bodyTargetName(target)))
        end,
    })

    local lastTargetHex = nil
    Tab:CreateInput({
        Name = "HEX del objetivo",
        PlaceholderText = "Ej: #00AAFF",
        RemoveTextAfterFocusLost = false,
        Flag = "TargetPlayerHexColor",
        Callback = function(text)
            if text and text ~= "" then lastTargetHex = text end
        end,
    })
    Tab:CreateButton({
        Name = "Aplicar HEX al objetivo",
        Callback = function()
            local target = B.TargetPlayer
            if not target then
                UCam.notify("Cuerpo", "Selecciona un objetivo.", 3)
                return
            end
            local color = lastTargetHex and UCam.hexToColor(lastTargetHex)
            if not color then
                UCam.notify("Cuerpo", "Escribe un HEX válido.", 3)
                return
            end
            UCam.applyBodyColorToPlayer(target, B.TargetSelectedPart or "Todo", color, nil, nil)
            UCam.notify("Cuerpo", "HEX aplicado a " .. UCam.bodyTargetName(target))
        end,
    })

    local targetPreset = Tab:CreateDropdown({
        Name = "Preset para el objetivo",
        Options = B.PresetOptions,
        CurrentOption = { B.PresetOptions[1] },
        MultipleOptions = false,
        Flag = "TargetPreset",
        Callback = function() end,
    })
    Tab:CreateButton({
        Name = "🎭 Aplicar preset al objetivo",
        Callback = function()
            local target = B.TargetPlayer
            if not target then
                UCam.notify("Cuerpo", "Selecciona un objetivo.", 3)
                return
            end
            local preset = UCam.resolveDropdownValue(targetPreset.CurrentOption)
            if preset then
                UCam.applyPresetToPlayer(target, preset)
                UCam.notify("Cuerpo", "Preset '" .. preset .. "' → " .. UCam.bodyTargetName(target))
            end
        end,
    })
    Tab:CreateButton({
        Name = "Copiar mi aspecto al objetivo",
        Callback = function()
            local target = B.TargetPlayer
            if not target then
                UCam.notify("Cuerpo", "Selecciona un objetivo.", 3)
                return
            end
            local nameMap = {
                Head = "Cabeza", Torso = "Torso",
                LeftArm = "Brazo Izq.", RightArm = "Brazo Der.",
                LeftLeg = "Pierna Izq.", RightLeg = "Pierna Der.",
            }
            for partName, data in pairs(B.Parts) do
                if data.Color or data.Material or (data.Transparency or 0) ~= 0 then
                    UCam.applyBodyColorToPlayer(target, nameMap[partName] or partName,
                        data.Color, data.Material, data.Transparency)
                end
            end
            UCam.notify("Cuerpo", "Aspecto copiado a " .. UCam.bodyTargetName(target))
        end,
    })
    Tab:CreateButton({
        Name = "↩ Restaurar objetivo seleccionado",
        Callback = function()
            if B.TargetPlayer then
                local name = UCam.bodyTargetName(B.TargetPlayer)
                UCam.restorePlayerBodyColor(B.TargetPlayer)
                UCam.notify("Cuerpo", "Restaurado: " .. name)
            end
        end,
    })
    Tab:CreateButton({
        Name = "🧹 Restaurar TODOS los jugadores y clones",
        Callback = function()
            UCam.restoreAllPlayerBodyColors()
            UCam.notify("Cuerpo", "Todos restaurados.")
        end,
    })

    -- ============================================================
    -- PRESETS PERSONALIZADOS
    -- ============================================================
    Tab:CreateSection("Presets personalizados")
    Tab:CreateInput({
        Name = "Nombre del preset",
        PlaceholderText = "Mi estilo",
        RemoveTextAfterFocusLost = false,
        Flag = "CustomPresetName",
        Callback = function() end,
    })
    Tab:CreateButton({
        Name = "💾 Guardar aspecto actual",
        Callback = function()
            local flag = UCam.Rayfield.Flags and UCam.Rayfield.Flags["CustomPresetName"]
            local name = flag and (flag.CurrentValue or flag.Value) or ""
            if not name or name == "" then
                UCam.notify("Cuerpo", "Escribe un nombre.", 3)
                return
            end
            if UCam.saveBodyColorPreset(name) then
                UCam.notify("Cuerpo", "Preset guardado: " .. name)
            else
                UCam.notify("Cuerpo", "No se pudo guardar.", 3)
            end
        end,
    })

    local savedNames = {}
    for presetName in pairs(B.Presets or {}) do table.insert(savedNames, presetName) end
    if #savedNames == 0 then savedNames[1] = "(Sin presets guardados)" end
    Tab:CreateDropdown({
        Name = "Preset guardado",
        Options = savedNames,
        CurrentOption = { savedNames[1] },
        MultipleOptions = false,
        Callback = function(o)
            local name = UCam.resolveDropdownValue(o)
            if not name or name == "(Sin presets guardados)" then return end
            if UCam.loadBodyColorPreset(name) then
                local nameMap = {
                    Head = "Cabeza", Torso = "Torso",
                    LeftArm = "Brazo Izq.", RightArm = "Brazo Der.",
                    LeftLeg = "Pierna Izq.", RightLeg = "Pierna Der.",
                }
                for partName, data in pairs(B.Parts) do
                    if data.Color or data.Material or (data.Transparency or 0) ~= 0 then
                        UCam.applyBodyColorToPart(nameMap[partName] or partName,
                            data.Color, data.Material, data.Transparency)
                    end
                end
                UCam.notify("Cuerpo", "Preset cargado: " .. name)
            end
        end,
    })

end
