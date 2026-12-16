# Universal Camera Pro v13 · Interfaz WindUI

Camara libre cinematografica para Roblox con modos de camara, espectador,
Director, filtros, iluminacion, guias de composicion, Clean Shot, escenas,
**Props** locales por ID de asset, **Animador** que reproduce las animaciones
que trae cada modelo, **Modelo**: vístete con un prop importado solo en tu
cliente, y **Clones**: copias locales de cualquier jugador para grabar tomas
con mucha gente, y **Replay**: grabacion y reproduccion local de la partida
para filmar tomas de camara.

### v12.1

- Intensidad global del look entre 0% y 100%, aplicable a filtros built-in y custom.
- Intensidad de desenfoque cercano del DOF configurable.
- Guias exactas para 16:9, 9:16, 1:1 y 4:5 que se recalculan al redimensionar el viewport.
- Parche: la intensidad global tambien se respeta al seleccionar filtros custom.

### v12.2

- Shot Builder integrado al Director: Dolly In/Out, Orbit, Crane y Reveal.
- Las plantillas generan waypoints editables y no comienzan la reproducción automáticamente.

### v12.3

- Biblioteca local de tomas con nombre, descripción, duración y rutas editables.
- Preparación de captura con cuenta atrás configurable.
- Ocultación opcional de guías durante la toma y restauración del estado anterior.

### v12.4

- Clones locales de jugadores: copia a cualquiera las veces que quieras, sin
  contar para el límite de jugadores de la partida y sin enviar nada al servidor.
- Los clones copian movimiento, saltos y emotes en tiempo real, con modos
  "Seguir movimiento" y "Fijar en el sitio".
- Colocación con clic en el mapa, snap al suelo, rotación y formaciones
  (cuadricula, fila, circulo) al clonar.

### v12.5

- **Inicio** sin "Recuperacion V10" ni "Acciones rapidas". El HUD tiene un solo
  comportamiento: se oculta al activar la camara libre y vuelve al salir, con un
  toggle manual para ocultarlo sin cámara libre.
- **Cámaras** muestra solo los controles del modo elegido y añade el modo
  **Personalizada** (distancia, altura, giro, inclinacion, sway, roll y FOV).
- **Espectador** y **Cinematografico** unificados: encuadre condicional, un solo
  boton de shake y Director condensado.
- **Filtros** sin la parrilla de 30 botones; **Iluminacion** con presets en
  selectores.
- **Estudio** mejorado: croma unificado, rotacion y ajuste automatico al encuadre.
- **Props** con empuje por ejes y duplicado. Nueva pestaña **Animador**:
  timeline de keyframes para animar props en conjunto o por separado, con
  duracion, easing, loop, reproduccion y tecla rapida.
- **Diversion** y **Cuerpo** unificados.
- Eliminadas las pestañas **Poses**, **Mod Jugadores**, **Replay**, **Perfiles**
  y **Demo** (y su estado, persistencia y referencias).

### v12.6

- **Clones**: el espejo de movimiento ya no copia a 60 Hz. Se limita a la tasa
  elegida (60/30/20), solo escribe las partes que cambiaron, agrupa todas las
  escrituras en un `BulkMoveTo` por tick y actualiza menos a los clones lejanos
  (LOD por distancia, configurable).
- Los clones llevan el **Humanoid apagado**, sin `Animator`, sin colisión, sin
  raycast, sin eventos de toque y con sombras opcionales: menos trabajo por
  personaje sin cambiar su aspecto.
- Nueva sección **Rendimiento** en la pestaña Clones con tasa del espejo,
  distancia de detalle, sombras, Humanoid y un botón **Ver coste actual**
  (clones, partes, CFrames/s y si el lote está activo).

### v12.6.1

- Corregido el error `table index is nil` en el espejo de clones: el jugador de
  origen no se guardaba al crear cada clon, así que la caché de inversas
  fallaba en cada tick.
- Efecto secundario arreglado: los clones vuelven a mostrar el nombre del
  jugador en la lista, se borran correctamente al liberar el seguimiento y se
  reconstruyen solos cuando el original respawnea.

### v12.7

- **Diseño capturado en los clones**: cada clon guarda el modelo que tenía el
  jugador al crearlo. Si el juego permite cambiar de personaje con su propio
  panel (por ejemplo 10 diseños y 7 cupos), el clon sigue mostrando el diseño
  viejo y aun así copia el movimiento del personaje nuevo.
- El emparejamiento de partes es por **rol de rig** (cabeza, torso, brazos,
  piernas) en vez de por ruta exacta, así que funciona aunque el jugador pase
  de R6 a R15, de R15 a R6 o a un modelo con otro orden de partes. Las piezas
  sin equivalente se mueven rígidas junto a su parte de apoyo.
- Toggle **Conservar diseño capturado** y botones para recapturar el diseño del
  clon seleccionado o de todos.
- **Cuerpo** acepta clones como objetivo: aparecen en la lista como
  `Clon 03 · Nombre` y se les aplica color, material, transparencia, HEX,
  presets y restaurar igual que a un jugador.

### v12.8

- **Cinematografico → Director: ir a un waypoint**: vuelve el salto individual
  que se habia perdido al simplificar la pestaña. Lista de waypoints, boton
  **🎯 Ir al waypoint seleccionado** y botones **◀ anterior / siguiente ▶**
  que recorren la ruta de uno en uno con ciclo.
- El salto no reproduce la ruta: detiene el Director si estaba activo, entra en
  camara libre y deja el encuadre exacto del waypoint para ajustarlo a mano
  (aplica FOV y roll cuando esos toggles estan activos).
- La lista se refresca al guardar, deshacer o limpiar waypoints, y se
  autocorrige cuando la seleccion ya no existe.

### v12.9

- **FOV y zoom con la rueda arreglados en camara libre** y auditados en los 17
  modos. El valor se aplica al instante (mitad del recorrido en el mismo frame)
  en vez de depender de que corra el suavizado, y la rueda se atiende antes del
  filtro de "evento procesado" de Roblox, que era lo que la anulaba.
- Elegir un modo en el selector **enciende de verdad** ese modo (antes solo
  cambiaba la etiqueta y `updateCamera` salia sin hacer nada).
- **Personalizada** y **Vertigo** conservan la rueda: mueve su FOV propio en vez
  de perderse al frame siguiente.
- Pestaña **Camaras → Lente**: nuevos controles *Zoom con la rueda* y
  *Grados por muesca* (1-10).

### v13

- **Nueva interfaz sobre WindUI** (MIT, `1.6.66` vendorizado en `src/lib/`):
  tema propio, barra lateral agrupada en 5 secciones (Camara, Escena,
  Personajes, Creacion, Sistema), **buscador integrado**, iconos Lucide en vez
  de emojis y **imagen de fondo** configurable (`rbxassetid://8741056068`).
- Las 16 pestañas y sus 527 controles **no cambiaron de codigo**: un adaptador
  (`ui/05_adapter.lua`) traduce la API anterior a WindUI.
- **Ajustes → Tema de UI** con cuatro temas (UCam Pro, Claro, Aqua, Amatista),
  **Imagen de fondo de la UI** y **Opacidad de la imagen** de 0% a 100%
  (sustituyen al "Modo compacto", que no aplicaba nada).
- **Boton flotante solo para moviles** para abrir la UI sin teclado.
- Los paneles por modo de **Camaras** y **Espectador** ahora se ocultan por
  `ElementFrame` en vez de escarbar el arbol de la GUI: ya no dependen de
  nombres internos de la libreria.
- La libreria se carga con version fija y copia local, asi que una actualizacion
  de la UI no puede romper el script a mitad de partida.
- Clean Shot oculta la UI por su propia API (`UCam.UI.setVisible`) y `Unload`
  destruye las cuatro ScreenGui de WindUI antes de recargar.

### v13.0.1

- Corregido el fallo que dejaba el script **sin interfaz** al arrancar
  (`[string "windui"]:15482: attempt to index nil with 'Value'`): el gradiente
  del tema propio se llamaba con punto en vez de dos puntos, así que la librería
  recibía los argumentos desplazados y no encontraba ni un punto de color.
- Instalar los temas ya no puede tumbar la ventana: un fallo de color o de
  gradiente se registra en el log y el tema cae a un color plano.
- Elegir un tema que no exista ya no viaja hasta `CreateWindow` como `nil`: se
  usa `Dark` y se avisa en la consola.
- El mensaje final del Loader muestra la versión real que se cargó.

### v13.1

