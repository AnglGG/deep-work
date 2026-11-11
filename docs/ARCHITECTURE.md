# Arquitectura vigente

Producto local macOS 14+: `native-entry/main.swift` → DesktopComposition → NativeApp.
AppKit representa la interfaz; WebKit solo aloja el IFrame YouTube de SoundAdapter.
No hay servidor ni web de producto en el paquete.

## Localizar responsabilidades

| Área física | Unidades Swift conservadas | Estado y contrato |
|---|---|---|
| `native-swift/Sound/{Domain,Adapter,UI}` | SoundDomain, SoundAdapter, SoundUI | Preferencias/cola, motores externos y presentación respectivamente |
| `native-swift/Calendar/{Domain,Adapter,UI}` | CalendarDomain, CalendarAdapter, CalendarUI | Planes/sincronización, EventKit o Google Calendar API (si existe `~/.config/deep-work/google-oauth-client.json`; token en el llavero) y presentación |
| `native-swift/Tasks/{Domain,Adapter}` | TasksDomain, TasksAdapter | Caché local de tareas y escritura bidireccional con Todoist y Notion (versión antes de escribir, deshacer); secretos en el llavero |
| `native-swift/Activity/{Domain,Adapter}` | ActivityDomain, ActivityAdapter | Uso del Mac por app (archivos locales por día, 90 días, sin títulos), lectura solo lectura del uso del iPhone en Biome y atribución a sesiones/bloques |
| `native-swift/Assistant/{Domain,Adapter}` | AssistantDomain, AssistantAdapter | Contexto por flujo, propuestas validadas (la IA solo propone) y CLI local de Claude Code aislado, sin herramientas ni MCP |
| `native-swift/{Tasks,Assistant}/UI`, `Planner/UI` | TasksUI, AssistantUI, PlannerUI | Columna de tareas, panel de IA con propuestas y planificador Día/3 días/Semana; solo presentación |
| `native-swift/Routines/Domain` | RoutinesDomain | Rutinas, hechas y rachas |
| `native-swift/Capture/{Domain,UI}` | CaptureDomain, CaptureUI | Interpretación de ⌘K/⌥Espacio y panel de captura con su atajo global |
| `native-swift/MCP/Adapter` | DeepWorkMCP | Servidor MCP local (127.0.0.1:52731): leer el día y proponer; token en un archivo 0600 |
| `native-swift/Session/{Domain,UI}` | Sessions, SessionUI | Ciclo/segmentos y presentación/preparación |
| `native-swift/History/{UI,Progress}` | HistoryUI, Progress | Vista y agregación; persistencia en Sessions/Infrastructure |
| `native-swift/Shell` | AppShell | Navegación, pulso, menú, estado y notch; no posee registros |
| `native-swift/Composition/{Session,Application,Desktop}` | Composition, NativeApp, DesktopComposition | Efectos ordenados, documento único y conexiones de producción |
| `native-swift/Shared/{Contracts,Infrastructure}` | Contracts, Infrastructure | Valores/capacidades comunes y documento persistido transaccional |
| `native-swift/Shared/Motion` | MotionSystem | Resortes y política de movimiento de presentación. Solo guarda un registro transitorio de presentación (referencias débiles a animaciones, imágenes de salida y relojes en curso) y una política global que solo inyectan las pruebas; ningún estado de dominio. Shell, SessionUI e HistoryUI lo importan desde `interfaces/Motion.swift` |

Las agrupaciones físicas no fusionan bibliotecas. `module.json` conserva nombres,
dependencias, dueño, estado, consumidores y suites; `scripts/swift_registry.py`
descubre manifests anidados. Cada unidad conserva `apis/domain_to_domain`,
`interfaces`, implementación y `tests`. No se permiten módulos solapados, imports
no declarados, imports entre dominios fuera de interfaces (excepto composición),
ni acceso de producción a internals. Swift mantiene internals privados por biblioteca.
Se aplican los criterios de ingeniería de T3: responsabilidades claras y pruebas
del comportamiento, sin límite de líneas, función única por archivo ni espejos
obligatorios. Los contratos e imports reales se conservan; esta retirada no exige
reorganizar el árbol ni renombrar APIs que ya tienen consumidores.

