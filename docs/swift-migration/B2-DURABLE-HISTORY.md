# B2 — contrato durable Historial / Calendario

Base 0e7a709dc9141ba4d6a1d43bb8de369ba9e59bd8. Sol implementa y mide; sin subdelegación.
Inicio UTC: 2026-10-24T22:08:57.362Z. Medición compartida al cierre:
`/tmp/deepwork-swift-durable-history-usage.json` (no atribuye consumo individual).

## API para los frentes

Sessions publica en `apis/domain_to_domain/persistence/SessionHistoryMutation.swift`:

- `SessionHistoryMutation(id:operation:before:after:segmentIndex:)`, Codable/Equatable/Sendable.
  Operation: edit, delete, undo, editSegment, deleteSegment. Before/after son registros completos
  opcionales; borrar tiene after nil y restaurar tiene before nil. ID UUID estable por intento.
- `SessionHistoryStorage: SessionStorage`, requisito `commitHistory(_:mutation:expectedBefore:) throws`.
  Extensión pública `commitHistory(_:mutation:)` usa mutation.before como precondición por defecto.
- `SessionHistoryJournal.pendingHistoryMutations() throws -> [SessionHistoryMutation]`.
- `SessionHistoryJournal.acknowledgeHistoryMutation(id:) throws`.
- `SessionRecordExporting.exportSessionRecords(_:) throws -> Data` (array JSON legacy fiel).

Historial, dentro de Sessions, reemplaza su transacción ordinaria por:

```swift
let change = try historyTransaction(operation: .delete, recordID: record.id, before: record) {
    saved.remove(at: index)
}
changed(change) // AFTER commit. Callback adapta HistoryChange si conserva ese tipo; B3 usa callback como wake de la cola durable.
```

Firma interna completa: `historyTransaction(id: String = UUID().uuidString,
operation: SessionHistoryMutation.Operation, recordID: String, before: SessionRecord?,
segmentIndex: Int? = nil, change: () throws -> Void) throws -> SessionHistoryMutation`.
Para undo: before nil, recordID del recibo y el closure inserta el registro completo.
La extensión nueva resuelve before/after en saved O active; también soporta saved→active y rechaza IDs duplicados.
No edita ActiveSessions.swift. Revierte configuración/activo/historial
ante fallo, incluido fallo real de disco. Falta de SessionHistoryStorage produce
`durableStorageRequired`, sin fallback a save. Fixtures de Historial deben implementar el puerto.

Composición obtiene `document.sessions()` y `document.historyJournal()` del MISMO
CompatibleDocument. El primero implementa storage durable y export. Inyecta export
como protocolo Sessions: UI no importa Infrastructure. HistoryPersistence demuestra ese consumo.

B3 debe conectar callback y replay al mismo reconciliador serial de Calendario:

```swift
for mutation in try journal.pendingHistoryMutations() {
    try calendar.reconcile(mutation) // pseudocódigo: reglas/ledger pertenecen a Calendar
    // Esperar confirmación durable de metadatos Y compensaciones calendarDeletions.
    try journal.acknowledgeHistoryMutation(id: mutation.id)
}
```

No enviar evento externo antes del commit. Reconcile debe ser idempotente por ID:
crash después de reconciliar y antes del ACK provoca replay. ACK sólo elimina la cabeza;
ID ausente es no-op, fuera de orden falla. Callback y replay deben compartir cola serial,
no dos consumidores concurrentes. El puerto limita capacidad; no puede verificar por sí
mismo una confirmación de servicio externo. B3 debe demostrar crashes entre pasos con su ledger.

## Persistencia y compatibilidad

`sessionHistoryJournal` es una clave version1 con sólo mutaciones pendientes ordenadas.
Archive + append se serializan en la MISMA transaction y el MISMO StateStore atómico.
ID ya pendiente con idéntico payload no reaplica archive; conflicto de payload falla.
Después del ACK el consumidor no vuelve a hacer commit del intento: reintenta reconciliación,
no una edición de UI. No hay tombstones permanentes ni segunda copia autoritativa del historial.
El before suministrado se compara contra el snapshot lógico ACTUAL del dueño (incluida metadata).
El puerto compara expectedBefore contra el registro persistido dentro del lock: una petición
obsoleta falla explícitamente. Separar precondición persistida de before lógico cubre B1:
al abrir, ActiveSessions pausa/repara el activo en memoria antes del siguiente guardado.
La extensión carga esa precondición ANTES del closure y el puerto la revalida dentro del commit;
no introduce reglas de recuperación en Infrastructure. Fixtures durables implementan el requisito
con expectedBefore (no basta implementar sólo la sobrecarga de dos argumentos).

reviewDraft es ahora `String? = nil`, público lectura/set interno en SessionRecord: Sessions posee su semántica.
SessionJSON lo conserva por nombre y filtra conocidos de previous Y payload para que nil no resucite.
Cada registro/tramo lleva `compatibilityPayload: Data?` por valor (nil = vacío en nuevos).
Es opaco, de sólo lectura pública y sin referencias mutables. SessionJSON separa campos
conocidos/calendario de extras; encode mezcla previous desconocido → payload → campos
conocidos. Antes de mezclar elimina TODOS los conocidos previos; nil elimina, sin resurrección. since/end ausentes conservan null explícito exigido por B1.
Para tramos, previous se busca por start, nunca por índice. El payload acompaña el valor
al borrar/deshacer, snapshots, mutaciones, reload y export. No cambia la autoridad de Sessions.
Los ajustes ajenos, version y calendarDeletions permanecen en el único envelope.