- **Imagen de fondo arreglada**: el tema propio se instala en cuanto se pide
  (la configuracion se aplica antes de que exista la ventana, asi que antes se
  quedaba en `Dark`, con el panel opaco tapando la foto) y el fondo se aplica
  al abrir la ventana, no solo al tocar Ajustes. Opacidad por defecto 65 %.
- **Buscador sin tirones**: agrupa la busqueda mientras escribes en vez de
  reconstruir la lista de resultados en cada tecla (causa de los bajones de FPS).
- **Inicio** abre con un bloque de bienvenida: version, tecla `Delete`, como
  funciona la barra lateral y donde estan el tema y el fondo.

### v13.2

- **Arranque sin tirones**: las 16 pestañas ya no se rellenan de golpe. Se crean
  vacías y el contenido se construye la primera vez que abres cada una, así que
  el pico de ~7 s del arranque desaparece. El buscador integrado, en cambio, solo
  encuentra controles de pestañas que ya hayas abierto.
- **Fondo más presente**: opacidad por defecto al 85 % (las configuraciones
  guardadas con el 50 % se migran una sola vez) y panel al 50 % de transparencia
  en los cuatro temas, para que la imagen se vea detrás de los controles.
- El log de arranque imprime `UI lista en N ms` y el aspecto real aplicado
  (tema, transparencia del panel e imagen con su transparencia).

### v13.2.1

- **Pestañas vacías arregladas**: WindUI avisa del cambio de pestaña con su
  índice, no con el título, así que el constructor diferido nunca encontraba la
  pestaña abierta y todas salían con "This tab is Empty". Ahora se resuelve por
  índice (y por título como respaldo) y cada pestaña se rellena al abrirla.
- **Fondo al 85 %**: la migración anterior no se aplicaba a las configuraciones
  ya guardadas con la marca v2, así que seguían al 50 %.
- Nuevo campo **Ajustes → ID de la imagen de fondo**: acepta `123456`,
  `rbxassetid://123456` o una URL, para probar otra imagen sin editar código.

### v13.3

- **Fondo de la UI, por fin visible**: se pinta en una capa propia dentro del
  marco redondeado, por encima del fondo de la ventana y por debajo del panel.
  Los IDs de asset que se copian del catálogo suelen ser **Decals**, que en
  `ImageLabel` se quedan en blanco: si a los 2 s la imagen no ha cargado se
  cambia automáticamente a su miniatura (`rbxthumb://`), que sí resuelve el ID.
- **Sin tirón al abrir/cerrar con `Delete`**: la librería animaba el tamaño de
  toda la ventana (0,8–0,9 s), lo que recalculaba el layout completo en cada
  frame. Ahora el tamaño se aplica de golpe y solo quedan los fundidos.
- El arranque avisa en consola si el fondo no cargó como imagen directa.

### v13.3.1

- **Fondo con decals, resuelto**: ni la imagen directa ni `rbxthumb` cargaban en
  juego. Ahora, si la imagen no carga, se pide su miniatura a la API de Roblox,
  se descarga el PNG y se registra con `getcustomasset` (la misma vía que usa la
  librería para fondos por URL). Si el executor no expone esas funciones, se
  intenta `rbxthumb` como último recurso.
- El campo de ID de fondo espera a que termines de escribir antes de aplicar la
  imagen (antes lanzaba una descarga por tecla).

### v13.4

- **Fondo más visible**: la imagen va al 100 % de opacidad y el panel al 60 % de
  transparencia (40 % opaco) en los cuatro temas. Con una imagen oscura no hay
  nada que ver: eso pasaba con los decals de prueba, que son arte casi negro.
- Nuevo botón **Ajustes → Probar posición del fondo (3 s)**: pinta la capa de
  fondo en magenta. Si aparece, la capa está bien colocada y lo que falla es la
  imagen; si no aparece, el problema es de dibujado.
- El selector de tema ya no muestra `Dark` cuando en realidad se está aplicando
  `UCam Pro` (se guarda el nombre real del tema).

### v13.5

- **Compatibilidad con juegos que controlan la camara**: nuevo modulo
  `camera/72_compat.lua`, cargado despues de `70_camcore`.
- **Filtros respawn-safe**: el script de camara del juego destruye los
  `ColorCorrectionEffect` y apaga el `BlurEffect` en cada spawn. UCam vuelve a
  crear su efecto y reaplica el look tras ese barrido (0,25 s y 1,2 s), y otra
  vez si el juego borra un efecto propio de `Lighting`.
- **FOV handshake**: el FOV que impone el juego se adopta como base
  (`Saved.ServerFOV` y `DEFAULT_FOV`) en vez de forzar 70; "Restablecer FOV" y
  el respawn vuelven al encuadre real del juego. La lectura por
  `Remotes.DataUpdate` queda como opcion desactivada (`UseRemote`).
- **Arbitraje de camara**: si otro script escribe `CameraType` o `FieldOfView`
  mientras UCam manda, se avisaba una sola vez y `Ceder control` devuelve la
  camara al juego sin dejarla clavada en `Scriptable`. (El aviso automatico se
  retiro en v13.6: ver abajo.)
- **Abrir una pestaña ya no activa sus opciones**: WindUI ejecuta el `Callback`
  de cada control con su valor inicial al construirlo, asi que entrar en
  Iluminacion aplicaba solo un preset (y lo mismo con el modo de camara o el
  filtro). El adaptador descarta esos callbacks sinteticos hasta el frame
  siguiente; los clics y cambios reales siguen funcionando igual.
- El Loader apunta al tag `v13.5.0`.

### v13.6

- **Fin del aviso de compatibilidad repetido**: el script de camara del juego
  (`StarterCharacterScripts.cam`) escribe `CameraType = Scriptable` en cada
  frame y su CFrame antes que UCam. Eso se contaba como conflicto y hacia
  saltar el aviso cada 8 s al usar la camara libre, aunque nada estuviera
  roto. Ya no se avisa: el estado se consulta a mano en
  **Ajustes → Ver estado de compatibilidad**.
- La deteccion del script de camara usa la estructura real del juego
  (`StarterPlayer.StarterCharacterScripts.cam`) en vez de leer `Source`, que
  en partida no es legible y hacia que el informe dijera "no detectado".
- **Camara lenta local** (`visuals/25_slowmo.lua`): baja la velocidad de las
  animaciones de tu cliente con `Animator:AdjustSpeed`, sin tocar servidor,
  fisica ni `WalkSpeed`. Funciona con rigs `Humanoid` y `AnimationController`.
  Se aplica en `PreRender`, porque el `Animate` del juego reajusta la
  velocidad de caminar/correr en cada `Heartbeat` y en `Heartbeat` la escala
  se perdia. Controles en **Creator → Cámara lenta local**.
- **Exportar skin a Studio** (`actors/38_skinexport.lua`): copia el rig del
  jugador a `UniversalCamera/skins/*.rbxmx` con partes, mallas, huesos,
  joints y accesorios, excluyendo scripts. El nombre sale de los atributos
  `Character` y `Skin` del juego. Controles en **Creator → Skin a Studio**.
- El serializador cierra el `<Item>` de una clase no soportada antes de
  omitirla; antes dejaba el XML abierto y Studio rechazaba el archivo.
- `visuals/25_slowmo.lua` y `actors/38_skinexport.lua` entran al `ORDER`; el
  Loader apunta al tag `v13.6.0`.

### v13.6.1

- **La camara lenta sobrevive al `Animate` del juego**: ese script llama
  `AdjustSpeed` para walk/run en cada `Heartbeat`, asi que aplicar la escala
  ahi se veia como un parpadeo de un frame. Ahora se aplica en `PreRender`,
  que corre despues de los `Heartbeat` y antes de dibujar.
- El Loader apunta al tag `v13.6.1`.

### v13.6.2

- **Skin a Studio ya importa bien el rig**: el serializador escribia las
  propiedades con el nombre de la API y Studio las descartaba. `Size` va
  como `size` y `Shape` como `shape`; `MeshPart.MeshId` como `MeshContent`
  y `TextureID` como `TextureContent` (tipo `Content` con `<uri>`), igual en
  `SpecialMesh`, `Decal`, uniones (`Content`) y `SurfaceAppearance`. Sin
  `size` cada `MeshPart` se importaba con el tamano bruto de su malla: de
  ahi el modelo gigante y desfigurado.
