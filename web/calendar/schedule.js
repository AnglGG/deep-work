import { eventWorkKind } from './calendar.js';

export function scheduleRange(date, mode = 'day') {
  const start = new Date(date); start.setHours(0, 0, 0, 0);
  if (mode === 'week') start.setDate(start.getDate() - (start.getDay() + 6) % 7);
  const end = new Date(start); end.setDate(end.getDate() + (mode === 'week' ? 7 : 1));
  return { start: start.toISOString(), end: end.toISOString() };
}
export function shiftRange(date, count, mode) {
  const next = new Date(date); next.setDate(next.getDate() + count * (mode === 'week' ? 7 : 1)); return +next;
}
export function segmentEvents(state) {
  return [...state.sessions, ...(state.active ? [state.active] : [])].flatMap(record => (record.segments || []).flatMap((segment, index) => segment.removed ? [] : [{
    occurrenceKey: `session:${record.id}:${index}`, eventID: `session:${record.id}:${index}`, sessionID: record.id, segmentIndex: index,
    calendarID: segment.calendarTarget || record.calendarTarget || state.settings.calendarID,
    title: record.objective || 'Deep work', start: segment.start, end: segment.end || segment.provisionalEnd,
    kind: record.kind || 'deep', segment: true, open: !segment.end, version: JSON.stringify([segment.start, segment.end, segment.elapsedMs, record.objective]),
    editable: Boolean(segment.end), ownedWithoutGuests: true, calendarEvent: segment.calendarEvent
  }]));
}
export function scheduleEvents(query, state) {
  const own = segmentEvents(state).map(segment => {
    const linked = (query.events || []).find(event => event.eventID === segment.calendarEvent?.eventID
      || event.externalID && event.externalID === segment.calendarEvent?.externalID);
    return linked ? { ...segment, ownedWithoutGuests: linked.ownedWithoutGuests, hasOtherAttendees: linked.hasOtherAttendees, calendarTitle: linked.calendarTitle } : segment;
  }), references = new Set(own.flatMap(event => [event.calendarEvent?.eventID, event.calendarEvent?.externalID]).filter(Boolean));
  const visible = new Set(state.settings.calendarVisibleIDs || [state.settings.calendarID]);
  const events = (query.events || []).filter(event => !references.has(event.eventID) && !references.has(event.externalID)
    && !String(event.url || '').startsWith('deepwork://session/') && !String(event.notes || '').includes('deepwork-session:'));
  return [...events, ...own].filter(event => visible.has(event.calendarID)).map(event => ({ ...event,
    kind: event.kind || eventWorkKind(event, state.settings.calendarOverrides) })).sort((a, b) => Date.parse(a.start) - Date.parse(b.start));
}
export function readOnlyReason(event) {
  if (event.open) return 'Tramo en curso. Pausa la sesión antes de editarlo.';
  if (event.segment && event.ownedWithoutGuests !== false) return '';
  return event.ownedWithoutGuests === true ? '' : event.hasOtherAttendees ? 'Solo lectura: este evento tiene invitados.' : 'Solo lectura: evento ajeno o calendario no editable.';
}
export function movedFields(event, minutes, stretch = false) {
  return { title: event.title, start: new Date(Date.parse(event.start) + (stretch ? 0 : minutes * 60000)).toISOString(),
    end: new Date(Date.parse(event.end) + minutes * 60000).toISOString() };
}
