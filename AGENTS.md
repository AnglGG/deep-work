# Deep Work — mapa para agentes

App macOS local (macOS 14+) compuesta en Swift por `native-entry/main.swift` →
`DesktopComposition` → `NativeApp` y los módulos de `native-swift/`. WebKit solo
vive en SoundAdapter para el IFrame YouTube. `web/` y `native/App` se conservan
como referencia de caracterización, fuera del paquete de producto.

## Cómo demostrar un cambio

1. Antes de editar, define el resultado observable, qué debe seguir igual y
   qué fallo invalidaría el cambio. Guarda una base única con
   `zsh scripts/check.sh --snapshot build/mi-tarea.json`. Para comparar tiempos
   guarda también el SHA de partida y comprueba que representa el código original.
2. Mira el impacto con `zsh scripts/check.sh --since build/mi-tarea.json --dry-run`.
   Cada ruta indica el dueño y los grupos. Si partes de una rama ya editada,
   usa `--base origin/main`. Busca la prueba junto al módulo y cubre el fallo
   por su interfaz. Comprueba también un caso que deba seguir funcionando.
3. En [Prueba del cambio](docs/TESTING.md#prueba-del-cambio) tienes los comandos
   para reproducir un defecto en la base, introducir fallos en copias aisladas y
   medir una mejora sin perder casos. Usa `python3 verification/compare.py --help`
   para ver los grupos compatibles. Declara qué quedó fuera.
4. Ejecuta el feedback y la revisión con la misma base, luego
   `zsh scripts/check.sh` sin filtros. Comprueba el recibo y documenta la evidencia.
   Una comparación aislada nunca autoriza entrega, instalación ni acceso a datos.

## Mapa Swift vigente

Producto: native-entry/main.swift → Composition/Desktop → Composition/Application.
Unidades Swift y manifiestos anidados bajo native-swift/:
- Sound/{Domain,Adapter,UI}; Calendar/{Domain,Adapter,UI}.
- Tasks/{Domain,Adapter,UI}; Activity/{Domain,Adapter}.
- Planner/UI; Routines/Domain; Capture/{Domain,UI}.
- Session/{Domain,UI}; History/{UI,Progress}; Power/{Domain,Adapter,UI}.
- Shell; Composition/{Session,Application,Desktop}; Shared/{Contracts,Infrastructure}.
Cada unidad conserva nombre Swift, dueño/estado/API, dependencias y tests propios.
Comunicación por apis/domain_to_domain mediante interfaces; solo composición
conecta proveedores. Los tests y sus fixtures están dentro del dueño; tooling
en scripts/tests y verification/tests. No hay tests/ raíz. Scripts/registry,
contratos y comandos granulares documentados en docs/TESTING.md y ARCHITECTURE.md.
El selector distingue implementación interna/test-only, contratos y consumidores;
shared/tooling/desconocidos amplían conservadoramente. Agrupar no fusiona targets
ni permite despliegue parcial de macOS. tests.dependencies no crea aristas producto.
Organizador (Composition/Desktop, `DesktopOrganizer` + `Organizer*.swift`): visor de
tareas y registro de tiempo en una pantalla, sin IA dentro (decisión del 16/11/2026:
organiza Gestor; T3 ejecuta). `OrganizerScreen` (barra de 52 px, columna 320 + 14 y
PlannerView en el resto, a cualquier ancho) llena la ventana con `ShellHost.singleScreen`:
sin pestañas Sesión/Historial/Calendario, sin Música ni panel de sesión (⌥+▶);
el notch lleva el temporizador y pestañas Bloque/Tareas (`OrganizerNotch`): Bloque con Pausar · +15 min ·
Terminar, la lista del bloque con casilla, «Después · hora · siguiente» y avisos «Quedan 5 min» / «Tiempo
cumplido» con «+15 min» (`OrganizerBlockEnd`, `addTime` del motor de sesiones). Claro u oscuro según la apariencia del shell (sigue al
sistema; Visualización › Apariencia la fija y `OrganizerTheme` reproduce `ThemeTransition` de
MotionSystem); colores solo de los tokens `Theme`, con valores de «Aumentar contraste»
(`Theme.color(high:highDark:)`, `Theme.watchContrast`).
Diseño B (aprobado por Ángel el 19/12/2026, `OrganizerNavigation`): la barra solo lleva fecha y avisos; navegación como Calendario (⌘T,
⌘←/→, ⌘1–3, menú Visualización con la leyenda bajo demanda); el día por defecto.
Centro simple (Ángel, 19/12/2026): Deep Work es el visor de tareas de todos los orígenes y T3 el que las
completa. Fuera música, ritmo, uso del iPhone/Mac, distracciones, rutinas en el día, repaso, bandeja de
iCloud y duraciones de tarea. La columna es una bandeja única por prioridad (`TaskListing.unified`:
«En curso» = tareas del bloque en marcha · P1 · P2 · P3 · Sin prioridad · Más adelante plegable · Hecho);
una tarea en un bloque que no ha terminado sale de la bandeja y vuelve si el bloque acaba sin hacerla.
Soltar una tarea en una hora crea un bloque de 1 h; en un bloque, la añade a su lista (sin minutos).
Recordatorios de Apple es un origen (`RemindersSource`, lista «Deep Work», permiso pedido una vez al
arrancar). Con Google pidiendo volver a entrar (token guardado) se pueden crear bloques: esperan en la
cola de disco. Sin cabina de foco (Ángel la descartó el 19/12/2026): el bloque en marcha
sigue en el día con su temporizador en el notch, y al terminar ofrece «Marcar hecha»
o la revisión de tareas en su ficha. ▶ de una fila crea su bloque desde ahora (un
bloque = una sesión). Captura ⌥Espacio/⌘K (`CapturePanelView`, tarjeta como los editores): solo el título (sin fechas), chip de proyecto con logo (menú con su destino; se recuerda; ⇥) y de prioridad (⌘1–4); el proyecto escribe en su lista con `TaskChange.create(…place:)` (Todoist project/sección, select de proyecto en Notion). Ledger, motor e historial siguen.
OrganizerTasks/Plan/Writes/Capture/SettingsView/Theme son sus partes (Writes: escrituras
de tareas por el motor con su resultado y los pasos de «Deshacer»).
Servicios reales solo en `OrganizerProduction` (desde DesktopProduction):
llavero vía TaskCredentials, `~/.config/deep-work/organizer.json`
(OrganizerConfiguration; si falta, Notion apagado; ambos leídos en una cola de fondo
al arrancar), Recordatorios y ⌥Espacio. organizer.json no se reescribe por claves retiradas (`assistant` se ignora).
Proyectos (`OrganizerProjects`): la clave `projects` de organizer.json (lista con logo
leído en ejecución o icono lucide, y listas asignadas a mano; nunca imágenes en el repo)
y `ProjectCatalog` (Notion por base/workspace, Todoist por mismo nombre; manda lo
elegido). Ajustes · Proyectos solo reescribe esa clave (0600). Filtro y agrupación de
la columna en el estado propio.
Bloques como Google Calendar (`OrganizerBlocks`): tarjeta al pulsar, editor completo,
arrastrar/redimensionar/crear con título, ⌘E ⌘D ⌘C ⌘V ⌫, color, «Deshacer» y el diálogo
«Solo este / Este y los siguientes / Todos»; escribe con `CalendarController.create(_:)`,
`update(_:to:scope:)` y `remove(_:scope:)`. Solo eventos propios; el portapapeles es en memoria.
Reconectar (`OrganizerReconnect`): con el token de Google caducado o revocado la lectura da
`CalendarQuery.status == "signin"`; la barra muestra «Reconectar Google», los últimos eventos
leídos quedan «sin actualizar» y de solo lectura, y «Reconectar» ejecuta el OAuth existente
(`CalendarController.reconnect`), que guarda el token en el llavero «Deep Work · Google Calendar»/«oauth».
Entregas (`OrganizerDayPlan`): soltar una tarea crea su bloque de 1 h sin diálogo, con «Deshacer»;
el borde ajusta la duración. Una entrega no es una
tarea ni un tipo nuevo: es la tarea de origen con proyecto «Fechas fijas…» o etiqueta
«entrega»; sale de la columna y se dibuja como marca a su hora (23:59 sin hora). Bloques con
varias tareas: soltar sobre un bloque propio añade la tarea a su lista sin diálogo; se guarda
en local, `blockTasks[eventID]` del estado propio, nunca en las notas de Google, y en la ficha
cada tarea puede quedar Completado (completa en el origen) / Parcial / No hecho.
Lista del día de Gestor (solo lectura, `OrganizerToday.swift`): tras cada refresco se
lee fuera del hilo principal `<planFolder>/propuestas/dia-AAAA-MM-DD.json` (esquema
estricto `deep-work.day/1`, ≤60 tareas, ≤256 KB, sin enlaces simbólicos, día igual al del
nombre; `plan-*.json` se ignora). Sus tareas entran en la bandeja por prioridad como las demás (la
bandeja no muestra su orden ni las no cargadas; el registro y T3 sí lo usan). Sin archivo de hoy sigue la última lista válida de los 7 días anteriores (solo sus tareas abiertas y no movidas a otro día, sin marcadores; «Gestor: sin lista de hoy; sigue la del …» en el detalle); sin ninguna, columna igual que antes; inválido,
solo una línea «Gestor» en el detalle de sincronización. Deep Work no escribe nada al recibirla.
Tiempo real por tarea (`OrganizerFocus.swift`), sin botón de empezar: soltar una tarea en el
bloque propio en curso (o en la hora actual sin bloque: bloque de 1 h desde ahora) la añade sin preguntar, arranca la sesión del bloque si no corre y la hace la tarea
activa (una a la vez; `focusSwitches[sesión]` del estado). Se para al marcarla hecha
(casilla o «Completado») o si el refresco la ve hecha o «En revisión»; la sesión sigue.
Tiempo = tramos de cada cambio ∩ segmentos efectivos de la sesión (pausas fuera). Registro
diario `<planFolder>/registro/registro-AAAA-MM-DD.json` (`deep-work.log/1`), atómico en cola
serie, agrupado (≤1 escritura cada 2 s), nada sin carpeta. Horas y bloques futuros: igual
que antes. Estado propio en `<datos>/Organizer/organizer-state.json`, nunca en
state.json; las claves retiradas (`closeDay`, `gestorPlans`, distracciones, `dayReview`, `usageStrip`,
`importedCaptures`) se ignoran al leerlo.
Mantener despierto (`Power`, 20/12/2026; rediseño 21/12): un interruptor con dos modos, pantalla encendida (`awake`) o
«Dejar que la pantalla se apague» (`displayOff`); la tapa cerrada va incluida en ambos (no es opción aparte). Pantalla:
aserciones IOKit del propio proceso (macOS las suelta si Deep Work muere). Tapa: bloqueo de hombre muerto, una conexión
al socket launchd de `Power/Adapter/watcher/power-watcher.c` (C, kqueue sin temporizador; libera por EOF o NOTE_EXIT y
sale; no está en memoria sin bloqueo). Con el bloqueo puesto relee SleepDisabled en cada cambio de cargador y con un
temporizador kqueue de 60 s en segundo plano, y lo vuelve a poner a 1 si otro proceso lo borró (Amphetamine-Enhancer #42/#46). Lo único privilegiado es `sudo -n pmset -a disablesleep 0|1`
(`/etc/sudoers.d/deepwork-power`). Instalación con `Power/Adapter/launchd/install.py` (nunca desde build ni pruebas).
Batería/cargador/temperatura solo por avisos (notify IOPS, thermalStateDidChange) y solo con el interruptor encendido;
la tapa solo con cargador, batería mínima 20 %. Al arrancar, `recoverAtLaunch` lee SleepDisabled y, si quedó a 1 sin
dueño, pide al vigilante ponerlo a 0. UI: tercera pestaña del notch (taza, `ShellNotchTab.awake`, `NotchKeepAwakeView`)
con interruptor, duraciones (Sin límite, 30 min, 1/2/4 h, «Este bloque» solo con un bloque en marcha) y la línea de la
tapa; estado en `OrganizerKeepAwake` (un único temporizador de un disparo con 60 s de margen para las duraciones; ninguno
sin límite o con «Este bloque»). Salir lo suelta todo, pero la elección se guarda (`UserDefaults` «keepAwake»): al reabrir (actualización, cuelgue)
vuelven «Sin límite» y una duración sin terminar; «Este bloque» no. Un bloqueo de tapa fallido se reintenta al
enchufar o desenchufar el cargador. Cifras en RESULTS («Mantener despierto»).
Integración de documentos/journals/crash en Composition; vistas compuestas reales
y copias ad-hoc ocultas en DesktopComposition. StateStore legacy sigue siendo
extraSource explícito de Infrastructure. native/web no se empaquetan; las suites
legacy son referencia y no acreditan producto Swift. research y diario de
swift-migration retirados a Git; worktrees/builds/runs/recibos originales intactos.

## Comandos desde la raíz

```sh
zsh scripts/build.sh                       # producto Swift completo y firma estable
zsh scripts/build.sh --incremental         # solo si cambian entradas
zsh scripts/check.sh --contracts           # dueños, estado, API, consumidores y pruebas
zsh scripts/check.sh --quick               # feedback de los módulos cambiados frente a HEAD
zsh scripts/check.sh --prepare             # feedback + matrices visuales afectadas
zsh scripts/check.sh                       # entrega por impacto, con revisión previa si falta evidencia costosa
zsh scripts/check.sh --working-tree        # feedback desde HEAD; no acredita la entrega completa
zsh scripts/check.sh --snapshot build/task-baseline.json # una vez al empezar
zsh scripts/check.sh --since build/task-baseline.json --dry-run # delta de la tarea
zsh scripts/check.sh --base <ref> --dry-run # inspeccionar selección
zsh scripts/check.sh --group youtube       # forzar grupo; conserva unitarias
zsh scripts/verify.sh swift-integration swift-desktop # composición/persistencia y UI nativas
zsh scripts/verify.sh swift-sound-adapter native-audio # audio real aislado silenciado
zsh scripts/verify.sh --list
zsh scripts/verify.sh youtube-shuffle --repeat 5 --jobs 1
zsh scripts/verify.sh core calendar         # grupos concretos
zsh scripts/verify.sh --jobs 2              # completa explícita; fallback transversal/sin evidencia
```

`check` sin flags es la puerta de entrega: ejecuta unitarias/arquitectura y los
grupos que carecen de evidencia verde aplicable a las entradas actuales. Compara
contenido de código, tests, fixtures y herramientas, también cambios anteriores
sin commit; no se apoya solo en el último diff ni en un baseline sin comprobar.
Cada grupo conservado cita el summary que lo ejecutó. Un cambio que le afecta,
un archivo desconocido, o falta de evidencia/entorno compatible impide reutilizarlo.

Los contratos están en `verification/contracts.py`: dueño, estado, API,
consumidores y grupos quick/integration/visual. `groups.py` define cadenas y consume
esos contratos; no mantengas otro mapa de selección en documentación. `check
--contracts` muestra el registro. Las guardas exigen dueño para todo archivo de
producción, grupos existentes y conservación de escenarios/cadenas de reinicio.
Presentación de Historial no selecciona Calendario; sus acciones de borrar/deshacer
sí. Compartidos (estado/persistencia/protocolo/composición), selector y runner
seleccionan la completa. No conviertas una dependencia real en una excepción para
reducir tiempo. Actualiza las reglas y sus pruebas cuando cambien responsabilidades.

`--base`, `--working-tree`, `--since` y `--group` son feedback acotado; no generan
el recibo de entrega. `--snapshot` guarda la base de la tarea para medir su delta.
Antes de entregar/instalar/integrar, ejecuta `check.sh` sin flags de feedback.
Si necesita grupos costosos, exige una revisión registrada de las entradas vigentes:
primero `--quick` (o `--since <baseline> --quick`), revisa diff y renders afectados,
y registra `--record-review build/reviews/<tarea>.json --note "qué revisaste"`.
Para UI incluye `--visual-evidence <png>` de un grupo verde vigente. `--prepare`
ejecuta feedback y visuales para obtener esos artefactos, sin certificar entrega.
El registro es una atestación del agente, no una aprobación humana ni una prueba
automática de calidad visual. No pidas a Ángel una segunda aprobación por este paso.
Cambiar entradas, entorno, reportes de feedback o capturas invalida la revisión. No hace falta
otra suite completa si genera `delivery.json` con `deliveryReady:true` para las
entradas actuales. Sin evidencia compatible, `check` ejecuta lo que falte, hasta
la completa. No borres informes verdes si quieres poder reutilizar su evidencia.
`verify` sigue disponible para grupos manuales o una completa explícita; solo web/
música actualiza recursos sin Swift, y `unit` funciona sin build.

`--jobs` vale 2 por defecto; los grupos largos arrancan pronto. Una cadena
con restauraciones es un único trabajo.
Cada grupo web usa bundle ID, estado y preferencias propios; WKWebView usa
almacén efímero; no hay puertos. Grupos serie y motivos en `SERIAL_GROUPS`.
Informes, logs, copias de prueba y resumen en `verification/runtime/<run>/`.
`--repeat` conserva todos los intentos; no reintenta para esconder fallos.

## Cierre sin repetir trabajo

Termina la revisión del diff, interacciones y PNG afectados antes de la puerta
de entrega por impacto. Usa grupos dirigidos mientras corriges. El runner captura código,
fixtures y tests en `<run>/inputs/`; todas las pruebas leen esa misma copia.
Solo admite una ejecución por repositorio. `passed`/`snapshotUnchanged` acreditan
esa copia; `sourcesUnchanged` indica si sigue coincidiendo con el árbol actual.
No instales ni entregues como versión actual una copia con `sourcesUnchanged:false`.
No edites durante la pasada final. Si cambia el código, explica qué evidencia
invalida y repite `check.sh` sobre el estado final. No repitas evidencia vigente.
Al delegar o preparar un traspaso, pide «cierre con `check.sh` sin flags de feedback
y `deliveryReady:true`», sin añadir una completa final por rutina. Una completa
adicional requiere una petición explícita del usuario o una incertidumbre concreta
que el mapa no cubra; explica cuál. Una instrucción de completa escrita por el
coordinador no debe confundirse con un requisito del usuario.
Si una completa falla en un grupo, conserva el informe, diagnostica y corrige;
usa `check.sh` para cerrar reutilizando los grupos aún válidos. Por ejemplo, si
solo cambia `verification/custom-session.js`, requiere `unit` + `custom`, no otra
completa. Si ese custom ya pasó dirigido con las mismas entradas, solo falta unit.
Durante las próximas cinco funcionalidades anota una fila en el registro de
RESULTS: alcance, orientación, primer flujo comprobado, tiempo del runner,
repeticiones/motivo y retrabajo tras entregar. Usa un nombre único para el
baseline de cada tarea; no sumes fases solapadas ni ejecutes suites solo para
medir. Después compara tareas de alcance equivalente.

## Cobertura por grupo

- `unit`: Node `web/*/tests/` y Python `scripts/tests` + `verification/tests`; reglas y arquitectura.
- `core`: sesión, persistencia, cierre/suspensión simulados, progreso y revisión.
- `appearance`: claro/oscuro, tamaños, sesión, historial y controles YouTube.
- `appearance-choice`: elección de tema de ventana, sesión intacta y restauración.
- `premium-dial`: gestos sintéticos, teclado, límites, restauración y apariencia.
- `stopwatch`: selector, conteo, pausa, cierre/Calendario, límite de 12 h, reinicio,
  menú/notch y matriz claro/oscuro de reposo, marcha, horas y foco.
- `custom`, `custom-ready`: editor de duración, preferencias y preparación.
- `audio`, `music`: puente, ruido y biblioteca; `native-audio`: AVAudioPlayer
  real silenciado, reloj, bucle e importación.
- `youtube`, `youtube-shuffle`: controles, listas, orden y restauración con stub.
- `youtube-library`: pegado, edición, foco y estabilidad del DOM en WKWebView real,
  sin reproducción ni recorridos de red; no sustituye integración `youtube`.
- `calendar`: permisos/escrituras simulados y reinicio, sin EventKit.
- `calendar-planning`: inicio planificado y su restauración, conserva su cadena.
- `calendar-appearance`: matrices de Calendario; sigue en serie porque sus
  escenarios existentes arrancan sesiones y música.
- `youtube-appearance`, `dial-appearance`, `stopwatch-appearance`: matrices
  independientes separadas de las cadenas de integración, sin eliminar escenarios.
- `session-ui`, `progress-ui`, `sound-ui`, `calendar-ui`: recorridos rápidos en
  WKWebView real, estado propio y sonido silencioso; no sustituyen integración.
  State/contratos puros usan Node; políticas nativas rápidas usan native-policy.
- `motion`: reglas de movimiento; `notch-snapshots`: renders fuera de pantalla.
- `native-policy`: políticas Foundation con adaptadores en memoria.

## Convenciones y evidencia

Diseño minimalista blanco y negro según [DESIGN.md](DESIGN.md). No añadas
patrones visuales ni dependencias si existe una pieza reutilizable. En pruebas
de apariencia usa foco programático y `[data-verification-focus]`: una ventana
oculta no activa `:focus-visible` como una interacción humana.

Commits con un propósito; para cambios de GPT termina el mensaje con una línea
en blanco y `Co-Authored-By: GPT-6.1 Sol <noreply@openai.com>`.
Registra comandos, retorno, runs, duración, fallos y límites en
[verification/RESULTS.md](verification/RESULTS.md). Compilar no prueba el flujo;
un stub no acredita servicios reales. Las intermitencias sin causa demostrada
siguen abiertas aunque varias repeticiones pasen.

## Restricciones obligatorias

- Verificación en segundo plano: sin sonido, ventanas visibles, activar apps,
  tomar foco ni usar ratón/teclado globales. No abras la app al terminar.
- No abras, cierres ni mates `~/Applications/Deep Work.app`.
- No escribas `~/Library/Application Support/Deep Work/state.json`.
- No toques `build/verified/` ni `build/installed-*`.
- No uses `tccutil`, no modifiques permisos ni aceptes avisos del llavero.
- Conserva la firma de build `Apple Development: Ángel Gallego (FYT3CY62ZP)`.
  Las copias aisladas de verificación se firman ad-hoc, nunca se instalan.
- El principal implementa. Se permiten revisores de solo lectura cuando corresponda sol-loop o Council según las skills originales de Theo y la petición de Ángel; no delegan a su vez. Council no es obligatorio. Conserva el resto de restricciones y la verificación por impacto.

## Apps de prueba y limpieza — Ángel, 11/11/2026 (sustituye la regla del 24/10)

Ángel no quiere que se acumulen apps de prueba: «es completamente innecesario
que haga todas y consume mucho espacio». El 11/11 había 127 ejecuciones en
`verification/runtime` (16 GB), 40 backups y ~4.300 bundles registrados en
LaunchServices, que dejaron a `siriknowledged` 13 h al 100 % de CPU.

- Conserva solo la app final instalada (`~/Applications/Deep Work.app`), su
  código, la evidencia de la última entrega válida y un backup (el más reciente).
- No generes un `.app` nuevo por cada ejecución si puede reutilizarse una ruta
  fija; evita copias de diagnóstico en `~/.t3/release-artifacts`.
- Antes de borrar un bundle, desregístralo:
  `/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u <ruta.app>`.
- Al cerrar cada tarea, retira los runs antiguos, backups sobrantes y bundles de
  prueba; resuelve antes qué evidencia reutilizada necesita la entrega vigente.
  No limpies con pruebas, builds o instalaciones en curso. Informa del espacio
  recuperado y comprueba `lsregister -dump | grep -c 'verification/runtime'`.
- Red de seguridad en el Mac: `limpiar-apps-fantasma` (desregistra bundles que ya no existen).

## Icono e instalación — Ángel, 16/11/2026

El icono aprobado (cuerpo blanco, túnel oscuro, núcleo lima) volvía al viejo porque se
instalaban builds de ramas con un `icon.swift` antiguo y LaunchServices guardaba ~20
copias de `local.angel.deepwork` (backups y builds de worktrees) con iconos distintos.
- `scripts/app_icon.py` fija el hash de `icon.swift` (`APPROVED_ICON_SOURCE`): si no
  coincide, el build se para. Cambiar el icono a propósito = editar ambos en el mismo commit.
- Instala solo con `python3 scripts/install.py [candidata.app]` (`--dry-run` para probar):
  rechaza la app abierta, la firma inválida o un icono no aprobado; intercambio atómico,
  un único backup en zip (no se registra), `diff -r`, `state.json` sin cambios y deja la
  instalada como única copia registrada. No hagas copias `.app` de respaldo a mano.
- Trabaja en ramas cortas desde `main` y llévalas a `main` al terminar; borra la rama y su worktree.

## Actualizaciones y entregas — 21/12/2026

Detalle en [docs/RELEASES.md](docs/RELEASES.md). Sparkle 2 (descarga fijada en `scripts/sparkle.py`) instala
al salir y nunca con una sesión de foco activa (`native-entry/Updates.swift`); sin canales: cada push a `main`
publica una actualización (`build-N`). `CFBundleVersion` = commits de HEAD. `state.json` lleva `version` + `readableBy` (`StateSchema`): un
cambio que las builds anteriores corromperían sube `readableBy`; añade siempre su prueba a `SchemaChecks` y pasa
`python3 scripts/state_roundtrip.py --base main`. `install.py --check` (CI) y `--latest` (primera instalación).
Publicar, subir secrets, crear tags/releases o activar el workflow: solo con permiso de Ángel.