- **Rig articulado**: `WeldConstraint` guarda sus referencias como
  `Part0Internal` y `Part1Internal`. Con `Part0`/`Part1` se importaba sin
  partes y el personaje se desarmaba. Los referents ahora son numericos,
  como los escribe Studio.
- Se dejo de escribir `Motor6D.Transform` y `Humanoid.Health`, que no se
  serializan en `.rbxmx`.
- **Diagnostico temporal** en **Creator → Skin a Studio → Diagnóstico de
  rig (temporal)**: guarda un JSON con el rig real del personaje en partida
  (tallas, mallas, joints, accesorios y atributos del juego) y lo copia al
  portapapeles si el executor lo permite.
- El Loader apunta al tag `v13.6.2`.

### v13.6.3

- **Diagnostico de rig mas completo**: cada parte registra ademas su
  `AssetId`, color, material y forma; las uniones creadas en partida (sin
  `AssetId`) se cuentan aparte porque su geometria no viaja en el `.rbxmx`.
- El JSON incluye `exportPreview`: simula el export con las mismas reglas
  que el archivo final (cuantas partes, joints y adjuntos entran, que clases
  se omiten). Asi se ve el resultado antes de abrir Studio.
- El aviso de exportar skin menciona cuantas uniones quedaron sin malla.
- El Loader apunta al tag `v13.6.3`.

### v13.6.4

- **Todas las pestañas quedan armadas al arrancar**: el contenido ya no se
  construye recién al abrir cada pestaña (ese primer clic pagaba el costo
  completo y parecía que había que cargar cada módulo a mano). Después de
  crear los cascarones, un precargador arma una pestaña por frame en segundo
  plano; abrir la ventana y recorrer cualquier pestaña es instantáneo.
- Si se abre una pestaña que todavía no llegó, se arma en ese momento y el
  precargador la salta, así que nunca se ve vacía.
- Sin cambios en cámara, filtros ni ningún otro módulo: solo cambia cuándo se
  construye la UI, no lo que hace.
- El Loader apunta al tag `v13.6.4`.

### v13.7

- **Replay local tipo `record` de L4D2** (`demo/92_recorder.lua`,
  `demo/94_player.lua`, `demo/96_file.lua`, `demo/98_takes.lua`): graba a los
  jugadores y a los props locales, los reproduce con un rig fantasma y permite
  filmar tomas de camara sobre esa reproduccion. El demo es de tu cliente:
  nadie mas lo ve y no se envia nada al servidor.
- **Que se graba**: la raiz de cada personaje (CFrame) y el `Transform` de cada
  `Motor6D`, mas posicion y rotacion de los props. No se guardan animaciones ni
  se reproduce logica del servidor: es una captura visual del movimiento.
- Formato binario `.ucamdemo` (`UCDM`, cabecera JSON y bloques `float32`
  little-endian) con tasa de muestreo configurable (20/30/60 Hz). En la misma
  sesion el fantasma es un clon exacto del personaje; al cargar un archivo se
  arma un rig proxy con las partes guardadas y los mismos joints, por si el
  juego ya no tiene ese diseño.
- **Pestaña 🎬 Replay** en **Creacion**: Grabar/Detener, duracion maxima,
  incluir jugadores y props, barra de tiempo, play/pausa/detener, marcadores,
  biblioteca de demos guardados (cargar, guardar como, borrar), exportar e
  importar base64 y lista de tomas.
- **Tomas**: cada toma guarda el recorrido de la camara libre (CFrame + FOV) y
  su ventana del demo. Se reproducen con la UI oculta (Clean Shot) y en
  secuencia, una detras de otra; al terminar se restauran camara, HUD y
  jugadores reales.
- Los demos se guardan en `UniversalCamera/<PlaceId>/demos` cuando el executor
  tiene filesystem; sin el, la grabacion y la reproduccion funcionan igual
  durante la sesion.
- **RageUI del juego**: cuando el HUD se oculta (camara libre, Clean Shot o
  secuencia de tomas) tambien se apaga `PlayerGui.RageUI`. Si el exe la crea o
  la vuelve a abrir mientras el HUD esta oculto, el vigilante la apaga para que
  no entre en las tomas, y la restaura al salir junto con el resto del HUD.
- El Loader apunta al tag `v13.7.0`.

### v13.8

- **Emotes locales por personaje** (`actors/37_emotes.lua`,
  `ui/tabs/emotes.lua`): el baile propio de Amy y Sonic se carga en el
  `Animator` de tu personaje y se reproduce **solo en tu cliente**. No usa
  remotes, no toca el servidor y los demás jugadores no lo ven.
- Un id por personaje, como en el juego: Amy `100087556277798`, Sonic
  `105029386873522`. El personaje se detecta por el atributo `Character`
  del modelo (el mismo que lee el `Animate` del juego), con el nombre del
  modelo como respaldo cuando coincide.
- Tecla configurable (`G` por defecto), auto-play al equipar el personaje,
  bucle, corte al moverte o saltar y prioridad `Action4` para que no pelee
  con walk/run del juego.
- Se limpia al morir, al cambiar de personaje y al salir de ronda. La
  pestaña está en **Personajes → 🕺 Emotes**.
- `Emotes` entra en el `SCHEMA` de persistencia (la tabla `Dances` no: es
  código).
- El Loader apunta al tag `v13.8.0`.

### v13.9

- **Bailes empaquetados, sin permisos de assets**: el clip no se descarga de
  Roblox. Viaja dentro de UCam como datos (`src/emotes/amy.lua`,
  `sonic.lua`, `knuckles.lua`), se reconstruye en tu cliente como
  `KeyframeSequence` y se registra con
  `KeyframeSequenceProvider:RegisterKeyframeSequence`. El hash resultante es
  el `AnimationId` del track, así que el baile funciona **en cualquier
  juego**, incluido uno cuyo dueño no puede (ni necesita) autorizar nada.
- Se sigue el permiso roto solo como respaldo: `Emotes.Source` permite
  elegir **Empaquetado (local)** o **AssetId (requiere permiso)** en la
  pestaña. Con `Pack` presente se intenta el empaquetado primero.
- Formato binario compacto (cabecera + poses + rotaciones/cantidades
  cuantizadas a 1/24 de grado, ~0.04° de error). Amy 49 poses y 301
  keyframes, Sonic 52x314, Knuckles 28x314; los tres a 30 fps y ~10 s.
- **Cobertura de rig verificada**: 49/49, 52/52 y 28/28 poses encuentran su
  `Motor6D` en los rigs reales del juego (el Animator empareja por el nombre
  del `Part1`).
- Cada baile se descarga solo cuando se usa y se cachea durante la sesion;
  la construccion se reparte en tandas de 24 keyframes para no congelar el
  cliente. `📦 Preparar todos los bailes` adelanta el primer uso.
- Amortiguadores nuevos en la pestaña: aviso de "Empaquetando…" al primer
  uso, **Origen** en `ℹ️ Ver estado` y recuento de bailes ya empaquetados.
- Pruebas headless del codec y del baile (`tests/run.sh`): round-trip de los
  tres packs reales, cache, fallos de descarga, prioridad, corte al andar,
  saltar y morir, y cambio de personaje por atributo.
- El Loader apunta al tag `v13.9.0`.

### v13.9.1

- **El canal `KeyframeSequence` estaba muerto**: `RegisterKeyframeSequence`
  solo funciona en Studio (`Usage error: RegisterKeyframeSequence can only be
  called in Studio`), así que en un juego publicado "Preparar todos los
  bailes" daba 0. Se sustituye por un driver propio, **sin asset, sin
  `Animator` y sin permiso que pedir**.
- Nuevo `emotes/01_driver.lua`: decodifica el pack y escribe el `CFrame` de
  cada pose en `Motor6D.Transform` cuadro a cuadro, desde `RenderStepped`.
  Es exactamente el mismo valor que escribe el motor de animación, medido
  contra la animación real.
- **El formato de pack no cambia**: el payload v1 ya guardaba el `CFrame`
  local por junta (rotación cuantizada a 1/24 de grado + desplazamiento). No
  hizo falta un v2.
- Durante el baile se desactiva el `LocalScript` `Animate` del personaje (es
  el que pelea con el baile escribiendo `C0`) y se reactiva al parar. Los
  `Transform` del baile vuelven a identidad; los que el baile no usa se
  dejan intactos.
- **Sin raíz**: la pose `HumanoidRootPart` del clip no tiene `Motor6D` con
  ese `Part1`, así que el personaje no viaja por el mapa. Nada de
  rubberband con el servidor.
