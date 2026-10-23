export function retargetPending(session, calendars, calendarID) {
  if (
    !session.plannedEvent &&
    session.calendarPending &&
    session.calendarTarget &&
    !calendars.some((calendar) => calendar.id === session.calendarTarget)
  ) {
    return { ...session, calendarTarget: calendarID };
  }
  return session;
}

export function pendingSessions(sessions, enabled) {
  return sessions.filter(
    (session) => !session.calendarConflict && session.calendarPending && (enabled || session.calendarRestore)
  );
}

// EventKit constructs the event in Swift. Preserve the complete session payload here.
export function eventSession(session, calendarID) {
  return { ...session, calendarTarget: session.calendarTarget || calendarID };
}

// Exclusions precede both automatic classification and manual overrides.
export function eventKind(event, overrides = {}) {
  if (!event || event.allDay || event.status === 'cancelled' || event.cancelled || event.declined || event.responseStatus === 'declined') return null;
  if (eventWorkKind(event, overrides) === 'hidden') return null;
  if (event.eventType === 'focusTime') return 'focus';
  if (/^(foco|focus)$/i.test((event.calendarTitle || '').trim()) || (event.title || '').includes('🎯')) return 'focus';
  const guests = event.hasOtherAttendees === true || (Array.isArray(event.attendees) && event.attendees.some(person => !person.self));
  const call = /(?:meet\.google\.com|(?:[\w-]+\.)?zoom\.us|teams\.(?:microsoft|live)\.com|teams\.ms|\b(?:Meet|Zoom|Teams)\b)/i.test([event.location, event.notes, event.url].join(' '));
  return event.isOwn === true && !guests && !call ? 'focus' : 'meeting';
}
// Legacy values remain persisted verbatim until the series is changed explicitly.
export function eventWorkKind(event, overrides = {}) {
  const value = overrideKeys(event).map(key => overrides[key]).find(Boolean);
  return ({ focus: 'deep', meeting: 'shallow', deep: 'deep', shallow: 'shallow', hidden: 'hidden' })[value] || 'deep';
}
export function agendaEvents(events, settings, now = Date.now()) {
  const start = new Date(now); start.setHours(0, 0, 0, 0);
  const end = new Date(start); end.setDate(end.getDate() + 2);
  const visible = new Set(settings.calendarVisibleIDs || [settings.calendarID]);
  return events.filter(event => visible.has(event.calendarID) && eventKind(event, settings.calendarOverrides)
    && Date.parse(event.end) > now && Date.parse(event.start) < +end
    && !String(event.url || '').startsWith('deepwork://session/')
    && !String(event.notes || '').includes('deepwork-session:'))
    .sort((a, b) => Date.parse(a.start) - Date.parse(b.start));
}
export function agendaRange(now = Date.now()) {
  const start = new Date(now); start.setHours(0, 0, 0, 0);
  const end = new Date(start); end.setDate(end.getDate() + 2);
  return { start: start.toISOString(), end: end.toISOString() };
}
export function overrideKeys(event) {
  const prefix = (event.calendarID || '') + ':';
  const identity = event.seriesID || event.externalID || event.eventID;
  return [identity ? prefix + 'series:' + identity
    : prefix + 'title:' + (event.title || '').trim().toLocaleLowerCase('es')];
}
export function setEventOverride(overrides, event, kind) {
  const next = { ...overrides };
  for (const key of overrideKeys(event)) next[key] = kind;
  return next;
}
export function eventKey(event) { return [event.calendarID, event.eventID, event.start].join(':'); }
export function plannedMinutes(event, now = Date.now()) {
  const duration = (Date.parse(event?.end) - Math.max(now, Date.parse(event?.start))) / 60000;
  return event?.eventID && event?.calendarID && Number.isFinite(duration) && duration > 0 && duration <= 1440
    ? Math.max(1, Math.ceil(duration)) : null;
}
export function calendarContext(events, { now = Date.now(), minutes = 45, mode = 'timer', durationKey = null, overrides = {}, dismissed = new Set() } = {}) {
  const relevant = events.filter(event => eventKind(event) && Date.parse(event.end) > now
    && Number.isFinite(Date.parse(event.start)) && !String(event.url || '').startsWith('deepwork://session/')
    && !String(event.notes || '').includes('deepwork-session:')).sort((a, b) => Date.parse(a.start) - Date.parse(b.start));
  const focus = relevant.find(event => eventKind(event, overrides) === 'focus' && Date.parse(event.start) <= now + 600000
    && !dismissed.has(eventKey(event)) && plannedMinutes(event, now));
  const end = focus && eventKey(focus) !== durationKey ? Date.parse(focus.end) : now + minutes * 60000;
  const meeting = (focus || mode !== 'stopwatch') && relevant.find(event => (!focus || eventKey(event) !== eventKey(focus))
    && Date.parse(event.start) >= now && Date.parse(event.start) < end);
  const startsIn = meeting ? Math.max(0, Math.floor((Date.parse(meeting.start) - now) / 60000)) : null;
  return { sessionEnd: end, focus: focus || null, meeting: meeting || null, startsIn,
    adjustMinutes: meeting ? Math.max(0, Math.floor((Date.parse(meeting.start) - now) / 60000) - 5) || null : null,
    button: focus ? 'Empezar bloque' : 'Empezar' };
}
