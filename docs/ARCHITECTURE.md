# Arquitectura de Deep Work

## Composición Swift vigente — B3, 25/10/2026

`native-entry/main.swift` crea DesktopProduction. DesktopComposition conecta las
vistas AppKit y los adaptadores reales, y NativeApp crea un documento y un único
SessionsAPI. Shell no abre archivos. Progress recibe el exporter del mismo store.
Los targets y consumidores se declaran en `native-swift/*/module.json`; interfaces
poseen los imports entre dominios. WebKit queda únicamente en SoundAdapter/YouTube.

Sessions conserva transacciones y rollback; Infrastructure escribe el cambio de
registros y su recibo de efectos en una transacción. Composition drena primero
pendingHistoryMutations en serie: reconcileHistoryMutation → ACK del mismo ID →
synchronize. Calendar.beforeSynchronization impide saltarse ese orden incluso si
una vista pide sync. Reconciliar un journal atrasado considera el registro actual,
incluso si desapareció después. ACKs y metadatos no cambian propietarios.

La configuración libre usa la capacidad opcional `SessionConfigurationStorage`: solo
modifica minutes/mode/kind en el documento vigente, conserva registros/journals de
otros escritores y publica memoria después de la escritura atómica. Los demás
stores conservan el fallback transaccional. Un registro tipado intacto mantiene su
JSON original: normalizar campos ausentes no genera efectos de Calendario.

Calendar.preparedSession revalida y entrega metadatos a startPrepared: plan y activo
se guardan atómicamente. RuntimeSegmentEditing valida la versión de tramo actual y
adapta la edición a History con recibo undo. No existe start + attach en composición.

AppShell posee el Timer; SessionScreen no hace tick en el producto compuesto.
Sessions.tick posee cierre/checkpoint, y el callback confirmado refresca toast y
notas. Sound recibe identidad/fase confirmadas antes de efectos; cierre/suspensión
fuerzan pausa. Un overlay completo de Sonido tiene un botón Música y dismiss del
shell; Calendario recibe bounds completos e Historial el rectángulo reservado.
Los refrescos compuestos reconstruyen Historial/Calendario al estar seleccionados;
la navegación refresca su destino. Las filas/eventos sin cambios conservan nodos,
foco y scroll; comparan valores actuales (y zona local en Historial), sin cachear
registros externos. La cápsula y los fades pertenecen a presentación, son finitos
y reemplazables; no cambian el orden de los comandos ni la confirmación durable.

Detalle y evidencia: [B3-INTEGRATION](swift-migration/B3-INTEGRATION.md).

## Referencia legacy — aislamiento de funcionalidades, 21/10/2026

App local macOS: AppKit aloja módulos ES en WKWebView, sin servidor, bundler ni
contenedor de dependencias. `web/main.js` y `native/App/` componen las piezas.
Esta sección describe el código actual. Las rondas anteriores se conservan debajo
como historial; sus APIs y valoraciones no describen necesariamente la versión actual.

| Capacidad | Dueño y entrada | Estado que puede modificar | Consumidores y efectos |
|---|---|---|---|
| Sesión | `session/session-actions.js`: start, pause, resume, finish, updateNote, checkpoint, setMinutes, setMode, setAudioPaused | Activo, duración/modo, registros al terminar/deshacer/anotar, compensaciones de Calendario | Vistas mediante snapshot; almacenamiento, sonido y sincronización inyectados |
| Preparación | `calendar/session-preparation.js`: context, objective, durationMinutes, kind, setKind, requestStart | Plan descartado/duración separada en memoria; selecciona tipo mediante los puertos de Calendario o Sesión, sin escrituras directas | `session/preparation-view.js` y `session/session-view.js`; entrega `{minutes, plannedEvent, kind}` a Sesión tras refrescar y validar |
| Historial y meta | `progress/progress-actions.js`: deleteSession(id), changeGoal, changeObjectivePeriod, totals, exportText | Registros y compensaciones al borrar/deshacer; meta diaria y periodo por objetivo | `objective-totals.js` agrega tiempo guardado por objetivo/fecha local sin efectos; `progress-view.js` representa; guardado confirmado y rollback antes de anunciar éxito |
| Sonido | `sound/playback-intent.js` vía `sound-player.js`: selección, comandos, volumen, pausa, shuffle, respuestas | Solo preferencias de audio e intención en memoria | Engines nativo/WebAudio; pide a Sesión modificar audioPaused mediante callback |
| Biblioteca YouTube | `sound/youtube-library.js`: añadir, seleccionar, renombrar, borrar/deshacer, metadata; `youtube-list.js`: parseo y migración puros | `settings.youtubeLibrary`; selección confirmada conserva `youtubeURL` como último elemento | `youtube-library-view.js` posee filas estables por ID y un borrador; `youtube-view.js` representa el reproductor. Persistencia/comandos inyectados. CSS local en `youtube-library.css`, sin selectores fuera del panel; el límite del panel Sonido sigue compartido. Grupo rápido `youtube-library`; integración `youtube` |
| Calendario | `calendar/calendar-client.js`: configure, enable, selectCalendar, selectVisibleCalendar, calendarChanged, overrideEvent, sync, refreshUpcoming | Ajustes y estado de solicitudes; no recibe las colecciones de sesiones | `calendar-ledger.js` aplica exclusivamente metadatos de sincronización y compensaciones a registros |
| Plan y cumplimiento | `calendar/planning.js`: entries, update | Solo `settings.calendarPlans`: snapshot de compromiso, objetivo, prioridad, resultado y fecha de revisión; lee sesiones sin modificarlas | Preparación omite completados/no hechos en sugerencia automática; planning-view representa resumen/cierre y schedule-view compara Día; persistencia confirmada con rollback |
| Apariencia | Callback de composición consumido por `shared/appearance-view.js` | Solo setting appearance | Publica elección al host y persiste |
| Persistencia | `state/store.js`: loadState, persist, storageResult | Normalización inicial y documento persistido completo | Acuses FIFO, mismo formato JSON y recuperación existente |
| Acceso al estado | `state/access.js`: createStateAccess | Define permisos por dueño; no guarda ni ejecuta efectos | Vistas de solo lectura, puertos de escritura acotados para acciones |

### Reloj nativo — actividad y pulsos, 24/10/2026

`native/App/RuntimeClock.swift` posee `Timer?`, la actividad y el pulso inyectado.
`start()` sustituye el temporizador anterior (también al recargar); `stop()` invalida
y libera, incluso repetido. Conserva 1 s en `RunLoop.main.common` para ventanas
ocultas. AppDelegate conecta `playback.poll()` seguido de `bridge.tickIfRunning()`
y arranca en cada `onLoaded`, antes de la verificación. `NativeStatus` actualiza
la actividad: RuntimeClock invalida su Timer cuando no hay sesión en marcha ni
audio, y lo reinicia al volver cualquiera de ellos. La pausa con audio conserva
el pulso; sin audio lo suspende. Hasta el primer status conserva el pulso inicial.
WebBridge conserva phase y transporte: `tickIfRunning()` exige running; `tick()`
manual permanece incondicional. No cambian suspensión, cierre, checkpoint, fin,
protocolo ni estado persistido. Composición conserva invalidación transversal.
Contrato: temporizador real en `native-policy`, guarda de cableado/orden en
`architecture.test.js`, ticks ocultos/pausa/manual en `stopwatch` y ciclo en `core`.

