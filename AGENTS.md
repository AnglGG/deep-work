# Deep Work — mapa para agentes

App personal de Ángel: una ventana con su día y sus tareas, un temporizador en el notch y una captura global (⌥Espacio).
Swift y AppKit, macOS 27, sin servidor ni dependencias. Solo la usa Ángel. Diseño vigente: [DESIGN.md](DESIGN.md).

## Comprobar un cambio

```sh
zsh scripts/turno.sh zsh scripts/check.sh            # lo que tu cambio puede romper (sin commit; si no hay, tu rama desde main)
zsh scripts/turno.sh zsh scripts/check.sh --all      # todo, y la app empaquetada con optimización
zsh scripts/turno.sh zsh scripts/verify.sh GRUPO…    # grupos sueltos; --list los nombra
zsh scripts/turno.sh zsh scripts/build.sh            # build/Deep Work.app firmada; ni la abre ni la instala
zsh scripts/turno.sh python3 scripts/bench.py        # memoria, CPU en reposo y ms por gesto, con una copia temporal de los datos
```

- Cómo se ve de verdad (cristal, sombras, menús, foco), que una ventana oculta no enseña: `zsh scripts/visor.sh [escena,…]` abre la app
  con datos de ejemplo en la máquina de GitHub y deja las fotos en `build/visor-fotos`. Escenas: `scripts/visor/main.swift`.
- `turno.sh` reparte el trabajo pesado de todos los checkouts de este Mac de 16 GB: un carril siempre y dos más (uno si hay un simulador en marcha) si sobra memoria y procesador (con
  más margen si alguien está usando el Mac). El simulador solo va por el primero (`TURNO_IPHONE=1` si el guion no lo dice), y lo que mide, a solas (`TURNO_SOLO=1`). Lo para a los 25 minutos. Úsalo siempre.
  No apagues tú el simulador: se queda si otro lo espera. `zsh scripts/turno.sh --resumen [horas]` dice en qué se fue el tiempo.
- Solo se recompila lo que cambió: tocar el cuerpo de una función recompila ese módulo; tocar lo que otros ven, también a ellos.
  Lo que un checkout compiló, los demás lo copian de `~/Library/Caches/deep-work-swift-comun` (se borra sin miedo; `DEEPWORK_SWIFT_CACHE=off` la apaga).
- Un límite de milisegundos en una prueba se escribe `inTime(ms, under: 16)`: con `DEEPWORK_TIMES=off` (GitHub, o dos trabajos a la vez) es diez veces mayor. `unit` rechaza los que no lo usan.
- `swift-desktop` y `swift-calendar-adapter` se reparten por partes entre ocho y cuatro procesos. Si falla una, el error dice cuál y cómo repetir solo esa: `CHECKS_ONLY=parte`.
- Informes, registros y PNG de cada grupo: `build/checks/<grupo>/`. Mira los PNG antes de decir que algo se ve bien.
- Mientras corriges, usa el grupo del módulo. `--all` una vez, al terminar o antes de integrar o instalar.
- Una prueba nueva va en `tests/` de su módulo, por su interfaz y solo si detecta un fallo real: datos perdidos o duplicados,
  escrituras en servicios, tiempo mal contado, una acción de Ángel que no hace lo que dice. No fijes píxeles ni repitas la
  implementación. No quites una prueba de pérdida de datos o de escritura sin otra que cubra lo mismo.
- Compilar no prueba el flujo y un doble en memoria no prueba Google, Todoist ni Notion reales: dilo.

## Dónde está cada cosa

`native-entry/main.swift` → `DesktopProduction.launch` (servicios reales) → `DesktopApplication` (conexiones).
Cada carpeta de `native-swift/` con `module.json` es una biblioteca Swift: ahí se declaran sus imports y sus pruebas.