`tests.dependencies` enlaza proveedores exclusivos del harness y no crea aristas
de producción. Los tests que usan internals de Sessions viven en
`Session/Domain/tests/persistence`; los de interacción de SessionUI en
`Session/UI/tests/features`. Las fachadas HistoryPersistence y SessionFeatures, fuera del grafo de producto
y sin consumidores salvo tests, se retiraron; exportación y preparación conservan
pruebas contra sus capacidades reales sin wrappers de ejemplo. Integración compuesta pertenece a
Composition, NativeApp y DesktopComposition; los manifiestos son la fuente ejecutable.

## Persistencia y orden

NativeApp abre un CompatibleDocument y crea un SessionsAPI. Progress exporta desde
el mismo store. Sessions conserva transacciones/rollback, segmentos, checkpoints y
cierre. Infrastructure confirma registros y recibos de efectos en una transacción.
Sessions publica `recordsRevision`, una identidad nueva al modificar o restaurar
registros cerrados. AppShell conserva los totales derivados por revisión, día,
calendario e identidad activa; el tiempo de la sesión activa se calcula en cada
refresco. Los lectores sin revisión recalculan. No hay segundo dueño de registros
ni cambios en persistencia; edición, borrado, deshacer y rollback invalidan el caché.
El drainer serial sigue reconcileHistoryMutation → ACK del mismo ID → synchronize;
Calendar.beforeSynchronization impide saltarse ese orden. Journals/outbox durables
reproducen efectos tras crash sin duplicar registros.

SessionConfigurationStorage solo cambia minutes/mode/kind y conserva cambios de
otros escritores. Registros tipados intactos mantienen su JSON original. Calendario
solo escribe sus metadatos y compensaciones; preparación revalida y guarda el plan
con el inicio atómicamente. Edición de tramos valida versión y conserva undo.

AppShell posee Timer/pulse; Sessions.tick posee checkpoint/cierre. SessionScreen
solo refresca presentación en el pulso compuesto. Sonido recibe identidad/fase
confirmadas antes de efectos; cierre/suspensión fuerzan pausa. Shell posee Música
y dismiss; Calendario y Sonido reciben bounds completos, Historial el área reservada.
Los adapters reales solo se construyen en DesktopProduction; fixtures inyectan externos.

El notch recibe las fuentes guardadas y su identidad confirmada mediante
ShellSoundPresentation; emite youtubeSource/musicLibrary, sin poseer biblioteca
ni escribir sesiones. DesktopComposition revalida el ID y conecta esas intenciones
con SoundController o con el panel existente. SoundUI posee el borrador y el scroll:
revela el editor al abrir y la entrada guardada al añadir. Un menú obsoleto no
selecciona un elemento eliminado; abrir la biblioteca no modifica reproducción.
SoundDomain conserva la intención de reproducción pendiente al sustituir una
fuente durante la conexión; pausa y cancelación la siguen desactivando.

## Referencia anterior y límites de la retirada

`native/` y `web/` no forman parte del paquete actual. Infrastructure todavía compila
el pequeño StateStore de `native/State/StateStore.swift`, declarado en extraSources;
no se puede borrar `native` por nombre. La comparación de JSON/traza de sesión en
Composition también consume reglas puras legacy. DesktopComposition/tests mantiene
comparaciones pareadas con la web completa mediante LegacyParityHost; tampoco es
un consumidor de producto, pero retirarlo exige sustituir esa cobertura explícita. Las suites de referencia conservan
cadenas de reinicio y assertions; sus tests están junto a sus dueños, no en la raíz.
No acreditan por sí solas el producto Swift.

La retirada completa de legacy sigue acotada por esa dependencia y por la cobertura
histórica de servicios reales/entrada física que los harnesses Swift aislados no
acreditan. No se sustituye esa evidencia con stubs ni se declara paridad de servicios.
`research/` y el diario `docs/swift-migration/` se retiraron; Git conserva su historia.
Ningún worktree, build, run, recibo ni cadena transitiva se limpia con esta retirada.

Cobertura actual frente a referencia:

