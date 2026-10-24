import { eventWorkKind } from './calendar.js';
import { conflictOccurrence } from './calendar-selection.js';

export function scheduleRange(date, mode = 'day') {
  const start = new Date(date); start.setHours(0, 0, 0, 0);
  if (mode === 'week') start.setDate(start.getDate() - (start.getDay() + 6) % 7);
  const end = new Date(start); end.setDate(end.getDate() + (mode === 'week' ? 7 : 1));
  return { start: start.toISOString(), end: end.toISOString() };
}
export function shiftRange(date, count, mode) {
  const next = new Date(date); next.setDate(next.getDate() + count * (mode === 'week' ? 7 : 1)); return +next;
}
// Selection is in local clock minutes, including an end at next midnight.
export function selectedInterval(day, anchor, point) {
  if (!Number.isFinite(anchor) || point !== undefined && !Number.isFinite(point)) return null;
  anchor = Math.max(0, Math.min(1435, Math.round(anchor / 5) * 5));
  const target = point === undefined ? Math.min(1440, anchor + 30)
    : Math.max(0, Math.min(1440, Math.round(point / 5) * 5));
  const start = new Date(day), end = new Date(day);
  start.setHours(0, Math.min(anchor, target), 0, 0);
  end.setHours(0, Math.max(Math.min(anchor, target) + 5, anchor, target), 0, 0);
  return { title: '', start: start.toISOString(), end: end.toISOString() };
}
export function segmentEvents(state) {
  return [...state.sessions, ...(state.active ? [state.active] : [])].flatMap(record => (record.segments || []).flatMap((segment, index) => segment.removed ? [] : [{
    occurrenceKey: `session:${record.id}:${index}`, eventID: `session:${record.id}:${index}`, sessionID: record.id, segmentIndex: index,
    calendarID: segment.calendarEvent?.calendarID || segment.calendarTarget || record.calendarTarget || state.settings.calendarID,
    plannedCalendarID: record.plannedEvent?.calendarID,
    title: record.objective || 'Deep work', start: segment.start, end: segment.end || segment.provisionalEnd,
    kind: record.kind || 'deep', elapsedMs: segment.elapsedMs, segment: true, open: !segment.end, version: JSON.stringify([segment.start, segment.end, segment.elapsedMs, record.objective]),
    calendarPending: segment.calendarPending, calendarAccepted: segment.calendarAccepted, editable: Boolean(segment.end), ownedWithoutGuests: true, calendarEvent: segment.calendarEvent
  }]));
}
export function scheduleEvents(query, state) {
  const represented = new Set();
  const own = segmentEvents(state).map(segment => {
    const reference = segment.calendarEvent || {};
    const linked = conflictOccurrence(query.events || [], { reference, calendarID: segment.calendarID,
      occurrenceKey: reference.occurrenceKey, start: segment.start });
    if (linked) represented.add(linked);
    // Calendar's accepted display is independent of Session's effective time and edit version.
    const accepted = segment.calendarAccepted && !segment.calendarPending && !segment.open;
    const display = accepted ? { title: reference.writtenTitle ?? linked?.title ?? segment.title,
      start: reference.writtenStart ?? linked?.start ?? segment.start, end: reference.writtenEnd ?? linked?.end ?? segment.end } : {};
    return { ...segment, ...display, ...(linked ? { ownedWithoutGuests: linked.ownedWithoutGuests,
      hasOtherAttendees: linked.hasOtherAttendees, calendarTitle: linked.calendarTitle } : {}) };
  });
  const visible = new Set(state.settings.calendarVisibleIDs || [state.settings.calendarID]);
  const events = (query.events || []).filter(event => !represented.has(event)
    && !String(event.url || '').startsWith('deepwork://session/') && !String(event.notes || '').includes('deepwork-session:'));
  return [...events, ...own].filter(event => visible.has(event.calendarID) || event.segment && visible.has(event.plannedCalendarID)).map(event => ({ ...event,
    kind: event.kind || eventWorkKind(event, state.settings.calendarOverrides) })).sort((a, b) => Date.parse(a.start) - Date.parse(b.start));
}
export function readOnlyReason(event) {
  if (event.localPlan) return 'Plan conservado en Deep Work. El evento no está disponible para editar en Calendar.';
  if (event.open) return 'Tramo en curso. Pausa la sesión antes de editarlo.';
  if (event.segment && event.ownedWithoutGuests !== false) return '';
  return event.ownedWithoutGuests === true ? '' : event.hasOtherAttendees ? 'Solo lectura: este evento tiene invitados.' : 'Solo lectura: evento ajeno o calendario no editable.';
}
export function movedFields(event, minutes, stretch = false) {
  return { title: event.title, start: new Date(Date.parse(event.start) + (stretch ? 0 : minutes * 60000)).toISOString(),
    end: new Date(Date.parse(event.end) + minutes * 60000).toISOString() };
}

export function mutationReason(event, { deleting = false, scope = 'thisEvent' } = {}) {
  if (scope !== 'thisEvent') return 'Los cambios de serie se hacen en Calendario de macOS.';
  if (deleting && event?.recurrent && !event.segment) return 'Los eventos recurrentes se eliminan en Calendario de macOS.';
  return '';
}