Lectura desde Sesión sin importar Infrastructure (sólo Foundation + Sessions):

```swift
let extras = try record.compatibilityPayload.map {
    try JSONSerialization.jsonObject(with: $0) as! [String: Any]
} ?? [:]
let marker = extras["legacyMarker"]
let draft = record.reviewDraft // conocido/tipado; no extra opaco
```

`legacyMarker` opaco, `reviewDraft` tipado y extras genéricos se mantienen en el fixture, incluidos
los datos del registro que ya no existe en el raw tras borrar; undo usa el valor completo.

## Guía de conexión de las tres transacciones de Historial

La firma interna historyTransaction no cambia. Mantener el closure de mutación actual.

- HistoryCommands.commit: before es owner.active si index == -1, o owner.saved[index].
  operation .edit/.delete para registros; con segment usar .deleteSegment si el after
  marca removed, si no .editSegment. Pasar recordID: before.id y segmentIndex: segment.
- HistoryCommands.undo: operation .undo; before = owner.saved.first por ID (nil para
  reinsertar un borrado). NO usar receipt.change.after si quedó obsoleto por metadatos.
  El closure conserva las reglas existentes de índice/restauración/metadatos.
- HistoryCommands.undoActive: operation .undo, before: current real ya validado,
  recordID: current.id y segmentIndex del recibo. Closure owner.active = restored.

Después del retorno exitoso, callback actual puede mantenerse como aviso de cambios:
B3 drena pendingHistoryMutations en serie; evita reconciliar callback y replay por rutas
separadas sin ID estable. HistoryChange.restore se corresponde con mutation.operation.undo.

## Evidencia dirigida y alcance

- Build explícito HistoryPersistence + fixture: pasó con módulos reales y StateStore.
- Reproducción añadida de recuperación B1: falló realmente con staleRecord antes
  de separar expectedBefore; pasó después, conservando el before lógico en journal.
- Run `20261024-222319-474509-d6b0a2ef`: unit 221, swift-session 104,
  HistoryPersistence 63, passed/snapshotUnchanged/sourcesUnchanged true; 68.41 s runner.
- Añadida sólo prueba de concurrencia; run `20261024-222450-442868-962a23bd`:
  unit 221 + HistoryPersistence 70, verde, 23.19 s runner. B1 anterior sigue aplicable.
  El doble intercepta el borde storage y realiza una escritura REAL tras capturar
  expectedBefore: rechazo bajo lock, rollback memoria, archivo confirmado conservado,
  journal vacío. Ajustes ajenos intercalados se mezclan sin perderse.
- Gate antiguo `20261024-221624-317579-62fb8409` interrumpido con SIGINT antes de
  modificar entradas por active/typed reviewDraft. No acredita versión actual:
  SessionRecord/SessionJSON/HistoryJournal compartidos invalidan su cobertura.
- Los fixtures no construyen AppKit, ventanas, motores de audio ni servicios Calendar.
  Sus flags de ausencia de UI/audio describen ese ejecutable Foundation; no prueban
  interacción humana ni compensación EventKit. B3 aún debe conectar y demostrar
  reconciliación durable Calendar→ACK y crashes entre esos pasos.

## Cierre por impacto

Commits propios: `46fb781`, `6e846f7`, `9fcd3a2`; este último fija contrato definitivo
(active/saved, reviewDraft tipado, precondición persistida y regresión concurrente).
Prerequisitos de tooling originales: ee8881d y 27a4019. Fixtures compartidos integrados
sin editarlos: 13f1c162 (local 6c2800e) y 07eab8d (local c0ade3d).

Gate `20261024-222650-448340-91abf037`: 576.60 s runner, 25 grupos verdes,
único fallo calendar-planning/upcoming; snapshotUnchanged y sourcesUnchanged true.
La evidencia mostró creates4 en vez de5 aunque pending y notas externas eran correctos:
el caso inyectaba failSave sin esperar confirmación de la creación inicial.
El dueño corrigió esa precondición en 07eab8d. Se conserva el informe original,
sin declarar una intermitencia resuelta por repetir. No se reejecutó planning local.
Su evidencia compatible proviene del run dirigido original del otro hijo:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-d0cc5346/verification/runtime/20261024-223509-632863-2401a78b/summary.json`.
Se expuso por symlink a esa ruta original, sin copiar ni editar reportes.

Puerta definitiva `zsh scripts/check.sh` (sin flags), rc0, 2.93 s runner:
`verification/runtime/20261024-223708-765723-5e45c79b/delivery.json`.
`deliveryReady:true`, summary `passed:true`, `snapshotUnchanged:true`,
`sourcesUnchanged:true`. Ejecuta unit226 y reutiliza28 grupos por hashes/entorno.
No se añade completa por rutina. La cadena cita B1 104, durable70, calendar-ui130,
planning52 y los25 grupos verdes independientes de la pasada parcialmente fallida.

Medidor local ejecutado una sola vez al cierre por Sol:
`/tmp/deepwork-swift-durable-history-usage.json`. Ventana compartida con otros frentes;
no atribuye consumo individual ni demuestra ahorro causal. No se suman tiempos
solapados. No se tocó app instalada, datos personales, permisos, foco ni arranque legacy.

Pendiente del integrador B3: conectar historial real a esta extensión (los tres sitios),
drenar journal al abrir, persistir reconciliación/compensación Calendar y sólo entonces
ACK. Debe demostrar crash entre reconciliación y ACK. Este bloque acredita el contrato
y su persistencia/rollback, no esa integración de producto ni EventKit real.
