import { createNoticeView } from './shared/notice-view.js';
import { createNavigationView } from './shared/navigation-view.js';
import { nativeStatus } from './shared/native-status.js';
import { createSoundPlayer } from './sound/sound-player.js';
import { createSoundView } from './sound/sound-view.js';
import { createCalendarClient } from './calendar/calendar-client.js';
import { createCalendarView } from './calendar/calendar-view.js';
import * as session from './session/session.js';
import { createSessionActions } from './session/session-actions.js';
import { createSessionView } from './session/session-view.js';
import { createReviewView } from './session/review-view.js';
import { $ } from './shared/dom.js';
import { createProgressView } from './progress/progress-view.js';
import * as progress from './progress/progress.js';
import { createStore } from './state/store.js';
import { createNativeBridge } from './shared/native-bridge.js';
import { hm, recordFormat, clockText } from './shared/format.js';

const bridge = createNativeBridge(window);
const { clearUndo, notify, offerUndo } = createNoticeView({
  persist: () => persist(),
  render: () => render()
});
const { state, persist } = createStore({
  nativeState: window.__NATIVE_STATE__,
  storage: localStorage,
  bridge,
  notify
});
const nativeAudio = bridge.has('audio');

window.addEventListener('storage-result', (event) => {
  if (event.detail) notify('No se ha podido guardar. Mantén la app abierta.');
});

const elapsed = (at) => sessionActions.elapsed(at);
const checkpoint = () => sessionActions.checkpoint();
const renderClock = () => sessionActions.refresh();
const render = () => sessionActions.refresh(Date.now(), false);
const tick = () => sessionActions.tick();

function sendNative(remaining, today) {
  bridge.status(
    nativeStatus({
      active: state.active,
      elapsed: elapsed(),
      remaining,
      today,
      settings: state.settings,
      playback: soundPlayer.getPlayback(),
      audio: isPlaying()
    })
  );
}

const navigation = createNavigationView({ render: () => render() });
const { view } = navigation;
const soundView = createSoundView({
  state,
  getPlayback: () => soundPlayer.getPlayback(),
  isPlaying: () => isPlaying(),
  chooseSound: (...args) => chooseSound(...args),
  selectTrack: (...args) => selectTrack(...args),
  changeTrack: (...args) => changeTrack(...args),
  connect: () => soundPlayer.connect(),
  requestAudio: (...args) => requestAudio(...args),
  stopSound: (...args) => stopSound(...args),
  persist,
  changeVolume: () => soundPlayer.changeVolume(),
  toggleSound: () => toggleSound(),
  renderClock: () => renderClock(),
  wake: () => wake()
});
const {
  renderMusic,
  renderYouTube,
  renderSoundControl,
  showAudioError,
  setAudioErrorHidden,
  showImported
} = soundView;
const soundPlayer = createSoundPlayer({
  state,
  bridge,
  persist,
  notify,
  onChange: (change) => {
    if (change.status) showAudioError(change.status);
    if (change.errorHidden !== undefined) setAudioErrorHidden(change.errorHidden);
    if (change.imported) showImported();
    if (change.scope === 'import' || change.scope === 'error') return;
    if (change.scope === 'music') { renderMusic(); return; }
    if (change.scope === 'control') { renderSoundControl(); return; }
    if (change.full) render();
    else {
      renderSoundControl();
      renderMusic();
      renderYouTube();
      renderClock();
    }
  }
});
const {
  isPlaying,
  requestAudio,
  audioStatus,
  chooseSound,
  musicImported,
  selectTrack,
  changeTrack,
  playSound,
  stopSound,
  toggleSound
} = soundPlayer;
const calendarView = createCalendarView({ state, getOptions: () => calendarClient.getOptions() });
const { renderCalendar, calendarNotice, clearFailureNotice } = calendarView;
const calendarClient = createCalendarClient({
  state,
  bridge,
  persist,
  calendarNotice,
  renderCalendar,
  clearFailureNotice
});
const { calendarRequest, calendarResult, configureCalendar, syncCalendar, calendarStartup } =
  calendarClient;