### Presentación de Sesión — 24/10/2026

`session/session-view.js` compara el texto antes de escribir clock, dial-label y
today-text. Conserva los nodos y la estructura del resumen diario si no cambia;
no cambia el cálculo del tiempo, frecuencia de ticks ni acciones de Sesión.
`session-ui` comprueba las mutaciones DOM durante ticks en pausa.

### Calendario F4 — mapa vigente de edición, 23/10/2026

Actualización del 24/10: las sesiones nuevas inicializan la vía ya existente
`calendarEvent.separate:'true'`, incluso para planes propios sin invitados. No
modifican el plan; los marcadores por tramo, reintentos, conflictos y borrados
siguen en el ledger. Sesiones previas sin ese marcador retienen la política anterior
para conservar referencias y compensaciones. No hay reescritura externa al arrancar.
`planning.js` agrupa por calendario/ID externo y fecha de ocurrencia en series;
el primer snapshot de una sesión conserva el plan de comparación. No imputa
cumplimiento por tiempo: solo el usuario revisa el resultado. Los objetivos y
prioridades son locales, incluso en calendarios de solo lectura. La vista muestra
cambios externos sin alterar su baseline y sigue usando CAS para escribir.
Una revisión se anuncia tras el acuse de persistencia; mientras guarda muestra el
último resultado confirmado y bloquea ediciones concurrentes del mismo dueño.
No se recalculan vistas de calendario ocultas ni se anima en reposo.

- `calendar/schedule.js`: reglas puras de rango local (semana desde lunes),
  combinación de tramos/eventos, lectura de permisos y movimientos. Elimina
  duplicados por ocurrencia/calendario/fecha mediante `conflictOccurrence` y por
  marcador sin convertir el calendario en dueño de tramos. Las referencias antiguas
  usan writtenStart; una fecha distinta nunca se enlaza solo por compartir ID.
- `calendar/schedule-controller.js`: fecha/modo/ancho, intención de edición,
  conflicto y último recibo de Deshacer en memoria. Consume puertos inyectados;
  no importa Sesión. `schedule-view.js` representa listas por día y emite intenciones,
  conserva editor/foco y traduce gestos a fechas. `schedule.css` contiene su superficie.
- `calendar-client.js` conserva tres consultas/revisiones independientes:
  upcoming/preparación, agenda hoy/mañana y schedule/rango visible. Las notificaciones
  del almacén releen las tres solo si fueron solicitadas; las dos primeras nunca
  reciben la semana de la pestaña. No retiene objetos EventKit entre solicitudes.
  Un sync limpio reutiliza la lectura satisfactoria de preparación hecha por
  configuración. Los intentos de guardar/borrar y las lecturas fallidas conservan
  el refresco final original. No cambia el orden de configuración, agenda/schedule,
  la revalidación de inicio, el refresco periódico ni las notificaciones nativas.
- `session/segment-actions.js`: dueño de edición de intervalos cerrados, objetivo,
  tiempo efectivo y tombstones `removed`. Persiste con rollback antes de sincronizar;
  su Deshacer conserva las referencias escritas más recientes. No importa Calendario.
  Los índices permanecen estables: no se renumeran marcadores al borrar un tramo.
- `calendar-ledger.js`: sigue limitado a metadatos pending/attempt/ref/conflict y
  compensaciones. Expone conflictos de registros y borrados y acepta la versión
  externa elegida explícitamente. Mantener Calendario reconoce esa versión y deja
  el intervalo local de Sesión intacto; `calendarAccepted` es metadata de Calendario
  que representa writtenTitle/Start/End reconocidos hasta una nueva intención local
  confirmada. No añade valores no textuales a calendarEvent (Swift lo lee como
  `[String:String]`). Aplicar Deep Work reintenta por el ledger. El acuse compara
  título/objetivo, tiempos efectivos y resumen además del intervalo, sin incluir
  referencias/attempt generados por el propio guardado.
- `CalendarOccurrence.swift`: política Foundation compartida por EventKit/fixture,
  campos validados, guarda de propiedad/sin invitados, rechazo de marcadores de
  Sesión y comparación estricta de `occurrenceKey`/`expectedVersion`.
  `occurrenceKey = eventID + @ + originalStart`; originalStart procede de la fecha
  de ocurrencia de EventKit (o inicio), no del texto del título. Version incluye
  campos escritos, modificación y permiso. Las lecturas exponen recurrencia,
  última modificación, editable y ownedWithoutGuests.
- CRUD `createOccurrence`/`updateOccurrence`/`deleteOccurrence` usa `fields`,
  `expectedVersion` y `scope:thisEvent|futureEvents`; crea en calendarID destino.
  Swift resuelve la ocurrencia de nuevo y aplica la guarda en cada escritura,
  también en borrados de sincronización. `undoOccurrence` consume un token efímero:
  inverso con nueva comparación; al restaurar un borrado no sobrescribe un evento
  reaparecido. Solo conserva copias de campos/reglas, no un EKEvent obsoleto.
- `shared/navigation-view.js` posee navegación y mini-reloj. Main compone puertos
  y `window.deepWork.schedule`/`undoCalendarEdit`. Edición → Deshacer usa WebBridge
  y vuelve a la cadena estándar de texto cuando el calendario no consume la acción.

Invalidación y grupos se consumen de verification/contracts.py. Las guardas
registran los nuevos módulos puros y conservan las 168 instancias históricas,
las adiciones F2/F3 y las nuevas seis variantes visuales más schedule-ui.

### Calendario F1 — 23/10/2026

`calendarID` conserva el destino de escritura, ledger y contratos anteriores.
`calendarVisibleIDs` es una lista independiente: al configurar un estado antiguo
se inicializa con el destino resuelto; vacío significa no leer eventos. Los IDs
no disponibles se conservan para fuentes que regresen y pueden desmarcarse en el
menú. El fallback existente del destino arrastra la visibilidad si solo estaba
seleccionado ese destino desaparecido. Todos los visibles cuentan para foco,
reuniones y overrides; el inicio planificado mantiene su calendario original.
Los calendarios de solo lectura aparecen como visibles, nunca como destinos de
escritura; actualizar un bloque sin permiso sigue fallando sin crear duplicados.

El cliente posee solicitudes, ajustes y última lectura. `calendar-selection.js`
concentra reglas puras de selección/estado. La vista conserva nodos de controles
si no cambian sus datos. Main evita renderizar Sesión durante una lectura con
sesión activa; solo actualiza Calendario. El refresco periódico también lee con
sesión activa. Las notificaciones no alteran activo ni ledger.

`upcoming` admite `calendarVisibleIDs`, `start`/`end` ISO y `refreshSources`.
Sin rango conserva ahora→siete días; con solo start, end es start+7 días.
El límite nativo es cuatro años (1460 días), con rechazo de rangos inválidos.
`events` incluye identidad/título del calendario de cada evento; el campo legado
`event` mantiene su selección sobre el destino de escritura por compatibilidad.
Preparación usa `events`, filtrados por todos los visibles.