- Verificado en el place real contra la animación del motor: 49/49
  articulaciones emparejadas en el rig de Amy, peor diferencia **0.0288°**
  de rotación y **0.032 studs** de posición (es cuantización del pack, no
  error del driver). Si un rig no tiene ninguna junta que escribir, el driver
  lo dice y no deja nada a medias.
- La prioridad `Action4` desaparece del control: en su lugar hay un slider
  de **Velocidad del baile** (0.25x–2x) y el bucle se cambian sobre la
  marcha. `ℹ️ Ver estado` ahora informa de articulaciones emparejadas, joints
  que faltan y si el `Animate` del juego está pausado.
- Pruebas headless: 29 (round-trip de los tres packs, muestreo, caché, 404,
  `Transform`/identidad, rig sin juntas, baile sin `Animator`, velocidad y
  bucle en caliente, corte al andar/saltar/morir y cambio de personaje).
- El Loader apunta al tag `v14.2.0`.

### v14

- **Animador rehecho**: la timeline de keyframes desaparece. La pestaña
  🎬 **Animador** ahora escanea el prop importado, lista las instancias
  `Animation` que trae dentro y las reproduce con el `Animator`: en bucle,
  con velocidad 0.1x–3x, prioridad elegible y **una animación distinta por
  prop** (o la misma en todos con el alcance `Todos`). También acepta un
  `rbxassetid://` pegado a mano para modelos que no traen ninguna.
- **Preparación del rig**: `props/45_props` ancla todas las partes al
  importar, y una parte anclada ignora los `Motor6D` (la animación no se
  ve). El Animador crea el `Animator` si el asset no lo trae, deja anclada
  solo la raíz y suelta las extremidades. `🦴 Volver a anclar el prop`
  restaura el estado anterior.
- **Permisos, sin silencios**: Roblox solo deja cargar animaciones del
  creador de la experiencia o animaciones libres; las demás cargan vacías.
  El módulo avisa cuando un track no reporta duración y `ℹ️ Ver estado`
  marca cuál es `(vacía: sin permiso)`.
- Nueva pestaña 🧍 **Modelo** (`props/47_modelswap.lua`): tu personaje se
  oculta **solo en tu cliente** y un prop importado sigue a tu
  `HumanoidRootPart` con una de sus animaciones en bucle. Caminas, saltas y
  giras como siempre: no se toca el `Humanoid` ni se envía nada al
  servidor. Ajusta altura, giro, escala y desplazamiento; al quitarlo tu
  cuerpo vuelve a la normalidad y el prop prestado sigue en 🪑 Props.
- Un vigía repasa el personaje una vez por segundo: si el juego añade
  accesorios o repinta transparencias, se vuelven a ocultar.
- `Unload()` quita el modelo vestido y suelta todos los tracks antes de
  destruir instancias.
- **Espectador arreglado**: Distancia, Altura y Suavizado ya valen para los
  nueve estilos (antes `Sobre hombro` tenía la distancia 4 y la altura 1.8
  escritas a mano y cuatro estilos ignoraban el Suavizado), el ratón mueve la
  cámara en todos ellos y `Sobre hombro` estrena lado y desplazamiento
  configurables. Cada estilo conserva su encuadre con un factor propio sobre
  los sliders, así que con los valores por defecto se ve igual que antes.
- El FOV personalizado se restaura en el acto al desactivarlo (se quedaba
  pegado hasta dejar de espectar), la rueda del ratón usa el mismo rango que
  el slider Distancia y el anti-clip respeta el punto de mira de cada estilo
  en vez de apuntar siempre al pecho del objetivo. En primera persona ya no
  se reconstruye el CFrame de la cabeza, que perdía la inclinación.
- La sacudida, el pulso de FOV, el zoom suave y la auto-exposición vivían al
  final de `updateCamera`, después del `return` del espectador: mientras
  espectabas no funcionaba ninguno. Ahora son `applyGlobalCameraEffects()` y
  la rama del espectador también la llama.
- Pruebas headless: 33 (escaneo y etiquetas, rig con raíz anclada y
  extremidades sueltas, loop independiente por prop, alcance `Todos`, ID
  manual, índice inexistente y vestir/restaurar el personaje).

### v14.1

- **AnimSaves**: las animaciones guardadas dentro del modelo (carpeta
  `AnimSaves` del Animation Editor) viajan sin `AnimationId`, y el escáner del
  Animador las descartaba justo por eso: modelos que sí traen bailes salían
  como si no trajeran ninguno. Ahora se listan con su nombre y se cargan sobre
  su propia instancia, sin fabricar una `Animation` vacía.
- **Re-vestido**: cambiar de modelo mientras llevas uno puesto importaba el
  prop nuevo y soltaba el viejo después; si ese paso fallaba, el prop quedaba
  tirado en el mundo y el vestido no se aplicaba. Ahora el modelo anterior se
  suelta primero y cada etapa (rig, escaneo, bucle) avisa por separado sin
  reventar el botón.
- **Objetivo elegible** en 🧍 Modelo: el reemplazo visual ya no es solo sobre
  ti, también sobre otro jugador (siempre solo en tu cliente). Si el objetivo
  se va del juego, el modelo se quita en vez de heredarse sobre ti.

### v14.1.1

- El aviso del Animador cuando un modelo no trae animaciones ahora incluye el
  recuento de hijos, cuántas instancias `Animation` hay dentro y si existe la
  carpeta `AnimSaves`: distingue un modelo sin bailes de un entorno que
  recorta esas animaciones al descargar el asset.
- El título de la ventana muestra la versión cargada (`UCam.VERSION`), para
  saber de un vistazo qué código está corriendo en el juego.

### v14.1.2

- El diagnóstico del Animador ahora recuenta por clase lo que sí llegó dentro
  de `AnimSaves` (`Animation x2`, `KeyframeSequence x1`…): distingue la carpeta
  vacía (las animaciones locales no salieron de Studio) de otros contenidos, y
  el aviso explica el muro de permisos y las dos vías que sí funcionan.
- El aviso de arranque y el print de consola decían siempre «v13» aunque
  corrieras v14: ahora usan la versión real cargada.

### v14.2.0

- El Animador reproduce las `KeyframeSequence` de `AnimSaves`: es lo que llega
  al cliente en vivo de los guardados locales del Animation Editor (el
  Animator no sabe reproducirlas). Se recorren sus keyframes cuadro a cuadro y
  sus poses se escriben en los Motor6D del rig, la misma vía que los packs de
  bailes de Emotes: sin asset, sin Animator y sin muro de permisos. Loop,
  velocidad y stop funcionan igual, y al parar cada junta vuelve a su
  Transform original.

### v14.3

- **Nueva pestaña 💧 Marca** (`props/48_watermark.lua`, `ui/tabs/marca.lua`):
  escribe un texto (por ejemplo `@brightside_ins`) y colócalo dentro del mapa
  como una marca de agua 3D. Igual que los props, **solo la ves tú**: se crea
  en tu cliente y no se envía nada al servidor.
- Dos modos: **Cartel** (`BillboardGui`, siempre mira a la cámara) y **Plano**
  (`SurfaceGui`, queda pintada sobre la pared o el suelo y gira con el mundo).
- Se mueve como un prop: **Mover con la cámara** (rueda = acercar/alejar),
  **Colocar donde miro** (se pega a la superficie y se orienta con su normal),
  **Apoyar en el suelo**, empuje por ejes, giro yaw/pitch/roll y duplicado.
- Personalización: 18 fuentes del motor, **tamaño de letra en studs**, color y
  transparencia del texto, **relieve 3D** (grosor y color), contorno con grosor
  real (`UIStroke`), color y transparencia del fondo, alineación y
  **Siempre visible**.
- El estilo se aplica a la marca seleccionada y pasa a ser el valor por
  defecto de las nuevas; **🎨 Aplicar este estilo a todas** lo replica.
- Estilo y marcas colocadas se guardan por juego (`_watermarks` en la config)
  y reaparecen solas al cargar.
- Valores por defecto pensados para los mapas del juego (escenas oscuras):
  blanco con contorno negro y siempre por encima de la geometría.

- El Loader apunta al tag `v14.3.0`.

### v14.3.1

- **El texto ya no sale diminuto**: el cartel se mide con
  `TextService:GetTextSize` y se dimensiona a lo que ocupa la frase, así que el
  nuevo slider **Tamaño del texto** es el alto real de la letra en studs
  (1–40; antes el texto se encogía para caber en un ancho fijo de 18 studs).