| Quiero cambiar… | Está en |
|---|---|
| El día: rejilla (`PlannerGrid` y sus partes: `Gestures`, `Push`, `Keys`, `Drop`, `Draft`, `Gaps`, `Drawing`), bloques (`PlannerBlockView`), ficha, editor | `Planner/UI`; reglas puras en `Day/Domain` (`DayColor`, `DayPush`, `DayGaps`) |
| La lista de tareas, el Tablero y sus filas | `Tasks/UI`; dónde está cada tarea, `TaskBucket` en `Tasks/Domain` y `OrganizerBoard` |
| Todoist, Notion, Recordatorios, escrituras y deshacer | `Tasks/Adapter`, `Tasks/Domain` (`TaskSyncEngine`) |
| «Sin asignar»: lo que nadie tiene en Notion y «Asignarme» | `TaskClaim` y `TaskChange.take` en `Tasks/Domain`; `OrganizerTasks.free` es el único sitio que las separa de las suyas; `OrganizerFree`, `Tasks/UI` (`TaskSwitch`, `TaskListing(free:)`) y `ios/App/FreeScreen` |
| Los planes: lo que ocupa días enteros («Bilbao, el 7») y lo que hay que hacer para ello | Un plan es un evento propio de todo el día; sus tareas, en `OrganizerState.blockTasks`. `OrganizerPlans`; encima de los días, `PlannerAllDayStrip`; en la lista, `TaskListing`; en el iPhone, `PhoneCore/Plans.swift`; la orden, `SyncOp.setPlan` |
| Decirlo entero: una frase con varias cosas | Cuándo se pregunta y qué se acepta, `CaptureSense` en `Capture/Domain`; el Mac, `OrganizerSense`; el iPhone, `App/Sense.swift` y `DayModel.understand`; quien lo lee, `integrations/entender` en el servidor. Las palabras se guardan antes de preguntar |
| El proyecto de una tarea, también a otro servicio (se copia allí, se comprueba y solo entonces se quita de aquí, con el mismo id local) | `TaskChange.move`, `TaskRelocation` en `Tasks/Domain`; qué se ofrece, `OrganizerMoving`; `TaskRowEditor` |
| La captura ⌥Espacio / ⌘K | `Capture/UI`, `Capture/Domain`; la página o el archivo que hay delante, `Capture/Adapter` (nunca pide permiso); qué enlace se guarda, `TaskLink` en `Tasks/Domain` |
| Google Calendar: lectura, cola en disco, series, OAuth | `Calendar/Adapter` (`GoogleCalendarBackend`, `…Outbox`, `…Cache`) |
| Qué se escribe en el calendario y cuándo; conflictos | `Calendar/Domain` (`CalendarController`) |
| Ajustes › Calendarios | `Calendar/UI` |
| El temporizador: empezar, pausar, tramos, historial, deshacer | `Session/Domain` |
| `state.json` y sus diarios de cambios | `Shared/Infrastructure` |
| Ventana, menús, atajos, avisos y notch | `Shell` (`features/notch`) |
| Mantener despierto (pantalla y tapa) | `Power` |
| Colores, controles del sistema, popovers, muelles, animaciones | `Shared/Motion` (`Theme`, `SystemControls`, `EditorKit`, `Motion`) |
| Órdenes del iPhone y de Claude: cola, foto, lotes, deshacer | `Sync/Domain`; iCloud en `Sync/Adapter` (solo en una app firmada para él: [docs/SYNC-CLOUDKIT.md](docs/SYNC-CLOUDKIT.md)). Uso: [SYNC.md](docs/design-research/2026-12-21-cielo/SYNC.md) |
| La app de iPhone, sus widgets y Siri | `ios/` ([guía](ios/README.md)): reglas en `ios/Core`, pantallas en `ios/App` |
| Unir todo lo anterior | `Composition/Desktop` (`DesktopOrganizer` + `Organizer*`), `Composition/Application` (`NativeRuntime`) |
| La puerta MCP para Claude y otras IA | `integrations/mcp`, `OrganizerAssistant` |
| Foco y cierre desde T3, informe semanal | `integrations/t3`; canal en [docs/LOCAL-CONTROL.md](docs/LOCAL-CONTROL.md) |

En `Composition/Desktop`: `OrganizerPlan` (eventos → bloques), `OrganizerBlocks` (crear, mover y editar), `OrganizerDayPlan`
(soltar tareas), `OrganizerPush` (empujar con un solo «Deshacer», «+15 min», pasarse del final, «Reajustar», «Mover a 17:00» de un bloque sin hacer),
`OrganizerRefusals` (lo que se rechazó tarde, tras reabrir la app o de una orden de Claude: se dice hasta que se lee), `OrganizerPicking` («¿Qué haces a las 13:00?»), `OrganizerMeeting` («Unirse»; qué enlace vale: `CalendarMeeting`), `OrganizerNotices` (la hora de cada bloque; quién avisa, el Mac o el iPhone: `SyncAlertDuty`; el sistema, `BlockNoticeCenter`, solo en la app instalada), `OrganizerClaim` («Lo hice»: trabajo a mano ligado al bloque),
`OrganizerFocus` (tiempo por tarea y registro diario), `OrganizerNotch`, `OrganizerProjects`,
`OrganizerSync` (el único que ejecuta órdenes de fuera),
`OrganizerProduction` (llavero, `organizer.json`, atajos globales), `LocalHistoryMailbox` y `Handle*Request` (canal local).

`ios/Core` enlaza (no copia) `Day`, `Capture`, `Routines`, `Tasks` y `Sync` de `native-swift/*/Domain`: si cambias lo que otros ven ahí, pasa también
`zsh scripts/turno.sh swift test --parallel --package-path ios/Core --scratch-path build/ios-core`. El simulador se apaga al acabar.
Los recorridos del iPhone: `zsh ios/recorridos.sh` (coge turno él solo). Si ya pasaron con este mismo contenido, en cualquier checkout, lo dice y no
los repite; `--otra-vez` los pasa igual, por ejemplo si quieres sus fotos.
Lo que falla se repite una vez en el mismo turno; si pasa sin cambiar nada, se dice («⚠︎») y queda en `~/Library/Logs/deep-work-recorridos.jsonl`: es un
fallo que sale a veces, y con «‼︎» hay que mirarlo. Si aun así falla, la próxima pasada con el mismo contenido hace solo lo que faltaba.

