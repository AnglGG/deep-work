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
  Los tres usan transacción del dueño, no un almacén propio. Los fallos restauran
  memoria y no anuncian éxito. Antes/después completos se conservan en el recibo.
- `HistoryChange {operation,before,after,segmentIndex}` notifica después del acuse.
  Su callback es para UI/coordinación; **no es una cola durable** ni prueba de
  sincronización Calendario. Integrador conecta transacción histórica común.
- Progress deriva siete días por fecha local de cierre/tipo (incluye activo en
  hoy), objetivos normalizados por hoy/7/30 días, porcentajes, objetivos recientes,
  meta diaria 30–600 minutos y exportación JSON versión 1. No cachea registros.
  `ProgressController(reading:storage:calendar:now:)` recibe
  `CompatibleDocument.progressSettings()`; solo escribe dailyGoalMin/objectivePeriod.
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

## Límites pendientes de integración

Astra ha encargado retención opaca de atributos antiguos, mutación histórica y
cola durable atómica/replay/ack. Hasta conectar su contrato no se acredita
borrar→reinicio→ledger ni exportación íntegra de atributos desconocidos. La UI y
sus comandos no escribirán campos de Calendario para suplir esa capacidad.

Servicios reales, VoiceOver, foco humano, animación visible y equivalencia exacta
de rasterización no quedan acreditados por las ventanas ocultas. No se ha cambiado
arranque legacy, instalado, hecho push/PR, abierto la app instalada ni medido CPU
ni energía durante builds/suites. No hay subdelegación de este frente.

El cierre final, runs vigentes, revisión PNG y medición se añadirán aquí una vez
recibido y verificado el contrato común.
