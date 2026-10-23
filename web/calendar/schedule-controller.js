import { CalendarActions } from '../shared/protocol.js';
import { scheduleRange, shiftRange, readOnlyReason, mutationReason } from './schedule.js';

// Owns range, optimistic-version intents, pending conflict and one undo receipt.
export function createScheduleController({ client, editSegment, undoSegment, startEvent, changed, clock = () => Date.now() }) {
  let date = clock(), mode = 'day', wide = false, busy = false, conflict = null, undo = null;
  const range = () => scheduleRange(date, mode);
  const refresh = () => client.readSchedule(range());
  function setWidth(value) {
    if (wide === value) return;
    wide = value;
    if (!wide && mode === 'week') { mode = 'day'; void refresh(); }
    changed();
  }
  async function navigate(count) { date = count === 0 ? clock() : shiftRange(date, count, mode); await refresh(); }
  async function setMode(value) { if (!['day','week'].includes(value) || value === 'week' && !wide) return; mode = value; await refresh(); }
  async function mutate(event, fields, { deleting = false, scope = 'thisEvent' } = {}) {
    if (busy || event && readOnlyReason(event)) return { error: event ? readOnlyReason(event) : 'Espera a la edición anterior.' };
    const unsupported = mutationReason(event, { deleting, scope });
    if (unsupported) return { error: unsupported };
    busy = true; changed();
    const result = event?.segment ? await editSegment(event, fields, deleting)
      : await client.calendarRequest(deleting ? CalendarActions.deleteOccurrence : event ? CalendarActions.updateOccurrence : CalendarActions.createOccurrence,
        { event, expectedVersion: event?.version, fields, scope, calendarID: client.getDestination() });
    busy = false;
    if (result.error) {
      if (result.error.includes('conflicto:')) conflict = { event, fields, deleting, scope, message: result.error };
      changed(); return result;
    }
    conflict = null; undo = event?.segment ? { segment: result.undo } : { token: result.undoToken };
    await refresh(); await client.refreshUpcoming(); changed(); return result;
  }
  async function resolveConflict(keepCalendar) {
    const pending = conflict; if (!pending) return;
    await refresh();
    if (keepCalendar) { conflict = null; changed(); return {}; }
    const current = client.getSchedule().events?.find(event => event.occurrenceKey === pending.event.occurrenceKey);
    if (!current) return { error: 'La ocurrencia ya no está disponible. Mantén lo del Calendario y crea otro bloque si lo necesitas.' };
    return mutate(current, pending.fields, pending);
  }
  async function undoLast() {
    if (!undo || busy) return { error: 'No hay una edición que deshacer.' };
    busy = true; changed();
    const result = undo.segment ? await undoSegment(undo.segment) : await client.calendarRequest(CalendarActions.undoOccurrence, { undoToken: undo.token });
    busy = false; if (!result.error) undo = null;
    await refresh(); await client.refreshUpcoming(); changed(); return result;
  }
  return { refresh, navigate, setMode, setWidth, mutate, undoLast, resolveConflict, startEvent,
    snapshot: () => ({ date, mode, wide, busy, conflict, canUndo: Boolean(undo), range: range() }) };
}
