-- ============================================================
-- Universal Camera Pro v11 · 90_init
-- Paso final: carga la configuracion persistida, llama a
-- UCam.buildUI(), notifica que arranco, declara
-- UCam.Initialized = true y define UCam.Unload().
--
-- v8: Unload() ahora limpia TODO via el registry central
-- (conexiones + instancias trackeadas por trackConnection /
-- trackInstance en cada modulo) y guarda la config en disco.
-- ============================================================
local UCam = _G.UCam

if type(UCam.buildUI) ~= "function" then
    warn("[UCam] buildUI() no registrado. ui/90_builder.lua probablemente no se cargo.")
    return
end

-- ============================================================
-- UNLOAD: apaga modulos, restaura estado, desconecta TODO
-- ============================================================
function UCam.Unload()
    UCam._unloading = true
    if type(UCam._cancelLoader) == "function" then
        pcall(UCam._cancelLoader)
    end
    pcall(function()
        -- Guardar config antes de limpiar (v8). v14.18: solo si AutoSave
        -- esta activo; por defecto la sesion no deja config para la siguiente.
        if UCam.saveConfig and UCam.Persistence and UCam.Persistence.AutoSave then
            pcall(UCam.saveConfig)
        end

        -- Stop all active modules
        if UCam.stopFun then UCam.stopFun() end
        if UCam.stopBodyColor then UCam.stopBodyColor() end
        if UCam.stopClones then UCam.stopClones() end
        -- v13.9: cortar el baile (deja los Transform en identidad) y soltar
        -- los clips decodificados de memoria.
        if UCam.stopEmote then pcall(UCam.stopEmote) end
        if UCam.EmoteCodec then pcall(UCam.EmoteCodec.release) end
        -- v13.7: soltar la camara del Replay y borrar los rigs fantasma
        -- antes de que el registry destruya instancias.
        if UCam.demoSequenceStop then pcall(UCam.demoSequenceStop) end
        if UCam.demoTakeStop then pcall(UCam.demoTakeStop) end
        if UCam.demoStop then pcall(UCam.demoStop) end
        UCam.DemoCamera = nil
        if UCam.restoreAllPlayers then UCam.restoreAllPlayers() end
        -- v14: quitar el modelo prestado (devuelve el cuerpo a la vista) y
        -- soltar los tracks de animación de los props antes de destruir.
        if UCam.modelSwapStop then pcall(UCam.modelSwapStop, true) end
        if UCam.propAnimStopAll then UCam.propAnimStopAll() end
        if UCam.destroyGreenScreen then UCam.destroyGreenScreen() end
        -- v14.4: devolver el mapa a su aspecto original (puede tardar un
        -- instante en mapas grandes: la restauración va por lotes).
        if UCam.whiteWorldStop then pcall(UCam.whiteWorldStop) end
        if UCam.charSilhouetteStop then pcall(UCam.charSilhouetteStop) end
        if UCam.destroyLetterbox then UCam.destroyLetterbox() end
        if UCam.destroyVignetteGui then UCam.destroyVignetteGui() end
        if UCam.destroyCustomSky then UCam.destroyCustomSky() end
        if UCam.clearPathVisualizer then UCam.clearPathVisualizer() end
        if UCam.stopSpectate then UCam.stopSpectate() end
        -- v8.1 FIX: restauración forzada que NO pasa por el debounce de
        -- toggleFreeCam (que podía dejar cámara Scriptable + personaje anclado).
        -- También cubre el caso de solo Director activo.
        if UCam.forceRestoreCamera then pcall(UCam.forceRestoreCamera) end
        if UCam.directorTogglePlay and UCam.Director and UCam.Director.Active then
            pcall(function() UCam.directorTogglePlay(false) end)
        end
        if UCam.Spectate and UCam.Spectate.Active and UCam.stopSpectate then UCam.stopSpectate() end
        -- v8: detener todos los plugins (llama a su stop() si lo tienen)
        if UCam.stopAllPlugins then UCam.stopAllPlugins() end
        -- v8 fase 4: detener el monitor de performance
        if UCam.stopPerformance then UCam.stopPerformance() end
        -- v10: cerrar estado de captura y guias antes de destruir instancias
        if UCam.restoreCapture then pcall(UCam.restoreCapture) end
        if UCam.destroyGuides then pcall(UCam.destroyGuides) end

        -- Heartbeat connections de modulos con su propio loop
        if UCam.Fun._connHeartbeat then
            pcall(function() UCam.Fun._connHeartbeat:Disconnect() end)
            UCam.Fun._connHeartbeat = nil
        end
        if UCam.BodyColor._connHeartbeat then
            pcall(function() UCam.BodyColor._connHeartbeat:Disconnect() end)
            UCam.BodyColor._connHeartbeat = nil
        end
        if UCam._viewportResizeConn then
            pcall(function() UCam._viewportResizeConn:Disconnect() end)
            UCam._viewportResizeConn = nil
        end

        -- v8: limpieza TOTAL via registry central
        -- Desconecta BindToRenderStep, InputBegan/Ended/Changed,
        -- RenderStepped, Heartbeat slow-mo, GetPropertyChangedSignal,
        -- CharacterAdded, y cualquier otra conexion trackeada.
        if UCam.cleanupConnections then UCam.cleanupConnections() end
        -- Destruye instancias trackeadas (parts de visualizador, etc.)
        if UCam.cleanupInstances then UCam.cleanupInstances() end

        -- Destruir la UI de Rayfield por completo
        if UCam.Rayfield and UCam.Rayfield.Destroy then
            pcall(function() UCam.Rayfield:Destroy() end)
        end
        -- v8 FIX: soltar la referencia a la Window destruida
        UCam._window = nil

        -- Restaurar iluminacion del juego
        if UCam.applyLightingTweaks then
            UCam.LightingTweaks.Enabled = false
            pcall(UCam.applyLightingTweaks)
        end
    end)
    -- v13: destruir la UI de WindUI (y restos de Rayfield de versiones
    -- anteriores) para que una recarga no deje ventanas duplicadas.
    if UCam.UI and UCam.UI.destroy then
        pcall(UCam.UI.destroy)
    end
    UCam.Initialized = false
    UCam._unloading = false
end

-- ============================================================
-- v8: AUTO-LOAD de la config persistida antes de construir la UI
-- ============================================================
if UCam.initPersistence then
    pcall(UCam.initPersistence)
end
if UCam.Guides and UCam.Guides.Enabled and UCam.setGuidesEnabled then
    pcall(UCam.setGuidesEnabled, true)
end

local ok, err = pcall(function()
    UCam.buildUI()
end)

if ok then
    UCam.Initialized = true
    -- v8: invocar start() de todos los plugins ya cargados
    if UCam.Plugins and UCam.Plugins.Loaded then
        for name, p in pairs(UCam.Plugins.Loaded) do
            if p.startFn then
                task.defer(function()
                    local ok, err = pcall(p.startFn, UCam)
                    if not ok then warn(("[UCam] Plugin '%s' start falló: %s"):format(name, tostring(err))) end
                end)
            end
        end
    end

    local versionTag = tostring(UCam.VERSION or "v13")
    UCam.notify(
        "Universal Camera Pro " .. versionTag .. " · WindUI",
        "Nueva interfaz con fondo, secciones y buscador. Presiona Delete para abrirla."
    )
    print(("[UCam] Universal Camera Pro %s cargado OK. UI WindUI activa."):format(versionTag))
else
    warn("[UCam] Error al construir la UI: " .. tostring(err))
end
