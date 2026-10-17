export function retargetPending(session, calendars, calendarID) {
  if (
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
    (session) => session.calendarPending && (enabled || session.calendarRestore)
  );
}

// EventKit constructs the event in Swift. Preserve the complete session payload here.
export function eventSession(session, calendarID) {
  return { ...session, calendarTarget: session.calendarTarget || calendarID };
}
