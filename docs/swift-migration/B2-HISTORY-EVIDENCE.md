# B2 — Historial y Progreso

Responsable: Sol implementador, coordinación/revisión/integración Astra.
Inicio UTC: 2026-10-24T22:01:37Z. HEAD inicial comprobado:
`f32dacf728ffff10cb7d3f68c41be0867ae44bfc`, árbol limpio.
Baseline único: `build/task-baseline-b2-history-20261024T220137Z.json`.
Medidor al cierre, una vez: `/tmp/deepwork-swift-b2-history-usage.json`.
Ventana compartida con otros frentes; no atribuye consumo individual.

## Dueños y conexión

- Sessions conserva el único dueño. El frente añade exclusivamente
  `Sessions/features/history/` y `Sessions/apis/domain_to_domain/history/`.
  `makeSessionHistory(reading:changed:)` resuelve el dueño existente; no añade
  requisitos a SessionsAPI ni a SessionCompletionCommands. Rechaza un lector ajeno.
- `SessionHistoryCommands`: edit por ID (patch objetivo/nota/tipo/tiempo), variante
  con expected snapshot para editor, delete, undo con recibo del mismo dueño,
  editSegment/deleteSegment con snapshot esperado. Un tramo abierto no se edita.
  Acortar limita tiempo efectivo; ampliar no suma; solapes se rechazan; borrar
  conserva índice y marcador tombstone; undo conserva el último acuse de Calendario.
  También se pueden editar tramos cerrados del activo sin cambiar su fase.
- Punto de guardado: `HistoryCommands.commit` aplica la mutación al dueño;
  `HistoryCommands.undo` y `HistoryCommands.undoActive` aplican la inversa.
  Los tres usan `owner.historyTransaction` durable del dueño, no un almacén propio. Los fallos restauran
  memoria y no anuncian éxito. Antes/después completos se conservan en el recibo.
- `HistoryChange {operation,before,after,segmentIndex}` notifica después del acuse.
  Su callback es para UI/coordinación; **no es una cola durable** ni prueba de
  sincronización Calendario. El callback solo despierta UI/reconciliador serial; B3 drena el journal por ID.
- Progress deriva siete días por fecha local de cierre/tipo (incluye activo en
  hoy), objetivos normalizados por hoy/7/30 días, porcentajes, objetivos recientes,
  meta diaria 30–600 minutos y exportación JSON versión 1. No cachea registros.
  `ProgressController(reading:storage:exporter:calendar:now:)` recibe
  `CompatibleDocument.progressSettings()`; solo escribe dailyGoalMin/objectivePeriod.
  Composition B3 obtiene `exporter = document.sessions()` del MISMO documento y
  lo inyecta como SessionRecordExporting. Shell recibe capacidades y vistas, sin
  abrir documentos ni importar Infrastructure. Exportar sin puerto falla de forma
  visible y no produce éxito ni datos parciales.
- `ProgressExportDestination.write(_:suggestedName:)` permite adaptador de Shell
  y errores de escritura. `DirectoryProgressExport(directory:)` escribe atómicamente
  `deep-work.json` solo en la ruta inyectada. Los fixtures no abren diálogos.
- `HistoryScreen(reading:commands:progress:dark:exportDestination:calendarOptions:
  transparent:notice:changed:)` es NSView hospedable, sin imports AppShell/Calendar.
  Shell reserva su cabecera/pie y entrega ese rectángulo de contenido; `transparent:
  true` permite el fondo común. `setDark`, `refresh`, `undoLastChange` son públicos.
  `notice` entrega texto y acción opcional de deshacer para el aviso fijo de Shell;
  `calendarOptions` hospeda la vista de ajustes del proveedor sin poseerlos.
  El fallback autónomo ofrece aviso/deshacer dentro del scroll. No crea timers.

## Recorridos implementados y prueba

Controles AppKit reales: vacío, listado/paginación de 20, tipo por popup, detalle
nota/valoración anterior, editor, Cancelar/Escape, fallo Guardar con borrador
conservado y reintento, borrado y deshacer con efectos en totales, metas, periodos,
Otros, días del gráfico, flechas locales y exportación. No hay escrituras desde
las vistas a un registro; solo comandos de las capacidades entregadas.

Los harness propios se descubren por manifests: `swift-history` y `swift-progress`.
`tests.dependencies: [Infrastructure]` mantiene Infrastructure fuera del grafo de
producción de UI/reglas. Fixtures reales usan CompatibleDocument/StateStore en
subdirectorios propios; fallos controlados decoran sus puertos. La restauración
incluye proceso independiente. No hay writer de state.json personal.

Se observan NSApp.isActive y visibilidad de todas las ventanas; activation policy
prohibited. Eventos NSEvent locales y performClick/sendAction, sin entrada global,
sonido, EventKit ni YouTube real. `nativeAudio.outputMuted:true` significa aquí
que no se construye ningún motor de audio; no es una medición de salida audible.

