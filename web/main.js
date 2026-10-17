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
let lastCheckpoint = Date.now();
const nativeAudio = bridge.has('audio');

window.addEventListener('storage-result', (event) => {
  if (event.detail) notify('No se ha podido guardar. Mantén la app abierta.');
});

function elapsed(at = Date.now()) {
  return session.elapsed(state.active, at);
}
function checkpoint() {
  if (state.active?.phase === 'running') {
    state.active.elapsedMs = elapsed();
    state.active.since = Date.now();
  }
  lastCheckpoint = Date.now();
  persist();
}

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
  render: () => render(),
  renderClock: () => renderClock(),
  renderSoundControl,
  renderMusic,
  renderYouTube,
  showAudioError,
  setAudioErrorHidden,
  showImported
});
const {
  isPlaying,
  requestAudio,
  audioStatus,
  chooseSound,
  musicImported,
  selectTrack,
  changeTrack,
  noiseBuffer,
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
  sendNative,
  renderSoundSettings: soundView.renderSettings,
  finish: (...args) => finish(...args),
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
const { renderClock, render, animateDial, finishDurationEdit, editDuration, sleepSoon, wake } =
  sessionView;
const {
  start,
  pause,
  resume,
  distraction,
  finish,
  endBlock,
  continueWorking,
  discardReview,
  saveReview
} = createSessionActions({
  state,
  isEditing: sessionView.isEditing,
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
});
sessionView.bindDuration();
soundView.bind();
document.addEventListener('keydown', (event) => {
  if ($('review').open || event.target === $('result') || event.repeat) return;
  if ((event.metaKey || event.ctrlKey) && event.key === 'Enter') {
    event.preventDefault();
    view('session');
    if (state.active) {
      state.active.phase === 'running' ? pause() : resume();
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

function tick() {
  renderClock();
  if (state.active?.phase === 'running' && Date.now() - lastCheckpoint > 15000) checkpoint();
}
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
  if (name === 'toggle') state.active?.phase === 'running' ? pause() : resume();
  if (name === 'distraction') distraction();
  if (name === 'finish') finish();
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
sessionView.bindActions({ start, pause, resume, distraction, finish });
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
  sendNative,
  renderClock,
  render,
  renderSoundControl,
  noiseBuffer,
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
