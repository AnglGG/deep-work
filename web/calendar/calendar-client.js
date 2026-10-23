import { Channels, CalendarActions, CalendarChangeReasons, StateKeys } from '../shared/protocol.js';
import { visibleCalendarIDs } from './calendar-selection.js';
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
      calendarNotice('No se pudo guardar en Calendario: ' + result.error);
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
        if (state.settings.calendarEnabled) await configureCalendar(false, { refreshSources: false });
        do {
          calendarAgain = false;
          for (const deletion of ledger.deletions()) {
            const result = await calendarRequest(deletion.segmentIndex ? CalendarActions.deleteSegment : CalendarActions.delete, { session: deletion });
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
            const result = await calendarRequest(session.segmentIndex ? CalendarActions.saveSegment : CalendarActions.save, { session });
            if (result.error) {
              if (result.error.includes('conflicto:')) { ledger.conflicted(session, result.error); persist(); }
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
  }
  function calendarChanged(info) {
    if (!Object.values(CalendarChangeReasons).includes(info?.reason)) return;
    if (!state.settings.calendarEnabled) return;
    // Store notifications only refetch; refreshing sources here could cause a notification loop.
    void refreshUpcoming({ refreshSources: info.reason === CalendarChangeReasons.foreground });
  }
  function overrideEvent(event, kind) {
    state.settings.calendarOverrides = setEventOverride(state.settings.calendarOverrides, event, kind);
    persist(); renderCalendar();
  }
  return {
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