## Referencia visual

Goldens legacy preservados en `verification/swift-modules/HistoryUI/reference/`.
`sources.json` registra origen absoluto y SHA-256, procedentes de la puerta base
`20261024-214945-069340-ab3cc716` en t3-af25044f. Su escenario final es la colección
sintética de nueve objetivos de simplify-appearance.js. El fixture Swift usa
idénticos nombres, cantidades, tipos y fechas locales (24/10/2026).

Capturas claro/oscuro y 560×660/420×520: vacío, historial, fallo del editor, detalle,
borrado, opciones y día seleccionado. La comparación específica de referencia
incluye reposo, día y objetivos; el JSON mide diferencia por canal del viewport de
contenido y excluye chrome de Shell. No convierte la métrica en paridad automática.
El host de referencia solo aporta fondo/rectángulos reservados; no simula navegación.

## Ejecuciones y correcciones

- Baseline: `check.sh --snapshot ...`, retorno 0.
- Compilaciones dirigidas HistoryUI/Progress: corregidos nombres de archivo Swift
  duplicados y escapes literales del generador; luego retorno 0. No acreditan UI.
- Primer recorrido local `build/b2-history-local-run-2`: 47 checks verdes, 28 PNG;
  `build/b2-progress-local-run`: 16 verdes. Usaba puertos de archivo de fixture;
  sustituido después por el adaptador compatible real, no se reutiliza su verde.
- `check.sh --group swift-history --group swift-progress`:
  `verification/runtime/20261024-220602-960225-1b9991b9`, fallo tooling base (colisión
  HistoryUI/harnesses omitidos), sin llegar a grupos Swift. Comunicado al padre.
- Parches comunes recibidos y aplicados: ee8881d y 27a4019; commits locales
  0074452 y 7f9b962. No fueron escritos por este frente ni acreditan su entrega.
- `python3 -m unittest discover -s tests/tooling`: 45 verdes tras primer parche.
- Feedback con Infrastructure real:
  `verification/runtime/20261024-221233-583152-a76d2132`: unit 221 verdes,
  swift-progress 16 verdes (9.57 s), swift-history falla comparación estructural de
  un record recargado (nil vs metadata vacía normalizada). Se corrige el test para
  comparar contenido confirmado y se comprueban metadatos explícitamente en otros
  escenarios. No se modifica la normalización ni se borra el informe.

- `verification/runtime/20261024-221348-051298-8f64da56`: unit 221 verdes (4.96 s),
  swift-progress 16 verdes (9.30 s), swift-history 74 verdes (21.67 s); 49.76 s total.
  Es evidencia compatible real anterior a refinamientos visuales; se conserva.
- Pasadas locales `build/b2-history-local-run-4` (82 checks) y
  `build/b2-history-local-run-5` / `-6` (84 checks) verdes. Añaden fallos de borrar y
  deshacer en los cuatro formatos y hover/blur mediante NSEvent local. Revisión
  directa de PNG frente a los goldens: corregidos tamaño de filas, alineación de
  cantidades, coma decimal, resumen Otros, track de periodos, suavizado de fuentes,
  readout al pasar/salir y texto singular. Notas largas se expanden sin truncarse.
  Cada run registra app inactiva y cero ventanas visibles. Compilación dirigida
  previa retorno 0; estas pasadas locales aún no son recibo de entrega.

## Conexión durable y evidencia vigente

Lote común 46fb781 + 6e846f7 + 9fcd3a2 aplicado (locales 7c20a51, fc14b0c,
120dec9). Parche calendar-ui 13f1c162 aplicado como 803176d; sin edición propia
sobre esos archivos. Se mantienen enlaces runtime a recibos originales de base,
tooling y calendario, sin modificar sus informes.

- commit utiliza before real de activo/saved; undo lee el registro actual del dueño
  (nil tras borrar); undoActive usa current validado. Operaciones edit/delete/undo/
  editSegment/deleteSegment y segmentIndex llegan al journal. Callback después del
  retorno, nunca como acreditación de efectos externos.
- FixtureStore implementa SessionHistoryStorage y delega commitHistory con los TRES
  argumentos, incluido expectedBefore; no elude la precondición bajo lock.
- Notas modifican result/reviewDraft tipados juntos; vaciar y reiniciar no resucita
  texto antiguo; undo restaura ambos. Historial muestra fallback reviewDraft legacy.
- Export usa exclusivamente el puerto SessionRecordExporting, conservando extras
  opacos de registro/tramos y campos de Calendario. No serializa wrappers internos.
- `build/b2-history-local-run-8`: 103 checks verdes tras conexión durable.
- `verification/runtime/20261024-222832-325267-af7c6530`: 414 checks verdes,
  unit 224 (13.40 s), Progress 16 (21.75 s), adaptador común HistoryPersistence 70
  (17.38 s), Historial 104 (46.54 s); total 97.30 s. Añade reapertura en proceso
  independiente sin callback, journal antes/después completo, export legacy, fallo
  con journal inalterado y reinicio tras vaciar nota.
