import { validKind } from '../shared/work-kinds.js';
import { Commands } from '../shared/protocol.js';
import * as session from './session.js';
export function createSessionActions({
  state, storage, sound, presentation, calendar, onChange,
  preparationMinutes = () => null,
  clock = () => Date.now(), identify = () => crypto.randomUUID()
}) {
  let lastCheckpoint = clock(), closing = false, completion = null;
  const persist = () => storage.save();
  async function persistConfirmed() {
    try { return (await persist()) !== false; } catch { return false; }
  }
  const notify = (message) => presentation.notify(message);
  const render = () => refresh(clock(), false);
  function snapshot(now = clock()) {
    return { active: state.active, completion,
      elapsed: session.elapsed(state.active, now),
      remaining: session.remaining(state.active, !state.active ? preparationMinutes(now) ?? state.settings.minutes : state.settings.minutes, now) };
  }
  function refresh(now = clock(), clockOnly = true) {
    const current = snapshot(now);
    if (closing) return current;
    onChange(current, clockOnly);
    if (!closing && state.active?.phase === 'running' && current.remaining <= 0) void finishAt(now);
    return current;
  }
  function checkpoint(now = clock()) {
    if (closing) return;
    if (state.active?.phase === 'running') {
      state.active.elapsedMs = session.elapsed(state.active, now);
      state.active.since = now;
    }
    lastCheckpoint = now;
    return persist();
  }
  function tick(now = clock()) {
    if (closing) return;
    refresh(now);
    if (state.active?.phase === 'running' && now - lastCheckpoint > 15000) checkpoint(now);
  }
  function command(name) {
    if (name === Commands.toggle) return state.active?.phase === 'running' ? pause() : resume();
    if (name === Commands.finish) return finish();
  }
  function start(objective = '', { plannedEvent = null, minutes = null } = {}) {
    if (state.active || closing) return;
    if (plannedEvent && !minutes) return;
    completion = null;
    presentation.clearCompletion();
    notify('');
    sound.prepareSession();
    state.active = session.start(
      plannedEvent ? { ...state.settings, mode: 'timer', kind: 'deep', minutes } : state.settings,
      objective.trim(), identify(), clock());
    if (plannedEvent) Object.assign(state.active, {
      plannedEvent: structuredClone(plannedEvent),
      calendarTarget: plannedEvent.calendarID,
      calendarEvent: { eventID: plannedEvent.eventID, externalID: plannedEvent.externalID,
        calendarID: plannedEvent.calendarID }
    });
    persist();
    sound.play();
    render();
    presentation.started();
  }
  function pause(reason, at = clock()) {
    const activeSession = state.active, forced = reason === 'sleep' || reason === 'close';
    if (!activeSession || activeSession.phase !== 'running') {
      if (forced) sound.pause(true);
      return;
    }
    if (session.isStopwatch(activeSession) && session.elapsed(activeSession, at) >= activeSession.targetMs)
      return finishAt(at);
    Object.assign(activeSession, session.pause(activeSession, at));
    if (state.settings.pauseSound || forced) sound.pause(forced);
    persist(); render();
    if (reason === 'sleep') notify('Sesión pausada al suspender el Mac.');
    if (reason === 'close') notify('Sesión pausada al cerrar la ventana.');
  }
  function resume() {
    const activeSession = state.active;
    if (!activeSession || activeSession.phase !== 'paused' || closing) return;
    Object.assign(activeSession, session.resume(activeSession, clock()));
    notify(''); persist();
    if (!activeSession.audioPaused) sound.play();
    render(); presentation.resumed();
  }
  function finish() { return finishAt(clock()); }
  async function finishAt(now) {
    const active = state.active;
    if (!active || closing) return;
    closing = true;
    const existing = state.sessions.find(record => record.id === active.id);
    const record = existing || session.complete(active, state.settings.calendarEnabled, now);
    sound.finish();
    if (!existing) state.sessions.unshift(record);
    state.active = null;
    // Never announce a successful close until the storage adapter acknowledges it.
    const saved = await persistConfirmed();
    closing = false;
    if (!saved) {
      if (!existing) state.sessions = state.sessions.filter(item => item !== record);
      state.active = { ...active, elapsedMs: record.elapsedMs, phase: 'paused', since: null };
      render();
      notify('No se ha podido guardar. Mantén la app abierta.');
      return false;
    }
    completion = record;
    presentation.clearObjective();
    render();
    presentation.finished(record, () => undoFinish(record), result => updateNote(record.id, result));
    calendar.sync();
    return true;
  }
  async function undoFinish(record) {
    if (state.active || closing || !state.sessions.includes(record)) return false;
    closing = true;
    const index = state.sessions.indexOf(record);
    const deletions = [...state.calendarDeletions];
    if (record.calendarEvent || record.calendarPending) state.calendarDeletions.push(structuredClone(record));
    state.sessions.splice(index, 1);
    state.active = { ...record, reviewDraft: record.result || '', phase: 'paused', since: null };
    // A resumed block ends again later; retain endedAt only on the saved/tombstone record.
    delete state.active.endedAt;
    if (!await persistConfirmed()) {
      closing = false;
      state.active = null;
      state.sessions.splice(index, 0, record);
      state.calendarDeletions = deletions;
      notify('No se ha podido guardar. Mantén la app abierta.');
      render(); return false;
    }
    closing = false;
    completion = null;
    presentation.clearCompletion();
    render(); presentation.continued(); calendar.sync();
    return true;
  }
  async function updateNote(id, result) {
    const record = state.sessions.find(item => item.id === id);
    if (!record || closing) return false;
    closing = true;
    const previous = { ...record };
    record.result = result.trim();
    if (record.calendarEvent || record.calendarPending) record.calendarPending = true;
    if (!await persistConfirmed()) {
      closing = false;
      for (const key of ['result', 'calendarPending']) {
        if (Object.hasOwn(previous, key)) record[key] = previous[key];
        else delete record[key];
      }
      notify('No se ha podido guardar. Mantén la app abierta.');
      return false;
    }
    closing = false;
    render(); calendar.sync(); return true;
  }
  function clearCompletion() { completion = null; render(); }
  function recover() { if (state.active?.phase === 'review') return finish(); }
  function setMinutes(value) {
    if (state.active || !session.validDuration(String(value))) return false;
    state.settings.minutes = Number(value);
    return true;
  }
  function setKind(value) {
    if (state.active || !validKind(value)) return false;
    state.settings.kind = value;
    return true;
  }
  function setMode(value) {
    if (state.active || !['timer', 'stopwatch'].includes(value)) return false;
    state.settings.mode = value;
    return true;
  }
  function setAudioPaused(paused) { if (state.active) state.active.audioPaused = paused; }
  return { setMinutes, setMode, setKind, setAudioPaused, snapshot, refresh, checkpoint, tick, command, recover, clearCompletion, updateNote,
    elapsed: (at = clock()) => session.elapsed(state.active, at), start, pause, resume, finish };
}
