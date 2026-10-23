// Missing selection migrates to the write destination; an explicit empty list stays empty.
export function visibleCalendarIDs(settings) {
  return [...new Set((Array.isArray(settings.calendarVisibleIDs)
    ? settings.calendarVisibleIDs : [settings.calendarID]).filter(id => typeof id === 'string' && id))];
}
export function visibleEvents(events, settings) {
  const ids = new Set(visibleCalendarIDs(settings));
  return events.filter(event => ids.has(event.calendarID));
}
export function calendarSyncText(upcoming, now = Date.now()) {
  if (upcoming.status === 'off') return 'Calendario desconectado';
  if (upcoming.status === 'loading') return 'Actualizando…';
  if (upcoming.status === 'error') return 'No se pudo actualizar: ' + upcoming.error;
  const minutes = Math.max(0, Math.floor((now - upcoming.updatedAt) / 60000));
  return minutes < 1 ? 'Actualizado hace un momento' : `Actualizado hace ${minutes} min`;
}

// A recurring series can share identifiers. Never select another occurrence merely by ID.
export function conflictOccurrence(events, entry) {
  const candidates = events.filter(event => event.eventID === entry.reference.eventID
    || event.externalID && event.externalID === entry.reference.externalID);
  if (entry.occurrenceKey) return candidates.find(event => event.occurrenceKey === entry.occurrenceKey);
  return candidates.find(event => Math.abs(Date.parse(event.start) - Date.parse(entry.reference.writtenStart || entry.start)) < 1000)
    || (candidates.length === 1 ? candidates[0] : undefined);
}
