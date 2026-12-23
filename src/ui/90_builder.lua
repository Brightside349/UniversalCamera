-- ============================================================
-- Universal Camera Pro v13 · UI builder
-- Construye la ventana, tabs estáticos/dinámicos y autosave.
--
-- v13.2: los builders se ejecutan primero contra una pestaña inerte para
-- conocer su título e icono; con eso se crean las 16 pestañas vacías
-- (baratas). El contenido se construía recién al abrir cada pestaña.
--
-- v13.6.4: ese "al abrir" era el problema: cada primer clic pagaba el costo
-- completo. Ahora el contenido de TODAS las pestañas se precarga en segundo
-- plano, una por frame, después de crear los cascarones: abrir la ventana y
-- recorrer cualquier pestaña es instantáneo, sin tirón al arrancar.
--
-- Dependencias: core/00_config.lua, core/05_persistence.lua,
--               ui/00_registry.lua y todos los ui/tabs/*.lua.
-- ============================================================
local UCam = _G.UCam

-- Error centinela: la Fase 1 solo necesita titulo e icono, asi que CreateTab
-- corta el builder en seco en vez de ejecutar todo su cuerpo.
local TAB_PROBE = "__UCAM_TAB_PROBE__"

function UCam.buildUI()
    local startedAt = os.clock()

    -- v13: la ventana, el tema y el fondo los arma ui/05_adapter.lua.
    local Window = UCam.UI and UCam.UI.createWindow and UCam.UI.createWindow()
    if not Window then
        warn("[UCam] UI no disponible: se cargan los modulos sin panel.")
        return
    end
    UCam._window = Window

    local UI = UCam.UI

    -- Refleja tema/fondo guardados en cuanto existe la ventana.
    if UCam.applyUISettings then
        pcall(UCam.applyUISettings)
    end

    -- ========================================================
    -- FASE 1 · cascarones
    -- ========================================================
    local meta, order = {}, {}

    for _, name in ipairs(UCam._uiBuilders) do
        local fn = UCam["build_" .. name]
        if type(fn) == "function" then
            local captured
            -- v14.22: CreateTab captura titulo e icono y corta el builder en
            -- seco. Antes la Fase 1 ejecutaba el cuerpo entero de las 20
            -- pestanas y la Fase 2 lo ejecutaba otra vez: cada conexion
            -- PlayerAdded/PlayerRemoving y cada aviso salian duplicados.
            local recorder = {}
            function recorder:CreateTab(title, icon)
                captured = { title, icon }
                error(TAB_PROBE, 0)
            end

            local ok, err = pcall(fn, recorder)

            if captured then
                meta[name] = captured
                table.insert(order, name)
                local shell = UI.makeTab(Window, captured[1], captured[2])
                if not shell then
                    warn(("[UCam] No se pudo crear la pestaña '%s'."):format(tostring(captured[1])))
                end
            else
                warn(("[UCam] Sub-builder '%s' no registrado. Carga ui/tabs/%s.lua antes de ui/90_builder.lua."):format(name, name))
            end

            if not ok and tostring(err):find(TAB_PROBE, 1, true) == nil then
                warn(("[UCam] Sub-builder '%s' falló al simularse: %s"):format(name, tostring(err)))
            end
        else
            warn(("[UCam] Sub-builder '%s' no registrado. Carga ui/tabs/%s.lua antes de ui/90_builder.lua."):format(name, name))
        end
    end

    -- ========================================================
    -- FASE 2 · contenido de todas las pestañas
    -- v13.6.4: antes cada pestaña se armaba recién al abrirla, así que el
    -- primer clic en cada una pagaba el costo completo (y parecía que había
    -- que "cargar" cada módulo a mano). Ahora, después de crear los
    -- cascarones, un precargador arma una pestaña por frame en segundo plano:
    -- cuando el usuario abre la ventana, el contenido ya está listo.
    -- ========================================================
    local built = {}

    local function makeProxy()
        -- El builder pide su pestaña otra vez: se le devuelve la ya creada.
        return {
            CreateTab = function(_, title)
                return UI.tabsByTitle[UI.cleanTitle(title)]
            end,
        }
    end

    local function buildTab(name)
        if built[name] or not meta[name] then
            return false
        end
        built[name] = true

        local ok, err = pcall(UCam["build_" .. name], makeProxy())
        if not ok then
            warn(("[UCam] Sub-builder '%s' falló: %s"):format(name, tostring(err)))
        end
        return true
    end

    -- v14.9: medido con el informe del Loader, cada pestaña costaba 350-1450 ms
    -- en un solo frame (el cliente se cuelga aunque se arme "una por frame").
    -- Ahora el builder corre en una corrutina y ui/05_adapter cede el control
    -- antes de crear cada elemento: el mismo trabajo, repartido, con frames
    -- cortos.
    local FRAME_BUDGET = 0.008

    local function startChunked(name)
        if built[name] or not meta[name] then
            return nil
        end
        built[name] = true

        return coroutine.create(function()
            local ok, err = pcall(UCam["build_" .. name], makeProxy())
            if not ok then
                warn(("[UCam] Sub-builder '%s' falló: %s"):format(name, tostring(err)))
            end
        end)
    end

    --- Arma una pestaña sin bloquear: crea elementos hasta agotar el
    -- presupuesto del frame y cede el resto.
    local function pumpTab(name)
        local co = startChunked(name)
        if not co then
            return
        end

        while coroutine.status(co) ~= "dead" do
            local frameStart = os.clock()
            repeat
                UI._chunked = true
                UI._chunkThread = co
                local ok, err = coroutine.resume(co)
                UI._chunkThread = nil
                UI._chunked = false
                if not ok then
                    warn(("[UCam] Sub-builder '%s' falló: %s"):format(name, tostring(err)))
                    return
                end
            until coroutine.status(co) == "dead" or (os.clock() - frameStart) >= FRAME_BUDGET

            if coroutine.status(co) ~= "dead" then
                if not UCam._window then
                    return
                end
                task.wait()
            end
        end
    end

    -- WindUI avisa del cambio con el ÍNDICE de la pestaña (no con el título).
    -- Se resuelve por índice y, por si una versión futura cambia la
    -- convención, también por título.
    local byIndex, byTitle = {}, {}
    for index, name in ipairs(order) do
        byIndex[index] = name
        byTitle[UI.cleanTitle(meta[name][1])] = name
    end

    local function resolve(current)
        if type(current) == "number" then
            return byIndex[current]
        end
        if type(current) == "table" then
            current = current.Title
        end
        if type(current) == "string" then
            return byTitle[UI.cleanTitle(current)]
        end
        return nil
    end

    -- Todo el contenido, repartido en frames (incluso la primera pestaña: el
    -- panel arranca cerrado, así que no hace falta pagarla de golpe). Si el
    -- usuario abre una pestaña que todavía no llegó, se arma en ese momento y
    -- el precargador la salta.
    task.spawn(function()
        for index = 1, #order do
            -- Si el script se descargo a mitad de la precarga, se corta.
            if not UCam._window then
                return
            end
            local visible = resolve(Window.CurrentTab)
            if visible and not built[visible] then
                pumpTab(visible)
            end
            if not built[order[index]] then
                local name = order[index]
                -- Deja el nombre en el informe: así el log dice qué pestaña
                -- coincide con cada bajón en vez de "post-carga".
                local profiler = UCam._profiler
                local started = os.clock()
                if profiler then
                    profiler.phase = "tab " .. name
                end
                pumpTab(name)
                if profiler and profiler.run then
                    profiler.run[#profiler.run + 1] = {
                        name = "tab " .. name,
                        ms = (os.clock() - started) * 1000,
                    }
                end
                if profiler then
                    profiler.phase = "post-carga"
                end
            end
        end

        -- Red de seguridad: cualquier pestaña que haya quedado pendiente.
        for _, name in ipairs(order) do
            if not built[name] then
                buildTab(name)
            end
        end

        UCam._uiReady = true
        print(("[UCam] UI completa: %d pestañas listas."):format(#order))
    end)

    -- ========================================================
    -- Pestañas dinámicas (plugins, etc.) — siguen siendo inmediatas.
    -- ========================================================
    for name, fn in pairs(UCam._dynamicTabBuilders) do
        if type(fn) == "function" then
            UCam._builtDynamicTabs[name] = true
            local ok, err = pcall(fn, Window)
            if not ok then
                warn(("[UCam] Tab dinámico '%s' falló: %s"):format(name, tostring(err)))
            end
        end
    end

    -- v11 FIX: el watcher antiguo comparaba un hash de tostring() de valores
    -- numéricos cada Heartbeat: con floats (3.0000001) disparaba saves falsos
    -- en bucle, y con valores estables nunca ahorraba nada real. El autosave
    -- real ya lo disparan los módulos (persistence: scheduleSave en cada
    -- mutación relevante, incluidos los props); aquí solo se garantiza un
    -- guardado tras construir la UI por si loadConfig cambió algo.
    if UCam.scheduleSave then
        UCam.scheduleSave()
    end

    -- Diagnóstico: con esto el log dice si el tema y el fondo llegaron de
    -- verdad a la ventana, sin tener que adivinar por la captura.
    local elapsed = (os.clock() - startedAt) * 1000
    local appearance = UI.describeAppearance and UI.describeAppearance() or "?"
    print(("[UCam] UI lista en %.0f ms; contenido de %d pestañas en segundo plano. Aspecto: %s"):format(
        elapsed, #order, appearance
    ))
end
