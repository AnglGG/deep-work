import { Channels, CalendarActions, StateKeys } from '../shared/protocol.js';
import { retargetPending, pendingSessions, eventSession } from './calendar.js';
export function createCalendarClient({
  state,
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
      renderCalendar();
      return false;
    }
    calendarOptions = result.calendars;
    state.settings.calendarID = result.calendarID;
    for (const session of state.sessions.filter((session) => session.calendarPending)) {
      Object.assign(session, retargetPending(session, calendarOptions, result.calendarID));
    }
    persist();
    renderCalendar();
    if (result.warning) calendarNotice(result.warning);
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
          for (const deletion of [...state.calendarDeletions]) {
            const result = await calendarRequest(CalendarActions.delete, { session: deletion });
            if (result.error) {
              calendarNotice('No se pudo eliminar de Calendario: ' + result.error);
              continue;
            }
            calendarChanged = true;
            state.calendarDeletions = state.calendarDeletions.filter(
              (session) => session !== deletion
            );
            const restored = state.sessions.find((session) => session.id === deletion.id);
            if (restored) {
              restored.calendarPending = true;
              restored.calendarRestore = true;
            }
            persist();
          }
          for (const session of pendingSessions(
            [...state.sessions],
            state.settings.calendarEnabled
          )) {
            if (
              !state.sessions.includes(session) ||
              state.calendarDeletions.some((deletion) => deletion.id === session.id)
            )
              continue;
            // Preserve the original destination of an attempted save, to find it after a crash.
            Object.assign(session, eventSession(session, state.settings.calendarID));
            persist();
            const result = await calendarRequest(CalendarActions.save, { session });
            if (result.error) {
              calendarNotice('No se pudo guardar en Calendario: ' + result.error);
              continue;
            }
            calendarChanged = true;
            if (state.sessions.includes(session)) {
              session.calendarEvent = result.event;
              session.calendarPending = false;
              delete session.calendarRestore;
              persist();
            }
          }
        } while (calendarAgain);
        if (
          calendarChanged &&
          !state.sessions.some((session) => session.calendarPending) &&
          !state.calendarDeletions.length
        )
          clearFailureNotice();
      } finally {
        calendarSyncing = false;
      }
    })();
    return calendarCompletion;
  }

  async function enableCalendar(enabled) {
    state.settings.calendarEnabled = enabled;
    persist();
    renderCalendar();
    if (state.settings.calendarEnabled) {
      await configureCalendar(true);
      await syncCalendar();
    }
  }

  async function calendarStartup() {
    if (state.settings.calendarEnabled) await configureCalendar(false);
    if (
      state.calendarDeletions.length ||
      state.settings.calendarEnabled ||
      state.sessions.some((session) => session.calendarRestore)
    )
      await syncCalendar();
  }
  return {
    calendarRequest,
    calendarResult,
    configureCalendar,
    syncCalendar,
    enableCalendar,
    calendarStartup,
    getOptions: () => calendarOptions
  };
}
