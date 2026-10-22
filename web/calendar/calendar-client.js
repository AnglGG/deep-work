import { Channels, CalendarActions, StateKeys } from '../shared/protocol.js';
import { setEventOverride } from './calendar.js';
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
  let upcoming = { status: 'off' }, upcomingRevision = 0;
  async function refreshUpcoming() {
    const revision = ++upcomingRevision, calendarID = state.settings.calendarID;
    if (!state.settings.calendarEnabled || !calendarID) {
      upcoming = { status: 'off' };
      renderCalendar();
      return upcoming;
    }
    upcoming = { ...upcoming, status: 'loading' };
    renderCalendar();
    const result = await calendarRequest(CalendarActions.upcoming, { calendarID });
    if (revision !== upcomingRevision || calendarID !== state.settings.calendarID || !state.settings.calendarEnabled) return null;
    upcoming = result.error ? { status: 'error', error: result.error }
      : { status: 'ready', event: result.event || null, events: result.events || (result.event ? [result.event] : []) };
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

  async function configureCalendar(ask = false) {
    const result = await calendarRequest(CalendarActions.configure, {
      ask,
      calendarID: state.settings.calendarID || ''
    });
    if (result.error) {
      calendarNotice('No se pudo guardar en Calendario: ' + result.error);
      upcoming = { status: 'error', error: result.error };
      renderCalendar();
      return false;
    }
    calendarOptions = result.calendars;
    state.settings.calendarID = result.calendarID;
    ledger.retarget(calendarOptions, result.calendarID);
    persist();
    renderCalendar();
    if (result.warning) calendarNotice(result.warning);
    await refreshUpcoming();
    return true;
  }

  function syncCalendar() {
    if (calendarSyncing) {
      calendarAgain = true;
      return calendarCompletion;
    }
    calendarSyncing = true;
    calendarCompletion = (async () => {
      let calendarChanged = false;
      try {
        if (state.settings.calendarEnabled) await configureCalendar(false);
        do {
          calendarAgain = false;
          for (const deletion of ledger.deletions()) {
            const result = await calendarRequest(CalendarActions.delete, { session: deletion });
            if (result.error) {
              calendarNotice('No se pudo eliminar de Calendario: ' + result.error);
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
            const result = await calendarRequest(CalendarActions.save, { session });
            if (result.error) {
              calendarNotice('No se pudo guardar en Calendario: ' + result.error);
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
          clearFailureNotice();
      } finally {
        calendarSyncing = false;
        if (state.settings.calendarEnabled) await refreshUpcoming();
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
    state.settings.calendarID = id;
    persist();
    void refreshUpcoming();
  }
  function overrideEvent(event, kind) {
    state.settings.calendarOverrides = setEventOverride(state.settings.calendarOverrides, event, kind);
    persist(); renderCalendar();
  }
  return {
    selectCalendar, overrideEvent,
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
