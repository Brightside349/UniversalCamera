-- ============================================================
-- Universal Camera Pro v11 · 00_config
-- Servicios, Rayfield, notify y TODAS las tablas de estado.
-- Esta parte NO define logica; solo crea el namespace UCam y
-- expone lo que el resto de archivos necesita.
--
-- v11: añadido UCam.Props. Retirado el estado de i18n (Locale).
-- Expone: UCam.Servicios, UCam.Rayfield, UCam.notify,
--         UCam.player, UCam.camera, UCam.controls,
--         UCam.Saved, UCam.Hud, UCam.CamModes, UCam.camMode,
--         UCam.Orbit, UCam.DronePath, UCam.Lateral, UCam.Follow,
--         UCam.CrashZoom, UCam.Vertigo, UCam.Crane, UCam.Dolly,
--         UCam.Handheld, UCam.RollAxis, UCam.Waypoint, UCam.Director,
--         UCam.Letterbox, UCam.Bloom, UCam.DOF,
--         UCam.SunRays, UCam.Vignette, UCam.Shake, UCam.FovPulse,
--         UCam.Spectate, UCam.CameraTransition, UCam.AutoFocusDOF,
--         UCam.AutoCycle, UCam.UIRefs, UCam.AutoHUD, UCam.LookAtLock,
--         UCam.GreenScreen, UCam.WhiteWorld, UCam.OriginalLighting, UCam.LightingTweaks,
--         UCam.PathVisualizer, UCam.Fun, UCam.Filters, UCam.CustomFilters,
--         UCam.customEditing, UCam.customFilterLiveApplied,
--         UCam.MAX_CUSTOM_FILTERS, UCam.BLOOM_EFFECT_NAME,
--         UCam.DOF_EFFECT_NAME, UCam.SUNRAYS_EFFECT_NAME,
--         UCam.DEFAULTS, UCam.triggerTransition,
--         UCam.MOUSE_SENSITIVITY, UCam.SLIDER_MIN_SPEED,
--         UCam.SLIDER_MAX_SPEED, UCam.currentSpeed,
--         UCam.MOVEMENT_SMOOTHING, UCam.SPRINT_MULTIPLIER,
--         UCam.MIN_FOV, UCam.MAX_FOV, UCam.DEFAULT_FOV,
--         UCam.freeCamEnabled, UCam.camCFrame, UCam.currentVelocity,
--         UCam.character, UCam.humanoid, UCam.rootPart,
--         UCam.cameraYaw, UCam.cameraPitch, UCam.rightMouseHeld,
--         UCam.dutchRoll, UCam.currentFilterIndex,
--         UCam.BLOOM_EFFECT_NAME, UCam.DOF_EFFECT_NAME,
--         UCam.SUNRAYS_EFFECT_NAME,
--         UCam.resolveDropdownValue
-- ============================================================
local UCam = _G.UCam
if not UCam then
    UCam = {}
    _G.UCam = UCam
end

-- ============================================================
-- SERVICIOS
-- ============================================================
UCam.UserInputService = game:GetService("UserInputService")
UCam.RunService       = game:GetService("RunService")
UCam.Players          = game:GetService("Players")
UCam.StarterGui       = game:GetService("StarterGui")
UCam.Lighting         = game:GetService("Lighting")
UCam.TweenService     = game:GetService("TweenService")

-- ============================================================
-- UI LIBRARY
-- v13: la UI es WindUI (ver lib/00_windui.lua y ui/05_adapter.lua).
-- Aqui no se descarga nada: el adaptador expone UCam.UI y UCam.Rayfield
-- (alias de compatibilidad) despues de que cargue la libreria.
-- ============================================================

-- ============================================================
-- NOTIFY (wrapper de la UI) — v9: modos de notificación
-- ============================================================
-- UCam.Config.Notifications:
--   .Mode       "all" | "important" | "silent"
--   .Duration   duración global por defecto (s)
--   .MuteOnCapture  silencia TODO mientras Replay graba/reproduce
-- Cada llamada puede pasar opts como 4º argumento:
--   { important = true }  → sobrevive al modo "important"
--   { critical  = true }  → sobrevive incluso al modo "silent"
UCam.Config = UCam.Config or {}
UCam.Config.Notifications = UCam.Config.Notifications or {
    Mode         = "all",
    Duration     = 3,
    MuteOnCapture = true,
}

function UCam.notify(title, content, duration, opts)
    -- Compatibilidad con la firma v9 propuesta: notify(title, msg, opts).
    if type(duration) == "table" and opts == nil then opts, duration = duration, nil end
    opts = opts or {}
    local ncfg = UCam.Config.Notifications
    -- Silencio automático durante tomas preparadas (Clean Shot)
    if ncfg.MuteOnCapture and not opts.critical and UCam.CleanShot and UCam.CleanShot.Enabled then
        return
    end
    local mode = ncfg.Mode or "all"
    if UCam.emit then UCam.emit("notification", { title = title, content = content, opts = opts }) end
    if mode == "silent" and not opts.critical then return end
    if mode == "important" and not (opts.important or opts.critical) then return end
    if not (UCam.UI and UCam.UI.notify) then return end
    UCam.UI.notify({
        Title    = title,
        Content  = content,
        Duration = duration or ncfg.Duration or 3,
    })
end

