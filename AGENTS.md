# Deep Work — mapa para agentes

App macOS local (macOS 14+) compuesta en Swift por `native-entry/main.swift` →
`DesktopComposition` → `NativeApp` y los módulos de `native-swift/`. WebKit solo
vive en SoundAdapter para el IFrame YouTube. `web/` y `native/App` se conservan
como referencia de caracterización, fuera del paquete de producto.

## Mapa Swift vigente

- `NativeApp`: abre un CompatibleDocument; crea un SessionsAPI; Progress exporta
  desde el mismo store. Su drainer serial reconcilia journal de Historial, confirma
  el mismo ID y después permite synchronize. Outbox de sesión durable y versionado.
- `DesktopComposition`: conecta capacidades públicas, vistas y lifecycle; no posee
  registros. `AppShell` posee Timer/pulse; `Sessions.tick` posee checkpoints y cierre.
  SessionScreen solo refresca presentación en el pulso compuesto.
- `SessionUI`, `HistoryUI`, `CalendarUI`, `SoundUI` consumen sus interfaces; las reglas
  permanecen en Sessions, Progress, CalendarDomain y SoundDomain. Los adapters
  reales solo se construyen en DesktopProduction; fixtures inyectan externos fake.
- Shell entrega bounds completos a Sesión/Calendario/Sonido, contenido reservado a
  Historial. SoundPanel hosted no dibuja otro pie; Shell posee Música y dismiss.
- Registro de compilación/consumidores/impacto: cada `module.json`,
  `scripts/swift_registry.py` y `verification/swift_contracts.py`. APIs D2D y archivos
  mantenidos ≤100 líneas. Solo composition puede importar proveedores directamente.
- `swift-integration` prueba owners/documento/journals/crashes de verdad;
  `swift-desktop` prueba el bundle Swift aislado con vistas reales y externos fake.
  Las suites web son referencia legacy y no acreditan por sí solas la app Swift.
- `zsh scripts/build.sh` empaqueta Swift y firma Apple Development FYT3CY62ZP;
  `scripts/build_legacy_reference.sh` sirve exclusivamente al runner legacy.
  Ningún paquete de producto copia web ni arranca WebBridge.

El mapa siguiente documenta la referencia legacy para conservar sus pruebas.

## Dónde cambiar

- `native/App/`: composición, ciclo de vida y ventana; `native/Web/`: esquema,
  puente y adaptador IFrame. Dominios en `Audio/`, `YouTube/`, `Calendar/`,
  `State/`, `StatusBar/` y `Notch/`.
- `web/main.js` compone los dominios `session/`, `sound/`, `calendar/`,
  `progress/`, `state/` y `shared/`. Reutiliza sus reglas, clientes y vistas.
  `state/access.js` entrega vistas de solo lectura y escrituras acotadas por dueño.
- Protocolo compartido: `web/shared/protocol.js` ↔
  `native/Protocol/BridgeProtocol.swift`. Conserva nombres y payloads.
- `window.deepWork` es un contrato estable de interacción y verificación.
  La guarda `tests/unit/architecture.test.js` protege las fronteras.
- `native/Verification/` contiene fixtures y modos aislados;
  `verification/` contiene escenarios, runner y manifiesto de grupos/impacto.
- [Arquitectura](docs/ARCHITECTURE.md), [pruebas](docs/TESTING.md),
  [deuda y límites](docs/TECH-DEBT.md), [diseño](DESIGN.md).

## Cambios habituales y dueño