- Única ampliación posterior: falta de puerto de exportación debe fallar desde el
  control real sin archivo parcial. Repetidos solo unit + swift-history en
  `verification/runtime/20261024-223039-411683-4bf40fec`: 224 + 105 checks verdes,
  37.76 s. Progress/HistoryPersistence conservan su evidencia previa aplicable.
- Revisión directa de capturas de ambas pasadas: claro/oscuro, ambos tamaños,
  reposo/día/objetivos, vacío, detalles, guardado fallido, borrar/fallos/undo y
  opciones. Se desplazó el fixture de detalles para incluir la nota en el viewport.
  Barras con esquinas redondeadas y texto nativo sin engrosado oscuro adicional.
  La métrica de diferencia no acredita paridad por sí sola; chrome de Shell queda
  fuera del host, con pequeñas diferencias propias de rasterización/control nativo.

- `verification/runtime/20261024-223201-514736-09d28a0c`: swift-session B1,
  104 checks verdes (55.93 s), por dependencia del proveedor Sessions modificado.
- Revisión de teclado detectó pérdida de foco al repintar popup/periodo/meta.
  Se restaura por identificador tras éxito/fallo; Ver anteriores desplaza y enfoca
  el primer control nuevo. `20261024-223310-782447-dc3b69bd`: unit 224 + Historial
  107 verdes (55.94 s). La matriz de objetivos añadió el mismo foco real de Semana
  presente en legacy; `20261024-223456-506735-c0f8134c`: unit 224 + Historial 111
  verdes (65.60 s). Solo estos cambios invalidaron su grupo; sin repetir verdes
  independientes. Revisadas las capturas finales, incluido foco claro/oscuro.

## Límites de integración

Queda a B3 conectar wake + replay serial del journal al ledger de Calendario y
ack tras compensación durable. Este frente acredita borrar→reinicio→journal,
**no borrar→reinicio→ledger/servicio real**. No modifica campos de Calendario para
suplir esa conexión. La semántica de replay/ack del puerto está cubierta por el
harness compartido; la política y efectos pertenecen a Calendario.

Servicios reales, VoiceOver, foco humano, animación visible y equivalencia exacta
de rasterización no quedan acreditados por las ventanas ocultas. No se ha cambiado
arranque legacy, instalado, hecho push/PR, abierto la app instalada ni medido CPU
ni energía durante builds/suites. No hay subdelegación de este frente.

## Cierre por impacto

Fuentes finales propias: b3f0c1e, c25df00, 19703ad, d0dc01c (cada commit con
Co-Authored-By requerido). Último parche común 07eab8d aplicado como 0ba9ad5.
Recibo común original expuesto por symlink:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-a4853e39/verification/runtime/20261024-223708-765723-5e45c79b/delivery.json`,
con su cadena original conservada. El runner contrastó los hashes actuales.

- `check.sh --group unit`: `20261024-223854-332146-95b4b552`, 226 verdes (6.23 s).
- Revisión completa frente a f32dacf registrada en `build/reviews/b2-history-final.json`,
  con dos PNG de la pasada vigente `20261024-223456-506735-c0f8134c/swift-history/`.
  Este grupo contiene 48 PNG en claro/oscuro y ambos tamaños. Se mantienen también
  doce goldens legacy con procedencia y hash. Cambiar fuentes/fixtures invalida sus
  grupos según registro; no se reutiliza evidencia por el nombre del commit.
- `zsh scripts/check.sh` SIN flags de feedback: retorno 0,
  `verification/runtime/20261024-224002-268945-327aae1a/delivery.json`.
  deliveryReady:true, missingGroups:[], 30 grupos conservados; unit 226 ejecutado
  por obligación de la puerta (10.38 s). summary passed:true,
  sourcesUnchanged:true y snapshotUnchanged:true. Ninguna fuente se editó durante
  la pasada. La revisión registrada existe aunque el recibo unit-only no la exige.
- Se descartó una alerta prematura sobre selección vacía al comprobar que
  coverage_plan siempre incluye unit: sin parche tooling ni repetición amplia.

Medidor ejecutado UNA vez, retorno 0:
`/tmp/deepwork-swift-b2-history-usage.json`, UTC 22:01:37→22:40:17 del 24/10/2026.
Ventana compartida de 15 sesiones Codex: agregados no atribuibles a este frente,
no sumables con los otros medidores ni evidencia de ahorro causal. El medidor
advierte registros solo locales e inferencias activas posiblemente ausentes.

Este cierre acredita exclusivamente el frente Historial/Progreso y la conexión
atómica al journal. Hospedaje real Shell, consumo/reconciliación Calendar y servicios
externos siguen en B3; no acredita la aplicación Swift completa.