Al arrancar, al actualizar y al volver a primer plano se solicita
`refreshSourcesIfNecessary()`. EventKit decide si sincroniza, sin callback de
finalización: se cede 700 ms antes de releer y los cambios tardíos provocan otra
lectura. `reset()` inmediatamente antes de consultar invalida objetos cacheados;
no se retienen EKObjects entre peticiones y toda escritura usa commit inmediato.
El controlador observa su almacén lazily y aplica debounce de 300 ms con
`CalendarChangeNotifier`. `CalendarHandling.onChange(CalendarChangeReason)` y
el vocabulario JS/Swift transportan `calendarChanged({reason})`; `storeChanged`
solo relee y `foreground` también refresca fuentes, evitando bucles de sync.
Las respuestas incluyen opciones actualizadas, incluidas fuentes de solo lectura.
El texto «Actualizado hace…» indica la última relectura local satisfactoria,
no certifica que el servidor remoto haya terminado su sincronización.

F2 debe añadir tramos/escrituras en directo sin cambiar esta separación. F3/F4
pueden usar el rango mediante `calendarRequest` o `refreshUpcoming`; si muestran
una agenda distinta de preparación necesitarán estados de consulta separados
para no reemplazar la ventana que usa la sugerencia actual. No se ha añadido
ningún tramo, agenda o editor en F1.

### Calendario F2 — 23/10/2026

Sesión posee `segments`, cada uno con `start`, `end` nullable y `elapsedMs` efectivo.
Los checkpoints acumulan tiempo efectivo en el tramo abierto; la suma coincide con
el elapsedMs de la sesión. Una pausa menor de `SHORT_PAUSE_MERGE_MS` (60 s) reabre
el mismo tramo: su intervalo incluye esa pausa pero sus minutos efectivos la
excluyen. Al suspender/cerrar se cierra igual que al pausar. Tras caída, las sesiones
con tramos recuperan pausadas en checkpointAt (cada 15 s), también el cronómetro;
los documentos antiguos conservan la recuperación previa y no se reescriben.

Calendario solo añade metadatos de sincronización a los tramos. El ledger expande
activo/historial en operaciones `saveSegment`/`deleteSegment` con snapshots de wire;
main conserva su composición existente. Cada apertura/cierre solicita sync sin
esperarlo; checkpoints reintentan pendientes, y el cronómetro amplía el provisional
cada cinco minutos. Temporizador usa el restante efectivo. Los acuses tardíos
resuelven el dueño actual por ID/índice y comparan su firma para no limpiar una
versión posterior pendiente. El intento se persiste antes de escribir; plannedWrite
puede reconocerlo tras un crash sin aceptar campos modificados externamente.

El primer tramo planificado es una actualización de la ocurrencia original;
conserva campos ajenos y el plan completo, y el borrado restaura ese plan. Los demás
tramos se crean en el destino de escritura. Marcadores URL por sesión/índice;
las sesiones antiguas y su tramo implícito conservan el marcador anterior. La
expansión implícita solo ocurre si el usuario reanuda una sesión antigua deshecha,
nunca por cargar el historial. Notas de abiertos: En curso; cerrados: tiempo
efectivo/número; solo el último terminado recibe valoración/resultado y total.

Undo finish no elimina eventos: devuelve el activo pausado y fuerza un nuevo tramo
al reanudar. Esa reanudación retira el resumen del tramo anterior. Historial borra
cada tramo con confirmaciones independientes; su Undo recrea los tramos y reaplica
la ocurrencia planificada. Editar resultado ensucia solo el último tramo.

El notifier suprime durante un segundo avisos tras reset/escrituras propias y
cancela el debounce pendiente, evitando realimentación. Un cambio externo dentro
de esa ventana puede verse en la siguiente lectura periódica/manual. Calendarios
visibles desaparecidos se omiten con warning sin invalidar los restantes; un error
de escritura pendiente mantiene prioridad sobre ese aviso. EventKit se resuelve
por IDs/ocurrencias/marcadores después de reset, sin conservar EKObjects.

F3/F4 mantienen pendientes agenda/Empezar, overrides profundo/superficial y editor.
No deben inferir tiempo efectivo restando extremos de eventos con pausas fusionadas,
ni tratar `calendarEvent` de sesión (compatibilidad del primer tramo) como lista de
eventos. Sus consultas de agenda siguen necesitando estado separado de preparación.
Preparación congela su contexto durante el activo para conservar el espacio del
chip aunque el evento propio desaparezca de las lecturas en directo. El tooltip
explica las nuevas escrituras y Undo. No se ha cambiado la presentación de
Historial ni añadido contador de pausas.

### Dependencias que se permiten

- Un módulo web importa su dominio o `shared/`. Solo `main.js` conecta dominios.
- Excepción explícita: el cargador de estado importa las reglas puras de sonido y
  URL de YouTube para normalizar preferencias heredadas. No importa engines ni vistas.
- Las acciones reciben efectos como callbacks; no importan DOM ni implementaciones
  de almacenamiento/puentes. Las vistas reciben callbacks; no importan clientes/players.
- Los proxies de lectura rechazan escrituras normales, borrado y mutación de arrays.
  Los puertos congelados impiden añadir campos y limitan preferencias por dominio.
  Son controles contra errores de programación, no una barrera de seguridad JavaScript.
- `calendar-ledger.js` es el adaptador de integración del registro: conserva identidad
  para respuestas asíncronas, ignora guardados tardíos de registros eliminados y
  marca restauraciones después de confirmar eliminaciones. No decide inicio/cierre.

### Coordinación entre funcionalidades — 22/10/2026

Las vistas no ordenan renderizar otras funcionalidades. Main conecta la actualización
de sesión con sonido/historial, y el render de Historial con los ajustes de Calendario.
Progress-view representa registros/gráfico/meta; los comandos siguen en sus acciones.
Session-view representa sesión/reloj y emite acciones; no conoce renderizadores de
sonido ni historial. La guarda unitaria protege también estos callbacks, además de
imports. Así un cambio de presentación local no equivale a cambiar una integración.

```mermaid
flowchart TD
  M[main: composición compartida] --> S[Vista de sesión y reloj]
  M --> P[Vista de progreso]
  M --> A[Vistas de sonido]
  M --> C[Vista de Calendario]
```

Compartir un componente estable sigue siendo válido: el renderer del reloj sirve
Temporizador/Cronómetro y estados de preparación. Sus consumidores se comprueban
cuando cambia ese componente. No se duplica un reloj por modo ni se crean archivos
compartidos que solo reexporten funciones para ocultar dependencias.

La verificación por impacto y evidencia sustituye la completa universal: véase
TESTING. Decisión: aprovechar límites comprobados y snapshots verdes por grupo;
trade-off: exige mantener mapa/guardas y conservar informes. Sin evidencia compatible,
o ante estado/protocolo/composición/herramientas desconocidas, se amplía hasta completa.

### Mapa nativo