- **Relieve 3D**: el texto se dibuja con capas detrás de sí mismo (grosor en
  studs y color propio) para que tenga volumen y no parezca una calcomanía
  plana. `0` lo deja plano.
- Los sliders de ancho y alto desaparecen (el tamaño se deduce del texto) y el
  estilo del relieve se guarda con cada marca.
- El Loader apunta al tag `v14.3.1`.

### v14.3.2

- **El tamaño está donde se usa**: el slider de tamaño (1–30 studs) y los
  botones **＋ x2 / － /2** viven en la sección de creación, junto a los botones
  de colocar; antes quedaban al final de Personalización y parecía que la marca
  no se podía agrandar. El valor por defecto pasa a 5 studs.
- **Modo Plano nítido**: el `SurfaceGui` pasa de 64 a 128 px/stud y la letra se
  fija en píxeles del lienzo (`TextScaled` desactivado), así que el tamaño es
  exacto y no se ve pixelado al acercarse. En modo Cartel el texto lo sigue
  escalando el billboard, que se dibuja vectorial y no pixela.
- El estilo y el tamaño se aplican en el acto a la marca seleccionada y a las
  nuevas.
- El Loader apunta al tag `v14.3.2`.

### v14.3.3

- **La marca se queda donde la colocas**: colocar donde miras, apoyar en el
  suelo, empujar o girar sueltan el arrastre "Mover con la cámara". Antes el
  RenderStepped del arrastre devolvía la marca a delante de la cámara cada
  frame y parecía que te perseguía por todo el mapa. Colocar una marca nueva
  también suelta el arrastre de la anterior, y el toggle se apaga solo cuando
  el arrastre termina.
- **Tamaño de verdad pequeño**: el mínimo de letra baja de 2 studs a 0.1
  (slider 0.1–30 con paso de 0.1) y el valor por defecto pasa de 5 a 1 stud.
  Antes el botón /2 se topaba en 2 studs y la marca seguía siendo más alta
  que el personaje.
- El Loader apunta al tag `v14.3.3`.

### v14.3.4

- **Agrandar/achicar ya escala la letra, no solo la hitbox**: el motor
  rasteriza el texto sin RichText a un máximo de 100 px y `TextScaled` sobre
  lienzos grandes se topa ahí, así que la placa crecía con el slider pero la
  letra se quedaba diminuta. Ahora el lienzo se dimensiona para que la letra
  quepa en ~100 px y el `TextSize` se fija en píxeles exactos derivados de
  los studs: el tamaño es real y lineal en los dos modos.
- **Cartel sin BillboardGui**: la placa del modo Cartel gira cada frame para
  mirar a la cámara (mismo aspecto que antes) y se pinta con el mismo
  SurfaceGui exacto que Plano; el BillboardGui tenía el mismo tope de 100 px.
- El Loader apunta al tag `v14.3.4`.

### v14.4.0

- **Mundo blanco (siluetas)** en 🎬 Estudio: pinta todo el mapa de blanco y a
  los jugadores de negro, solo en tu cliente, para los edits de siluetas. El
  acabado es plano de verdad: material **Neon** (color puro, sin luz ni
  sombras) y luz ambiente blanca con los efectos del juego apagados. El
  pintado va por lotes cediendo el hilo cada 400 instancias para no congelar
  mapas grandes, y lo que entra por streaming se pinta al vuelo con
  `DescendantAdded`.
- **Fondo blanco infinito**: una caja blanca de 2048 studs (el máximo del
  motor por eje) colgada de `CurrentCamera` con la CFrame identidad, así
  siempre te rodea y tapa lo que quede más allá. La niebla no sirve para esto
  porque Roblox no aplica la niebla al cielo; por eso queda como slider
  opcional aparte (0 = apagada).
- **Ojos y cara**: `Conservar la cara (ojos)` deja los decals
  `face`/`cara`/`eye`/`ojo` de la cabeza y el `ColorMap` de las caras
  dinámicas (`FaceControls`), que es donde se dibujan los ojos. Limitación:
  las caras oscuras por defecto no se ven sobre negro; solo se aprecian las
  que tienen ojos claros.
- **Marcar estructuras**: con `Modo selección` activo, **clic izquierdo**
  marca en negro y **clic derecho** devuelve el aspecto normal. `Qué
  selecciona el clic` elige entre la parte, el primer modelo o el modelo
  raíz. Los marcados guardan su ruta (`Ciudad.Edificio`) y se reatan solos si
  el streaming destruye el objeto y lo vuelve a crear.
- **Qué no se toca**: props (`UCam_Prop_*`), marca de agua (`UCam_Marca*`),
  pantalla verde, cámara ni nada con nombre `UCam*`. Los clones
  (`UCam_Clone*`) sí se pintan de negro, con toggle propio. Las partes con
  `Transparency >= 1` (hitboxes y triggers) se dejan intactas para no revelar
  geometría que el mapa esconde a propósito.
- Al apagar el modo (o al hacer `Unload()`) cada propiedad vuelve a su valor
  original desde el snapshot. Los ajustes se guardan por juego; el modo
  activado y los marcados son de sesión.
- Pruebas: 5 nuevas en `tests/run.lua` (42 en total) y stubs ampliados con
  `Enum:GetEnumItems`, `DescendantAdded` y `Players.PlayerAdded`.
- El Loader apunta al tag `v14.4.0`.

### v14.4.1

- **Mundo blanco: partes que no se pintaban**. El `MaterialVariant` y la
  `TextureID` propia del `MeshPart` se dibujan por encima del Color/Material;
  ahora `paintPart` los vacía (con snapshot y restauración), así que pilares,
  banderines y demás geometría texturizada del mapa sí quedan blancos. Es por
  clase, no por nombre: vale para cualquier mapa.
- **Marcar estructuras: clic que no detectaba**. Los mapas están llenos de
  partes invisibles con `CanQuery=true` (hitboxes, triggers) que se comían el
  rayo. El raycast del picker ahora se relanza excluyendo cada golpe con
  `Transparency >= 1` (hasta 8 intentos) hasta dar con geometría visible.
- **Gráficos al máximo: brillo y blur**. Los `Atmosphere`/efectos que el juego
  mueve a Lighting o a la cámara al cambiar de mapa o de calidad gráfica se
  apagan al vuelo: nueva conexión `Lighting.DescendantAdded`, revisado
  periódico cada 1 s en `RenderStepped`, y cualquier `LightingEffect` (no solo
  la lista fija de antes) entra en la regla. Además `ExposureCompensation` se
  fija en 0 con la luz plana y vuelve a su valor al apagarla.
- **Ojos de los modelos del juego**. En rigs tipo Sonic/Knuckles los ojos son
  partes sueltas (`eye1`, `eye2`, `REye`/`LEye`) unidas a Head por Motor6D,
  con su propia malla y pupila. Con `Conservar la cara (ojos)` activo, toda
  parte llamada `eye`/`ojo`/`pupil` dentro de una silueta (y sus mallas y
  texturas hijas) se conserva intacta: cuerpo negro, ojos y pupilas normales.
- Pruebas: 6 nuevas aserciones y 1 prueba nueva en `tests/run.lua` (43 en
  total); stubs ampliados con las bases `LightingEffect` y `Atmosphere`.
- El Loader apunta al tag `v14.4.1`.

### v14.4.2

- **Mundo blanco: texturas cocidas**. Los `MeshPart` con la textura dentro
  del propio mesh (sin `SurfaceAppearance`) ignoran el `Color`; ahora se les
  inserta un `SurfaceAppearance` vacío (`UCam_FlatSA`) que gana sobre la
  textura cocida y deja pintar la parte. Se retira solo al restaurar. Era lo
  que hacía que trozos del mapa siguieran con su color original (o negruzcos
  si la textura era oscura).
- **Texturas y ropa ya no dependen de "Ocultar detalles"**: el `ColorMap` de
  los `SurfaceAppearance`, el `TextureId` de los `SpecialMesh` y las
  plantillas de ropa son la pintura de la parte, no un detalle, así que se
  vacían siempre. "Ocultar detalles" ahora solo gobierna decals, partículas
  y letreros.