| Comportamiento | Prueba Swift conservada | Retirada |
|---|---|---|
| Ciclo, segmentos, límites y rollback | Sessions/tests + Composition/Session/tests | Compatibilidad JSON aún usa reglas puras web |
| Journals, concurrencia y crash/replay | Sessions/tests/persistence + Composition/Application/tests | No se elimina cobertura durable |
| Historial, notas, undo, totales | History/{UI,Progress}/tests + Composition/Desktop/tests | DOM legacy no es requisito Swift |
| Plan, agenda, permisos fake y edición versionada | Calendar/{Domain,Adapter,UI}/tests | No acredita EventKit personal |
| Cola YouTube, biblioteca y recuperación | Sound/{Domain,UI,Adapter}/tests | Stub no acredita red/autoplay real |
| Audio local, importación y ganancia cero | Sound/Adapter/tests | AVFoundation real silenciado |
| Shell, notch, Reduce Motion y reentrada | Shell/tests, resorte original trasladado | Probes globales legacy sin consumidor actual retirados |

Se retiran los launchers manuales legacy run-live/run-calendar-live/run-youtube-live,
sus drivers de input global/fullscreen y escenarios opt-in sin grupos consumidores.
No se retiran las cadenas ordinarias de comparación por una equivalencia nominal:
su conversión completa exige revisar assertions específicas de servicios/recuperación.
Ese límite queda abierto a Astra; el traslado de tests y el producto no dependen de él.

Calendario mantiene un único `CalendarController`: `CalendarScreen.settingsView`
compone su editor de preferencias; Shell recibe la fábrica por `ShellSlots` y
presenta el panel desde el menú global o ⌘,. Historial ofrece el mismo acceso,
sin otro editor ni almacén. Abrir no pide permisos ni habilita sincronización.
Shell posee la caducidad de ocho segundos de la confirmación del notch y mantiene
su pulso hasta retirarla; no modifica el registro ni el borrador de SessionUI.
La preparación inline de Sesión no presenta ajustes por solape; la revalidación
y el Deshacer de un movimiento previo siguen perteneciendo a CalendarDomain.

## Organizador — 08/11/2026

`DesktopOrganizer` (Composition/Desktop) compone una sola ventana: columna de
tareas, PlannerView como protagonista y panel de IA que se cierra con «Ocultar IA».
Una pantalla y una IA (09/11/2026): `ShellHost.singleScreen` hace que el organizador
(hueco de Calendario) llene la ventana; Shell oculta las pestañas Sesión, Historial y
Calendario, el mini temporizador, Música/Sonido (menús y acciones de sonido incluidos)
y el panel de sesión de ⌥+▶. ▶ arranca la cuenta atrás y el notch hace Pausar,
Descanso y Terminar. Los avisos son un toast. El organizador sigue la apariencia del shell (sistema, claro u oscuro; el botón de tema la fija y el clic derecho ofrece «Seguir al sistema»); la transición es `ThemeTransition` (círculo de 420 ms desde el botón, fundido de 200 ms si cambia el sistema, 150 ms con Reducir movimiento).
Las sesiones, el ledger, el motor y los datos de historial no cambian. `OrganizerScreen`
es dueño de la barra (Ir a hoy, ‹ ›, título, Día/3 días/Semana, estado de sincronización,
Buscar o crear ⌘K, Hablar con la IA / Cerrar el día / Ocultar IA / Saltar hoy) y de la
disposición: normal, aside de 420 px o Cierre (planificador de 380 px y conversación
centrada de 640 px). Sus colores viven en `OrganizerStyle`. `OrganizerLookChecks` rehace
las maquetas aprobadas con contenido de ejemplo solo de prueba; la app sin orígenes
muestra la disposición vacía, «Conecta Todoist o Notion para ver tus tareas» y «Abrir Ajustes».
Dueños: TaskSyncEngine posee caché, escrituras y deshacer de tareas (refresco cada
60 s y al volver al primer plano); CalendarDomain los bloques; RoutinesDomain las
rutinas; AssistantDomain valida propuestas (borrar tareas solo con `deleteTask`). El
organizador guarda solo su estado de vista, vínculos sesión→tarea y «Cerrar el día»
en `<datos>/Organizer/organizer-state.json`; nunca escribe state.json.

- `OrganizerTasks`/`OrganizerPlan`: acciones de columna y planificador con deshacer.
- `OrganizerAI`: flujos con streaming; aplicar pasa por el motor y el calendario.
- `OrganizerCapture`: ⌘K (Shell `onCommandK`) y ⌥Espacio abren CapturePanel; crear
  tarea → motor, rutina → RoutinesDomain, buscar abre el elemento, preguntar abre la IA.