| Carpeta | Responsabilidad y frontera |
|---|---|
| `App/` | Composición, ventana, menús y ciclo de vida; conecta contratos, sin evaluar JavaScript |
| `Web/` | Transporte, esquema local y adaptador IFrame. WebBridge decodifica peticiones, correlaciona requestId y publica resultados |
| `Playback/` | PlaybackCoordinator selecciona proveedor local/YouTube, pausa el anterior, destruye YouTube al salir y publica solo el proveedor vigente |
| `Audio/` | Biblioteca, importación y reproducción AVFoundation; estado privado, sin conocer YouTube ni el host |
| `YouTube/` | Controller de reproducción/restauración y cola; YouTubePlayback permite adaptadores WebKit y memoria, sin conocer Audio ni el host |
| `Calendar/` | CalendarHandling y políticas del evento; EventKit perezoso, fixture inyectado desde App |
| `State/` | Lectura, copia y escritura atómica del archivo, directorio recibido |
| `StatusBar/`, `Notch/` | Presentación nativa de NativeStatus y emisión de Command; estado visual encapsulado |
| `Protocol/` | Vocabulario, solicitudes y snapshots compartidos con JS |
| `Verification/` | Adaptadores y runtime aislados; ningún dominio depende de estos tipos |

`YouTubePlayer` conserva el contrato de snapshot: para vídeo individual omite
getPlaylist/getPlaylistIndex porque la selección nativa suministra lista e índice;
las listas mantienen lectura en vivo. No cambia frecuencia de sondeo ni
configuración audiovisual. El controller deduplica snapshots periódicos; una
petición pendiente garantiza la siguiente publicación incluso sin cambios, también
si comparte un sondeo en curso. `sound.js` persiste el parche de índice, tiempo y
shuffle solo cuando algún valor cambia, conservando las fronteras de guardado.
Estos cambios reducen operaciones redundantes comprobadas; CPU/energía y batería
siguen sin medir.

Los motores, el renderer del dial y el notch ya encapsulaban su estado. Se revisan
como unidades completas; repartir sus detalles en más archivos no aportaría por sí
solo aislamiento. Los frameworks AVFoundation/EventKit/AppKit siguen donde se usan.

### Contratos y acoplamientos conservados

`window.deepWork` mantiene state, audio, elapsed, checkpoint, tick, command,
exportText, audioStatus, musicImported, calendarResult, calendarRequest,
syncCalendar y configureCalendar. Se conservan nativePause y los globals usados
por la verificación; el acceso público mutable a state sigue siendo una excepción
por compatibilidad. Los módulos de producto no consultan esos globals.

Hay un único documento persistido. Sesión e Historial comparten las operaciones
sobre registros y la cola de compensación; Calendario accede a ella mediante su
ledger. El guardado de ese agregado y los cambios de protocolo/composición tienen
consumidores reales amplios. Esta arquitectura reduce escrituras accidentales y
búsquedas, pero no promete independencia total, pruebas siempre locales ni tiempos
instantáneos. El render coordinado y las interfaces JSON se conservan.

### Cómo mantener los límites

`tests/unit/architecture.test.js` comprueba imports relativos existentes, ausencia
de ciclos, dependencias permitidas por dominio, pureza de acciones, vistas sin
escrituras directas y composición con puertos acotados. En Swift comprueba dirección
de dependencias, independencia de motores y que el puente delegue selección en
Playback. Son guardas léxicas, complementadas por comportamiento; no equivalen a
módulos separados del compilador ni analizan todas las formas posibles de JS/Swift.

`tests/unit/state-access.test.js` prueba permisos reales, reemplazos observables,
borrado/deshacer con fallo y sincronización tardía. `native-audio` prueba también
el cambio de proveedor contra el motor silenciado y el adaptador YouTube en memoria.
No se añaden dependencias, hooks ni procesos permanentes. Las guardas forman parte
de `unit`, que descubre automáticamente cada `.test.js`.

Para ampliar una capacidad: localizar su dueño en esta tabla, extender su contrato,
añadir comportamiento significativo y revisar consumidores. Actualizar aquí si
cambia una responsabilidad y en `verification/groups.py` si cambia el impacto.
Una dependencia nueva entre funcionalidades debe justificarse y verificarse, no
silenciar la guarda. Resultados y limitaciones en `verification/RESULTS.md`.

## Historial de decisiones y refactorizaciones anteriores

La web se organiza por dominio, con reglas puras, adaptadores y vistas dentro de cada dominio. `main.js` es la raíz de composición: carga el store, conecta callbacks entre dominios, registra órdenes/atajos, delega el tick y publica el contrato con Swift. No hay bundler, npm, clases de servicio ni contenedor de dependencias.

## Mapa de dominios y capas

```text
web/
  main.js
  index.html / style.css
  state/store.js
  shared/
    format.js / dom.js
    native-bridge.js / native-status.js
    navigation-view.js / notice-view.js
  session/
    session.js
    session-actions.js
    session-view.js / completion-view.js
  progress/
    progress.js / progress-view.js
  calendar/
    calendar.js / calendar-client.js / calendar-view.js
  sound/
    sound.js / playback-intent.js
    sound-player.js / native-audio-engine.js / web-audio-engine.js / sound-view.js
```

| Dominio | Reglas independientes del entorno | Adaptación y presentación |
|---|---|---|
| Sesión | Transiciones que devuelven datos nuevos; elapsed, cierre, validación decimal 1–1440; reloj recibido como argumento | Actions controla ciclo, guardado confirmado, recuperación, deshacer, nota, checkpoint y pausa con reloj inyectado. Vistas pintan snapshots y controlan editor y confirmación sin modal |
| Progreso | Fechas locales, siete días, totales, objetivos recientes y exportación con reloj explícito | Historial, gráfico, opciones de meta/Calendario y borrado/deshacer; sincronización inyectada |
| Calendario | Selección del destino pendiente, selección de escrituras y datos de sesión que recibe EventKit | Cliente serializa solicitudes, reintentos y tombstones; vista muestra selección y avisos |
| Sonido | Selección, intención de reproducción, rechazo de estados obsoletos y preferencias persistidas | Playback intent controla pending, respuestas obsoletas y reproducción tras conectar; engines NativeBridge/WebAudio ejecutan; vista gestiona biblioteca, controles y errores |
| Estado | Forma inicial y migración en `loadState`, sin consultar globals | `createStore` recibe almacenamiento y puente; persiste en store nativo o clave `deep-work-v1` |
| Shared | Formato y presentador del estado nativo | `$`, navegación, aviso/deshacer y transporte nativo |

La construcción del evento (título, notas, fechas y búsqueda por identificador) sigue en `native/Calendar/`: no se duplica en JS. `calendar/eventSession` conserva el payload completo y fija el destino original.

## Regla de dependencias

Las reglas de `session.js`, `progress.js`, `sound.js`, `calendar.js` y `shared/format.js` no conocen DOM, window, almacenamiento, WebKit ni adaptadores. Las reglas reciben datos y, cuando procede, `now`; devuelven datos. Los controllers `session-actions.js` y `playback-intent.js` reciben adapters de efectos explícitos y no acceden directamente al entorno ni importan sus implementaciones. La misma guarda de arquitectura los protege. Las vistas importan utilidades puras/DOM y reciben acciones como callbacks desde main. No importan clientes ni players. Los adaptadores importan reglas, nunca al revés. `native-bridge.js` es el único acceso a `webkit` de toda la web.

`tests/unit/architecture.test.js` protege estas dependencias y el acceso único al puente. El estado mutable compartido se mantiene en las capas externas por compatibilidad: los consumidores del contrato pueden modificar `deepWork.state`. Las funciones puras no lo capturan.

## Contratos preservados

