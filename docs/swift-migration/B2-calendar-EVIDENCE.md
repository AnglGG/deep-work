# B2 Calendario — implementación y evidencia

Sol implementa este frente; Astra coordina/revisa/integra. Sin subdelegación.
Inicio UTC único: **2026-10-24T22:01:32Z**. HEAD inicial comprobado limpio:
`f32dacf728ffff10cb7d3f68c41be0867ae44bfc`.
Baseline: `build/b2-calendar-baseline-20261024T220132.json`.

## Propiedad y alcance

- CalendarDomain (Foundation): permisos representados, selección/destino/visibilidad,
  consultas independientes, preparación y revalidación, planes/resultados/prioridades,
  rangos, conflictos/undo, ledger de sincronización y compensaciones.
- CalendarUI (AppKit): pantalla de calendario, timeline día/semana, creación por selección,
  edición/resize/mover, teclado local, editor, selector, preparación y agenda.
  Vistas emiten intenciones. No acceden a documento ni poseen tiempos de Sesión.
- CalendarAdapter: EventKit real, autorización explícita, lectura, revalidación en el borde
  de escritura, una ocurrencia propia sin invitados y avisos tipados/debounce.
- Capacidad compartida concedida: cuatro archivos nuevos CalendarDeletionStorage,
  CalendarDeletionStore, CalendarDeletionAccess y su interface. Solo calendarDeletions,
  mediante read/transaction del CompatibleDocument existente. No dependencia hacia CalendarDomain.
  Estos cambios son **compartidos/transversales**, sin excepción de impacto.

Los tres module.json descubren sus grupos/harness. Sin listas autoritativas duplicadas,
WebKit, otro journal, escritor externo de state.json ni modificación de arranque legacy.
No se tocaron fuentes reservadas salvo los cherry-picks comunes autorizados:
ee8881d → 1527c76, 27a4019 → 62a51c6, 13f1c162 → 06edf1b,
46fb781 → c28860d, 6e846f7 → 13e9da6, 9fcd3a2 → 23c1dde.

## Conexión exacta para B3

1. `CalendarController(storage:deletions:service:reading:metadata:segmentEditing:clock:)`
   recibe `document.calendarSettings()`, `document.calendarDeletions()`, servicio y
   las capacidades reading/metadata del **mismo** dueño Sessions.
   Alternativa `makeCalendarController(directory:service:reading:metadata:segmentEditing:clock:)`:
   abre la identidad canónica existente de CompatibleDocument; no posee otro envelope.
2. `CalendarScreen(controller:size:dark:onStart:)` ocupa 560×660 / 420×520 completos;
   deja las bandas shell sin chrome. Shell conserva navegación y Música.
   `CalendarPreparationView(...onDuration:onStart:)` y `CalendarAgendaView(...onStart:)`
   son superficies hospedables. Las capturas de auxiliares son de esos componentes,
   sin dial ni composición de Sesión: no acreditan la pantalla integrada B3.
3. Preparación entrega `PreparedCalendarStart { minutes, kind, plannedEvent }`.
   La fuente revalidable es `{ try calendar.prepareStart(event) }`;
   desde calendario, `{ try calendar.prepareStart(event,fromSchedule:true) }`.
   B3 adapta a `sessionPreparation(for:reading).startPrepared`, modo timer, duración
   normalizada, kind y objetivo. Tras start confirmado, `attachPlan(plan,sessionID:)`
   persiste exclusivamente los metadatos Calendar con separate:"true".
   `preparedObjective(current)` conserva/restaura el borrador previo; `detachDuration`
   conserva duración libre de la configuración de Sesión. Calendario no inicia el ciclo.
4. Ciclo: `reconcile([CalendarSessionIntent])` valida ID/índice/tiempos/objetivo contra
   SessionsReading, marca cambios y sincroniza. B3 entrega todos los tramos afectados
   tras commit, incluido último tramo al cerrar y el resumen de sesión. `synchronize()`
   reintenta pendientes persistidos; leer registros antiguos no crea eventos por sí solo.
   No emitir intents de importación como si fueran cambios del ciclo.
5. Historial: **un drainer serial**, callback solo wake. Para cada elemento de
   `document.historyJournal().pendingHistoryMutations()` llamar
   `calendar.reconcileHistoryMutation(mutation)`, y solo tras retorno exitoso
   `journal.acknowledgeHistoryMutation(id:mutation.id)`.
   También existe entrada ID/operation/before/after/segmentIndex para adaptación local.
   Consume before lógico completo, nunca expectedBefore técnico. No combina otro callback
   directo. El retorno acredita compensaciones/metadatos durables, no éxito EventKit;
   luego `synchronize()` ejecuta/reintenta servicio. Serializar drainer y sync en B3.
   Replay antes del ack deduplica por calendarOperationID en la cola; no añade journal propio.
   Undo de un tramo cancela solo su compensación, conserva borrados de otros tramos.
6. `CalendarSegmentEditing` es el puerto entrante de integración: edit(sessionID,index,
   title,start,end,expectedVersion), delete(sessionID,index,expectedVersion), undo().
   B3 conecta comandos Historial transaccionales. expectedVersion representa JSON
   [segment.start, segment.end o "", String(elapsedMs), record.objective]. El adaptador
   compara la lectura vigente antes de entregar el comando del dueño Historial.
   No adaptar escribiendo SessionRecord ni usando callback posterior como persistencia.
