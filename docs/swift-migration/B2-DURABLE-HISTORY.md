# B2 — contrato durable Historial / Calendario

Base 0e7a709dc9141ba4d6a1d43bb8de369ba9e59bd8. Sol implementa y mide; sin subdelegación.
Inicio UTC: 2026-10-24T22:08:57.362Z. Medición compartida al cierre:
`/tmp/deepwork-swift-durable-history-usage.json` (no atribuye consumo individual).

## API para los frentes

Sessions publica en `apis/domain_to_domain/persistence/SessionHistoryMutation.swift`:

- `SessionHistoryMutation(id:operation:before:after:segmentIndex:)`, Codable/Equatable/Sendable.
  Operation: edit, delete, undo, editSegment, deleteSegment. Before/after son registros completos
  opcionales; borrar tiene after nil y restaurar tiene before nil. ID UUID estable por intento.
- `SessionHistoryStorage: SessionStorage`, `commitHistory(_:mutation:) throws`.
- `SessionHistoryJournal.pendingHistoryMutations() throws -> [SessionHistoryMutation]`.
- `SessionHistoryJournal.acknowledgeHistoryMutation(id:) throws`.
- `SessionRecordExporting.exportSessionRecords(_:) throws -> Data` (array JSON legacy fiel).

Historial, dentro de Sessions, reemplaza su transacción ordinaria por:

```swift
let change = try historyTransaction(operation: .delete, recordID: record.id, before: record) {
    saved.remove(at: index)
}
changed(change) // AFTER commit. Callback adapta HistoryChange si conserva ese tipo.
```

Firma interna completa: `historyTransaction(id: String = UUID().uuidString,
operation: SessionHistoryMutation.Operation, recordID: String, before: SessionRecord?,
segmentIndex: Int? = nil, change: () throws -> Void) throws -> SessionHistoryMutation`.
Para undo: before nil, recordID del recibo y el closure inserta el registro completo.
La extensión nueva no edita ActiveSessions.swift. Revierte configuración/activo/historial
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
Before se compara contra el registro actual: una petición obsoleta falla explícitamente.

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
let draft = extras["reviewDraft"]
```

`legacyMarker`, `reviewDraft` y extras genéricos se mantienen en el fixture, incluidos
los datos del registro que ya no existe en el raw tras borrar; undo usa el valor completo.
