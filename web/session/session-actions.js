import { $ } from '../shared/dom.js';
import * as session from './session.js';
export function createSessionActions({
  state,
  isEditing,
  finishDurationEdit,
  notify,
  nativeAudio,
  stopSound,
  persist,
  playSound,
  render,
  animateDial,
  sleepSoon,
  requestAudio,
  showReview,
  view,
  offerUndo,
  suggestion,
  syncCalendar
}) {
  function start() {
    if (state.active) return;
    if (isEditing() && !finishDurationEdit(true)) return;
    const objective = $('objective').value.trim();
    notify('');
    if (!nativeAudio) stopSound();
    state.active = session.start(state.settings, objective, crypto.randomUUID(), Date.now());
    persist();
    playSound();
    render();
    animateDial('enter');
    $('pause').focus();
    sleepSoon();
  }

  function pause(reason, at = Date.now()) {
    const activeSession = state.active,
      forced = reason === 'sleep' || reason === 'close';
    if (!activeSession || activeSession.phase !== 'running') {
      if (forced) stopSound(true);
      return;
    }
    Object.assign(activeSession, session.pause(activeSession, at));
    if (state.settings.pauseSound || forced) stopSound(forced);
    persist();
    render();
    if (reason === 'sleep') notify('Sesión pausada al suspender el Mac.');
    if (reason === 'close') notify('Sesión pausada al cerrar la ventana.');
  }

  function resume() {
    const activeSession = state.active;
    if (!activeSession || activeSession.phase !== 'paused') return;
    Object.assign(activeSession, session.resume(activeSession, Date.now()));
    notify('');
    persist();
    if (!activeSession.audioPaused) playSound();
    render();
    sleepSoon();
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
    Object.assign(activeSession, session.finish(activeSession, Date.now()));
    stopSound();
    requestAudio('stop');
    persist();
    render();
    animateDial('done');
    showReview();
  }

  function endBlock(now = Date.now()) {
    if (state.active) Object.assign(state.active, session.endBlock(state.active, now));
  }

  function continueWorking() {
    const activeSession = state.active;
    if (
      !activeSession ||
      activeSession.phase !== 'review' ||
      activeSession.elapsedMs >= activeSession.targetMs
    )
      return;
    Object.assign(activeSession, session.continueWorking(activeSession, $('result').value));
    $('review').close();
    persist();
    render();
    $('pause').focus();
  }

  function discardReview() {
    if (!state.active) return;
    const discarded = { ...state.active, reviewDraft: $('result').value };
    state.active = null;
    persist();
    $('review').close();
    $('review-form').reset();
    render();
    $('objective').focus();
    offerUndo('Sesión descartada.', () => {
      state.active = discarded;
      view('session');
      showReview();
    });
  }

  function saveReview(quality) {
    const activeSession = state.active;
    if (!activeSession || !quality) return;
    state.sessions.unshift(
      session.review(
        activeSession,
        quality,
        $('result').value,
        state.settings.calendarEnabled,
        Date.now()
      )
    );
    state.active = null;
    const next = suggestion();
    if (next) state.settings.minutes = next.minutes;
    persist();
    $('review').close();
    $('review-form').reset();
    $('objective').value = '';
    notify('Sesión guardada. Ahora, un descanso.');
    render();
    $('objective').focus();
    syncCalendar();
  }
  return {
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
