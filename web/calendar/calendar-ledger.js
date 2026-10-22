import { retargetPending, pendingSessions, eventSession } from './calendar.js';

// Calendar owns sync metadata, never the lifecycle or content of a saved session.
export function createCalendarLedger(state) {
  return {
    deletions: () => [...state.calendarDeletions],
    pending: enabled => pendingSessions([...state.sessions], enabled),
    contains: record => state.sessions.includes(record),
    isDeleting: id => state.calendarDeletions.some(record => record.id === id),
    retarget(options, calendarID) {
      for (const record of state.sessions.filter(record => record.calendarPending)) {
        const target = retargetPending(record, options, calendarID);
        if (target.calendarTarget !== record.calendarTarget) record.calendarTarget = target.calendarTarget;
      }
    },
    prepare(record, calendarID) { record.calendarTarget = eventSession(record, calendarID).calendarTarget; },
    deleted(record) {
      state.calendarDeletions = state.calendarDeletions.filter(item => item !== record);
      const restored = state.sessions.find(item => item.id === record.id);
      if (restored) { restored.calendarPending = true; restored.calendarRestore = true; }
    },
    saved(record, event) {
      if (!state.sessions.includes(record)) return;
      record.calendarEvent = event;
      record.calendarPending = false;
      delete record.calendarRestore;
    },
    isClean: () => !state.sessions.some(record => record.calendarPending) && !state.calendarDeletions.length,
    needsStartup: () => Boolean(state.calendarDeletions.length || state.sessions.some(record => record.calendarRestore))
  };
}
