import { objectivePeriods } from './objective-totals.js';
import * as progress from './progress.js';

export function createProgressActions({ state, persist, render, syncCalendar, offerUndo, notify,
  elapsed, restoredFocus = () => {}, clock = () => Date.now() }) {
  let historySaving = false;
  async function persistHistory() {
    try { return (await persist()) !== false; } catch { return false; }
  }
  async function deleteSession(id) {
    const session = state.sessions.find(item => item.id === id);
    if (historySaving) return;
    const index = state.sessions.indexOf(session);
    if (index < 0) return;
    historySaving = true;
    const deletion = session.calendarEvent || session.calendarPending ? structuredClone(session) : null;
    if (deletion) state.calendarDeletions.push(deletion);
    state.sessions.splice(index, 1);
    if (!await persistHistory()) {
      state.sessions.splice(Math.min(index, state.sessions.length), 0, session);
      state.calendarDeletions = state.calendarDeletions.filter(item => item !== deletion);
      historySaving = false;
      render();
      notify('No se ha podido guardar. Mantén la app abierta.');
      return false;
    }
    historySaving = false;
    render();
    syncCalendar();
    offerUndo('Sesión eliminada.', async () => {
      if (historySaving) return false;
      historySaving = true;
      const restored = { ...session, ...(deletion ? { calendarPending: true, calendarRestore: true } : {}) };
      state.sessions.splice(Math.min(index, state.sessions.length), 0, restored);
      if (!await persistHistory()) {
        state.sessions = state.sessions.filter(item => item !== restored);
        historySaving = false;
        render();
        notify('No se ha podido guardar. Mantén la app abierta.');
        return false;
      }
      historySaving = false;
      restoredFocus();
      syncCalendar();
      return true;
    }, { persists: true });
    return true;
  }

  function changeObjectivePeriod(period) {
    if (!objectivePeriods.includes(period)) return;
    state.settings.objectivePeriod = period;
    persist(); render();
  }

  function changeGoal(delta) {
    state.settings.dailyGoalMin = Math.max(30, Math.min(600, state.settings.dailyGoalMin + delta));
    persist(); render();
  }
  return { deleteSession, changeGoal, changeObjectivePeriod, isSaving: () => historySaving,
    totals: () => progress.totals(state.sessions, elapsed(), clock()),
    goalText: () => progress.goalText(state.settings),
    exportText: () => progress.exportText(state.sessions, clock()) };
}