`window.deepWork` expone state, audio, elapsed, checkpoint, tick, command, exportText, audioStatus, musicImported, calendarResult, calendarRequest, syncCalendar y configureCalendar, con getters para state y audio. `suggestion` se retiró junto con todos sus consumidores en la simplificación. Swift invoca las funciones a través de `callWeb`; `window.nativePause` conserva el callback de suspensión/cierre.

`main.js` publica únicamente `$` y `animateDial`, más getters de `state`, `nativeAudio`, `source` y `audioContext` para los scripts de verificación. Los scripts se adaptaron a los controles y al cierre vigentes. La exposición global es solo una frontera de compatibilidad; los módulos se comunican por imports y callbacks, sin consultarla.

## Violaciones restantes y límites

| Ubicación | Situación | Tratamiento |
|---|---|---|
| Núcleos puros web | Sin dependencia exterior detectada por la guarda de arquitectura | Mantener prueba en `unit` |
| `window.deepWork.state` y globals de verificación | Acceso mutable público heredado; excepción consciente de encapsulación en la frontera, no dependencia de los núcleos | Preservado por contrato; retirarlo exige otro encargo |
| Composición / vistas | Render coordinado mediante callbacks y store compartido; interfaz de algunos factories todavía amplia | Deuda de simplicidad, sin service locator; reducir solo con nuevos casos caracterizados |
| `native/` | Separación por dominios, adaptadores Web y composición App | Véase sección nativa; contratos dinámicos y dependencias del sistema conservados |

## Registro de decisiones

| Decisión | Evidencia y motivo |
|---|---|
| Módulos ES sin bundler | `<script type="module" src="main.js">`; Node 24 permite importar los `.js` ES desde las pruebas sin package.json |
| `deepwork://app/` mediante WKURLSchemeHandler | El primer `core` sobre `loadFileURL` no inicializó deepWork (`20261017-141447-781022`). Un segundo diagnóstico con espera acotada confirmó que file tampoco inicializaba en cinco segundos (`20261017-141625-995868`). El esquema del bundle sí ejecutó módulos e imports y pasó core (`20261017-141646-265172`) |
| Espera acotada en el arranque de verificación | Con módulos, didFinish puede preceder a su ejecución; la verificación espera deepWork hasta cinco segundos antes de ejecutar sus scripts. No cambia el contrato JS ni el flujo normal |
| Origen y estado | WKWebView ya usa `nonPersistent`; no había localStorage persistente del origen file que migrar entre procesos. La fuente nativa continúa inyectándose a documentStart. Se mantienen prioridad nativa, fallback y clave `deep-work-v1`; prueba de WKWebView aislada y unitarias verifican ambos caminos |
| Secuencia de extracción | Caracterización antes de extraer, luego shared/format, state, progress, session, calendar, sound y composición; commits separados de pruebas, estructura y documentación |
| Rarezas | Se conservan WEB-01–03 en TECH-DEBT; WEB-04 registra el timeout intermitente de restauración de la segunda suite, de causa no aislada. Ninguna corrección funcional de esas rarezas se mezcla |

Durante la extracción web no se instaló la app, hizo push/merge ni reorganizó Swift. La app normal, sus datos y las integraciones reales permanecen fuera de la verificación de este encargo.

## Revisión cualitativa

Juicio del modelo, no métricas ni porcentaje de cobertura: arquitectura web 9/10 (regla de dependencias comprobada; frontera mutable heredada), simplicidad 8/10 (listas de callbacks amplias), legibilidad 8/10 (algunos renderizadores largos) y seguridad del refactor 9/10 (caracterización, unitarias y e2e; integraciones reales fuera de alcance). Para mejorar: reducir coordinación y renderizadores en otro bloque caracterizado, y mantener las fronteras Swift descritas en la continuación nativa. Estas valoraciones no sustituyen los resultados observados de TESTING y RESULTS.

Puerta final: la primera completa pasó 411 checks; la segunda falló en restauración YouTube y el retry puntual pasó. Los 412 casos finales se comprobaron de forma repartida, sin una tercera completa. Véase `verification/RESULTS.md`; después, la revisión del coordinador ejecutó una completa sobre el HEAD final con código 0 y 412 checks (`verification/runtime/20261017-152437-953268/`); la fase 5 web queda done.

## Arquitectura nativa — fase 5

```text
native/
  App/
    main.swift                 # arranque y composición de runtime
    AppDelegate.swift          # composición de dominios y ciclo de vida
    MainWindow.swift           # configuración de la ventana
    AppMenu.swift              # menús y paneles del delegado
    RuntimeOptions.swift       # valores y efecto de arranque inyectables
  Web/
    WebBridge.swift             # mensajes, respuestas JS, reloj y navegación
    BundleSchemeHandler.swift  # recursos del bundle bajo deepwork://app/
    YouTubePlayer.swift         # ventana invisible, WebKit y API IFrame
  State/StateStore.swift       # lectura, copia ante corrupción y escritura atómica
  StatusBar/StatusBarController.swift # texto, tooltip, aviso y actividad de macOS
  Audio/audio.swift            # biblioteca, importación, ruido y AVAudioPlayer
  YouTube/
    youtube.swift              # intención, restauración, permutación y sondeo
    YouTubePlayback.swift      # verbos de dominio y snapshot tipado del reproductor
    YouTubeQueue.swift         # permutación, historial y restauración de IDs
    YouTubeRestore.swift / YouTubeState.swift # valores de entrada y estado tipados
  Protocol/BridgeProtocol.swift # vocabulario wire y decode de status/audio/órdenes
  Calendar/
    calendar.swift             # adaptador EventKit
    CalendarHandling.swift     # contrato con dos implementaciones
    CalendarSession.swift      # selección, fechas, título y notas
  Notch/notch.swift             # modelo, vistas, panel y snapshots genéricos
  Verification/
    NativeRuntime.swift        # argumentos, fixtures y selección de modo
    VerificationController.swift # mensajes de prueba, espera de módulos e informes/captura
    CalendarFixture.swift      # backend JSON de calendario aislado
    NotchVerification.swift    # capturas offscreen y demo existente
    MemoryYouTubePlayer.swift  # segundo adapter de YouTube, sin WebKit
```

`scripts/build.sh` compila con un glob todos los Swift anidados, en orden. `verification/runner.py` compila `native/Audio/audio.swift` directamente para la prueba aislada de AVFoundation.

### Dependencias y decisiones nativas