- `OrganizerCloseDay`: máquina de estados pura (`waiting/pending/folded/done/skipped`).
  Pasa a pendiente a la hora configurada o al terminar la sesión que corría entonces;
  aviso en el notch (`ShellNotchNotice`), plegar deja punto en la barra, «Saltar hoy»
  con deshacer y caduca cuando empieza el horario del día siguiente (8:00). Al terminar
  una sesión vinculada a una tarea, Shell ofrece «Marcar hecha» (`offer`; ⌘Z no lo ejecuta).
- `OrganizerMCP`: `readDay` construye `MCPDay` desde los datos del planificador (sesiones
  desde el registro, filtradas por el día) y las propuestas llegan a ProposalList: cambios
  de fecha, tareas nuevas (en el origen de su proyecto) y bloques con tarea o título propio;
  nada se escribe antes de «Guardar».
- `OrganizerSettingsView`: «Ajustes…» reutiliza el popover de Calendario y añade tokens
  (solo al pulsar Guardar, vía `saveToken`), hora de cierre y comando `claude mcp add`.
  `OrganizerSettingsPanel` lo envuelve con las pestañas General / Proyectos.
- `OrganizerProjects` / `OrganizerProjectSettings` (Proyectos, AjustesProyectos): la clave
  `projects` de organizer.json (`list` con `name`, `logo` —ruta leída en ejecución, con la
  inicial si falta— o `icon` lucide en violeta; `lists`: clave de lista → proyecto, "" =
  sin proyecto) y `ProjectCatalog`: una lista es un proyecto de Todoist («todoist/Budgy»,
  con sus secciones) o una base de Notion («notion/<workspace>/<id>», nombre opcional
  `name` en el mapping). Automático: base de Notion → proyecto con su nombre o el del
  workspace; Todoist → mismo nombre sin mayúsculas ni tildes; lo elegido en Ajustes manda.
  `ProjectSettings.save` reescribe solo `projects` (atómico, 0600). El filtro
  (`projectFilter`) y `groupByProject` se guardan en organizer-state.json; con filtro, los
  bloques y sesiones de otros proyectos se dibujan al 35 % (`PlannerItem.dimmed`).
- `OrganizerBlocks` (BloquePopover, BloqueEditor, BloqueGestos): `PlannerBlockDetail` y
  `PlannerBlockDraft` desde `CalendarEvent` (cuándo en español, regla legible, invitados con
  sus respuestas, Meet, tarea enlazada con el logo de su proyecto, calendario y aviso) y de
  vuelta a campos de Google (`colorId`, descripción, `recurrence`, `attendees`,
  `conferenceData`). Crear con título en línea (↵) o con el editor (⌘↵), duplicar justo
  después, copiar/pegar en memoria y ⌥-arrastrar crean copias sin invitados, Meet ni regla.
  Mover, redimensionar, color, guardar y eliminar un evento recurrente preguntan el alcance
  (`CalendarScope`) antes de escribir; eliminar uno simple no pregunta y deja «Deshacer» 8 s y
  ⌘Z (`ShellHost.keepUndo`). Solo eventos propios (`ownedEditable`); los ajenos son de solo
  lectura. `ShellHostView.keyFirst` da las teclas al editor abierto y luego al planificador
  (solo con el foco en la cuadrícula). `openURL` (Meet, «Abrir ↗») solo lo pone producción.
- `OrganizerReconnect` (Reconectar): `CalendarService.signsIn` (solo el servicio de Google)
  convierte la pérdida de permiso en `status == "signin"`. El organizador guarda los últimos
  eventos leídos (`googleCache`, `googleUpdated`) y, mientras tanto, los pinta discontinuos en
  gris «Google · sin actualizar» y sin edición; la píldora «Reconectar Google» abre el popover
  («Reconectar» / «Ahora no»). `CalendarController.reconnect` pide el permiso al servicio, que
  abre el OAuth en el navegador y guarda el token en el llavero; «Abriendo Google…» mientras.