| Cambio | Entrada y contrato | Comprobación inicial |
|---|---|---|
| Foco/reunión, preparación e inicio planificado | `calendar/session-preparation.js` valida el plan y entrega `{minutes, plannedEvent}`; `session/preparation-view.js` solo representa/intenta acciones | `tests/unit/session-preparation.test.js`, grupos `calendar-ui` + `calendar-planning` |
| Pestaña Calendario y edición | `calendar/schedule-controller.js` posee rango, conflicto y recibo de deshacer; `schedule-view.js` solo emite intenciones; `session/segment-actions.js` posee cambios de tramos cerrados; `shared/navigation*` selector y mini-reloj | `schedule.test.js`, `calendar-ui`, `calendar-appearance`; contratos en `verification/contracts.py` |
| Plan, prioridades y cumplimiento | `calendar/planning.js` posee `settings.calendarPlans` (objetivo, prioridad, resultado explícito); solo lee sesiones. `planning-view.js` representa avance/cierre opcional; `schedule-view` compara plan/tramos en Día | `planning.test.js`, `calendar-ui` con reinicio, cuatro `planning-appearance` dentro de `calendar-appearance` |
| Inicio/pausa/cierre/deshacer | `session/session-actions.js` recibe duración normalizada y efectos; no importa política de Calendario | `tests/unit/session-actions.test.js`, `core` + `calendar` si hay sincronización |
| Dial/teclado/duración | `session/session-view.js` conserva input/teclado y entrega borrador/selección a `dial-renderer.js`; `duration-dial*` conserva gestos | `duration-editor.test.js`, `premium-dial`, `custom`, `stopwatch`, apariencia afectada |
| Borrado/deshacer/meta | `progress/progress-actions.js`, estado `access.progress`; vista sin escrituras | `state-access.test.js`, `core` + `calendar` |
| Selección local/YouTube | `native/Playback/PlaybackCoordinator.swift`; motores independientes, puente transporta | `native-audio`, `audio`, `music`, `youtube` |
| Permutación/reproducción YouTube | `native/YouTube/YouTubeQueue.swift` y controller; WebKit en el adaptador | `native-policy` + recorrido `youtube-shuffle` |
| Biblioteca YouTube: filas, edición, foco y estilos propios | `sound/youtube-library-view.js` conserva nodos por ID; `youtube-library.css` solo selecciona `#youtube-panel` y descendientes; acciones en `youtube-library.js` | `verify.sh youtube-library` (WKWebView sin reproducción), `youtube` + `appearance`; CSS incluye `motion` |

No añadas lógica de preparación en `main.js`: construye y conecta módulos.
La coordinación de render entre dominios vive allí: ninguna vista renderiza
Calendario, Sonido o Historial por encargo de otra funcionalidad.
El cliente de Calendario posee sus ajustes, visibilidad y estados independientes de preparación, agenda (`readRange`) y pestaña (`readSchedule`); su vista solo emite acciones.
`calendarID` sigue siendo el destino de escritura; `calendarVisibleIDs` selecciona
lecturas y preparación (todos los visibles, también de solo lectura). La ausencia
de lista migra al destino, una lista vacía es intencional. `CalendarHandling.onChange`
transporta avisos tipados del almacén mediante WebBridge; App compone el aviso de
primer plano. `calendar-selection.js` posee selección y texto de sincronización puros.
La preparación posee plan, descarte, inicio arbitrario revalidado y duración separada; Sesión posee el ciclo. Agenda solo emite intenciones; overlap-view conserva confirmación/Deshacer y nativo valida moveOccurrence de una ocurrencia propia sin invitados.
Sesión posee `segments` (start/end/elapsedMs, fusión <60 s, checkpoint y cierre);
Calendario posee exclusivamente calendarPending/Event/Target/Attempt por tramo.
El ledger expande activo e historial a saveSegment/deleteSegment. Las sesiones
planificadas nuevas usan `calendarEvent.separate:'true'`: el plan original queda
intacto y todos los tramos reales tienen marcador propio. Los registros anteriores
conservan su vínculo y política de restauración; no se migran eventos externos.
Deshacer terminar conserva eventos y fuerza un tramo nuevo al reanudar.
Historial borra/restaura por ID mediante `progress-actions.js`. El ledger de
Calendario solo modifica metadatos de sincronización de registros y compensaciones.
Sonido pide a Sesión modificar `audioPaused`; no escribe su activo directamente.
Ninguna vista recibe estado mutable. Los dominios no se importan entre sí: conecta
sus contratos en main. Excepción: migraciones de store usan reglas puras de sonido.
`native/Playback/` coordina motores; WebBridge solo transporta y correlaciona.
El documento persistido, los registros y los globals de compatibilidad conservan
acoplamientos explícitos; véase el mapa vigente al inicio de ARCHITECTURE.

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

- `unit`: Node `tests/unit/` y Python `tests/tooling/`; reglas y arquitectura.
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
- No delegues a otros agentes.