const enableCalendar = () => calendarClient.enableCalendar($('calendar-enabled').checked);
const reviewView = createReviewView(state);
const { showReview } = reviewView;
const sessionView = createSessionView({
  state,
  elapsed,
  totals,
  goalText,
  getSnapshot: () => sessionActions.snapshot(),
  renderSoundSettings: soundView.renderSettings,
  suggestion,
  recentObjectives: (...args) => recentObjectives(...args),
  renderMusic,
  renderYouTube,
  renderSoundControl,
  renderProgress: (...args) => renderProgress(...args),
  persist,
  notify,
  start: (...args) => start(...args),
  pause: (...args) => pause(...args),
  resume: (...args) => resume(...args),
  distraction: (...args) => distraction(...args)
});
const { animateDial, finishDurationEdit, editDuration, sleepSoon, wake } = sessionView;
const sessionActions = createSessionActions({
  state,
  storage: { save: persist },
  sound: { prepareSession: soundPlayer.prepareSession, play: playSound, pause: stopSound, finish: soundPlayer.finish },
  presentation: {
    notify, offerUndo,
    started: () => { animateDial('enter'); $('pause').focus(); sleepSoon(); },
    resumed: sleepSoon,
    finished: () => { animateDial('done'); showReview(); },
    closeReview: () => $('review').close(),
    continued: () => $('pause').focus(),
    clearReview: () => { $('review').close(); $('review-form').reset(); },
    ready: () => $('objective').focus(),
    clearObjective: () => { $('objective').value = ''; },
    restoreReview: () => { view('session'); showReview(); }
  },
  training: { suggestion },
  calendar: { sync: syncCalendar },
  onChange: (snapshot, clockOnly) => {
    if (clockOnly) sessionView.renderClock(snapshot);
    else sessionView.render(snapshot);
    const week = totals();
    sendNative(snapshot.remaining, `Hoy ${hm(week.amounts[6])} de ${goalText()}`);
  }
});
function start() {
  if (sessionView.isEditing() && !finishDurationEdit(true)) return;
  sessionActions.start($('objective').value);
}
const { pause, resume, distraction, finish, endBlock } = sessionActions;
const continueWorking = () => sessionActions.continueWorking($('result').value);
const discardReview = () => sessionActions.discardReview($('result').value);
const saveReview = (quality) => sessionActions.saveReview(quality, $('result').value);
sessionView.bindDuration();
soundView.bind();
document.addEventListener('keydown', (event) => {
  if ($('review').open || event.target === $('result') || event.repeat) return;
  if ((event.metaKey || event.ctrlKey) && event.key === 'Enter') {
    event.preventDefault();
    view('session');
    if (state.active) {
      sessionActions.command('toggle');
    } else start();
  } else if (
    event.metaKey &&
    event.key.toLowerCase() === 'd' &&
    state.active?.phase === 'running'
  ) {
    event.preventDefault();
    distraction();
  } else if (event.metaKey && event.key === '.' && state.active) {
    event.preventDefault();
    view('session');
    finish();
  }
});
window.addEventListener('pagehide', () => pause('close'));
window.nativePause = (reason, at) => pause(reason, at);

function command(name) {
  if (name.startsWith('music-track:')) {
    state.settings.trackID = name.slice(12);
    chooseSound('music');
    if (!isPlaying()) requestAudio('select', { trackID: state.settings.trackID });
  }
  if (name.startsWith('sound:')) chooseSound(name.slice(6));
  if (name.startsWith('track:')) selectTrack(name.slice(6));
  if (name === 'next' || name === 'previous') changeTrack(name);
  if (name.startsWith('volume:')) {
    state.settings.volume = Math.max(0, Math.min(100, Number(name.slice(7)) || 0));
    $('volume').value = state.settings.volume;
    requestAudio('volume');
    persist();
    renderClock();
  }
  sessionActions.command(name);
  if (name === 'sound') toggleSound();
}

function totals() {
  return progress.totals(state.sessions, elapsed(), Date.now());
}
function goalText() {
  return progress.goalText(state.settings);
}
function suggestion() {
  return progress.suggestion(state.sessions);
}
function exportText() {
  return progress.exportText(state.sessions, Date.now());
}
const dayKey = progress.dayKey;
const days = () => progress.days(Date.now());

const progressView = createProgressView({
  state,
  totals,
  goalText,
  renderCalendar,
  persist,
  render,
  syncCalendar,
  offerUndo
});
const { renderProgress, deleteSession, recentObjectives } = progressView;
progressView.bindGoals();
sessionView.bindActions({ start, command: sessionActions.command, distraction, finish });
reviewView.bind({ saveReview, discardReview, continueWorking, persist });
navigation.bind();
calendarView.bind({ enableCalendar, persist });
setInterval(tick, 250);
render();
if (state.active?.phase === 'review') showReview();
// Expose observable state for native commands and the verification scripts.
window.deepWork = {
  get state() {
    return state;
  },
  get audio() {
    return soundPlayer.audioSnapshot();
  },
  elapsed,
  checkpoint,
  tick,
  command,
  exportText,
  suggestion,
  audioStatus,
  musicImported,
  calendarResult,
  calendarRequest,
  syncCalendar,
  configureCalendar
};
calendarStartup();
if (nativeAudio)
  requestAudio(state.settings.sound === 'music' && state.settings.trackID ? 'select' : 'status');

Object.assign(window, {
  isPlaying,
  requestAudio,
  audioStatus,
  renderMusic,
  renderYouTube,
  chooseSound,
  musicImported,
  selectTrack,
  changeTrack,
  calendarRequest,
  calendarResult,
  calendarNotice,
  renderCalendar,
  configureCalendar,
  syncCalendar,
  enableCalendar,
  calendarStartup,
  clearUndo,
  notify,
  offerUndo,
  recentObjectives,
  persist,
  elapsed,
  checkpoint,
  hm,
  recordFormat,
  goalText,
  clockText,
  dayKey,
  days,
  totals,
  suggestion,
  getSnapshot: () => sessionActions.snapshot(),
  renderClock,
  render,
  renderSoundControl,
  playSound,
  stopSound,
  toggleSound,
  endBlock,
  start,
  pause,
  resume,
  distraction,
  finish,
  animateDial,
  showReview,
  continueWorking,
  discardReview,
  deleteSession,
  saveReview,
  renderProgress,
  view,
  sleepSoon,
  wake,
  finishDurationEdit,
  editDuration,
  tick,
  command,
  exportText,
  $
});
for (const [name, read] of Object.entries({
  state: () => state,
  nativeAudio: () => nativeAudio,
  source: () => soundPlayer.source,
  audioContext: () => soundPlayer.audioContext
}))
  Object.defineProperty(window, name, { configurable: true, get: read });