- `OrganizerProduction`: único lugar con servicios reales (TaskCredentials, Notion desde
  `~/.config/deep-work/organizer.json` —si falta, «Notion: sin configurar»—,
  MacUsageRecorder con registro en `<datos>/Organizer/Activity`, CaptureHotKey y
  MCPServer). Solo `DesktopProduction` lo construye; fixtures y tests usan fakes. Su
  constructor no lee archivos ni el llavero: `organizer.json` y los tokens se leen en una
  cola de fondo al arrancar el organizador (`OrganizerServices.configure`, que sustituye el
  motor manteniendo su almacén), y `OrganizerUsageLog` abre, escribe y lee el registro de
  uso del Mac en su propia cola serie.

# Control local de historial

DesktopComposition posee el canal local y su cliente `scripts/deep-work-history.py`;
NativeApp valida versiones y conecta las peticiones con el dueño Session/Domain.
El canal consulta también diagnósticos sin contenido del notch de Shell. El
contrato, las limitaciones y el flujo están en [LOCAL-CONTROL.md](LOCAL-CONTROL.md).

## Ejecución del plan y revisión diaria — 03/11/2026

CalendarDomain conserva la copia original del plan, proyecta el resultado desde
los registros de Sessions y guarda solo las correcciones manuales en calendarPlans.
Una sesión abierta prevalece sobre cierres anteriores del mismo plan; una corrección
explícita prevalece sobre el cálculo. Asociar/desvincular usa el puerto de metadatos
existente, compara el vínculo esperado y conserva tiempo e identidades del proveedor.
CalendarUI reutiliza planes ya calculados al componer tramos, selección y resumen.
Sesiones es dueño de `deadline` (ms absolutos, opcional, compatible con archivos
anteriores), del tiempo efectivo y de `extend`: transacción sobre un único registro,
nuevo tramo, misma identidad, sin contar espera ni reabrir tramos sincronizados.
Infrastructure conserva deadline en el codec; AppShell pulsa también en pausa cuando
existe un límite. DesktopComposition conecta el conflicto de inicio y ampliación;
ningún módulo de presentación escribe directamente persistencia o EventKit.
Las pruebas del dueño cubren reinicio/rollback/límite; CalendarUI y SessionUI capturan
las superficies en ventanas ocultas y Desktop comprueba el recorrido compuesto.

CalendarUI posee la selección y el panel contextual, separados del documento
desplazable. CalendarContextPanel reutiliza las acciones existentes y captura la
ocurrencia mostrada; CalendarPopover comparte movimiento con CalendarEditor usando
QuartzCore del sistema. El modelo de posición y la identidad de la acción cambian
inmediatamente; un contador invalida cierres animados anteriores. No se añaden
puertos públicos, persistencia ni escrituras del proveedor desde la presentación.

### Operaciones YouTube y diagnósticos de composición

`SoundController` conserva la API y el estado de Sonido. Las operaciones de
biblioteca/conexión viven en `Sound/Domain/features/manage_youtube_feature/api`;
`services/ReceivePlayback` ordena confirmación, reconciliación, checkpoint,
reanudación y fin. `SavePlayback` publica preferencias solo después del guardado;
`PlaybackQueue` es el valor compartido del dominio. Se conserva el índice original
del IFrame aunque la cola deduplique IDs. El panel sigue invalidándose únicamente
por los campos representados, no por cada avance del tiempo.

Desktop conecta foreground con `ResumeForeground` y el canal `runtime.onError`.
El mailbox separa listado, procesamiento de archivo y despacho de operación;
los diagnósticos incluyen operación fija y código numérico, nunca petición,
credencial, ruta o descripción arbitraria. Si se pierde la respuesta después de
un edit confirmado, no se revierte ni se reintenta: el cliente relee la versión.
El canal observa cambios de su directorio privado mediante DispatchSource, sin
temporizador de sondeo. Registra la observación antes de explorar peticiones
pendientes; los cambios generados al consumir un lote despiertan el siguiente.
Parar invalida las notificaciones encoladas, cierra el observador y libera el lock.
Una sustitución o eliminación del directorio detiene el canal con diagnóstico;
el protocolo de petición atómica, credenciales y control de versiones no cambia.

## Render de la esfera durante el giro

Dueño: `NativeDial` (estado de render, hilo principal) y `DialGraphics` (Metal, depósito de píxeles). Consumidores: la pantalla de sesión; las decisiones perceptibles están en `DESIGN.md` (movimiento, «Rendimiento»).

