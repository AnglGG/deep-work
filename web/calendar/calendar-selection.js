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