-- Cicla el modo de notificaciones (para keybind/botón rápido).
-- Devuelve el nuevo modo. El cambio NO notifica salvo en modo "all"
-- (para no arruinar la toma que se intenta limpiar).
function UCam.cycleNotificationMode()
    local ncfg = UCam.Config.Notifications
    local order = { "all", "important", "silent" }
    local idx = 1
    for i, m in ipairs(order) do
        if m == ncfg.Mode then idx = i; break end
    end
    ncfg.Mode = order[(idx % #order) + 1]
    if ncfg.Mode == "all" then
        local names = { all = "Todas", important = "Solo importantes", silent = "Silencio total" }
        UCam.notify("Notificaciones",
            "Modo cambiado a: " .. (names[ncfg.Mode] or ncfg.Mode), 2)
    end
    return ncfg.Mode
end

-- Modo Toma Limpia: prepara una captura sin UI ni notificaciones.
UCam.CleanShot = {
    Enabled = false,
    HideNametag = true,
    _previousNotificationMode = nil,
    _previousAutoHUD = nil,
    _previousHudHidden = nil,
    _previousMouseIcon = nil,
    _previousDisplayDistanceType = nil,
}

-- v10: estado local para preparar tomas sin introducir un sistema externo.
-- Capture describe el estado de preparación; no promete crear un archivo de
-- imagen si el entorno no expone una API de screenshot.
UCam.Capture = {
    Prepared            = false,
    ScreenshotAvailable = false,
    _previousCleanShot  = nil,
}

-- v10: guías de composición dibujadas solo durante el preview.
UCam.Guides = {
    Enabled = false,
    Type    = "Thirds",
    Opacity = 0.65,
    Gui     = nil,
}

function UCam.setCleanShot(enabled)
    enabled = enabled and true or false
    local cs = UCam.CleanShot
    if cs.Enabled == enabled then return end
    cs.Enabled = enabled
    if UCam.emit then UCam.emit("onToggle", { name = "CleanShot", value = enabled }) end
    if enabled then
        cs._previousNotificationMode = UCam.Config.Notifications.Mode
        cs._previousAutoHUD = UCam.AutoHUD.Enabled
        cs._previousHudHidden = UCam.Hud and UCam.Hud.Hidden or false
        cs._previousMouseIcon = UCam.UserInputService.MouseIconEnabled
        UCam.Config.Notifications.Mode = "silent"
        UCam.AutoHUD.Enabled = true
        if UCam.setHudHidden then UCam.setHudHidden(true) end
        UCam.UserInputService.MouseIconEnabled = false
        if cs.HideNametag and UCam.humanoid then
            cs._previousDisplayDistanceType = UCam.humanoid.DisplayDistanceType
            UCam.humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
        end
    else
        UCam.Config.Notifications.Mode = cs._previousNotificationMode or "all"
        UCam.AutoHUD.Enabled = cs._previousAutoHUD or false
        UCam.UserInputService.MouseIconEnabled = cs._previousMouseIcon ~= false
        if UCam.humanoid and cs._previousDisplayDistanceType then
            UCam.humanoid.DisplayDistanceType = cs._previousDisplayDistanceType
        end
        if not cs._previousHudHidden and UCam.setHudHidden then UCam.setHudHidden(false) end
    end
end
-- alias local
local notify = UCam.notify

-- ============================================================
-- VARIABLES GLOBALES (jugador / camara)
-- ============================================================
UCam.player = UCam.Players.LocalPlayer
UCam.camera = workspace.CurrentCamera

-- ============================================================
-- CONSTANTES DE MOVIMIENTO
-- ============================================================
UCam.MOUSE_SENSITIVITY  = 0.35
UCam.SLIDER_MIN_SPEED   = 10
UCam.SLIDER_MAX_SPEED   = 300
UCam.currentSpeed       = 50
UCam.MOVEMENT_SMOOTHING = 8
UCam.SPRINT_MULTIPLIER  = 2.5
UCam.MIN_FOV            = 1
UCam.MAX_FOV            = 120
UCam.DEFAULT_FOV        = 70

-- ============================================================
-- ESTADO DE CAMARA LIBRE
-- ============================================================
UCam.freeCamEnabled  = false
UCam.camCFrame       = nil
UCam.currentVelocity = Vector3.new()

-- Referencias al personaje (se actualizan con refreshCharacterRefs en 10_utils)
UCam.character = UCam.player.Character
UCam.humanoid  = nil
UCam.rootPart  = nil

-- ============================================================
-- TABLAS DE ESTADO
-- ============================================================
UCam.Saved = {
    AutoRotate = true,
    RootAnchored = false,
    FOV = UCam.DEFAULT_FOV,
    RootCFrame = nil,
    Collide = {},
    _hudHiddenBeforeFreeCam = false, -- v6: marca si el HUD lo oculto el Auto-HUD
}

UCam.Hud = {
    Hidden = false,
    ManualHidden = false,  -- v12.5: el usuario oculto el HUD a mano
    CharacterHidden = false,
    Transparencies = {},
    CustomStates = {},
    CoreGuiStates = {},
    _rageConn = nil,        -- vigilante de PlayerGui.RageUI (v13.7)
    _ragePlayerGui = nil,
}

-- v6: 14 modos de camara
UCam.camMode = "Libre"
UCam.CamModes = {
    "Libre",
    "Orbita",
    "Tripode",
    "Cenital",
    "Lateral",
    "Dron",
    "Follow",
    "CrashZoom",
    "Director",
    "Crane",        -- v3 (plano de grua: sube/baja + rota)
    "Dolly Glide",  -- v3 (carril cinematico lateral / forward)
    "Handheld",     -- v3 (camara en mano con micro-sacudidas)
    "Roll Axis",    -- v3 (roll sobre el eje forward, tipo barrel roll)
    "Vertigo",      -- v6 (dolly zoom / efecto Hitchcock)
    "FPV Dron",     -- v7 (drone FPV con inercia y roll extremo)
    "Snorricam",    -- v7 (cámara atada al personaje mirando hacia su cara)
    "Cable Cam",    -- v7 (cámara que se mueve solo en una línea entre dos puntos)
    "Security Cam", -- v7 (cámara estática con paneo automático lento)
    "Personalizada", -- v12.5 (modo armado por el usuario con sus propios valores)
}

-- v12.5: modo Personalizada. Es una orbita armada por el usuario:
-- distancia, altura, giro, balanceo, roll y FOV propios.
UCam.CustomCam = {
    Distance   = 12,
    Height     = 3,
    OrbitSpeed = 0.35,   -- vueltas de orbita por segundo (0 = fija)
    Tilt       = 10,     -- grados sobre el objetivo (negativo = contrapicado)
    Sway       = 0,      -- balanceo suave en studs
    SwaySpeed  = 0.6,
    Roll       = 0,      -- grados de inclinacion fija
    FOV        = 70,
    UseFOV     = true,
    Manual     = false,  -- clic derecho para orbitar a mano
    Angle      = 0,
}

-- v7: Nuevos modos de cámara (se implementarán en 70_camcore.lua)
UCam.FPVDrone = {
    Inertia = 0.85,
    RollSpeed = 120,
    MaxRoll = 45,
}

UCam.Snorricam = {
    Distance = 3,
    HeightOffset = 0.5,
}

UCam.CableCam = {
    PointA = nil,
    PointB = nil,
    Speed = 0.5,
    Progress = 0,
}

UCam.SecurityCam = {
    PanSpeed = 0.3,
    PanAngle = 60,
    Phase = 0,
    Anchor = nil,      -- v7: posición estática del Security Cam (Vector3)
}

-- v7: mejoras del core de cámara (smooth zoom, auto-exposure, motion blur, save/load)
UCam.CamCore = {
    SmoothZoom    = true,    -- interpolar FOV al usar la rueda (en vez de salto)
    ZoomSpeed     = 10,      -- velocidad del lerp de FOV
    WheelZoom     = false,   -- v14.18: apagado por defecto; se activa en Cámaras → Lente
    ZoomStep      = 3,       -- v12.9: grados de FOV por muesca de la rueda
    TargetFOV     = nil,     -- FOV objetivo para smooth zoom
    AutoExposure  = false,  -- ajustar brillo automáticamente según dónde mira la cámara
    ExposureRange = { min = -0.15, max = 0.15 },
    -- v11: MotionBlur/MBAmount eliminados (sin efecto real).
    -- Save/Load de posiciones de cámara (5 slots)
    SavedPositions = {},    -- { [1] = CFrame, ... }
}

-- ============================================================
-- v14.18: PERSISTENCIA ENTRE SESIONES
-- El script guardaba solo en UniversalCamera/<PlaceId>/config_v8.json y lo
-- volvia a cargar al arrancar: props, marcas, filtros, teclas y ajustes de
-- una sesion anterior reaparecian en la siguiente. Ahora arranca limpio.
-- La API manual (saveConfig/loadConfig/exportConfig/importConfig) sigue
-- disponible, pero no se llama sola salvo que se active aqui.
-- ============================================================
UCam.Persistence = {
    AutoLoad = false,   -- leer el config guardado al iniciar
    AutoSave = false,   -- guardar solo en cada cambio (scheduleSave)
}

-- ============================================================
-- v13.6: CAMARA LENTA LOCAL
-- Solo cambia la velocidad de las animaciones que ves en este
-- cliente. No toca el servidor, ni WalkSpeed, ni la fisica.
-- ============================================================
UCam.SlowMotion = {
    Enabled = false,
    Scale   = 0.5,
    Scope   = "Todos",
    Scopes  = { "Todos", "Solo mi personaje" },
    _baseSpeed = setmetatable({}, { __mode = "k" }),
    _applied   = 0,
    _timer     = 0,
}

-- ============================================================
-- v13.9.1: EMOTES LOCALES POR PERSONAJE
-- Un baile por personaje, que el propio UCam escribe en los Motor6D del
-- rig. Nada de remotes: no se envia nada al servidor y los demas
-- jugadores no ven el baile. La clave de Dances es el atributo
-- "Character" del modelo (el mismo que lee el Animate del juego),
-- no el nombre del jugador.
-- ============================================================
-- v14.8: apagado por defecto. Con las dos en true, el arranque bajaba y
-- decodificaba el pack del baile (~120 KB) y el driver escribia los
-- Motor6D en cada frame aunque el usuario no hubiera pedido bailar. Ahora
-- el baile solo existe si se enciende en Personajes -> Emotes (o con la
-- tecla, ya encendida a mano).
UCam.Emotes = {
    Enabled      = false,     -- la tecla de baile responde (G por defecto)
    AutoPlay     = false,     -- al equipar el personaje, baila solo
    CancelOnMove = true,      -- caminar o saltar corta el baile
    Loop         = true,      -- repetir hasta cancelar
    Speed        = 1,         -- 0.25 a 2, multiplica el ritmo del clip
    Key          = "G",       -- nombre de Enum.KeyCode, configurable
    -- v14.10: logs de diagnostico en la consola (F9) para ver por que un
    -- baile no arranca o por que no se ve en otro jugador. Se apaga en la
    -- pestana Emotes.
    Debug        = false,
    -- "local" = el baile empaquetado viaja dentro de UCam y lo maneja
    -- EmoteDriver (cualquier juego, sin permisos de assets).
    -- "asset" = AnimationId por el Animator, solo en experiencias
    -- autorizadas por el dueño del asset.
    Source       = "local",
    -- Target = nombre de otro jugador para bailar sobre el (solo en tu
    -- cliente); nil = tu personaje. Se elige en la pestaña Emotes.
    Target       = nil,
    -- v14.16: un personaje puede tener varios emotes. Dances[clave].Emotes
    -- es la lista ordenada ({ Name, Pack, AnimationId }); el primero es el
    -- que suena si no se elige otro. Choice[clave] recuerda la elección.
    Choice       = {},
    -- v14.16: índice en UCam.Clones.Items del clon sobre el que bailar.
    -- nil = jugador (Target o tú). El clon es local: nadie más lo ve.
    TargetClone  = nil,
    Dances       = {
        Amy      = {
            Emotes       = {
                { Name = "Amy", Pack = "emotes/amy.lua", AnimationId = "rbxassetid://100087556277798" },
                { Name = "Its Dynamite", Pack = "emotes/amydynamite.lua" },
            },
            Pack         = "emotes/amy.lua",
            AnimationId  = "rbxassetid://100087556277798",
        },
        Sonic    = {
            -- v14.16: el Jamal trae 15 juntas adaptadas del emote real
            -- (asset 83796130837213) y va primero: es el baile de la tecla.
            Emotes       = {
                { Name = "Jamal Brazil Groove", Pack = "emotes/sonicjamal.lua" },
                { Name = "Sonic Dance", Pack = "emotes/sonic.lua", AnimationId = "rbxassetid://105029386873522" },
                { Name = "Its Dynamite", Pack = "emotes/sonicdynamite.lua" },
            },
            Pack         = "emotes/sonicjamal.lua",
            AnimationId  = "rbxassetid://105029386873522",
        },
        Knuckles = {
            Emotes       = {
                { Name = "Knuckles", Pack = "emotes/knuckles.lua" },
                { Name = "Its Dynamite", Pack = "emotes/knucklesdynamite.lua" },
            },
            Pack         = "emotes/knuckles.lua",
        },
        -- Rat Dance real (asset 119386711855761) adaptado al rig de Cream.
        Cream    = {
            Emotes       = {
                { Name = "Cream", Pack = "emotes/cream.lua" },
                { Name = "Its Dynamite", Pack = "emotes/creamdynamite.lua" },
            },
            Pack         = "emotes/cream.lua",
        },
        -- v14.19: Its Dynamite (asset 71692479017439) adaptado al rig de
        -- cada personaje visible del juego (killer o superviviente).
        Blaze    = {
            Emotes = { { Name = "Its Dynamite", Pack = "emotes/blazedynamite.lua" } },
            Pack   = "emotes/blazedynamite.lua",
        },
        ["2011X"] = {
            Emotes = { { Name = "Its Dynamite", Pack = "emotes/2011xdynamite.lua" } },
            Pack   = "emotes/2011xdynamite.lua",
        },
        Kolossos = {
            Emotes = { { Name = "Its Dynamite", Pack = "emotes/kolossosdynamite.lua" } },
            Pack   = "emotes/kolossosdynamite.lua",
        },
        Fletway  = {
            Emotes = { { Name = "Its Dynamite", Pack = "emotes/fletwaydynamite.lua" } },
            Pack   = "emotes/fletwaydynamite.lua",
        },
        Tails    = {
            Emotes = { { Name = "Its Dynamite", Pack = "emotes/tailsdynamite.lua" } },
            Pack   = "emotes/tailsdynamite.lua",
        },
        Silver   = {
            Emotes = { { Name = "Its Dynamite", Pack = "emotes/silverdynamite.lua" } },
            Pack   = "emotes/silverdynamite.lua",
        },
        Tripware = {
            Emotes = { { Name = "Its Dynamite", Pack = "emotes/tripwaredynamite.lua" } },
            Pack   = "emotes/tripwaredynamite.lua",
        },
        Eggman   = {
            Emotes = { { Name = "Its Dynamite", Pack = "emotes/eggmandynamite.lua" } },
            Pack   = "emotes/eggmandynamite.lua",
        },
        -- Clip R15 de 0,6 s (asset 113552953347762) adaptado al rig de Metal
        -- Sonic del juego (Waist/Torso/Head, brazos Larm1..Rhand, piernas
        -- Lleg1..Rfoot). v14.22: el pack emotes/metalsonic.lua no existe en
        -- el repo; sin Pack se usa la animacion normal por AnimationId.
        MetalSonic = { AnimationId = "rbxassetid://113552953347762" },
    },
    _track     = nil,
    _anim      = nil,
    _character = nil,
    _mode      = nil,
    _match     = nil,
    _key       = nil,
    _restore   = nil,
    _targetName = nil,
    _preparing = false,
    -- v14.10: si el rig del objetivo aun no existe, se reintenta solo
    -- durante unos segundos en vez de fallar para siempre al pulsar.
    _pendingTarget = nil,
    _pendingUntil = 0,
}

-- ============================================================
-- v7: TECLAS PERSONALIZABLES (movement keybinds)
-- getKeyboardDirection() y el fly de Fun leen de aquí, en vez de hardcodear.
-- Los valores son strings de nombres de Enum.KeyCode.
-- ============================================================
UCam.Keybinds = {
    Forward      = "W",   -- avanzar
    Backward     = "S",   -- retroceder
    Left         = "A",   -- izquierda
    Right        = "D",   -- derecha
    Up           = "Space",        -- subir
    Down         = "LeftControl",  -- bajar
    Sprint       = "LeftShift",    -- sprint
}

-- Convierte un nombre de key (ej. "LeftControl") a Enum.KeyCode correspondiente.
-- Acepta strings de teclas comunes; devuelve Unknown si no coincide.
local function kcFromName(name)
    if not name or name == "" then return Enum.KeyCode.Unknown end
    if Enum.KeyCode[name] then return Enum.KeyCode[name] end
    -- Acepta letras simples (w/a/s/d) mapeándolas a la correspondiente
    if #name == 1 then
        local upper = name:upper()
        if Enum.KeyCode[upper] then return Enum.KeyCode[upper] end
    end
    return Enum.KeyCode.Unknown
end
UCam.kcFromName = kcFromName

-- Devuelve true si la tecla asociada a un action está actualmente presionada
function UCam.isKeybindDown(action)
    local kc = kcFromName(UCam.Keybinds[action])
    if kc == Enum.KeyCode.Unknown then return false end
    return UCam.UserInputService:IsKeyDown(kc)
end

-- Parametros de rotacion libres
UCam.cameraYaw      = 0
UCam.cameraPitch    = 0
UCam.rightMouseHeld = false

-- Dutch angle (inclinacion cinematografica)
UCam.dutchRoll = 0

UCam.currentFilterIndex = 1

-- Orbit / modos orbitales
UCam.Orbit = {
    Angle       = 0,
    Distance    = 15,
    Height      = 5,
    Speed       = 0.5,
    ManualYaw   = 0,
    ManualPitch = 0,
}

-- Dron
UCam.DronePath = {
    Mode      = "Circulo",
    Modes     = { "Circulo", "Figura 8" },
    BobAmount = 1.5,
}

-- Lateral
UCam.Lateral = {
    Distance = 12,
    Height   = 4,
    Side     = 1,
}

-- Follow
UCam.Follow = {
    Distance   = 8,
    Height     = 4,
    SideOffset = 0,
}

-- Crash Zoom
UCam.CrashZoom = {
    EndFOV    = 35,
    StartFOV  = nil,
    Duration  = 1.4,
    Playing   = false,
    StartCF   = nil,
    StartedAt = 0,
}

-- Vertigo / Dolly Zoom (Hitchcock) — v6
UCam.Vertigo = {
    MinDistance = 6,
    MaxDistance = 36,
    Speed       = 0.6,
    BaseFOV     = 70,
    Phase       = 0,
}

-- Crane (grua / jib) — v3
UCam.Crane = {
    Height     = 8,
    MinHeight  = -2,
    MaxHeight  = 40,
    AutoSpin   = false,
    SpinSpeed  = 0.2,
    Angle      = 0,
    TiltPitch  = 0,
}

-- Dolly Glide — v3
UCam.Dolly = {
    Axis        = "Lateral",
    AxisOptions = { "Lateral", "Forward", "Diagonal" },
    Distance    = 30,
    AutoReverse = false,
    Phase       = 0,
    Center      = nil,
}

-- Handheld — v3
UCam.Handheld = {
    Enabled   = false,
    Intensity = 1.2,
    Frequency = 1.4,
    Roll      = 0.6,
}

-- Roll Axis — v3
UCam.RollAxis = {
    Speed       = 60,
    Direction   = 1,
    Auto        = false,
    Accumulated = 0,
}

-- Director: waypoints
-- v7: cada waypoint ahora es una tabla {cf, fov, roll, speed} para soportar
-- FOV/roll por waypoint y velocidad por segmento. La lista puede mezclar
-- CFrames puros (retrocompatibilidad) y tablas completas.
UCam.Waypoint = {
    List        = {},          -- { {cf=CFrame, fov=70, roll=0, speed=1}, ... }
    Duration    = 6,
    Loop        = false,
    Easing      = "Smooth",
    -- v8 FIX: easing ampliado — Expo, Bounce, Elastic, Back (getEasingFn)
    Easings     = { "Linear", "Smooth", "Sin", "Expo", "Bounce", "Elastic", "Back" },
    UseFOV      = false,
    FOV         = 70,         -- FOV global por defecto (si un waypoint no tiene fov)
    UseRoll     = false,      -- v7: usar roll por waypoint
    Roll        = 0,           -- roll global por defecto (radianes)
    CurveMode   = "Linear",   -- v7: "Linear" | "Catmull-Rom" | "Bezier"
    CurveModes  = { "Linear", "Catmull-Rom", "Bezier" },
    PreviewArrows = false,    -- v7: dibujar flechas de dirección en el preview 3D
    -- Valores que se aplicarán al SIGUIENTE waypoint que se guarde
    Next        = { useFOV = false, fov = 70, roll = 0, speed = 1, hold = 0, label = "" },
}
UCam.Director = {
    Active       = false,
    StartTime    = 0,
    PlayStartCF  = nil,
    PlayStartFOV = nil,
    PlayStartRoll = 0,        -- v7: roll inicial para interpolar
    SavedRoutes  = {},        -- v7: rutas serializadas guardadas (strings)
}

-- Nombres de efectos post-procesado
UCam.BLOOM_EFFECT_NAME   = "UCamBloom"
UCam.DOF_EFFECT_NAME     = "UCamDOF"
UCam.SUNRAYS_EFFECT_NAME = "UCamSunRays"

-- Letterbox (cinematic)
UCam.Letterbox = {
    Enabled     = false,
    HeightRatio = 0.10,
    Gui         = nil,
}

UCam.Bloom = {
    Enabled   = false,
    Intensity = 0.7,
    Size      = 30,
    Threshold = 2,
}

UCam.DOF = {
    Enabled       = false,
    FarIntensity  = 0.2,
    NearIntensity = 0,
    FocusDistance = 20,
    InFocusRadius = 10,
}

UCam.SunRays = {
    Enabled   = false,
    Intensity = 0.3,
    Spread    = 0.5,
}

-- Vignette (viñeta) — v3
UCam.Vignette = {
    Enabled    = false,
    Gui        = nil,
    Intensity  = 0.6,
    Color      = Color3.fromRGB(0, 0, 0),
    Smoothness = 0.35,
}

-- Camera Shake (con patrones) — v3
UCam.Shake = {
    Enabled   = false,
    Pattern   = "Sutil",
    Patterns  = { "Sutil", "Terremoto", "Explosion", "Pulso", "Impacto" },
    Intensity = 1,
    BaseCF    = nil,
}

-- FOV Pulse (respiracion) — v3
UCam.FovPulse = {
    Enabled   = false,
    Amplitude = 3,
    Speed     = 1.2,
}

-- Espectador
UCam.Spectate = {
    Active       = false,
    Target       = nil,
    Mode         = "Primera persona",
    Modes        = {
        "Primera persona", "Tercera persona", "Cinematico", "Sobre hombro",
        "Dron aereo", "Contrapicado", "Dolly lateral", "Orbita dinamica", "Steadicam",
    },
    Smoothing    = 12,
    Distance     = 10,
    Height       = 3,
    FOV          = 70,
    UseCustomFOV = false,
    HideSelf     = true,
    Yaw          = 0,
    Pitch        = 0,
    -- v14: ajustes propios del estilo "Sobre hombro" (antes estaban escritos
    -- a mano dentro del cálculo de la cámara y no se podían tocar).
    Shoulder     = {
        Side   = "Derecho",
        Sides  = { "Derecho", "Izquierdo" },
        Offset = 1.5,
    },
    -- v7 expansiones
    AntiClip     = false,    -- empuja la cámara fuera de las paredes (raycast)
    AutoJump     = true,     -- si el target pierde personaje, salta al siguiente
    ZoomScroll   = true,      -- rueda del mouse ajusta la distancia
    Favorites    = {},       -- { Player, ... } marcados para acceso rápido
    OnlyFavorites = false,   -- al navegar Q/E, iterar solo por favoritos
    -- v9: Picture-in-Picture eliminado (clonar personajes ajenos fallaba en cliente)
    -- Director Espectador: grabar waypoints mientras espectas
    DirectorRecord = false,
}

-- Transicion suave entre modos de camara — v3.1
UCam.CameraTransition = {
    Active   = false,
    FromCF   = nil,
    Duration = 0.6,
    Elapsed  = 0,
}

-- Auto-Focus DOF — v3.1
UCam.AutoFocusDOF = {
    Enabled = false,
}

-- Auto-ciclo de espectadores — v3.1
UCam.AutoCycle = {
    Enabled  = false,
    Interval = 8,
    Elapsed  = 0,
}

-- Referencias a controles UI que otros modulos leen/escriben
UCam.UIRefs = {
    PlayerDropdown       = nil,
    FilterDropdown       = nil,
    CustomFilterDropdown = nil,
    MoveKeybinds         = {},
    TargetPlayerDropdowns = {},
}

--- v12.7: el objetivo de "Cuerpo" puede ser un jugador o un clon local.
-- Los clones no son Players, asi que se distinguen por ser tablas con model.
function UCam.setBodyTarget(target)
    if not target then return false end
    local isClone = (type(target) == "table")
    if isClone then
        if not (target.model and target.model.Parent) then return false end
    else
        if not target:IsA("Player") or target == UCam.player then return false end
    end
    UCam.BodyColor.TargetPlayer = target
    if UCam.emit then UCam.emit("targetChanged", target) end
    local label = (UCam.bodyTargetName and UCam.bodyTargetName(target)) or target.Name
    for _, dropdown in ipairs(UCam.UIRefs.TargetPlayerDropdowns or {}) do
        pcall(function()
            if dropdown and dropdown.Set then dropdown:Set({ label }) end
        end)
    end
    return true
end

function UCam.setTargetPlayer(player)
    if not player or player == UCam.player then return false end
    return UCam.setBodyTarget(player)
end

function UCam.registerTargetPlayerDropdown(dropdown)
    if dropdown then table.insert(UCam.UIRefs.TargetPlayerDropdowns, dropdown) end
    return dropdown
end

-- v12.5: el HUD se oculta solo al entrar en camara libre (comportamiento
-- unico, sin toggle). El toggle de Inicio queda para ocultarlo a mano
-- sin activar la camara libre.
UCam.AutoHUD = {
    Enabled = true,
}

-- Forward declaration de triggerTransition (lo asigna 70_camcore)
UCam.triggerTransition = nil

-- ============================================================
-- MÓDULOS v4
-- ============================================================
UCam.LookAtLock = {
    Enabled      = false,
    Target       = nil,
    Smoothing    = 10,
    HeightOffset = 1.5,
}

UCam.GreenScreen = {
    Enabled         = false,
    Color           = Color3.fromRGB(0, 255, 0),
    Transparency    = 0,
    Size            = Vector3.new(60, 40, 1),   -- v12.5: panel fino (antes era un bloque de 60st)
    Part            = nil,
    Position        = nil,
    Vertical        = "Detras",
    VerticalModes   = { "Detras", "Arriba", "Abajo", "Enfrente" },
    Distance        = 15,
    VerticalOffset  = 12,
    Rotation        = 0,      -- v12.5: giro de la pantalla sobre su eje Y
    AutoFit         = false,  -- v12.5: ajustar tamaño al encuadre de la camara
    AvoidSpawns     = true,
    BoxMode         = false,  -- v14.4.2: caja habitable (te metes dentro y todo el interior es croma)
    BoxDepth        = 60,     -- v14.4.2: fondo de la caja en studs
    Follow          = true,   -- v14.5: la caja sigue al personaje para no quedarse fuera
    HideMap         = true,   -- v14.5.1: oculta el mapa dentro de la caja; los jugadores siguen visibles
    HideAllMap      = false,  -- v14.6: oculta todo el mapa alrededor (si transparencia es 0)
    Parts           = {},     -- v14.5: paneles del caparazón (1 en panel, 12 en caja)
    Folder          = nil,    -- v14.5: contenedor de los paneles
    _shell          = nil,    -- v14.5: offsets locales para el seguimiento
    _followConn     = nil,
    _followPivot    = nil,
    _hiddenMap      = nil,    -- v14.5.1: instancias ocultas dentro de la caja -> valores originales
    _hidePivot      = nil,    -- v14.5.1: última posición donde se ocultó el mapa
    _hideConn       = nil,    -- v14.6: vigila instancias nuevas mientras la caja oculta el mapa
    _hideToken      = 0,      -- v14.6: cancela barridos si se apaga antes de terminar
    _spawnCache     = nil,
    _spawnCacheAt   = 0,
}

-- ============================================================
-- v14.4: MUNDO BLANCO (siluetas) — estilo "white void" de los edits.
-- Todo el entorno del mapa se ve blanco y los personajes se ven como
-- siluetas negras; lo que elijas con un clic puede quedarse en negro o
-- con su aspecto original. Es un pintado local con snapshot: al apagar
-- se restaura cada instancia. El runtime vive en visuals/26_whiteworld.
-- ============================================================
UCam.WhiteWorld = {
    Enabled         = false,
    WorldColor      = Color3.fromRGB(155, 155, 155), -- #9b9b9b: el blanco pleno sale sobreexpuesto
    SilhouetteColor = Color3.fromRGB(0, 0, 0),
    KeepFaces       = true,   -- conservar la cara (los ojos) en las siluetas
    HideDetails     = true,   -- decals, texturas, partículas y letreros del mapa
    FlatLight       = true,   -- luz plana + apaga los efectos del juego
    Sky             = true,   -- fondo blanco infinito colgado de la cámara
    HideNames       = true,   -- nametags y barras de vida
    IncludeLocal    = true,   -- tu personaje en negro
    IncludeOthers   = true,   -- los demás jugadores en negro
    IncludeClones   = true,   -- los clones de UCam en negro
    FogDistance     = 0,      -- niebla blanca (0 = apagada, deja la del juego)
    PickMode        = false,  -- clic izq. = negro, clic der. = aspecto normal
    PickScope       = "Primer modelo",
    PickScopes      = { "Primer modelo", "Solo la parte", "Modelo raíz" },
    BatchSize       = 400,    -- instancias por frame en los barridos
    Marks           = {},     -- { inst, path, mode, label } de la sesión
    _snapshot       = setmetatable({}, { __mode = "k" }),   -- [Instance] = originales
    _detachedSA     = {},     -- [SurfaceAppearance] = Parent original (referencia fuerte)
    _characters     = setmetatable({}, { __mode = "k" }),   -- [Model] = "local"|"other"
    _marksByInst    = setmetatable({}, { __mode = "k" }),   -- [Instance] = registro
    _postEffects    = setmetatable({}, { __mode = "k" }),   -- [Effect] = Enabled/Gravity
    _terrain        = nil,    -- [EnumItem] = color original del terreno
    _terrainWater   = nil,
    _lightSnapshot  = nil,
    _box            = nil,    -- caja blanca infinita
    _hoverBox       = nil,    -- SelectionBox del modo selección
    _hoverTarget    = nil,
    _token          = 0,      -- aborta barridos al apagar
    _queue          = {},
    _sweeping       = false,
    _restoring      = false,
    _painted        = 0,
    _total          = 0,
}

-- ============================================================
-- v14.6: SILUETAS DE PERSONAJES (independiente de Mundo blanco)
-- Pinta tu personaje, otros jugadores o clones de negro o cualquier
-- color (con o sin ojos/pupilas) sin alterar el mapa.
-- ============================================================
UCam.CharSilhouette = {
    Enabled       = false,
    Color         = Color3.fromRGB(0, 0, 0),
    Flat          = true,    -- Material Neon plano; false conserva sombreado del juego
    KeepFaces     = true,    -- conservar ojos y pupilas (cara)
    HideNames     = false,   -- ocultar nametags y barras de vida
    IncludeLocal  = true,
    IncludeOthers = true,
    IncludeClones = true,
    TargetPlayer  = "Todos", -- "Todos" o Name de un jugador específico
    _snapshot     = {},      -- [Instance] = originales
    _detachedSA   = {},      -- [SurfaceAppearance] = Parent original
    _characters   = setmetatable({}, { __mode = "k" }),
}

UCam.OriginalLighting = {
    ClockTime            = UCam.Lighting.ClockTime,
    ExposureCompensation = UCam.Lighting.ExposureCompensation,
    FogColor             = UCam.Lighting.FogColor,
    FogEnd               = UCam.Lighting.FogEnd,
    FogStart             = UCam.Lighting.FogStart,
    OutdoorAmbient       = UCam.Lighting.OutdoorAmbient,
    Ambient              = UCam.Lighting.Ambient,
    Brightness           = UCam.Lighting.Brightness,
    -- v7: snapshot de sombras y skybox originales
    GlobalShadows        = UCam.Lighting.GlobalShadows,
    ShadowSoftness       = UCam.Lighting.ShadowSoftness,   -- v8: para restaurar
    SkyInstance           = UCam.Lighting:FindFirstChildOfClass("Sky"),
}

UCam.LightingTweaks = {
    Enabled              = false,
    ClockTime            = 14,
    ExposureCompensation = 0,
    FogColor             = Color3.fromRGB(192, 192, 192),
    FogStart             = 0,             -- v7: inicio de la niebla volumétrica
    FogEnd               = 100000,
    OutdoorAmbient       = Color3.fromRGB(128, 128, 128),
    Ambient              = Color3.fromRGB(128, 128, 128),
    Brightness           = 2,
    -- v7: sombras
    ShadowsEnabled       = true,
    ShadowIntensity      = 0.7,           -- unmapeado a (0..1) de GlobalShadows
    -- v7: skybox override (asset Sky, 6 caras). nil preserva el del juego.
    SkyboxAssetId        = nil,
    -- Snapshots originales del juego (para restaurar al desactivar)
    _orig                = nil,
}

UCam.PathVisualizer = {
    Enabled      = false,
    VisualParts  = {},
}

-- ============================================================
-- MODULO FUN (Diversion) — v4.2
-- ============================================================
UCam.Fun = {
    Mount = {
        Enabled        = false,
        Target         = nil,
        Anchor         = "Cabeza",
        AnchorModes    = { "Cabeza", "Espalda", "Hombros" },
        HeightOffset   = 0.0,
        FollowRotation = true,
    },
    Noclip = {
        Enabled = false,
    },
    Gravity = {
        Enabled = false,
        Mode    = "Normal",
        Modes   = { "Normal", "Cero", "Luna", "Marte", "Reversa", "Pesada", "Custom" },
        Custom  = 50,
    },
    SuperJump = {
        Enabled = false,
        Power   = 100,
    },
    SpeedBoost = {
        Enabled   = false,
        WalkSpeed = 100,
    },
    Scale = {
        Enabled = false,
        Value   = 1.0,
    },
    BodySpin = {
        Enabled = false,
        Speed   = 180,
        Axis    = "Vertical",
        Axes    = { "Vertical", "Horizontal", "Diagonal" },
    },
    -- v9: Fun.Pose eliminado (unificado en 33_poses.lua)
    Rainbow = {
        Enabled = false,
        Speed   = 1.0,
    },
    NeonGlow = {
        Enabled = false,
        Color   = Color3.fromRGB(0, 255, 200),
    },
    Trail = {
        Enabled  = false,
        Width    = 1.0,
        Duration = 1.5,
        Color    = Color3.fromRGB(0, 200, 255),
        _parts   = {},
        _timer   = 0,
        -- v7: Nuevas opciones
        Type     = "Ball",          -- "Ball", "Line", "Star", "Square"
        Rainbow  = false,           -- Trail con colores arcoíris
        Painting = false,           -- Las esferas no desaparecen (modo pintura)
    },
    Disco = {
        Enabled = false,
        Size    = 14,
        Color   = Color3.fromRGB(255, 0, 200),
        Part    = nil,
        -- v7: Nuevas opciones
        Shape   = "Circle",         -- "Circle", "Square", "Star", "Hexagon"
        AnimatedLights = false,     -- Cambio de color automático
        Mirror  = false,            -- Efecto de espejo/reflejo
    },
    Material = {
        Current = "Plastic",
        Options = { "Plastic", "Neon", "Metal", "Glass", "Wood", "Slate", "Marble", "Granite", "Ice", "ForceField" },
    },
    Invisibility = {
        Enabled = false,
    },
    -- v7: Nuevas secciones
    Particles = {
        Enabled = false,
        Type    = "Fire",           -- "Fire", "Electric", "Ice", "Smoke", "Sparkles"
        Intensity = 1.0,
        Color   = Color3.fromRGB(255, 100, 0),
        _emitters = {},             -- ParticleEmitters activos
    },
    Teleport = {
        LastPosition = nil,         -- Para "volver"
    },
    Fly = {
        Enabled = false,
        Speed   = 50,
        _bodyVelocity = nil,
        _bodyGyro = nil,
    },
    _savedWalkSpeed   = nil,
    _savedJumpPower   = nil,
    _savedAutoRotate  = nil,
    _currentScale     = 1.0,
    _origModelScale   = nil,
    _origHipHeight    = nil,
    _origAutoScaling  = nil,
    _snapshottedCharacter = nil,
    _origHumanoidScales = {},
    _origJointData      = {},
    _origAttachmentData = {},
    _origMeshScales     = {},
    _origWCData         = {},
    _scaleUsingHumanoidValues = false,
    _scaleUsingManual   = false,
    _scaleWarningShown = false,
    _origPartSizes    = {},
    _origBodyColors   = {},
    _origMaterials    = {},
    _origParts        = {},
    _origTransparency = {},
    _highlight        = nil,
    _connHeartbeat    = nil,
    _spinAngle        = 0,
    _rainbowTick      = 0,
}

-- ============================================================
-- FILTROS DE COLOR (30 built-in)
-- ============================================================
UCam.Filters = {
    { Name = "Ninguno",          Brightness = 0,     Contrast = 0,     Saturation = 0,     TintColor = Color3.fromRGB(255, 255, 255) },
    { Name = "Cinematico",       Brightness = -0.02, Contrast = 0.15,  Saturation = -0.1,  TintColor = Color3.fromRGB(230, 230, 255) },
    { Name = "Vibrante",         Brightness = 0.03,  Contrast = 0.1,   Saturation = 0.35,  TintColor = Color3.fromRGB(255, 250, 240) },
    { Name = "Drama B/N",        Brightness = 0,     Contrast = 0.3,   Saturation = -1,    TintColor = Color3.fromRGB(255, 255, 255) },
    { Name = "Noir",             Brightness = -0.05, Contrast = 0.25,  Saturation = -0.6,  TintColor = Color3.fromRGB(210, 215, 230) },
    { Name = "Atardecer",        Brightness = 0.02,  Contrast = 0.08,  Saturation = 0.15,  TintColor = Color3.fromRGB(255, 200, 150) },
    { Name = "Cyberpunk",        Brightness = 0,     Contrast = 0.2,   Saturation = 0.2,   TintColor = Color3.fromRGB(180, 200, 255) },
    { Name = "Vintage",          Brightness = -0.03, Contrast = 0.05,  Saturation = -0.3,  TintColor = Color3.fromRGB(235, 210, 170) },
    { Name = "Terror",           Brightness = -0.08, Contrast = 0.35,  Saturation = -0.4,  TintColor = Color3.fromRGB(180, 255, 180) },
    { Name = "Teal & Orange",    Brightness = 0.02,  Contrast = 0.25,  Saturation = 0.05,  TintColor = Color3.fromRGB(255, 210, 160) },
    { Name = "Sepia",            Brightness = 0.04,  Contrast = 0.10,  Saturation = -0.7,  TintColor = Color3.fromRGB(255, 210, 150) },
    { Name = "Bleach Bypass",    Brightness = 0.05,  Contrast = 0.30,  Saturation = -0.55, TintColor = Color3.fromRGB(245, 245, 235) },
    { Name = "Polaroid",         Brightness = 0.05,  Contrast = 0.05,  Saturation = -0.2,  TintColor = Color3.fromRGB(255, 235, 200) },
    { Name = "Dream",            Brightness = 0.08,  Contrast = -0.05, Saturation = 0.45,  TintColor = Color3.fromRGB(255, 220, 255) },
    { Name = "Lomo",             Brightness = -0.04, Contrast = 0.30,  Saturation = 0.45,  TintColor = Color3.fromRGB(255, 200, 180) },
    { Name = "Vaporwave",        Brightness = 0.03,  Contrast = 0.15,  Saturation = 0.55,  TintColor = Color3.fromRGB(255, 180, 255) },
    { Name = "Matrix",           Brightness = -0.05, Contrast = 0.25,  Saturation = -0.4,  TintColor = Color3.fromRGB(180, 255, 180) },
    -- ====== NUEVOS v3 (13) ======
    { Name = "Anaglifo 3D",      Brightness = 0.02,  Contrast = 0.20,  Saturation = 0.10,  TintColor = Color3.fromRGB(255, 80, 80) },
    { Name = "Camara Seguridad", Brightness = -0.05, Contrast = 0.18,  Saturation = -0.55, TintColor = Color3.fromRGB(200, 220, 210) },
    { Name = "Instagram",        Brightness = 0.04,  Contrast = 0.12,  Saturation = 0.30,  TintColor = Color3.fromRGB(255, 225, 200) },
    { Name = "Caricatura",       Brightness = 0.06,  Contrast = 0.45,  Saturation = 0.65,  TintColor = Color3.fromRGB(255, 250, 235) },
    { Name = "Glitch",           Brightness = -0.02, Contrast = 0.40,  Saturation = -0.20, TintColor = Color3.fromRGB(190, 220, 255) },
    { Name = "Comic Book",       Brightness = 0.02,  Contrast = 0.55,  Saturation = 0.50,  TintColor = Color3.fromRGB(255, 235, 200) },
    { Name = "Synthwave",        Brightness = 0.04,  Contrast = 0.20,  Saturation = 0.50,  TintColor = Color3.fromRGB(255, 150, 220) },
    { Name = "Wes Anderson",     Brightness = 0.06,  Contrast = 0.15,  Saturation = 0.30,  TintColor = Color3.fromRGB(255, 200, 150) },
    { Name = "Film 35mm",        Brightness = 0.00,  Contrast = 0.10,  Saturation = -0.15, TintColor = Color3.fromRGB(255, 220, 180) },
    { Name = "HDR+",             Brightness = 0.05,  Contrast = 0.30,  Saturation = 0.40,  TintColor = Color3.fromRGB(255, 245, 225) },
    { Name = "VHS",              Brightness = -0.04, Contrast = 0.10,  Saturation = -0.35, TintColor = Color3.fromRGB(220, 180, 210) },
    { Name = "Noir Frances",     Brightness = -0.06, Contrast = 0.35,  Saturation = -1,    TintColor = Color3.fromRGB(210, 230, 220) },
    { Name = "Bypass Cyan",      Brightness = 0.04,  Contrast = 0.25,  Saturation = -0.50, TintColor = Color3.fromRGB(180, 240, 255) },
    -- v7: nuevos filtros ambientales
    { Name = "Noche Estrellada", Brightness = -0.12, Contrast = 0.20,  Saturation = -0.30, TintColor = Color3.fromRGB(150, 170, 255) },
    { Name = "Underwater",       Brightness = -0.06, Contrast = 0.05,  Saturation = -0.25, TintColor = Color3.fromRGB(120, 200, 230) },
    { Name = "Calor del Desierto",Brightness = 0.06,  Contrast = 0.18,  Saturation = 0.20,  TintColor = Color3.fromRGB(255, 220, 150) },
    { Name = "Bosque Encantado", Brightness = 0.04,  Contrast = 0.10,  Saturation = 0.35,  TintColor = Color3.fromRGB(180, 255, 180) },
    { Name = "Lluvia",           Brightness = -0.08, Contrast = 0.12,  Saturation = -0.35, TintColor = Color3.fromRGB(190, 200, 220) },
    { Name = "Neblina Densa",    Brightness = 0.05,  Contrast = -0.20, Saturation = -0.50, TintColor = Color3.fromRGB(220, 225, 230) },
}

-- ============================================================
-- FILTROS CUSTOM (v3) + estado del editor en vivo
-- ============================================================
UCam.CustomFilters = {}
UCam.MAX_CUSTOM_FILTERS = 12
UCam.LookIntensity = 1.0
UCam.customEditing = {
    Brightness = 0,
    Contrast   = 0,
    Saturation = 0,
    R          = 255,
    G          = 255,
    B          = 255,
}
UCam.customFilterLiveApplied = false

-- ============================================================
-- EXPANSIÓN FILTROS v7: transiciones suaves, combinación, temporal
-- ============================================================
UCam.FilterTransition = {
    Enabled   = true,    -- transición suave al cambiar de filtro (lerp)
    Speed     = 6.0,      -- velocidad del lerp (mayor = más rápido)
    Active    = false,    -- ¿hay una transición en curso?
    From      = nil,      -- {Brightness, Contrast, Saturation, TintColor} inicial
    To        = nil,      -- target
    Elapsed   = 0,
}
UCam.FilterCombine = {
    Enabled   = false,    -- aplicar 2 filtros simultáneamente (mezcla)
    IndexA    = 1,        -- filtro principal
    IndexB    = 1,        -- filtro secundario a mezclar
    Mix       = 0.5,      -- 0 = solo A, 1 = solo B, 0.5 = mitad
}
UCam.FilterTemporal = {
    Active    = false,    -- filtro que se desvanece tras N segundos
    Index     = 1,
    Duration  = 3.0,      -- segundos antes de desvanecer
    StartTime = 0,
}

-- ============================================================
-- MÓDULO COLOREAR CUERPO AVANZADO (v7) — 32_bodycolor.lua
-- ============================================================
UCam.BodyColor = {
    Parts = {
        Head      = { Color = nil, Material = nil, Transparency = 0 },
        Torso     = { Color = nil, Material = nil, Transparency = 0 },
        LeftArm   = { Color = nil, Material = nil, Transparency = 0 },
        RightArm  = { Color = nil, Material = nil, Transparency = 0 },
        LeftLeg   = { Color = nil, Material = nil, Transparency = 0 },
        RightLeg  = { Color = nil, Material = nil, Transparency = 0 },
    },
    Accessories = { Color = nil, Material = nil, Transparency = 0 },
    SelectedPart = "Todo",
    TargetPlayer = nil,            -- v12.5: jugador al que se aplica (local)
    TargetSelectedPart = "Todo",   -- v7: parte seleccionada para colorear a otros jugadores
    PartOptions = { "Cabeza", "Torso", "Brazo Izq.", "Brazo Der.", "Pierna Izq.", "Pierna Der.", "Accesorios", "Todo" },
    Presets = {},               -- presets guardados por el usuario
    PresetOptions = { "Robot", "Fantasma", "Demonio", "Dorado", "Rosa", "Invisible", "Glitch" },
    RainbowEnabled = false,
    RainbowSpeed = 1.0,
    RainbowPart = "Todo",
    _originals = {},            -- snapshot de estado original
    _playerTargets = {},        -- para aplicar a otros jugadores
    _connHeartbeat = nil,
}

-- ============================================================
-- v11: PROPS — objetos locales (solo visibles para ti)
-- ============================================================
UCam.Props = {
    Items          = {},      -- array de registros de props activos
    Selected       = 0,       -- indice del prop activo en UCam.Props.Items
    MaxProps       = 50,      -- tope de props por sesión
    MoveMode       = false,   -- mover con la camara (adjuntar al freecam)
    MoveDistance   = 12,      -- distancia al colocar/adjuntar
    SnapToGround   = true,    -- al colocar, apoyar sobre el suelo
    CanCollide     = false,   -- colisión por defecto de los nuevos props
    DragOffset     = Vector3.new(), -- offset que arrastras con la rueda
    _attachedIndex = 0,       -- prop adjuntado a la camara ahora mismo
    _renderBound   = false,
}

-- ============================================================
-- v14.3: MARCA DE AGUA EN TEXTO — firma (@brightside_ins) dentro
-- del mapa, solo para ti. Se coloca y se mueve como un prop.
--   "Cartel"  BillboardGui: siempre mira a la camara.
--   "Plano"   SurfaceGui: queda pintada en la pared o el suelo.
-- MaxMarks/Items son de sesion; el estilo y Text si se guardan.
-- ============================================================
UCam.Watermark = {
    Items            = {},      -- marcas colocadas (no se persisten aqui)
    Selected         = 0,       -- indice de la marca activa
    MaxMarks         = 20,      -- tope de marcas por sesion
    Mode             = "Cartel",
    Modes            = { "Cartel", "Plano" },
    Text             = "@brightside_ins",
    Font             = "GothamBlack",
    -- Solo fuentes que existen en Enum.Font; un nombre invalido cae a GothamBold.
    Fonts            = {
        "GothamBlack", "GothamBold", "GothamMedium", "Gotham",
        "SourceSansBold", "SourceSansSemibold", "SourceSans",
        "ArialBold", "Arial", "Code", "SciFi", "Arcade",
        "Fantasy", "Antique", "Cartoon", "Highway", "Roboto", "Ubuntu",
    },
    TextColor        = Color3.fromRGB(255, 255, 255),
    TextTransparency = 0,
    TextSize         = 1,       -- alto real de la letra, en studs (minimo 0.1)
    Depth            = 0.5,     -- grosor del relieve 3D, en studs (0 = plano)
    DepthColor       = Color3.fromRGB(15, 15, 15),
    Stroke           = true,    -- contorno con grosor real (UIStroke)
    StrokeThickness  = 2,
    StrokeColor      = Color3.fromRGB(0, 0, 0),
    StrokeTransparency = 0.15,
    Background       = false,
    BackgroundColor  = Color3.fromRGB(0, 0, 0),
    BackgroundTransparency = 0.45,
    Align            = "Centro",
    Aligns           = { "Izquierda", "Centro", "Derecha" },
    AlwaysOnTop      = true,    -- se ve por encima de la geometria
    MoveMode         = false,
    MoveDistance     = 14,
    SnapToGround     = true,
    DragOffset       = 0,
    _attachedIndex   = 0,
    _box             = nil,
}

-- ============================================================
-- v14: ANIMADOR DE PROPS — reproduce las animaciones que trae el
-- modelo importado (instancias Animation dentro del asset) en vez
-- de una timeline de keyframes. Cada prop puede tener su propia
-- animación en loop, o se aplica la misma a todos.
--
-- Aviso: cargar un AnimationId ajeno depende de los permisos de
-- Roblox (asset del creador del juego o animación libre). Por eso el
-- módulo informa cuál cargó y cuál no, en vez de fallar en silencio.
-- ============================================================
UCam.PropAnim = {
    Scope        = "Prop seleccionado",   -- "Todos" | "Prop seleccionado"
    Scopes       = { "Todos", "Prop seleccionado" },
    Loop         = true,
    Speed        = 1,
    Fade         = 0.15,
    Priority     = "Action4",
    Priorities   = { "Idle", "Movement", "Action", "Action2", "Action3", "Action4", "Core" },
    PrepareRig   = true,          -- crea Animator y desancla extremidades
    Clips        = {},            -- última lista escaneada: { { name, id } }
    ClipLabels   = { "(ninguna)" },
    SelectedClip = 0,             -- índice en Clips
    ManualId     = "",            -- rbxassetid:// pegado a mano
    _playing     = {},            -- [Model] = { track, anim, name, id }
}

-- ============================================================
-- v14: REEMPLAZO DE MODELO LOCAL — solo para ti: tu personaje se
-- oculta en tu cliente y un modelo importado (prop) lo sigue con
-- una de sus animaciones en bucle. El servidor no se entera: no se
-- toca el Humanoid ni se envía nada.
-- ============================================================
UCam.ModelSwap = {
    Active        = false,
    Source        = "Prop colocado",   -- "Prop colocado" | "ID de asset"
    Sources       = { "Prop colocado", "ID de asset" },
    PropIndex     = 0,                 -- prop prestado de UCam.Props
    AssetId       = "",
    OwnsModel     = false,             -- true si el módulo creó el prop
    TargetPlayer  = nil,               -- v14.1: nil = tú mismo; si no, ese Player
    TargetLabel   = "Yo mismo",        -- etiqueta del desplegable de objetivo
    HideBody      = true,
    HideName      = true,
    Loop          = true,
    Speed         = 1,
    Height        = 0,                 -- studs en Y (mundo)
    Rotation      = 0,                 -- yaw extra en grados
    Offset        = Vector3.new(),     -- offset local del modelo
    Scale         = 1,
    Clip          = 0,                 -- animación elegida del modelo
    Clips         = {},
    ClipLabels    = { "(ninguna)" },
    Model         = nil,
    _character    = nil,
    _hidden       = {},                -- [BasePart] = { Transparency, CastShadow }
    _display      = nil,               -- DisplayDistanceType original
    _conn         = nil,
    _charConns    = {},
}

-- ============================================================
-- v12.4: CLONES LOCALES — copias de un jugador que solo existen en
-- tu cliente. Sirven para grabar tomas con más jugadores del límite
-- de la partida (8 jugadores) sin enviar nada al servidor.
-- Cada clon copia las CFrames del personaje original cada frame, así
-- que reproduce caminar, saltar y cualquier emote.
-- ============================================================
UCam.Clones = {
    Items           = {},     -- registros de clones activos
    Selected        = 0,      -- índice del clon activo
    MaxClones       = 40,     -- tope total de la sesión
    SourcePlayer    = nil,    -- jugador a clonar (nil = yo)
    Count           = 1,      -- clones por clonación
    Spacing         = 3.5,    -- separación de la formación inicial
    Layout          = "Cuadricula",
    Layouts         = { "Cuadricula", "Fila", "Circulo" },
    Mode            = "Seguir movimiento",
    Modes           = { "Seguir movimiento", "Fijar en el sitio" },
    PlaceWithCursor = false,  -- clic en el mapa coloca el clon seleccionado
    SnapToGround    = true,   -- al colocar, apoyar sobre el suelo
    ShowLabels      = false,  -- números sobre cada clon
    -- v12.6 / v14.25: rendimiento. El espejo usa 60 Hz por defecto para
    -- mantener fluidez en emotes, se salta lo que no cambió, se agrupa con
    -- BulkMoveTo y los clones lejanos se actualizan cada FarSkip ticks.
    UpdateHz        = 60,     -- 60 / 30 / 20 actualizaciones por segundo
    FarDistance     = 300,    -- studs a partir de los cuales baja el detalle
    FarSkip         = 2,      -- 1 de cada N actualizaciones para clones lejanos
    CastShadows     = true,   -- proyectar sombras (desactivar sube FPS)
    DisableHumanoid = true,   -- apagar el Humanoid de los clones (mejor FPS)
    -- v12.7: el clon conserva el diseno con el que se creo. Si el jugador
    -- cambia de personaje (paneles de seleccion del juego), el clon mantiene
    -- su modelo viejo y sigue copiando el movimiento del nuevo por rol de rig.
    KeepDesign      = true,
    -- v14.14: si el jugador cambia a OTRO modelo (Sonic -> Tails), el clon
    -- se queda con el modelo viejo y la pose del emote, en vez de rehacerse
    -- con el modelo nuevo. Se apaga en la pestaña Clones.
    KeepOldModel    = true,
    _renderConn     = nil,
    _charConns      = {},     -- { [Player] = RBXScriptConnection }
    _accum          = 0,      -- acumulador del limitador de tasa
    _tick           = 0,      -- contador para el LOD
    _bulkSupported  = nil,    -- nil = sin comprobar, false = fallback directo
    _bulkParts      = nil,
    _bulkCFrames    = nil,
    _invCache       = {},
}

-- ============================================================
-- v13.7: REPLAY / DEMO — grabacion local de actores y props.
-- No es un demo del motor: guarda la pose de cada rig (Motor6D
-- Transform + raiz) y las CFrames de los props para reconstruir
-- la escena en tu cliente y filmarla con camara libre.
-- ============================================================
UCam.Demo = {
    Recording    = false,
    Playing      = false,
    Paused       = false,
    Rate         = 20,          -- muestras por segundo (20/30/60)
    Rates        = { 20, 30, 60 },
    MaxDuration  = 180,         -- tope de grabacion en segundos
    MaxActors    = 12,          -- actores simultaneos (jugadores)
    IncludeLocal = true,
    IncludeOthers = true,
    IncludeProps = true,
    HideLive     = true,        -- ocultar personajes vivos al reproducir
    Loop         = false,
    Speed        = 1,
    Playhead     = 0,
    Duration     = 0,
    Elapsed      = 0,
    Current      = nil,         -- demo cargado/grabado
    Library      = {},          -- indice de archivos guardados
    Selected     = "",
    _captureConn = nil,
    _playConn    = nil,
    _accum       = 0,
    _actors      = {},          -- pistas creadas en esta grabacion
    _actorByKey  = {},
    _ghosts      = {},          -- rigs de reproduccion
    _hiddenParts = {},
    _hiddenHumanoids = {},
    _warnedNoFS  = false,
    _lastError   = nil,
}

-- v13.7: TOMAS — pasadas de camara grabadas sobre un demo.
-- Una toma guarda su propio recorrido (CFrame + FOV por muestra),
-- de modo que el mismo demo se puede filmar desde varios angulos
-- sin volver a grabar a los actores. La secuencia las encadena.
UCam.DemoTakes = {
    Items        = {},          -- tomas del demo actual (alias de Current.takes)
    Selected     = 0,
    Playing      = false,
    SequencePlaying = false,
    Duration     = 6,
    Easing       = "Smooth",
    Easings      = { "Linear", "Smooth", "Sin", "Expo", "Bounce", "Elastic", "Back" },
    HideUI       = true,
    Letterbox    = true,
    _recording   = false,
    _elapsed     = 0,
    _takeIn      = 0,
    _takeDuration = 6,
    _route       = {},
    _recordConn  = nil,
    _playingTake = nil,
    _seqQueue    = {},
    _seqIndex    = 0,
    _seqElapsed  = 0,
    _savedUI     = nil,
    _savedLetterbox = nil,
}

-- v8.1 FIX (crítico #4): timeout de 5 s. Si el juego no tiene
-- PlayerModule, WaitForChild colgaría la carga para siempre dentro
-- del pcall (que no aborta un WaitForChild).
local controls = nil
pcall(function()
    -- v14.22: timeout en los dos Wait/Find. Antes WaitForChild("PlayerScripts")
    -- no tenia tope y el contador sumaba 0.5 por frame (expiraba en ~10
    -- frames, no en 5 segundos), asi que en equipos lentos no esperaba nada.
    local playerScripts = UCam.player:WaitForChild("PlayerScripts", 5)
    if not playerScripts then return end
    local module = playerScripts:FindFirstChild("PlayerModule")
    local deadline = os.clock() + 5
    while not module and os.clock() < deadline do
        task.wait()
        module = playerScripts:FindFirstChild("PlayerModule")
    end
    if module then
        local PlayerModule = require(module)
        controls = PlayerModule:GetControls()
    end
end)
UCam.controls = controls

-- ============================================================
-- DEFAULTS (para el boton "Restablecer todos los valores")
-- ============================================================
UCam.DEFAULTS = {
    currentSpeed         = 50,
    movementSmoothing    = 8,
    mouseSensitivity     = 0.35,
    sprintMultiplier     = 2.5,
    camMode              = "Libre",
    filterIndex          = 1,
    orbitDistance        = 15,
    orbitHeight          = 5,
    orbitSpeed           = 0.5,
    defaultFov           = UCam.DEFAULT_FOV,
    dutchRoll            = 0,
    letterboxHeightRatio = 0.10,
    bloomIntensity       = 0.7,
    dofFocusDistance     = 20,
    sunraysIntensity     = 0.3,
    followDistance       = 8,
    followHeight         = 4,
    followSideOffset     = 0,
    lateralDistance      = 12,
    lateralHeight        = 4,
    crashZoomEndFOV      = 35,
    crashZoomDuration    = 1.4,
    waypointDuration     = 6,
    waypointEasing       = "Smooth",
    waypointFOV          = 70,
    craneHeight          = 8,
    craneSpinSpeed       = 0.2,
    dollyDistance        = 30,
    handheldIntensity    = 1.2,
    handheldFrequency    = 1.4,
    handheldRoll         = 0.6,
    rollAxisSpeed        = 60,
    vignetteIntensity    = 0.6,
    vignetteSmoothness   = 0.35,
    shakeIntensity       = 1,
    fovPulseAmplitude    = 3,
    fovPulseSpeed        = 1.2,
    vertigoMinDistance   = 6,
    vertigoMaxDistance   = 36,
    vertigoSpeed         = 0.6,
    vertigoBaseFOV       = 70,
}

-- ============================================================
-- HELPER: resuelve el valor de un dropdown de Rayfield.
-- Robusto contra las variantes {Option}, {{...}}, y strings.
-- (lo usa casi todo el codigo de UI)
-- ============================================================
function UCam.resolveDropdownValue(options)
    if type(options) == "string" then
        return options
    elseif type(options) == "table" then
        local v = options[1] or options.Option or options.Value
        if type(v) == "table" then v = v[1] end
        if type(v) == "string" then return v end
        for _, val in pairs(options) do
            if type(val) == "string" and val ~= "" then return val end
        end
    end
    return nil
end

-- v14.22: se quito el notify final (texto obsoleto y sin UI todavia).