Un fotograma de la esfera con giro dibuja las cifras en CPU (unos 0,1 ms) en un búfer reutilizado que se sube tal cual (el shader lo muestrea de arriba abajo, sin copia volteada); el resto es el render de Metal y la lectura de la imagen. En una ventana visible, ese render espera a la GPU y lee la imagen fuera del hilo principal: el fotograma anterior sigue en pantalla hasta que llega el nuevo, solo hay uno en curso, uno tardío no sustituye al fotograma final ya asentado ni al de un giro redirigido después, y lo que cuenta como dibujado (de donde parte un giro redirigido) es lo que el siguiente dibujo ya ha puesto en pantalla. Mientras un fotograma está en la GPU, el giro no vuelve a pintar la misma imagen: su llegada pide el siguiente dibujo, que solicita el fotograma más reciente, así que una GPU lenta baja la frecuencia del giro sin cambiar su duración. El fotograma final que cierra un giro se dibuja por la misma vía: el hilo principal no espera a la GPU al terminar un giro, y el último fotograma del giro sigue en pantalla hasta que llega el final. Al terminar o cancelarse un giro (Reducir movimiento, vista oculta), el fotograma intermedio que aún estuviera en la GPU o esperando dibujo se descarta y no retiene su imagen. Un cambio directo justo después de un giro (arrastrar, teclado, VoiceOver) no descarta el fotograma asentado que va a mostrarlo, así que la esfera sigue al arrastre aunque los cambios lleguen más rápido que un render; al ocultarse o con Reducir movimiento, el primer dibujo al volver ya es el asentado. Si falla un fotograma de giro fuera del hilo principal, el giro termina y el fotograma asentado se intenta una vez por la misma vía, así que un fallo aislado no deja aviso; si falla el fotograma asentado, la esfera muestra su aviso de error una vez, como en el hilo principal, y no lo reintenta, tampoco en el hilo principal, hasta que cambie lo que muestra. Si se abre el editor con un fotograma aún en curso, ese fotograma se descarta y la imagen anterior se mantiene hasta que no queda nada en curso, sin esperar dos renders seguidos; los demás cambios (arrastrar, editar, el reloj en marcha) se dibujan al momento en el hilo principal. Mientras la esfera se desliza (Empezar, Terminar), su fotograma nuevo sigue la misma vía que el fotograma final de un giro. La ventana principal dibuja en Display P3 (`ShellWindowController` fija su espacio de color; WindowServer convierte al perfil real de la pantalla en GPU). Por eso en ella no se dibuja en RGB del dispositivo, que se leería como P3: los fondos degradados de Shell, Sesión, Historial y Calendario usan sRGB. En esa ventana el shader expresa el color en Display P3 y la imagen se etiqueta así, de modo que componerla en el almacén de la capa es una copia y no una conversión de color por fotograma en el hilo principal; en otras ventanas se mantiene RGB del dispositivo. Shell es dueño de esa elección y Session la consume a través de la ventana de la esfera; ambos lados tienen su comprobación. Qué hace cada dibujo con el fotograma que quiere (renderizarlo fuera del hilo principal, descartar el que está en curso, renderizarlo al momento, darlo por dibujado o esperar) lo decide una función pura, `DialFrames.step`, comprobada como tabla sin vista ni Metal. El estado de render y todas sus transiciones (imagen mostrada y lo que cuenta como dibujado, fotograma en la GPU, fotograma que espera un dibujo, generación, fallo) son de `DialFrames`, un tipo de valor sin vista ni Metal con sus propias comprobaciones; `NativeDial.draw` le pregunta qué hacer, lanza el render y pinta. Dibujar la esfera también avanza ese estado (adopta o descarta fotogramas), así que solo se dibuja en su propio ciclo: ninguna salida captura la esfera ni un contenedor suyo (el sistema de movimiento lo rechaza), y su ajuste propio de Reducir movimiento asienta igual que el del sistema. Las imágenes devuelven sus píxeles a un pequeño depósito al liberarse, así que el giro no reserva un búfer nuevo por fotograma; el depósito guarda como mucho 16 MB en reposo (un búfer a 2048 px, tres al tamaño de la ventana).