- `App/` crea dominios, adaptadores Web, estado, barra de menús y opciones. Conecta callbacks y ciclo de vida. `main.swift` solo crea NSApplication, runtime y delegado, mantiene su vida y ejecuta el run loop.
- Audio, YouTube, Calendar, State y Notch no nombran AppDelegate, WKWebView ni tipos de verificación y no leen argumentos. La guarda unitaria escanea los tipos declarados en las carpetas externas y rechaza sus referencias desde dominios; también prohíbe WebKit y comandos de verificación allí.
- `WebBridge` registra store/status/audio/calendar y conserva los payloads y globals. Solo Web/ y Verification/ evalúan JS. El reloj nativo sigue compensando el throttling de WebKit en ventanas ocultas. El scheme handler mantiene la validación de origen y ruta del bundle.
- YouTube conserva restauración, permutación, historial, reintentos y tiempos. `YouTubePlayback` ofrece verbos de dominio y snapshots tipados, implementados por el host WebKit y el adapter en memoria. `YouTubePlayer` contiene la ventana invisible, el JS IFrame y sus callbacks de navegación; recibe la API embebida desde la composición. Véase ronda 2.
- Calendar tiene dos implementaciones reales de `CalendarHandling`: EventKit y el fixture JSON. El runtime decide cuál construir; el dominio no sabe qué modo ejecuta. Ambos reutilizan `CalendarSession` para selección del calendario, fechas, títulos y notas. EventKit sigue construyéndose de forma perezosa y los permisos siguen ligados a la solicitud explícita.
- `RuntimeOptions` concentra ganancia silenciada, visibilidad, presentación, paneles, aviso final, notch, apariencia y directorio. Solo `Verification/NativeRuntime.swift` interpreta los flags. La composición inyecta el observador de activación y conecta la sesión de verificación opcional.
- `StateStore` recibe el directorio y conserva las dos lecturas, la validación asimétrica, la copia y los errores existentes. Menús y ventanas permanecen en AppKit, con sus selectores originales en una extensión del delegado.
- Los scripts, claves de informes, state.json y mensajes no se versionan ni migran en este cambio. Los comentarios conservados explican throttling, límites de rutas, recuperación y orden de restauración; se expanden las sentencias comprimidas.

### Límites y violaciones restantes

No se detectan dependencias de los dominios hacia App, Web o Verification con la guarda estática. Es una comprobación léxica, no un sistema de módulos Swift ni una prueba de ausencia de efectos.

La serialización conserva nombres JS y objetos JSON por contrato. StatusBar/Notch reciben `NativeStatus`, Audio/YouTube reciben `AudioRequest`, y Notch emite `Command`. El payload de Calendar y los snapshots de salida conservan diccionarios; no se ha tipado todo state.json. Audio/EventKit/AppKit/SwiftUI siguen como adaptadores dentro de sus dominios; `CalendarSession`, `YouTubeQueue` y los valores de restauración se pueden comprobar sin esos frameworks. No se afirma que toda la capa nativa sea pura ni independiente de los frameworks del sistema. `AppMenu` es una extensión de AppDelegate y conserva acceso al estado de composición para los paneles; separar esa superficie en objetos adicionales no aportaba un límite nuevo en este encargo.

Las rarezas NAT-01–06 se conservan en TECH-DEBT. WEB-04 sigue abierta; NAT-04 documenta una hipótesis estática, sin causalidad demostrada. La suite silenciosa no verifica EventKit/YouTube reales, la app instalada, paneles con foco, escucha física, animaciones/VoiceOver ni fallos reales de almacenamiento.

### Evidencia de cierre nativo

Build y suite completa sobre el código final: código 0, **414 checks**, `verification/runtime/20261017-155133-969786/`; una sola completa, sin retry. Los dos checks nuevos protegen las fronteras Swift. Auditoría de 27 informes: sin activación, item invisible, audio silenciado y ganancia cero. Nueve capturas del notch fuera de pantalla y prueba AVFoundation sin cambiar el volumen del sistema. Main 490 → 9 líneas; clase AppDelegate 450 → 149 más extensión de menús/paneles (93). Véanse RESULTS y el plan para pasos, commits y límites.

## Ronda 1: módulos web más profundos

Base `b3249a3`, rama `refactor/deepen-modules`. Swift y el protocolo web↔native quedan para ronda 2. No hay dependencias nuevas.

- **Session module (`session-actions.js`)**: `start(objective)`, `pause(reason, at)`, `resume()`, `finish()`, `continueWorking(draft)`, `saveReview(quality, result)`, `discardReview(draft)` y `command(name)` concentran el ciclo. `tick(now)` detecta fin y aplica checkpoint al superar estrictamente 15 000 ms. `snapshot(now)`, `refresh(now, clockOnly)`, `elapsed(at)` y `checkpoint(now)` permiten pintar y conservar el contrato heredado. `endBlock` queda dentro de las transiciones, sin exposición al caller. `onChange({active, elapsed, remaining}, clockOnly)` entrega la misma identidad activa; no es una copia inmutable del store público.
- **Adapters de sesión**: storage guarda; sound prepara/inicia/pausa/termina; presentation presenta transiciones, aviso y deshacer; training calcula sugerencia; calendar sincroniza. Reloj e identificador son inyectables. Los valores de objetivo y revisión llegan desde main; el module no consulta DOM ni conoce `nativeAudio`. La vista no decide el fin ni envía estado nativo. Atajo, botón y command de pausa cruzan `command('toggle')`.
- **Playback intent (`playback-intent.js`)**: selección, play/pause/toggle, conexión, pista, volumen y recepción de estado. Posee request ID, pending y play-after-connect; mantiene los payloads, el orden pause/status/select/play y las dos fronteras de persistencia existentes. Inyecta un engine y un único `onChange(change)`; los cambios distinguen presentación parcial/completa para conservar los puntos donde refrescar el reloj puede terminar la sesión.
- **Seam de engine con dos adapters reales**: NativeBridge (`native-audio-engine.js`) entrega mensajes y snapshots del motor que confirma estado; WebAudio (`web-audio-engine.js`) conserva contexto, fuente, ganancia, buffers y generación original. `reportsPlayback` describe si el engine confirma por respuestas asíncronas o expone reproducción local; la intención conserva esa diferencia heredada. `sound-player.js` compone engine e intención y ofrece los getters de compatibilidad. No se comparte ruido con Swift.
- **Globales**: búsqueda por nombre con `rg` en verification, native/Verification y tests antes de retirar alias; las coincidencias de funciones importadas, métodos, texto y variables locales no requieren globales. `verification/audio.js` sí usa `state` global, además de las referencias indicadas en la revisión. Se preserva. Verification usa ocho funciones de `deepWork` (elapsed, checkpoint, command, exportText, suggestion, calendarRequest, syncCalendar y configureCalendar), además de state/audio. El contrato completo conserva sus doce funciones, incluidas las respuestas que consume Swift.

Deletion test (juicio de diseño): borrar Session devuelve ciclo, reloj, checkpoint y pausa a main/vista; borrar Playback intent reparte pending, obsolescencia y conexión entre callers/engines. Ambos aportan locality y leverage. Los factories de composición no se presentan como módulos profundos. Las seam de efectos tienen adapter de producción y falso de pruebas; la seam de engine tiene dos implementaciones de producción.

Protección nueva: pruebas de acciones con reloj/adapters falsos (identidad, tiempos, orden, pausa forzada/manual, borrador/deshacer, guardado, checkpoint y fin); pruebas de intención con engine falso (obsolescencia, reconexión, cancelación y engine local). La guarda de arquitectura incorpora ambos controllers. Los escenarios WKWebView permanecen intactos; véase RESULTS para ejecución final y límites.

Puerta final de ronda 1 comprobada: una suite completa, código 0, 423 checks sobre `c481c41`, `verification/runtime/20261017-172629-507285/`; 27 informes inactivos/silenciados y nueve capturas offscreen. Sin retry ni reproducción de NAT-07. Resultados completos y límites en RESULTS.


## Ronda 2: protocolo tipado y YouTube