7. `onChange(CalendarChange)` se distribuye en composición a render de las superficies;
   `.foreground` entra por `handleChange`, `.storeChanged` lo produce el adaptador.
   `CalendarScreen.pulse()` solo invalida la representación del reloj; no crea otro timer.
   Consultas upcoming/agenda/schedule y syncError son independientes.

El legacy vinculado restaura el evento previsto original al borrar y lo reutiliza al undo.
Los planes nuevos conservan su evento original y cada tramo usa marcador independiente.
Referencia, destino e intento se persisten antes del efecto; reconciliación por marcador
recupera un save seguido de caída. Conflicto externo exige decisión explícita; mantener
Calendario no altera tiempos efectivos. Series/borrados recurrentes se remiten a Calendar;
mover/editar una ocurrencia revalida propiedad y ausencia de invitados.

## Comprobaciones y depuración observadas

Comandos dirigidos por módulo:
`python3 scripts/swift_targets.py build/b2-calendar-<domain|adapter|ui>-tests --module <Nombre> --test`
y ejecución del binario `<Nombre>Checks <directorio>/evidence`.
Reportes locales en esos tres directorios build; no constituyen recibo de entrega.

- Primer flujo probado: migración ausencia vs vacío de visibles → consulta → preparación
  → revalidación de inicio → persistencia/rollback de selección. Después CRUD/undo/planes,
  ledger legacy/nuevo y variantes de conflicto/compensación.
- Correcciones basadas en fallos reales: selección por minuto >59 (trap de fecha), wrapper
  values en cola, compensación con registro aún visible en fixture; enlace Swift optimizado
  de getters que filtraba metadata Sessions (se mantiene getter fuera de inline), y fixture
  de conflicto que alteraba un tramo distinto al modificado por el ciclo.
- Persistencia real aislada: intercalado Sesión/ajustes/cola, campos desconocidos, archivo
  bloqueado por directorio, memoria/bytes conservados, reintento y proceso nuevo.
- Replay durable: commitHistory real, registro completo en journal, reconciliar sin ack,
  proceso nuevo, repetir mismo ID, ack con cola durable, borrar marcador/reintentar.
- UI: performClick real, NSEvent local sobre NSView/NSButton, nueva edición/guardar/undo,
  clasificación/resultado, lista vacía intencional y readonly con plan local editable.
- Pasada rápida anterior al lote durable: run `20261024-222550-248573-d0db1cb1`,
  459 comprobaciones, 89.14 s runner, unit + tres grupos Calendar + swift-session verdes.
  El lote durable y las correcciones posteriores invalidan las entradas afectadas;
  este run conserva valor histórico, no acredita los fuentes finales.

## Inspección visual

Referencia B0 conservada en:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-19084656/verification/runtime/20261024-205104-202038-51e2440f/calendar-appearance/`.
Se inspeccionaron planning-light-compact, planning-light-normal, editor oscuro,
preparación con reunión y agenda. Fixtures equivalentes: Estudiar SEM 09:00–10:30,
75 min reales, CutMax 11:00–12:00, 35 min reales, prioridades y expectativas originales.

Matrices locales en `build/b2-calendar-ui-tests/evidence/`: claro/oscuro × 560×660 y
420×520, planning/editor/readonly/conflict/preparation-agenda; semana en ancho800,
igual que la condición legacy >=740. Se corrigieron distribución compacta, editor
sin solapamientos, cabeceras fijas, color del grid, duración efectiva, tiempo previsto,
Elegir y marca/check de completado, selector largo con scroll y agenda por día.
Las capturas finales y revisión previa se congelan en el run de check correspondiente.
El shell y el dial pertenecen a otros frentes; no se presenta su ausencia en estos
fixtures como paridad de la aplicación entera ni se infiere paridad de una compilación.

## Puerta de entrega y límites

`check.sh --dry-run` reconoció los archivos compartidos como transversales y seleccionó
la cobertura que faltaba. Se expusieron por symlink los directorios originales de la
cadena tooling+fixture entregada por Astra, sin editar reportes/recibos; el runner decide
compatibilidad por hashes. Tras revisar diff/PNG, registrar review y ejecutar `check.sh`
sin flags; el recibo exacto final se entrega en el mensaje de cierre.

Servicios personales no probados: EventKit real solo compilado, backend simulado sin
crear EKEventStore ni pedir acceso. Audio no instanciado. AppKit observa app inactiva y
cero ventanas visibles. Sin activación, input global, sonido, TCC, llavero ni instalación.
No se usaron rutas personales/verified/installed. Firma normal de build conservada;
fixtures del runner ad-hoc. VoiceOver humano, animación visible y composición B3 siguen
fuera de lo observado. No se midieron CPU/energía durante builds o suites.

Medidor de cierre único: `/tmp/deepwork-swift-b2-calendar-usage.json`.
Ventana compartida de cinco frentes; sin atribución individual ni ahorro inventado.