- **Gris por defecto (#9b9b9b)**: el blanco pleno sobreexpone las tomas; el
  color del mundo ahora arranca en gris suave (cielo infinito y niebla
  incluidos) y los ajustes guardados en blanco puro se migran al cargar.
- **Croma en modo caja**: nuevo toggle `Modo caja (meterse adentro)` que
  convierte la pantalla en una caja centrada en tu personaje (Ancho × Alto ×
  Fondo). Las caras de un `Part` se ven por ambos lados, así que al entrar,
  el interior se ve del color croma en todas direcciones. `CanQuery=false`
  para que no estorbe al marcar estructuras.
- **Selector de color para el croma**: la pestaña Estudio usa el mismo
  `ColorPicker` del mundo blanco en vez de los tres sliders R/G/B (los
  preajustes y "Usar el color del cielo" siguen).
- Pruebas: 3 nuevas en `tests/run.lua` (45 en total) y stub con
  `CFrame.Angles`.
- El Loader apunta al tag `v14.4.2`.

### v14.5.0

- **La caja de croma ya se puede habitar de verdad**. El modo caja anterior era
  un único `Part` sólido: Roblox solo dibuja las caras frontales, así que al
  entrar con la cámara se veía el mapa (estabas mirando el reverso de las
  caras). Ahora la caja se arma con **12 paneles finos**: 6 paredes y cada una
  con una cara hacia adentro y otra hacia afuera. El interior se ve del color
  elegido en todas direcciones, **incluidos piso y techo**, y el exterior
  también sigue siendo croma.
- **Seguir al personaje** (nuevo, activado por defecto): la caja se mueve
  contigo para que no te quedes fuera al caminar. Se puede apagar para grabar
  una zona fija.
- **Interfaz de Estudio más clara**: selector **Panel plano / Caja 360°**, sin
  el toggle y el slider de fondo duplicados; **Aplicar tamaño rápido** con
  presets (Pequeña, Mediana, Grande, Muy grande, 9:16 y 1:1); Ancho y Alto
  hasta 500/300 st con descripciones; Fondo separado y explicado; la
  transparencia ya no se llama "opacidad" al revés; y un botón **¿No ves la
  pantalla?** con las comprobaciones básicas.
- Pruebas: la prueba de la caja ahora comprueba las 12 caras (6 hacia adentro
  y 6 hacia afuera, en los tres ejes) y se añadió una prueba del seguimiento
  (46 en total).
- El Loader apunta al tag `v14.5.0`.

### v14.5.1

- **El mapa ya no se cuela dentro de la caja**. Las paredes tapaban el fondo,
  pero un edificio, una columna o un prop que quedara dentro se seguía viendo
  y arruinaba el croma. Nuevo toggle **Ocultar el mapa dentro de la caja**
  (activado por defecto): oculta solo en tu cliente las partes que caen dentro,
  junto con sus carteles, partículas y luces de letrero. Los jugadores y los
  clones de UCam se conservan visibles.
- Se usa `LocalTransparencyModifier` en vez de `Transparency`, así que no
  choca con el mundo blanco ni con los scripts del juego. Al apagar la caja o
  cambiar a panel, cada instancia recupera su valor original.
- La ocultación se actualiza al caminar (cada 8 st) para que la caja siga
  limpiando el mapa nuevo que va descubriendo.
- Pruebas: nueva prueba de ocultación/restauración del mapa y de que los
  jugadores siguen visibles (47 en total).
- El Loader apunta al tag `v14.5.1`.

### v14.16

- **Varios emotes por personaje**: `Dances[personaje].Emotes` es una lista
  ordenada de `{ Name, Pack, AnimationId }`. Sonic estrena **Jamal Brazil
  Groove** (`src/emotes/sonicjamal.lua`: 15 juntas adaptadas del emote real
  `83796130837213`, 162 cuadros a 30 fps) y conserva **Sonic Dance**. El
  primero es el que responde a la tecla; `E.Choice[personaje]` recuerda el
  elegido en **Personajes → 🕺 Emotes → Emote por personaje**.
- **El emote va donde tú quieras**: el desplegable **Bailar en** lista tu
  personaje, los demás jugadores y los **clones** de la pestaña Clones
  (`E.TargetClone`). Así puedes dejar un Sonic clonado quieto, cambiarte de
  personaje y ponerle el Jamal o el Sonic Dance a ese clon sin tocar el tuyo.
- El baile del clon se escribe en su `Motor6D.Transform` solo en tu cliente:
  no depende de que el original siga en la partida ni de su modelo actual.
- Pruebas: pack del Jamal (15 juntas × 162 cuadros), selector de emotes y
  pruebas del repo en 58 (los dos fallos que quedan son anteriores: falta
  `src/emotes/metalsonic.lua` y uno de White World).

### v14.17

- **El Jamal ya mueve brazos y piernas**: el pack conserva los nombres de
  junta del emote original (`Left Arm`, `Cylinder.032`) y el rig de Sonic
  nombra sus `Motor6D` por la pieza que mueven (`LArm1`, `LArm3`). El driver
  solo emparejaba por nombre exacto, así que 8 de las 15 juntas no se
  encontraban y solo bailaban torso, cabeza, manos y pies. Ahora busca por
  nombre exacto, por nombre sin espacios ni signos y por una tabla de alias
  entre ambos estilos (`emotes/01_driver.lua`).
- **Cambiar de emote ya cambia el baile**: el codec guardaba el clip por
  personaje, así que al elegir Sonic Dance devolvía el clip del Jamal y
  seguía bailando el anterior. Ahora la caché va por archivo del pack
  (`emotes/00_codec.lua`).
- Pruebas nuevas: el pack del Jamal engancha 15/15 juntas en un rig con los
  nombres de pieza, y dos emotes del mismo personaje conservan clips
  distintos.

### v14.18

- **Sin notificaciones "Marca" al cargar**: la UI disparaba el callback inicial
  de cada control al crearlo. Los toggles de la pestaña Marca aplicaban su
  estilo sin marca seleccionada y avisaban "Selecciona o coloca una marca
  primero.". Ahora los callbacks iniciales esperan a que el control esté
  creado (`ui/05_adapter.lua`).
- **Arranca limpio**: la persistencia entre sesiones viene apagada
  (`UCam.Persistence = { AutoLoad = false, AutoSave = false }` en
  `core/00_config.lua`). Ya no se lee `UniversalCamera/<PlaceId>/config_v8.json`
  al iniciar ni se guarda solo en cada cambio. La API manual
  (`saveConfig`/`loadConfig`/export/import) sigue disponible si se activa.
- **Zoom con la rueda apagado por defecto**: `WheelZoom = false` en
  `core/00_config.lua`; se activa en **Cámaras → Lente**.
- **Estabilidad**: se liberan conexiones que antes quedaban colgadas
  (`Props Animador`, `Modelo`, `Cuerpo`, `Diversión`, `Rendimiento` y el hook
  de `CharacterAdded` de `Mundo blanco`).
- Pruebas nuevas: el zoom con la rueda y la persistencia automática vienen
  apagados, y no se restaura la configuración de una sesión anterior.

### v14.19

- **Moño anclado a la cabeza real en Kolossos**: en el rig de Kolossos el hueso
  `Head` se queda en la pose inicial; la cabeza visible se mueve con los
  `Motor6D` de sus piezas. El moño se anclaba al hueso y se quedaba atrás al
  moverse o al inclinarse la cabeza. Ahora se ancla a la pieza visible de la
  cabeza (la parte `Head` si existe; si no, la pieza del cráneo más cercana al
  hueso `Head`, que en Kolossos es `Sphere.013`). El ancla se lee cada frame,
  así que el moño acompaña el movimiento y la inclinación de la cabeza. El
  hueso `Head` queda como respaldo para rigs deformados por huesos.
- **Its Dynamite para más personajes**: packs empaquetados de Its Dynamite para
  Amy, Sonic, Knuckles, Cream, Blaze, 2011X, Kolossos, Fletway, Tails, Silver,
  Tripware y Eggman (`src/emotes/*dynamite.lua`). El driver empareja juntas
  también por el par `Part0>Part1` (`emotes/01_driver.lua`).

### v14.20

- **Moño: pieza de anclaje seleccionable**: en **Cuerpo → Moño** hay un
  desplegable «Pieza donde se ancla el moño» con todas las piezas del modelo
  del jugador elegido (por ejemplo `Sphere.013`, `Sphere.012`, `Sphere.007` en
  Kolossos). El moño se apoya en la cara de arriba de esa pieza y la sigue con
  su `CFrame`, así que se mueve igual que la pieza elegida. «Automático
  (cráneo)» mantiene la elección automática. El botón «Cargar piezas del
  modelo» actualiza la lista.
- **Ajustes del moño**: «Tamaño del moño» ampliado (0.2 a 4) y tres sliders
  nuevos (subir/bajar, izquierda/derecha, atrás/adelante, de -6 a 6 studs)
  para colocarlo con precisión sobre la pieza ancla.
- **Altura automática corregida**: el anclaje automático usa solo el tamaño de
  la pieza de la cabeza (el cráneo), sin contar el pelo alto ni las puntas,
  que antes dejaban el moño flotando encima de la cabeza.

### v14.21

- **El moño sigue las animaciones del juego**: el moño se anclaba a
  `Player.Character`, pero el modelo visible que se anima en varios juegos
  vive en `Workspace.Players.<Nombre>`. Por eso el moño se quedaba quieto
  aunque el personaje se moviera en idle, al caminar o atacar. Ahora el moño
  usa el rig visible de `Workspace.Players` (con `Motor6D`) y, si no existe,
  `Player.Character`. La lista de piezas también sale de ese mismo rig.
- **Lectura en `PreRender`**: el moño lee el `CFrame` de la pieza ancla
  después de la animación y la física, en el mismo cuadro que se dibuja.
  Antes lo hacía en `RenderStepped`, un cuadro antes.
- El moño descargado se oculta cuando el rig del jugador no está presente
  (por ejemplo al cambiar de personaje) y vuelve a aparecer solo.

> Version estable: `v14.21`.
>
> Novedades v11: pestaña 🪑 Props (spawn por ID, mover con cámara, rotar,
> escalar, snap al suelo, colisión y persistencia), eliminación de opciones
> muertas (i18n, FunV6, MotionBlur, duplicados) y autosave real.

## Uso

Pega el contenido de `Loader.lua` en el entorno de ejecucion. El Loader
descarga las partes de `src/` desde GitHub raw y usa jsDelivr como fallback.
La version publicada apunta al tag `v14.21`.

Para probar una rama de desarrollo, cambia temporalmente:

```lua
local VERSION = "main"
```

Para una ejecucion reproducible, conserva un tag:

```lua
local VERSION = "v14.21"
```

## Interfaz (v13)

- `Delete` abre/cierra la ventana. En movil aparece un **boton flotante**
  ("Universal Camera") porque no hay teclado.
- La barra lateral agrupa las pestañas en **Camara / Escena / Personajes /
  Creacion / Sistema** y el **buscador** filtra controles de todas ellas.
- **Ajustes → Tema de UI**: UCam Pro, Claro, Aqua y Amatista.
- **Ajustes → Imagen de fondo de la UI** (on/off) y **Opacidad de la imagen**
  (0%-100%) controlan el fondo `rbxassetid://8741056068`.
- Los controles conservan los nombres y valores de v12: la configuracion
  guardada se sigue cargando igual, y los plugins que usan
  `Window:CreateTab` siguen funcionando.

## Props locales (v11)

1. Abre la pestaña **🪑 Props**, pega el ID del asset (mesh/modelo) y colocalo.
2. Todo se crea en tu cliente: **nadie mas lo ve** y no se envia al servidor.
3. Muevelo con **Mover con camara** (rueda = acercar/alejar), **Colocar donde
   miro** (raycast) o **Apoyar en el suelo**.
4. Empuja por ejes, rota en yaw/pitch/roll, escala 0.1x–20x, duplica y activa
   colision si lo necesitas.
5. Los props se guardan en tu config por juego y **reaparecen solos** la
   proxima sesion. `Eliminar TODOS` los borra y tambien limpia el guardado.

## Animador de props (v14)

1. Coloca el modelo en **🪑 Props** y selecciónalo en **🎬 Animador**.
2. Pulsa **🔍 Buscar animaciones del prop**: aparecen las que trae dentro
   (idle, caminar, baile…). Si el asset solo es un mesh, no habrá ninguna.
3. Elige una en el desplegable **Animación**, activa **Loop** y pulsa
   **▶ Reproducir animación** (o la tecla `P`).
4. Con `Aplicar a = Todos` la misma animación se reparte por todos los props;
   con `Prop seleccionado` cada prop guarda la suya, así puedes montar una
   escena con varios personajes animados a la vez.
5. **Velocidad** (0.1x–3x), **Prioridad** y **Loop** se cambian sobre la
   marcha. **⏹ Detener** corta todos los tracks.
6. Si el modelo no trae animaciones, pega un ID en **Animación por ID** y
   reprodúcelo sobre el prop seleccionado.
7. **ℹ️ Ver estado** dice por prop cuántas animaciones tiene, cuántas juntas,
   si suena alguna y si cargó vacía por permisos. **🦴 Volver a anclar el
   prop** lo deja como estaba antes de animarlo.

> Roblox solo permite cargar animaciones del creador de la experiencia o
> animaciones libres. Las demás cargan vacías y no se mueven: no es un fallo
> del módulo, y el aviso te dice cuál es.

## Modelo local (v14)

1. Trae el modelo en **🪑 Props** (o pega su ID directamente en **🧍 Modelo**).
2. Pulsa **👕 Vestir mi personaje**: tu cuerpo se oculta **solo en tu cliente**
   y el modelo pasa a seguir tus pasos.
3. **🔍 Buscar animaciones del modelo**, elige una y **▶ Poner en bucle**.
4. Ajusta **Altura**, **Giro**, **Escala**, **Adelante/atrás** e
   **Izquierda/derecha** hasta que encaje con tu personaje.
5. **Ocultar mi cuerpo** se puede desactivar para ver los dos a la vez mientras
   colocas el modelo. **↩️ Quitar y restaurar mi cuerpo** lo devuelve todo a la
   normalidad (y el prop prestado sigue en 🪑 Props).
6. Si respawneas, el modelo se vuelve a colocar y tu personaje nuevo se oculta
   solo. Mientras lo llevas puesto no uses *Mover con la cámara* sobre ese mismo
   prop: las dos cosas pelean por su posición.

## Marca de agua (v14.3)

1. Abre **💧 Marca** (Creación), escribe el texto (por ejemplo
   `@brightside_ins`) y pulsa **✨ Colocar frente a la cámara** o
   **🎯 Colocar donde miro**.
2. **Cartel** siempre mira a la cámara; **Plano** queda pegada a la superficie
   donde miras (pared, valla, suelo).
3. Muévela como un prop: **Mover con la cámara** (rueda = acercar/alejar),
   **Colocar donde miro**, **Apoyar en el suelo**, empuje por ejes y giro.
4. Personaliza fuente, ancho/alto, color, transparencia, contorno, fondo,
   alineación y si se ve por encima de la geometría.
5. **⧉ Duplicar** para firmar varias zonas y **🧹 Eliminar TODAS** para
   limpiar (también borra lo guardado).

La marca vive en tu cliente: los demás jugadores no la ven y nada se envía al
servidor. Se guarda por juego y reaparece la próxima sesión.

## Mundo blanco (v14.4)

1. Abre **🎬 Estudio** (Creación) y activa **Activar mundo blanco**: todo el
   mapa se pinta de blanco plano y los personajes quedan como siluetas negras.
   El aviso te dice cuántas instancias se pintaron; en mapas grandes tarda unos
   segundos porque el repintado va por lotes para no congelar el cliente.
2. Ajusta el acabado: **Conservar la cara (ojos)**, **Ocultar detalles**
   (texturas, partículas, carteles), **Luz plana y efectos del juego apagados**,
   **Ocultar nombres y barras de vida** y **Fondo blanco infinito**. Los dos
   selectores de color cambian el blanco del mapa y el negro de las siluetas, y
   los toggles **Mi personaje / Otros jugadores / Clones de UCam en negro**
   deciden quién se convierte en silueta.
3. Para que una estructura se vea en la cinemática, activa **Modo selección
   (clic en el mapa)** y haz **clic izquierdo** sobre ella (queda negra) o
   **clic derecho** (vuelve a su aspecto normal). Una caja de selección te
   muestra qué vas a marcar antes de hacer clic. **Qué selecciona el clic**
   decide el alcance: la parte suelta, el primer modelo o el modelo raíz.
4. La lista **Marcados** recoge lo marcado; desde ahí puedes quitar el marcado
   seleccionado, quitarlos todos, **🔄 Repintar el mapa** (si el juego cambió
   colores o el streaming cargó otra zona) o **📊 Estado del pintado**.
5. Al desactivar el modo, el mapa vuelve a su aspecto original. Todo es local:
   los demás jugadores no ven nada y no se envía nada al servidor.

> Los props, la marca de agua y la pantalla verde no se pintan, así puedes
> firmar la toma. Las partes invisibles del juego (hitboxes, triggers) tampoco:
> volverlas blancas revelaría geometría que el mapa esconde a propósito.

## Clones locales (v12.7)

1. Abre la pestaña **👥 Clones** y elige a quien clonar (tu o cualquier jugador).
2. Ajusta cantidad, formacion y separacion, y pulsa **Clonar jugador**.
   El tope por partida (por ejemplo 8 jugadores) no aplica: los clones son
   locales, **nadie mas los ve** y no se envían al servidor.
3. **Seguir movimiento** copia caminar, saltar y emotes desplazando el clon
   igual que el original. **Fijar en el sitio** reproduce la pose pero deja
   al clon quieto donde lo pusiste.
4. Activa **Colocar con clic en el mapa**, selecciona un clon en la lista y
   haz clic sobre el suelo para moverlo ahi. Tambien puedes usar
   **Colocar donde miro**, **Apoyar en el suelo** y girar ±15°.
5. Si el jugador original respawnea, sus clones se reconstruyen solos en la
   misma posicion. `Eliminar TODOS` los borra de tu cliente.
6. **Diseño capturado**: con `Conservar diseño capturado` activo, el clon
   mantiene el modelo con el que se creó aunque el jugador cambie de personaje
   en el panel del juego, y sigue copiando su movimiento. Los clones también
   se pintan desde la pestaña **Cuerpo** (`Clon 03 · Nombre`).
7. Con muchos clones, abre **Rendimiento**: baja la tasa del espejo a 20/s,
   reduce la distancia de detalle, desactiva sombras y pulsa **Ver coste
   actual** para ver cuantas partes se estan moviendo realmente. El coste que
   queda es de dibujado: cada clon sigue siendo un personaje completo.

## Replay y tomas (v13.7)

1. Abre **🎬 Replay** (Creacion), elige tasa y duracion maxima, y pulsa
   **Grabar**. Se graban tu personaje, los demas jugadores y los props locales
   mientras el demo corre en tu cliente.
2. Al detener, el demo queda cargado: usa la barra de tiempo o **Play** para
   verlo. Los jugadores vivos se ocultan y en su lugar aparecen fantasmas; los
   props se mueven con la misma pista.
3. Para una toma, busca el momento, mueve la camara libre al encuadre inicial y
   pulsa **Grabar toma**. La camara se graba desde ahi durante la duracion de
   la toma; repite en otros momentos para tener varias tomas del mismo demo.
4. **Reproducir secuencia** encadena todas las tomas con la UI oculta. Al
   terminar vuelven la camara, el HUD y los jugadores reales.
5. **Guardar como** escribe el `.ucamdemo` en
   `UniversalCamera/<PlaceId>/demos`; **Biblioteca** lo vuelve a cargar en otra
   sesion. **Exportar base64** sirve para compartirlo por texto.

Limites: el replay es una captura visual (no reproduce fisica, daño ni
eventos), los avatares de otra sesion usan un rig proxy si el diseño ya no
existe, y el archivo crece aproximadamente **1 MB por minuto y actor** a 30 Hz
(la exportacion base64 ocupa cerca de un tercio mas).

## Estructura del workspace

```text
Universal Camera/
├── Loader.lua                  # unico script que se pega en el juego
├── README.md
├── LICENSE.md
└── src/
    ├── lib/
    │   ├── 00_windui.lua        # carga de WindUI (copia local + fallbacks)
    │   └── windui.lua           # libreria vendorizada 1.6.66 (MIT)
    ├── core/
    │   ├── 00_config.lua       # namespace, servicios y estado base
    │   ├── 05_persistence.lua  # guardado, carga, export e import
    │   ├── 10_utils.lua         # helpers y cleanup transversal
    │   └── 90_init.lua          # persistencia, UI y Unload final
    ├── visuals/
    │   ├── 20_filters.lua       # filtros y postprocesado
    │   ├── 25_slowmo.lua        # camara lenta local de animaciones
    │   └── 26_whiteworld.lua    # mundo blanco y siluetas negras (v14.4)
    ├── actors/
    │   ├── 30_fun.lua           # diversion, escala y efectos locales
    │   ├── 32_bodycolor.lua     # colores y materiales
    │   ├── 36_clones.lua        # clones locales, espejo optimizado y diseño (v12.7)
    │   └── 37_emotes.lua        # baile local por personaje (v13.8)
    ├── emotes/
    │   ├── 00_codec.lua         # base64 → clip en memoria (v13.9)
    │   ├── 01_driver.lua        # escribe el clip en Motor6D.Transform (v13.9.1)
    │   ├── amy.lua              # pack del baile de Amy (datos, no en el ORDER)
    │   ├── sonic.lua            # pack del baile de Sonic
    │   └── knuckles.lua         # pack del baile de Knuckles
    ├── camera/
    │   ├── 50_spectate.lua      # espectador
    │   ├── 60_director.lua      # waypoints y director
    │   └── 70_camcore.lua       # nucleo de camara y render loop
    ├── props/
    │   ├── 45_props.lua         # props locales por ID de asset (v11)
    │   ├── 46_propsanim.lua     # animaciones del modelo con Animator (v14)
    │   ├── 47_modelswap.lua     # vístete con un prop, solo en tu cliente (v14)
    │   └── 48_watermark.lua     # marca de agua en texto (v14.3)
    ├── demo/
    │   ├── 92_recorder.lua      # grabacion de actores y props (v13.7)
    │   ├── 94_player.lua        # fantasmas y reproduccion (v13.7)
    │   ├── 96_file.lua          # .ucamdemo, biblioteca y base64 (v13.7)
    │   └── 98_takes.lua         # tomas de camara y secuencia (v13.7)
    ├── runtime/
    │   ├── 85_performance.lua  # diagnostico de frame budget
    │   ├── 88_v9extras.lua      # eventos, gamepad y escenas
    │   └── 89_v10extras.lua     # captura, guias y recovery
    ├── extensions/
    │   └── 85_plugins.lua       # API y carga de plugins
    └── ui/
        ├── 05_adapter.lua        # adaptador a WindUI (API estilo Rayfield)
        ├── 00_registry.lua      # registro de builders y tabs de plugins
        ├── 90_builder.lua        # ventana, tabs y autosave
        └── tabs/                 # un builder por pestaña (replay, modelo…)
```

## Orden de carga

El orden canonico esta en `Loader.lua`. Las carpetas organizan la propiedad
de cada dominio, pero no sustituyen el orden de dependencias de Luau:

```text
core/00_config → lib (WindUI) → ui/05_adapter → core (resto)
     → visuals → actors → props → camera → runtime/extensions
     → ui/00_registry → ui/tabs → ui/90_builder → core/90_init
```

Cada modulo puede usar APIs publicas de modulos anteriores y debe exponer
solo lo que otros modulos necesitan bajo `UCam`.

## Reglas para futuras features

1. Coloca la logica en el dominio que la posee.
2. Crea el estado inicial en `core/00_config.lua` o en su estado de dominio.
3. Publica una API pequena en `UCam`.
4. Registra conexiones con `UCam.trackConnection` e instancias con
   `UCam.trackInstance`.
5. Anade serializacion en `core/05_persistence.lua` si debe sobrevivir.
6. Anade controles en `ui/tabs/`, sin poner logica de runtime en la UI.
7. Anade el archivo al `ORDER` del Loader en su posicion correcta.
8. Prueba activacion, desactivacion, respawn, recarga y `Unload()`.

Los helpers privados deben permanecer como `local function`. Los loops por
frame deben tener un unico propietario y un objetivo medible.

## Plugins

Los plugins pueden registrar una pestaña mediante:

```lua
UCam.registerTabBuilder("mi_tab", function(Window)
    local Tab = Window:CreateTab("Mi tab", "star")
    -- controles del plugin
end)
```

La API se registra en `ui/00_registry.lua` antes de cargar
`extensions/85_plugins.lua`. Las pestañas se construyen en
`ui/90_builder.lua`.

## Versiones anteriores

Los tags historicos permanecen disponibles en Git:

- `v10.5`: estructura por dominios + Creator tools.
- `v10.0.1`: ultima estructura anterior.
- `v9.0.0`: version V9.
- `v6.0.0`: primera modularizacion.

## Licencia y creditos

- Script original: Cocoa Feliz.
- UI: [WindUI](https://github.com/Footagesus/WindUI) 1.6.66 de Footagesus,
  licencia MIT. Copia vendorizada en `src/lib/windui.lua`; no se modifica.