`web/shared/protocol.js` concentra canales, acciones de audio/calendario, órdenes, prefijos, sonidos y claves compartidas. Los callers de transporte y constructores de mensajes importan ese vocabulario. Las propiedades JS siguen usando acceso normal por nombre; no hay generación de código ni cambios en las formas JSON o en state.json.

`native/Protocol/BridgeProtocol.swift` declara el mismo vocabulario. WebBridge decodifica una vez cada petición de audio y status a `AudioRequest` y `NativeStatus`; conserva los defaults por campo del código anterior, incluido remaining opcional para que Notch mantenga el último texto si falta. La acción de audio se decodifica a enum una vez y conserva el nombre original para el error heredado de acción desconocida. Audio y YouTube reciben peticiones tipadas; StatusBar y Notch reciben status tipado con `[StatusTrack]`. Notch construye `Command` con casos para órdenes simples, sonido, pista y volumen; la conversión a string queda en la salida hacia `deepWork.command`. La restauración del archivo se convierte a `YouTubeRestore` en AppDelegate, junto a la lectura del store, antes de entrar al controller.

El decode es deliberadamente permisivo por compatibilidad: un cuerpo de tipo incorrecto se ignora en el bridge; los campos opcionales inválidos conservan los defaults anteriores. Fase y sonido de status siguen siendo strings para no imponer validaciones nuevas sobre valores heredados. Calendar mantiene su interface de diccionarios existente y usa el vocabulario común de acciones; sus dos adapters no se rediseñan en esta ronda. Los diccionarios de snapshots de salida son serialización, no entrada a los cuatro consumidores migrados.

`YouTubePlayback` es la seam del reproductor: `load`, `play`, `playAt`, `seek`, `pause`, `setVolume`, `poll` → `YouTubePlayerSnapshot` y `stop`, más el timeout de conexión ya existente. El callback de cada comando conserva el sondeo posterior y la comprobación de generación; la composición conserva 18 s en producción y 2 s con la API embebida. Solo `Web/YouTubePlayer` construye/evalúa el JS IFrame, incluido el sondeo literal anterior. Su operación `embeddedCommand` sigue restringida a la API embebida y permite las inyecciones de los tests existentes; reutiliza el callback del controller con captura de generación, y el controller no recibe scripts.

La seam tiene dos adapters: `YouTubePlayer` sobre WKWebView y `Verification/MemoryYouTubePlayer` en memoria. `YouTubeQueue` posee la permutación, cursor, historial y normalización de restauración; conserva orden, selección aleatoria y casos de borde. El controller conserva el reloj/reintentos y la coordinación de buscar solo cuando coincide índice y existe videoID. Esa política ya se prueba con el fake, sin WKWebView. `audioSettingsPatches` sigue siendo la regla JS pura de persistencia de la respuesta y conserva sus dos fronteras de guardado.

Deletion test (juicio de diseño): borrar el protocolo volvería a repartir vocabulario y casts entre callers; borrar los verbos del player devolvería JS IFrame al controller y obligaría a su fake a interpretar scripts; borrar Queue devolvería invariantes de permutación e historial al controller. El fake cruza la misma interface que producción, por lo que la seam es real. No se afirma que desaparezcan los riesgos de latencia de WebKit: WEB-04/NAT-04 siguen abiertas.

Pruebas: contrato léxico JS/Swift (conjuntos de vocabulario y claves reales de NativeStatus), caracterización exacta de mensajes, guardas Swift y pureza JS, y grupo `native-policy` compilado por el runner existente con Foundation y sin UI. Este grupo comprueba decode, restauración, shuffle, historial, reconciliación, volumen inválido, sondeo obsoleto y forma inicial de salida. `notch-snapshots` se puede seleccionar por separado y continúa siendo offscreen. No se añaden dependencias ni se cambian tiempos/reintentos.

Dos cambios de conducta están separados de la estructura: el cierre comunica el error de escritura con el evento storage-result ya existente; el volumen ausente/no finito del IFrame usa 20 para comandos y no fuerza un optional. Las demás rarezas permanecen. Evidencias, incidencias y puerta final en RESULTS, sección de ronda 2.


Puerta final de ronda 2 comprobada sobre `26b778b`: build sin warnings nuevos y una suite completa terminada, código 0, **456 checks** (`verification/runtime/20261017-175715-278076/`). Un intento parcial previo quedó detenido antes de la última sustitución de constantes de arranque; no se presenta como suite completa. Auditoría: 27 informes inactivos/invisibles/silenciados, nueve PNG offscreen y AVFoundation sin cambio de volumen del sistema. WEB-04/NAT-04/NAT-07 siguen abiertas; detalle e incidencias en RESULTS.

## Simplificación: cierre confirmado y datos compatibles

Esta sección sustituye las descripciones históricas de revisión y entrenamiento de las rondas anteriores. Se mantienen los módulos y la guarda de dependencias; no se añade infraestructura.

- `session-actions.js` conserva start/pause/resume/finish/command/tick/snapshot/checkpoint. Retira continueWorking/saveReview/discardReview y el adapter training. Añade recover, undoFinish interno, updateNote y clearCompletion. La confirmación transitoria pertenece al módulo, no se persiste como un activo. `closing` impide cierres simultáneos y estados nativos intermedios durante la escritura.
- `finish` captura el tiempo efectivo, deduplica por ID, inserta el registro y limpia active. Espera el resultado del almacenamiento antes de publicar `finished` y la confirmación. Si falla, revierte la inserción y conserva el bloque pausado con aviso visible. `recover` aplica el mismo camino a un `active.phase === 'review'` antiguo, reutilizando el registro si ese ID ya existe.
- El adapter de almacenamiento devuelve boolean o Promise de boolean. El canal `store` mantiene su string JSON; WebBridge responde ahora a cada escritura con el evento existente `storage-result`, `detail: false` en éxito y `true` en fallo. El store resuelve confirmaciones FIFO, según el orden de mensajes del bridge. Sin ID nuevo, versión nueva ni cambio de forma del archivo. La ruta de terminación nativa conserva su guardado final y su aviso de fallo.
- Deshacer guarda primero la retirada del registro y el activo pausado con nota, sin endedAt: si se continúa y termina otra vez debe recibir la fecha del nuevo cierre. Cuando existe evento o escritura pendiente en Calendario, añade un tombstone a `calendarDeletions`, conservando allí la fecha anterior. El sincronizador existente elimina o restaura el evento, mantiene el destino y reconcilia respuestas en vuelo; volver a terminar reutiliza el mismo ID. Un fallo de esa escritura restaura el registro y la cola anteriores. Añadir nota persiste antes de confirmar y marca el evento para actualizarlo.
- La fase de status `finished` reemplaza `review`: check/clic para abrir en notch, tooltip de sesión guardada y detector nativo `running → finished`. La transición se emite solo después del acuse de persistencia. Se retiran coordinadamente `Command.distraction` y la clave de status interruptions en JS/Swift; Swift rechaza la orden retirada y JS ignora órdenes desconocidas. No se mantiene un no-op nombrado. Las órdenes de sonido/pista/volumen y sus motores permanecen.
- `settings.minutes`, meta, configuración/colas de Calendario y datos de audio conservan sus valores. Los bloques nuevos no crean interruptions, quality ni campos de récord continuo. Los campos antiguos, result y notas siguen cargándose y exportándose; no se purgan claves ni se sube version 1. La retirada de la línea de distracciones solo afecta a las notas generadas en escrituras futuras de Calendario, no provoca una reescritura masiva de eventos existentes.