Reglas de módulos: los de tipo `rules` solo importan Foundation; los de interfaz no guardan datos; solo `Composition` conecta
dominios. Los servicios reales se construyen solo en `DesktopProduction`/`OrganizerProduction`; las pruebas usan dobles.

## Datos de Ángel (nunca se pierden)

| Archivo | Dueño |
|---|---|
| `~/Library/Application Support/Deep Work/state.json`: sesiones, ajustes, diarios de cambios (versión 1) | `CompatibleDocument` |
| `…/Deep Work/Organizer/organizer-state.json`: vínculos sesión–tarea–bloque | `OrganizerState` |
| `…/Deep Work/Organizer/editor.json`: lo escrito en el editor de un bloque y sin guardar | `OrganizerDrafts` |
| `…/Deep Work/Organizer/tasks.json`: caché de tareas y escrituras pendientes | `TaskStore` |
| `…/Deep Work/Organizer/tasks-en-camino.json`: lo que se acaba de hacer y el motor aún no ha recogido | `OrganizerTasks` |
| `…/Deep Work/Organizer/dicho.json`: lo dicho entero que aún no se ha leído; al abrir, va a la lista como se dijo | `OrganizerSense` |
| `…/Deep Work/Organizer/captura.json`: lo escrito en ⌥Espacio y sin guardar | `OrganizerCapture` |
| `…/Deep Work/Organizer/sync/`: órdenes recibidas y ya aplicadas; borrarlo puede repetir las que estén en camino | `SyncDesk`, `OrganizerSync` |
| `…/Deep Work/Organizer/descartada.json`: la última sesión descartada, para deshacerlo | `OrganizerDiscard` |
| `…/Deep Work/Calendar/`: caché de Google y de los calendarios del Mac, y cola de escrituras pendientes | `Calendar/Adapter` |
| `~/Developer/t3-workspaces/organizador/omb/registro/`: registro diario; lo lee el informe semanal | `OrganizerFocus` |
| `~/.config/deep-work/organizer.json`: Notion, destinos y proyectos | `OrganizerConfiguration`, `ProjectSettings` |

- Lo que no se reconoce se conserva: las claves de funciones retiradas (música, meta, rutinas) siguen en los archivos.
- Un campo nuevo se lee con valor por defecto. `OldDataChecks` abre copias sintéticas de cada formato anterior: amplíala si cambias uno.
- Una escritura fallida no cambia lo que se ve ni lo guardado. Un archivo dañado se copia aparte y no se sustituye.
- Lo que haría que Google escriba a un invitado no sale sin `CalendarEvent.tellsGuests`: se pregunta en `withScope` (y al deshacer, en `asking`) y el adaptador se niega si falta.
- Un bloque es una sesión. Los eventos de otros y lo ya trabajado no se mueven ni se reescriben.

## Prohibido

- Abrir, cerrar, matar o instalar `~/Applications/Deep Work.app`; escribir en `~/Library/Application Support/Deep Work`.
- Tokens, llavero, Google, Todoist, Notion o iCloud reales en pruebas. `tccutil`, cambiar permisos o aceptar avisos del llavero.
- Ventanas visibles, foco, ratón, teclado o sonido: Ángel está usando el Mac. Las pruebas corren ocultas.
- Tocar `build/verified/`, `build/installed-*`, ramas o worktrees ajenos.
- Push o PR sin que Ángel lo pida.

## Firma, icono e instalación

- `build.sh` firma con `Apple Development: Ángel Gallego (FYT3CY62ZP)`. Las copias de prueba van con firma ad hoc y se borran solas.
- El icono aprobado está fijado por hash en `scripts/app_icon.py`; cambiarlo a propósito es editar los dos en el mismo commit.
- Solo si Ángel lo pide: `python3 scripts/install.py [candidata.app]` (`--dry-run` para probar; `--when-closed`, si está abierta, espera a que él la cierre). Rechaza la app abierta, una firma
  inválida o un icono no aprobado, deja un único respaldo en zip y comprueba que `state.json` no cambió. Nada de copias `.app` a mano.
- `Power/Adapter/launchd/install.py` (vigilante de la tapa) nunca se ejecuta desde una compilación o una prueba.
- Al cerrar la tarea borra tus `.app` de prueba; si alguna se registró: `lsregister -u <ruta>`. Red de seguridad: `limpiar-apps-fantasma`.

## Commits

Un propósito por commit, en ramas cortas que vuelven a `main`; borra la rama y su worktree al terminar. Los informes van en la
respuesta o en el commit, no en el repo: lo histórico se consulta en Git.
