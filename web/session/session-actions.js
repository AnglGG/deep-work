import * as session from './session.js';
export function createSessionActions({
  state, storage, sound, presentation, training, calendar, onChange,
  clock = () => Date.now(), identify = () => crypto.randomUUID()
}) {
  let lastCheckpoint = clock();
  const persist = () => storage.save();
  const notify = (message) => presentation.notify(message);
  const render = () => refresh(clock(), false);
  function snapshot(now = clock()) {
    return {
      active: state.active,
      elapsed: session.elapsed(state.active, now),
      remaining: session.remaining(state.active, state.settings.minutes, now)
    };
  }
  function refresh(now = clock(), clockOnly = true) {
    const current = snapshot(now);
    onChange(current, clockOnly);
    if (state.active?.phase === 'running' && current.remaining <= 0) finish();
    return current;
  }
  function checkpoint(now = clock()) {
    if (state.active?.phase === 'running') {
      state.active.elapsedMs = session.elapsed(state.active, now);
      state.active.since = now;
    }
    lastCheckpoint = now;
    persist();
  }
  function tick(now = clock()) {
    refresh(now);
    if (state.active?.phase === 'running' && now - lastCheckpoint > 15000) checkpoint(now);
  }
  function command(name) {
    if (name === 'toggle') state.active?.phase === 'running' ? pause() : resume();
    if (name === 'distraction') distraction();
    if (name === 'finish') finish();
  }
  function start(objective = '') {
    if (state.active) return;
    notify('');
    sound.prepareSession();
    state.active = session.start(state.settings, objective.trim(), identify(), clock());
    persist();
    sound.play();
    render();
    presentation.started();
  }

  function pause(reason, at = clock()) {
    const activeSession = state.active,
      forced = reason === 'sleep' || reason === 'close';
    if (!activeSession || activeSession.phase !== 'running') {
      if (forced) sound.pause(true);
      return;
    }
    Object.assign(activeSession, session.pause(activeSession, at));
    if (state.settings.pauseSound || forced) sound.pause(forced);
    persist();
    render();
    if (reason === 'sleep') notify('Sesión pausada al suspender el Mac.');
    if (reason === 'close') notify('Sesión pausada al cerrar la ventana.');
  }

  function resume() {
    const activeSession = state.active;
    if (!activeSession || activeSession.phase !== 'paused') return;
    Object.assign(activeSession, session.resume(activeSession, clock()));
    notify('');
    persist();
    if (!activeSession.audioPaused) sound.play();
    render();
    presentation.resumed();
  }

  function distraction() {
    const activeSession = state.active;
    if (activeSession?.phase !== 'running') return;
    Object.assign(activeSession, session.distraction(activeSession));
    persist();
    render();
  }

  function finish() {
    const activeSession = state.active;
    if (!activeSession || activeSession.phase === 'review') return;
    Object.assign(activeSession, session.finish(activeSession, clock()));
    sound.finish();
    persist();
    render();
    presentation.finished();
  }

  function endBlock(now = clock()) {
    if (state.active) Object.assign(state.active, session.endBlock(state.active, now));
  }

  function continueWorking(draft = '') {
    const activeSession = state.active;
    if (
      !activeSession ||
      activeSession.phase !== 'review' ||
      activeSession.elapsedMs >= activeSession.targetMs
    )
      return;
    Object.assign(activeSession, session.continueWorking(activeSession, draft));
    presentation.closeReview();
    persist();
    render();
    presentation.continued();
  }

  function discardReview(draft = '') {
    if (!state.active) return;
    const discarded = { ...state.active, reviewDraft: draft };
    state.active = null;
    persist();
    presentation.clearReview();
    render();
    presentation.ready();
    presentation.offerUndo('Sesión descartada.', () => {
      state.active = discarded;
      presentation.restoreReview();
    });
  }

  function saveReview(quality, result = '') {
    const activeSession = state.active;
    if (!activeSession || !quality) return;
    state.sessions.unshift(
      session.review(
        activeSession,
        quality,
        result,
        state.settings.calendarEnabled,
        clock()
      )
    );
    state.active = null;
    const next = training.suggestion();
    if (next) state.settings.minutes = next.minutes;
    persist();
    presentation.clearReview();
    presentation.clearObjective();
    notify('Sesión guardada. Ahora, un descanso.');
    render();
    presentation.ready();
    calendar.sync();
  }
  return {
    snapshot, refresh, checkpoint, tick, command,
    elapsed: (at = clock()) => session.elapsed(state.active, at),
    start,
    pause,
    resume,
    distraction,
    finish,
    endBlock,
    continueWorking,
    discardReview,
    saveReview
  };
}
