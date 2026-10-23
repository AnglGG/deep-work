// Session owns intervals and effective time; Calendar only receives pending intents.
export function createSegmentActions({ state, persist, sync, changed }) {
  let saving = false;
  const find = id => state.active?.id === id ? state.active : state.sessions.find(record => record.id === id);
  const fingerprint = (record, segment) => JSON.stringify([segment.start, segment.end, segment.elapsedMs, record.objective]);
  function restore(record, snapshot) {
    for (const key of Object.keys(record)) delete record[key];
    Object.assign(record, snapshot);
  }
  async function save() { try { return (await persist()) !== false; } catch { return false; } }
  async function edit(event, fields, deleting = false) {
    const record = find(event.sessionID), segment = record?.segments?.[event.segmentIndex];
    if (saving || !segment?.end || segment.removed) return { error: 'El tramo no está disponible o sigue en curso.' };
    if (event.version !== fingerprint(record, segment)) return { error: 'conflicto: el tramo cambió. Actualiza antes de editarlo.' };
    const start = Date.parse(fields?.start), end = Date.parse(fields?.end);
    if (!deleting && (!Number.isFinite(start) || !Number.isFinite(end) || end <= start || !fields.title?.trim())) return { error: 'Revisa título, inicio y final.' };
    if (!deleting && record.segments.some((other, index) => index !== event.segmentIndex && !other.removed
      && Date.parse(other.start) < end && Date.parse(other.end || other.provisionalEnd) > start)) return { error: 'Los tramos de una misma sesión no pueden solaparse.' };
    saving = true;
    const original = structuredClone(record);
    const before = { segment: structuredClone(segment), objective: record.objective, elapsedMs: record.elapsedMs, startedAt: record.startedAt, endedAt: record.endedAt };
    let deletion;
    if (deleting) {
      if (segment.calendarEvent || segment.calendarPending) {
        deletion = structuredClone(record);
        deletion.segments.forEach((item, index) => { if (index !== event.segmentIndex) item.calendarDeleted = true; });
        state.calendarDeletions.push(deletion);
      }
      segment.removed = true; segment.calendarPending = false;
    } else {
      segment.start = new Date(start).toISOString(); segment.end = new Date(end).toISOString();
      segment.elapsedMs = Math.min(segment.elapsedMs, end - start);
      record.objective = fields.title.trim().slice(0,180);
      segment.calendarPending = Boolean(state.settings.calendarEnabled || segment.calendarEvent);
      // A renamed session updates the titles of its own events via the ledger.
      if (record.objective !== before.objective) for (const item of record.segments) if (!item.removed) item.calendarPending = Boolean(state.settings.calendarEnabled || item.calendarEvent);
    }
    record.elapsedMs += (deleting ? 0 : segment.elapsedMs) - before.segment.elapsedMs;
    record.calendarPending = record.segments.some(item => item.calendarPending);
    const retained = record.segments.filter(item => !item.removed);
    if (retained.length) {
      record.startedAt = retained.reduce((date, item) => item.start < date ? item.start : date, retained[0].start);
      if (record.endedAt) record.endedAt = retained.reduce((date, item) => (item.end || date) > date ? item.end : date, retained[0].end || record.endedAt);
    }
    if (!await save()) {
      restore(record, original);
      if (deletion) state.calendarDeletions = state.calendarDeletions.filter(item => item !== deletion);
      saving = false; changed(); return { error: 'No se ha podido guardar la edición.' };
    }
    const undo = { id: record.id, index: event.segmentIndex, before, after: fingerprint(record, segment), removed: Boolean(segment.removed) };
    saving = false; changed(); await sync(); return { undo };
  }
  async function undo(receipt) {
    const record = find(receipt.id), segment = record?.segments?.[receipt.index];
    if (saving || !segment?.end || fingerprint(record, segment) !== receipt.after || Boolean(segment.removed) !== receipt.removed) return { error: 'El tramo cambió; no se ha deshecho.' };
    saving = true;
    const original = structuredClone(record), current = structuredClone(segment);
    // Keep the latest acknowledged fingerprint so the inverse write is also concurrent-safe.
    const reference = segment.calendarEvent;
    Object.assign(segment, receipt.before.segment, { calendarEvent: reference || receipt.before.segment.calendarEvent, calendarPending: true });
    delete segment.removed; delete segment.calendarDeleted;
    record.objective = receipt.before.objective;
    if (record.objective !== original.objective) for (const item of record.segments) if (!item.removed) item.calendarPending = true;
    record.elapsedMs += receipt.before.segment.elapsedMs - (receipt.removed ? 0 : current.elapsedMs);
    record.startedAt = receipt.before.startedAt; if (receipt.before.endedAt) record.endedAt = receipt.before.endedAt;
    record.calendarPending = true; record.calendarRestore = true;
    if (!await save()) {
      restore(record, original);
      saving = false; changed(); return { error: 'No se ha podido guardar Deshacer.' };
    }
    saving = false; changed(); await sync(); return {};
  }
  return { edit, undo };
}
