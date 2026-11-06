# Arquitectura vigente

Producto local macOS 14+: `native-entry/main.swift` → DesktopComposition → NativeApp.
AppKit representa la interfaz; WebKit solo aloja el IFrame YouTube de SoundAdapter.
No hay servidor ni web de producto en el paquete.

## Localizar responsabilidades

| Área física | Unidades Swift conservadas | Estado y contrato |
|---|---|---|
| `native-swift/Sound/{Domain,Adapter,UI}` | SoundDomain, SoundAdapter, SoundUI | Preferencias/cola, motores externos y presentación respectivamente |
| `native-swift/Calendar/{Domain,Adapter,UI}` | CalendarDomain, CalendarAdapter, CalendarUI | Planes/sincronización, EventKit y presentación |
| `native-swift/Session/{Domain,UI}` | Sessions, SessionUI | Ciclo/segmentos y presentación/preparación |
| `native-swift/History/{UI,Progress}` | HistoryUI, Progress | Vista y agregación; persistencia en Sessions/Infrastructure |
| `native-swift/Shell` | AppShell | Navegación, pulso, menú, estado y notch; no posee registros |
| `native-swift/Composition/{Session,Application,Desktop}` | Composition, NativeApp, DesktopComposition | Efectos ordenados, documento único y conexiones de producción |
| `native-swift/Shared/{Contracts,Infrastructure}` | Contracts, Infrastructure | Valores/capacidades comunes y documento persistido transaccional |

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
