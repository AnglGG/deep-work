import { retargetPending, pendingSessions, eventSession } from './calendar.js';

// Session owns segment boundaries. Ledger owns only sync metadata and compensation.
export function createCalendarLedger(state) {
  const operations = new WeakMap();
  const records = () => [...state.sessions, ...(state.active ? [state.active] : [])];
  function payload(record, segment, index) {
    const value = { ...record, startedAt: segment.start, endedAt: segment.end || segment.provisionalEnd,
      elapsedMs: segment.elapsedMs, sessionElapsedMs: record.elapsedMs, calendarAttempt: segment.calendarAttempt, calendarEvent: segment.calendarEvent,
      calendarTarget: segment.calendarTarget || (index === 0 ? record.calendarTarget : undefined),
      segmentIndex: index + 1, legacyMarker: segment.legacyMarker === true, segmentOpen: segment.end === null,
      sessionSummary: record.phase === 'finished' && index === record.segments.length - 1 };
    delete value.segments;
    if (index !== 0) delete value.plannedEvent;
    if (!value.sessionSummary) { delete value.result; delete value.quality; }
    // The first write of a planned occurrence uses its original reference.
    if (index === 0 && !value.calendarEvent && record.plannedEvent) value.calendarEvent = record.calendarEvent;
    return value;
  }
  const signature = value => JSON.stringify([value.startedAt, value.endedAt, value.segmentOpen,
    value.sessionSummary, value.result, value.quality]);
  function expand(record, deleting = false) {
    if (!record.segments?.length) return [record]; // Legacy sessions are never backfilled.
    return record.segments.flatMap((segment, index) => {
      if (segment.calendarConflict || (deleting ? segment.calendarDeleted || !(segment.calendarEvent || segment.calendarPending) : !segment.calendarPending)) return [];
      const value = payload(record, segment, index);
      operations.set(value, { record, segment, index, signature: signature(value) });
      return [value];
    });
  }
  function pending(enabled) {
    return records().filter(record => enabled || record.calendarRestore).flatMap(record => {
      if (!record.segments?.length) return pendingSessions([record], enabled);
      if (record.calendarPending && !record.segments.some(s => s.calendarPending)) record.segments.at(-1).calendarPending = true;
      return expand(record);
    });
  }
  function updatePending(record) {
    record.calendarPending = record.segments.some(segment => segment.calendarPending);
    if (!record.calendarPending) delete record.calendarRestore;
  }
  return {
    deletions: () => state.calendarDeletions.flatMap(record => expand(record, true)),
    pending,
    contains: value => operations.has(value) ? records().some(r => r.id === value.id) : records().includes(value),
    isDeleting: id => state.calendarDeletions.some(record => record.id === id),
    retarget(options, calendarID) {
      for (const record of records().filter(record => record.calendarPending)) {
        if (record.segments?.length) {
          for (const segment of record.segments) {
            // A previously attempted write keeps its destination for marker recovery.
            if (!segment.calendarTarget && !record.plannedEvent) segment.calendarTarget = calendarID;
          }
        } else {
          const target = retargetPending(record, options, calendarID);
          if (target.calendarTarget !== record.calendarTarget) record.calendarTarget = target.calendarTarget;
        }
      }
    },
    prepare(value, calendarID) {
      value.calendarTarget = eventSession(value, calendarID).calendarTarget;
      const operation = operations.get(value);
      if (operation) {
        const current = records().find(r => r.id === value.id)?.segments?.[operation.index] || operation.segment;
        current.calendarTarget = value.calendarTarget;
        const attempt = structuredClone(value);
        delete attempt.calendarAttempt;
        current.calendarAttempt = attempt;
      }
    },
    deleted(value) {
      const operation = operations.get(value), record = operation?.record || value;
      if (operation) operation.segment.calendarDeleted = true;
      const restored = records().find(item => item.id === record.id);
      if (restored) {
        restored.calendarPending = true; restored.calendarRestore = true;
        if (operation && restored.segments?.[operation.index]) {
          restored.segments[operation.index].calendarPending = true;
          delete restored.segments[operation.index].calendarDeleted;
        }
      }
      if (!record.segments || record.segments.every(s => s.calendarDeleted || !(s.calendarEvent || s.calendarPending)))
        state.calendarDeletions = state.calendarDeletions.filter(item => item !== record);
    },
    conflicted(value, message) {
      const operation = operations.get(value);
      const current = operation ? [...records(), ...state.calendarDeletions].find(record => record.id === value.id)?.segments?.[operation.index] : value;
      if (current) current.calendarConflict = message;
    },
    conflicts: () => records().flatMap(record => record.segments || [record]).filter(segment => segment.calendarConflict),
    saved(value, event) {
      const operation = operations.get(value);
      if (!operation) {
        if (!state.sessions.includes(value)) return;
        value.calendarEvent = event; value.calendarPending = false; delete value.calendarRestore;
        return;
      }
      const { record, index } = operation;
      // Finish/Undo can replace the owner while the native request is in flight.
      const current = records().find(item => item.id === record.id);
      const segment = current?.segments?.[index];
      if (!segment) return;
      segment.calendarEvent = event;
      segment.calendarPending = signature(payload(current, segment, index)) !== operation.signature;
      if (index === 0) current.calendarEvent = event; // legacy consumers/read models
      updatePending(current);
      // A deletion queued while saving needs the acknowledged planned-write fingerprint too.
      for (const deletion of state.calendarDeletions.filter(item => item.id === record.id)) {
        if (deletion.segments?.[index]) deletion.segments[index].calendarEvent = event;
      }
    },
    isClean: () => !records().some(record => record.calendarPending || record.segments?.some(segment => segment.calendarConflict)) && !pending(true).length && !state.calendarDeletions.length,
    needsStartup: () => Boolean(state.active?.calendarPending || state.calendarDeletions.length || state.sessions.some(record => record.calendarRestore))
  };
}