Pruebas unitarias fijan tiempo efectivo, pausa/restauración, exportación antigua, cierre único manual/natural, recuperación por ID, fallo visible, espera del acuse y deshacer con nota/compensación. El harness nativo ejercita fallo real del validador sobre su fixture aislado y el backend de Calendario falso. No escribe estado personal ni prueba EventKit real. Evidencias finales y límites en `verification/RESULTS.md`, «Simplificación».


## ADR — preparación de sesión y verificación (21/10/2026)

Estado: implementado, conservando el diseño y formato persistido.

La preparación y revalidación del evento pertenecen a
`web/calendar/session-preparation.js`. Su API entrega contexto de presentación,
duración y una solicitud `{minutes, plannedEvent}`; posee descarte, duración
separada y restauración del objetivo libre. Recibe ajustes/eventos/estado activo
como consultas y reloj explícito, sin DOM ni escritura al calendario.

```mermaid
flowchart LR
  V[preparation-view] --> P[session-preparation]
  P --> C[calendar-client: actualizar/validar]
  P --> R[Solicitud normalizada]
  R --> S[session-actions]
  S --> E[Persistencia y audio]
  S --> Y[Sincronización al cerrar/deshacer]
```

`session/preparation-view.js` presenta chip, aviso y acciones con los mismos
nodos/estilos. `calendar-view.js` conserva ajustes, overrides y avisos de conexión.
`main.js` conecta estas piezas; no compara eventos ni calcula duración de planes.
`session-actions.js` y `session-view.js` reciben minutos, sin importar reglas de
Calendario. La guarda de arquitectura impide reintroducir esos imports. La
preparación no reemplaza la sincronización/deshacer ya existente.

Se descartó un rediseño completo del store o un bus de eventos: el estado mutable
persistido sigue compartido, y las integraciones de cierre/deshacer conservan sus
pruebas. Estas fronteras reducen dependencias de la zona cambiada; no declaran
independencia total de todos los dominios. Pruebas rápidas del contrato en
`tests/unit/session-preparation.test.js`; conexiones reales en grupos core/calendar.

Navegación operativa vigente en AGENTS.md. El mapa histórico anterior documenta
las fases de extracción; esta sección actualiza preparación/foco que se añadió después.

### Tipos de trabajo (22/10/2026)

`shared/work-kinds.js` posee IDs persistidos, etiquetas y tokens; las reglas de
Sesión y Progreso lo consumen sin DOM. Sesión posee `settings.kind` y fija el tipo
al iniciar (foco planificado: deep). Progreso lee el activo por puerto de solo
lectura para sumar cada tipo y corrige el tipo de registros guardados con escritura
confirmada/rollback. `shared/work-kind-view.js` reutiliza la corrección nativa en
cierre e historial. El documento JSON permanece versión 1; Swift conserva campos
adicionales y no necesita cambios de protocolo. La lectura usa deep para registros
sin kind o con valor desconocido, sin normalizar/regrabar el historial completo.


## Decisión: contratos de verificación por módulo — 23/10/2026

Problema: un cambio de foco/local podía repetir matrices y reinicios ajenos;
la revisión posterior a una puerta costosa volvía a invalidar su evidencia.
`verification/contracts.py` reúne dueños, estado/API, consumidores y grupos de
feedback, integración y visuales. groups.py consume esa fuente, mantiene las
cadenas y el fallback conservador. check prepara feedback/visual según contrato
y exige evidencia trazable de revisión antes de iniciar trabajo costoso.

Se conserva el runner stdlib y WKWebView aislado. No se introduce framework de
monorepo, análisis AST que ignore callbacks ni una caché basada en Git. La revisión
registrada atesta decisiones del agente y enlaza feedback/PNG; no demuestra por
sí sola calidad ni aprobación humana. La vigencia se comprueba por contenido y
entorno. La ventaja es adelantar fallos y conservar evidencia válida; el coste
es mantener contratos cuando cambian responsabilidades. Las guardas impiden
referencias desconocidas y eliminaciones accidentales de cobertura; las cadenas
de persistencia y restore siguen juntas. No se afirma independencia por carpetas.

### Guardas F2 (23/10/2026)
Nativo decide `ownedWithoutGuests` desde organizador, invitados, permiso de escritura
y estado del evento. Un plan ajeno/compartido crea un tramo separado en el destino;
la referencia `separate` conserva esa decisión al reintentar y borrar. Todos los
tramos nuevos devuelven firma escrita de inicio/fin/título/notas. El ledger conserva
`calendarConflict`, pendiente pero excluido del retry automático. Las lecturas no
resetean EventKit ni silencian avisos; escrituras y cambios externos se agrupan por
debounce sin ventana ciega y sin relectura que emita otro reset.

### Agenda F3 y movimiento de ocurrencias
`calendar-client.readRange({start,end})` posee agenda, estado/revisión y datos
propios; nunca reemplaza `getUpcoming`, que sigue alimentando la preparación.
`agenda-view` solo representa esos datos y emite inicio/override. `calendar.js`
posee agrupación temporal, clasificación por serie y cálculo compartido de fin
para el aviso y movimiento. `session-preparation.startEvent` relee y valida la
ocurrencia elegida entre visibles; entrega plan, minutos y kind. `session-actions`
acepta kind como dato sin importar Calendario. main compone estos puertos.
`overlap-view` posee únicamente confirmación y compensación temporal (8 s), y
emite `moveOccurrence`. El puente JS/Swift transporta evento esperado e inicio/fin;
nativo resuelve identidad+ocurrencia, compara fechas/título/notas, comprueba
organizador/invitados/permiso actuales y escribe `.thisEvent`, conservando duración.
Los tramos Deep Work no pasan por este comando. F4 reutiliza el transporte de lectura con `readSchedule` y estado independiente;
las ediciones de tramos pasan por Sesión/ledger.

## Transición Swift B0/B1 — 24/10/2026

La app habitual sigue compuesta por `native/App` + `web`; no cambia su entrada ni
sus datos. El reemplazo aislado vive en `native-swift/` y se compila en targets
reales por `scripts/swift_targets.py`: Sessions → reglas Foundation; Infrastructure
→ almacenamiento/reloj; SessionUI → AppKit y dial gráfico nativo; Contracts →
intenciones D2D; Composition → único punto de conexión. Los consumidores acceden
por `interfaces/` y las superficies del proveedor en `apis/domain_to_domain`.

Un controlador de Sesiones posee active/records por archivo inyectado; los puertos
de consulta devuelven valores. El ledger recibe un puerto que solo admite
metadatos de Calendario. Las features active/history tienen escrituras diferentes
sobre una misma transacción; no compiten como dueños. El nuevo adaptador reutiliza
StateStore y conserva el documento v1 y campos ajenos. El legacy nunca se conecta
a ese archivo durante la transición. El reloj se inyecta y no crea timers internos.

Inventario completo, cobertura y APIs de integración B2:
[referencia B0](swift-migration/B0-INVENTORY.md),
[contratos B1](swift-migration/B1-CONTRACTS.md),
[estado vivo](swift-migration/STATUS.md). El corte del arranque y la retirada del
puente general quedan para B3, después de migrar los consumidores inventariados.
