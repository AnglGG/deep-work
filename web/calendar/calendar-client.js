import { Channels, CalendarActions, CalendarChangeReasons, StateKeys } from '../shared/protocol.js';
import { visibleCalendarIDs, calendarSyncText, conflictOccurrence } from './calendar-selection.js';
import { setEventOverride, agendaRange } from './calendar.js';
export function createCalendarClient({
  state,
  ledger,
  bridge,
  persist,
  calendarNotice,
  renderCalendar,
  clearFailureNotice
}) {
  let calendarSequence = 0,
    calendarChain = Promise.resolve(),
    calendarWaiters = new Map(),
    calendarOptions = [],
    calendarSyncing = false,
    calendarAgain = false,
    calendarCompletion = Promise.resolve();
  let agenda = { status: 'off' }, agendaRevision = 0, agendaRequested = false;
  let syncError = '';
  const reportedErrors = new Set();
  function report(message) { if (!reportedErrors.has(message)) { reportedErrors.add(message); calendarNotice(message); } }
  async function readRange(range = agendaRange()) {
    agendaRequested = true;
    const revision = ++agendaRevision;
    if (!state.settings.calendarEnabled) { agenda = { status: 'off' }; renderCalendar(); return agenda; }
    agenda = { ...agenda, status: 'loading' }; renderCalendar();
    const result = await calendarRequest(CalendarActions.upcoming, { ...range, calendarID: state.settings.calendarID, calendarVisibleIDs: visibleCalendarIDs(state.settings) });
    if (revision !== agendaRevision) return null;
    agenda = result.error ? { ...agenda, status: 'error', error: result.error }
      : { status: 'ready', updatedAt: Date.now(), events: result.events || [], range };
    renderCalendar(); return agenda;
  }
  let schedule = { status: 'off' }, scheduleRevision = 0, scheduleRange = null;
  async function readSchedule(range = scheduleRange) {
    if (!range) return schedule;
    scheduleRange = range;
    const revision = ++scheduleRevision;
    if (!state.settings.calendarEnabled) { schedule = { status: 'off', events: [] }; renderCalendar(); return schedule; }
    schedule = { ...schedule, status: 'loading' }; renderCalendar();
    const result = await calendarRequest(CalendarActions.upcoming, { ...range, calendarID: state.settings.calendarID, calendarVisibleIDs: visibleCalendarIDs(state.settings) });
    if (revision !== scheduleRevision) return null;
    schedule = result.error ? { ...schedule, status: 'error', error: result.error } : { status: 'ready', events: result.events || [], range, updatedAt: Date.now() };
    renderCalendar(); return schedule;
  }
  async function moveOccurrence(event, start, end) {
    const result = await calendarRequest(CalendarActions.moveOccurrence, { event, start, end });
    if (result.error) report(result.error);
    else { await refreshUpcoming(); if (agendaRequested) await readRange();
    if (scheduleRange) await readSchedule(); }
    return result;
  }
  let upcoming = { status: 'off' }, upcomingRevision = 0;
  async function refreshUpcoming({ refreshSources = false, start, end } = {}) {
    const revision = ++upcomingRevision, calendarID = state.settings.calendarID;
    const calendarVisibleIDs = visibleCalendarIDs(state.settings);
    if (!state.settings.calendarEnabled || !calendarID) {
      upcoming = { status: 'off' };
      renderCalendar();
      return upcoming;
    }
    upcoming = { ...upcoming, status: 'loading' };
    renderCalendar();
    const result = await calendarRequest(CalendarActions.upcoming, { calendarID, calendarVisibleIDs, refreshSources, ...(start === undefined ? {} : { start }), ...(end === undefined ? {} : { end }) });
    if (revision !== upcomingRevision || calendarID !== state.settings.calendarID || !state.settings.calendarEnabled) return null;
    if (!result.error && result.calendars) calendarOptions = result.calendars;
    upcoming = result.error ? { ...upcoming, status: 'error', error: result.error }
      : { status: 'ready', updatedAt: Date.now(), event: result.event || null, events: result.events || (result.event ? [result.event] : []) };
    if (result.warning && ledger.isClean?.() !== false) calendarNotice(result.warning);
    renderCalendar();
    return upcoming;
  }
  function calendarRequest(action, extra = {}) {
    const run = () =>
      new Promise((resolve) => {
        if (!bridge.has(Channels.calendar)) {
          resolve({ error: 'disponible en la app del Mac.' });
          return;
        }
        const requestId = ++calendarSequence;
        calendarWaiters.set(requestId, resolve);
        bridge.post(Channels.calendar, { [StateKeys.action]: action, [StateKeys.requestId]: requestId, ...extra });
      });
    const result = calendarChain.then(run);
    calendarChain = result.catch(() => {});
    return result;
  }

  function calendarResult(info) {
    const resolve = calendarWaiters.get(info.requestId);
    calendarWaiters.delete(info.requestId);
    resolve?.(info);
  }

  async function configureCalendar(ask = false, { refreshSources = true } = {}) {
    const result = await calendarRequest(CalendarActions.configure, {
      ask,
      calendarID: state.settings.calendarID || ''
    });
    if (result.error) {
      syncError = result.error; report('No se pudo guardar en Calendario: ' + result.error);
      upcoming = { status: 'error', error: result.error };
      renderCalendar();
      return false;
    }
    calendarOptions = result.calendars;
    const previousID = state.settings.calendarID;
    const legacyVisibility = !Array.isArray(state.settings.calendarVisibleIDs);
    state.settings.calendarID = result.calendarID;
    // Preserve explicit visibility (including unavailable IDs for returning sources).
    // A legacy destination falling back follows that fallback only when it was the sole visible ID.
    const ids = visibleCalendarIDs(state.settings);
    state.settings.calendarVisibleIDs = legacyVisibility || (ids.length === 1 && ids[0] === previousID && previousID !== result.calendarID)
      ? [result.calendarID] : ids;
    ledger.retarget(calendarOptions.filter(calendar => calendar.writable !== 'false'), result.calendarID);
    persist();
    renderCalendar();
    if (result.warning) calendarNotice(result.warning);
    await refreshUpcoming({ refreshSources });
    if (agendaRequested) await readRange();
    if (scheduleRange) await readSchedule();
    return true;
  }

  function syncCalendar() {
    if (calendarSyncing) {
      calendarAgain = true;
      return calendarCompletion;
    }
    calendarSyncing = true;
    calendarCompletion = (async () => {
      let calendarChanged = false, calendarAttempted = false, preparationRefreshed = false;
      try {
        if (state.settings.calendarEnabled) {
          const configured = await configureCalendar(false, { refreshSources: false });
          preparationRefreshed = configured && upcoming.status === 'ready';
        }
        do {
          calendarAgain = false;
          for (const deletion of ledger.deletions()) {
            calendarAttempted = true;
            const result = await calendarRequest(deletion.segmentIndex ? CalendarActions.deleteSegment : CalendarActions.delete, { session: deletion });
            if (result.error) {
              if (result.error.includes('conflicto:')) { ledger.conflicted(deletion, result.error); persist(); }
              syncError = result.error; report('No se pudo eliminar de Calendario: ' + result.error);
              continue;
            }
            calendarChanged = true;
            ledger.deleted(deletion);
            persist();
          }
          for (const session of ledger.pending(state.settings.calendarEnabled)) {
            if (!ledger.contains(session) || ledger.isDeleting(session.id)) continue;
            // Preserve the original destination of an attempted save, to find it after a crash.
            ledger.prepare(session, state.settings.calendarID);
            persist();
            calendarAttempted = true;
            const result = await calendarRequest(session.segmentIndex ? CalendarActions.saveSegment : CalendarActions.save, { session });
            if (result.error) {
              if (result.error.includes('conflicto:')) { ledger.conflicted(session, result.error); persist(); }
              syncError = result.error; report('No se pudo guardar en Calendario: ' + result.error);
              continue;
            }
            calendarChanged = true;
            if (ledger.contains(session)) {
              ledger.saved(session, result.event);
              persist();
            }
          }
        } while (calendarAgain);
        if (calendarChanged && ledger.isClean())
          { syncError = ''; reportedErrors.clear(); clearFailureNotice(); }
      } finally {
        calendarSyncing = false;
        // A clean sync already read preparation during configuration. Writes and
        // failed reads retain the final refresh, including conflicts and retries.
        if (state.settings.calendarEnabled && (calendarAttempted || !preparationRefreshed)) await refreshUpcoming();
      }
    })();
    return calendarCompletion;
  }

  async function enableCalendar(enabled) {
    state.settings.calendarEnabled = enabled;
    persist();
    renderCalendar();
    if (!enabled) await refreshUpcoming();
    if (enabled) {
      await configureCalendar(true);
      await syncCalendar();
    }
  }

  async function calendarStartup() {
    if (state.settings.calendarEnabled) await configureCalendar(false);
    if (state.settings.calendarEnabled || ledger.needsStartup()) await syncCalendar();
  }
  function selectCalendar(id) {
    if (!calendarOptions.some(calendar => calendar.id === id && calendar.writable !== 'false')) return;
    state.settings.calendarID = id;
    persist();
    void refreshUpcoming();
  }
  function selectVisibleCalendar(id, visible) {
    if (!calendarOptions.some(calendar => calendar.id === id) && (visible || !visibleCalendarIDs(state.settings).includes(id))) return;
    const ids = visibleCalendarIDs(state.settings);
    state.settings.calendarVisibleIDs = visible ? [...new Set([...ids, id])] : ids.filter(value => value !== id);
    persist();
    void refreshUpcoming();
    if (agendaRequested) void readRange();
    if (scheduleRange) void readSchedule();
  }
  function calendarChanged(info) {
    if (!Object.values(CalendarChangeReasons).includes(info?.reason)) return;
    if (!state.settings.calendarEnabled) return;
    // Store notifications only refetch; refreshing sources here could cause a notification loop.
    void refreshUpcoming({ refreshSources: info.reason === CalendarChangeReasons.foreground });
    if (agendaRequested) void readRange();
    if (scheduleRange) void readSchedule();
  }
  async function resolveSyncConflict(entry, keepCalendar) {
    const start = entry.reference.writtenStart || entry.start;
    const end = entry.reference.writtenEnd || entry.end;
    const result = await calendarRequest(CalendarActions.upcoming, { start: new Date(Date.parse(start) - 86400000).toISOString(), end: new Date(Date.parse(end) + 86400000).toISOString(), calendarID: entry.calendarID, calendarVisibleIDs: [entry.calendarID] });
    if (result.error) return result;
    const event = conflictOccurrence(result.events || [], entry);
    if (!event) return { error: 'El evento ya no está disponible; no se ha cambiado la sesión.' };
    if (!keepCalendar && !event.ownedWithoutGuests) return { error: 'Solo lectura: no se puede aplicar Deep Work a un evento ajeno o con invitados.' };
    const resolved = ledger.resolveConflict(entry, event, keepCalendar);
    if (resolved === false) return { error: 'El conflicto cambió. Actualiza la vista.' };
    if (keepCalendar && ledger.isClean()) { syncError = ''; reportedErrors.clear(); clearFailureNotice(); }
    persist(); renderCalendar(); if (!keepCalendar) await syncCalendar();
    return {};
  }
  function overrideEvent(event, kind) {
    state.settings.calendarOverrides = setEventOverride(state.settings.calendarOverrides, event, kind);
    persist(); renderCalendar();
  }
  return {
    readSchedule, getSchedule: () => schedule, getDestination: () => state.settings.calendarID,
    getConflicts: () => ledger.conflictEntries?.() || [], resolveSyncConflict,
    readRange, moveOccurrence, getAgenda: () => agenda,
    getSyncStatus: () => ledger.conflicts?.().length ? 'Conflicto en Calendario. Se conserva la edición externa.' : syncError || calendarSyncText(agenda.status === 'error' ? agenda : upcoming),
    selectCalendar, selectVisibleCalendar, calendarChanged, overrideEvent,
    calendarRequest,
    calendarResult,
    configureCalendar,
    syncCalendar,
    enableCalendar,
    calendarStartup,
    refreshUpcoming,
    getUpcoming: () => upcoming,
    getOptions: () => calendarOptions
  };
}
