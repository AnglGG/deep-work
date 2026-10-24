import { createScheduleController } from './calendar/schedule-controller.js';
import { createScheduleView } from './calendar/schedule-view.js';
import { createDayPlanning } from './calendar/planning.js';
import { createPlanningView } from './calendar/planning-view.js';
import { scheduleEvents } from './calendar/schedule.js';
import { createSegmentActions } from './session/segment-actions.js';
import { createStateAccess } from './state/access.js';
import { createCalendarLedger } from './calendar/calendar-ledger.js';
import { createProgressActions } from './progress/progress-actions.js';
import { createSessionPreparation } from './calendar/session-preparation.js';
import { createPreparationView } from './session/preparation-view.js';
import { Commands, AudioActions } from './shared/protocol.js';
import { Channels } from './shared/protocol.js';
import { createNoticeView } from './shared/notice-view.js';
import { bindAppearance } from './shared/appearance-view.js';
import { createNavigationView } from './shared/navigation-view.js';
import { nativeStatus } from './shared/native-status.js';
import { createSoundPlayer } from './sound/sound-player.js';
import { createYouTubeLibrary } from './sound/youtube-library.js';
import { createSoundView } from './sound/sound-view.js';
import { createCalendarClient } from './calendar/calendar-client.js';
import { createAgendaView } from './calendar/agenda-view.js';
import { createOverlapView } from './calendar/overlap-view.js';
import { createCalendarView } from './calendar/calendar-view.js';
import { createSessionActions } from './session/session-actions.js';
import { createSessionView } from './session/session-view.js';
import { createCompletionView } from './session/completion-view.js';
import { $ } from './shared/dom.js';
import { createProgressView } from './progress/progress-view.js';
import { createStore } from './state/store.js';
import { createNativeBridge } from './shared/native-bridge.js';
import { hm } from './shared/format.js';

const bridge = createNativeBridge(window);
const { notify, offerUndo } = createNoticeView({
  persist: () => persist(),
  render: () => render()
});
const { state, persist, storageResult } = createStore({
  nativeState: window.__NATIVE_STATE__,
  storage: localStorage,
  bridge,
  notify
});
const access = createStateAccess(state);
const nativeAudio = bridge.has(Channels.audio);

window.addEventListener('storage-result', (event) => {
  storageResult(event.detail);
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
      completion: sessionActions.snapshot().completion,
      elapsed: elapsed(),
      remaining,
      today,
      settings: state.settings,
      playback: soundPlayer.getPlayback(),
      audio: isPlaying()
    })
  );
}

const navigation = createNavigationView({ render: () => render(), onCalendar: () => { void scheduleController.refresh(); } });
const { view } = navigation;
const youtubeLibrary = createYouTubeLibrary({ state: access.sound, persist, offerUndo,
  requestAudio: (...args) => requestAudio(...args), refresh: () => renderYouTube() });
const soundView = createSoundView({
  library: youtubeLibrary,
  state: access.view,
  getPlayback: () => soundPlayer.getPlayback(),
  isPlaying: () => isPlaying(),
  chooseSound: (...args) => chooseSound(...args),
  selectTrack: (...args) => selectTrack(...args),
  changeTrack: (...args) => changeTrack(...args),
  connect: () => soundPlayer.connect(),
  requestAudio: (...args) => requestAudio(...args),
  setVolume: value => soundPlayer.setVolume(value),
  setPauseSound: value => soundPlayer.setPauseSound(value),
  setShuffle: value => soundPlayer.setShuffle(value),
  toggleSound: () => toggleSound(),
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
  state: access.sound,
  setAudioPaused: value => sessionActions.setAudioPaused(value),
  bridge,
  persist,
  notify,
  onChange: (change) => {
    if (change.settings) soundView.renderSettings();
    if (change.status) { showAudioError(change.status); youtubeLibrary.metadata(change.status); }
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
const preparation = createSessionPreparation({ getSettings: () => access.view.settings,
  getUpcoming: () => calendarClient.getUpcoming(), refreshUpcoming: () => calendarClient.refreshUpcoming(),
  getAgenda: () => calendarClient.getAgenda(), refreshAgenda: () => calendarClient.readRange(),
  getSchedule: () => calendarClient.getSchedule(), refreshSchedule: () => calendarClient.readSchedule(),
  setFreeKind: value => sessionActions.setKind(value),
  overrideEvent: (...args) => calendarClient.overrideEvent(...args),
  isActive: () => Boolean(state.active) });
const preparationView = createPreparationView({ preparation, state: access.view,
  getUpcoming: () => calendarClient.getUpcoming(), refresh: () => render(),
  setDuration: minutes => { sessionActions.setMinutes(minutes); sessionActions.setMode('timer'); persist(); } });
const calendarView = createCalendarView({ state: access.view, getOptions: () => calendarClient.getOptions(),
  getUpcoming: () => calendarClient.getUpcoming(), refresh: () => render() });
const { renderCalendar, calendarNotice, clearFailureNotice } = calendarView;
const calendarClient = createCalendarClient({
  state: access.calendar,
  ledger: createCalendarLedger(state),
  bridge,
  persist,
  calendarNotice,
  renderCalendar: () => { renderCalendar(); agendaView.render(); overlapView.render(); scheduleView.render(); planningView.render(); if (!state.active) render(); },
  clearFailureNotice
});
const agendaView = createAgendaView({ state: access.view,
  getAgenda: () => calendarClient.getAgenda(), getSyncStatus: () => calendarClient.getSyncStatus(),
  readRange: () => calendarClient.readRange(), overrideEvent: calendarClient.overrideEvent,
  startEvent: async event => {
    const request = await preparation.startEvent(event);
    if (!request) return;
    if (request.error) { notify(request.error); return; }
    sessionActions.start(event.title, request); $('agenda').open = false; $('pause').focus({preventScroll:true});
  } });
const segmentActions = createSegmentActions({ state: access.session, persist,
  sync: () => calendarClient.syncCalendar(), changed: () => render() });
const scheduleController = createScheduleController({ client: calendarClient,
  editSegment: segmentActions.edit, undoSegment: segmentActions.undo,
  changed: () => { scheduleView.render(); planningView.render(); } });
const planning = createDayPlanning({ state: access.calendar, getRecords: () => access.view.sessions,
  getActive: () => access.view.active, persist, changed: () => { scheduleView.render(); planningView.render(); } });
const planningEntries = () => planning.entries(scheduleEvents(calendarClient.getSchedule(), access.view), scheduleController.snapshot().range);
const planningView = createPlanningView({ getEntries: planningEntries, update: planning.update, isBusy: planning.isBusy,
  openEvent: event => scheduleView.openEditor(event), notify });
const scheduleView = createScheduleView({ state: access.view, controller: scheduleController,
  getPlans: planningEntries, onSelectEvent: planningView.select,
  getQuery: calendarClient.getSchedule, getSyncStatus: calendarClient.getSyncStatus,
  getConflicts: calendarClient.getConflicts, resolveSyncConflict: calendarClient.resolveSyncConflict,
  overrideEvent: calendarClient.overrideEvent, notify,
  startEvent: async event => {
    const request = await preparation.startRangeEvent(event);
    if (!request) return;
    if (request.error) { notify(request.error); return; }
    view('session'); sessionActions.start(event.title, request); $('pause').focus({preventScroll:true});
  } });
const overlapView = createOverlapView({ state: access.view, getContext: () => preparation.context(),
  moveOccurrence: (...args) => calendarClient.moveOccurrence(...args), refresh: () => render() });
const { calendarRequest, calendarResult, configureCalendar, syncCalendar, calendarStartup } =
  calendarClient;
const enableCalendar = () => calendarClient.enableCalendar($('calendar-enabled').checked);
const completionView = createCompletionView({ offerUndo, onExpire: () => sessionActions.clearCompletion(), changeKind: (id, kind) => progressActions.changeKind(id, kind),
  reviewPlan: event => { view('calendar'); planningView.review(event); } });
const sessionView = createSessionView({
  state: access.view,
  totals,
  goalText,
  getSnapshot: () => sessionActions.snapshot(),
  setMinutes: value => sessionActions.setMinutes(value),
  setMode: value => sessionActions.setMode(value),
  setKind: preparation.setKind,
  refresh: () => render(),
  persist,
  notify,
  start: (...args) => start(...args),
  getPreparation: () => preparation.durationMinutes(),
  getPreparedKind: preparation.kind,
  detachDuration: () => preparation.detachDuration(),
  haptic: kind => bridge.haptic(kind)
});
const { animateDial, finishDurationEdit, sleepSoon, wake } = sessionView;
const sessionActions = createSessionActions({
  state: access.session,
  storage: { save: persist },
  sound: { prepareSession: soundPlayer.prepareSession, play: playSound, pause: stopSound, finish: soundPlayer.finish },
  presentation: {
    notify,
    started: () => { animateDial('enter'); $('pause').focus(); sleepSoon(); },
    resumed: sleepSoon,
    finished: completionView.show,
    clearCompletion: completionView.clear,
    continued: () => { view('session'); $('pause').focus({ preventScroll: true }); },
    clearObjective: () => { $('objective').value = ''; },
  },
  calendar: { sync: syncCalendar },
  preparationMinutes: () => preparation.durationMinutes(),
  onChange: (snapshot, clockOnly) => {
    const preparationChanged = preparationView.render();
    agendaView.render(); overlapView.render(); scheduleView.render(); planningView.render(); navigation.updateSession(snapshot);
    if (clockOnly && !preparationChanged) sessionView.renderClock(snapshot);
    else {
      sessionView.render(snapshot);
      soundView.renderSettings();
      recentObjectives();
      renderMusic(); renderYouTube(); renderSoundControl();
      if (!$('progress-view').hidden) renderProgress();
    }
    const week = totals();
    sendNative(snapshot.remaining, `Hoy ${hm(week.byKind.deep.amounts[6])} profundo · ${hm(week.amounts[6])} total`);
  }
});
async function start() {
  if (sessionView.isEditing() && !finishDurationEdit(true)) return;
  let request = preparation.requestStart();
  if (request?.then) request = await request;
  if (!request) return;
  if (request.error) { notify(request.error); render(); return; }
  sessionActions.start($('objective').value, request);
}
const { pause, resume, finish } = sessionActions;
sessionView.bindDuration();
preparationView.bind();
agendaView.bind(); overlapView.bind(); scheduleView.bind(); planningView.bind();
soundView.bind();
document.addEventListener('keydown', (event) => {
  if (event.target === $('result') || event.repeat) return;
  if ((event.metaKey || event.ctrlKey) && event.key === 'Enter') {
    event.preventDefault();
    view('session');
    if (state.active) {
      sessionActions.command(Commands.toggle);
    } else start();
  } else if (event.metaKey && event.key === '.' && state.active) {
    event.preventDefault();
    view('session');
    finish();
  }
});
window.addEventListener('pagehide', () => pause('close'));
window.nativePause = (reason, at) => pause(reason, at);

function command(name) {
  soundPlayer.command(name);
  sessionActions.command(name);
}

const progressActions = createProgressActions({ state: access.progress, persist, render,
  syncCalendar, offerUndo, notify, elapsed,
  restoredFocus: () => $('session-tab').focus({ preventScroll: true }) });
function totals() { return progressActions.totals(); }
function goalText() { return progressActions.goalText(); }
function exportText() { return progressActions.exportText(); }

const progressView = createProgressView({
  state: access.view,
  totals,
  goalText,
  render,
  actions: progressActions
});
const { recentObjectives } = progressView;
function renderProgress() {
  renderCalendar();
  progressView.renderProgress();
}
progressView.bindGoals();
sessionView.bindActions({ start, command: sessionActions.command, finish });
completionView.bind();
navigation.bind();
bindAppearance({ state: access.view, changeAppearance: value => {
  access.appearance.settings.appearance = value;
  bridge.post(Channels.appearance, value); persist();
} });
calendarView.bind({ enableCalendar,
  selectVisibleCalendar: calendarClient.selectVisibleCalendar,
  selectCalendar: calendarClient.selectCalendar, overrideEvent: calendarClient.overrideEvent,
  connectCalendar: () => calendarClient.enableCalendar(true),
  refreshUpcoming: () => calendarClient.refreshUpcoming({ refreshSources: true }),

});
// Refresh without asking for permission; Calendar remains lazy while disconnected.
setInterval(() => { void calendarClient.refreshUpcoming(); }, 60000);
setInterval(tick, 250);
render();
void sessionActions.recover();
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
  audioStatus,
  musicImported,
  calendarResult,
  calendarChanged: calendarClient.calendarChanged,
  calendarRequest,
  syncCalendar,
  configureCalendar,
  undoCalendarEdit: scheduleView.undoFromMenu,
  schedule: scheduleController
};
calendarStartup();
if (nativeAudio)
  requestAudio(state.settings.sound === 'music' && state.settings.trackID ? AudioActions.select : AudioActions.status);

Object.assign(window, { $, animateDial });
for (const [name, read] of Object.entries({
  state: () => state,
  nativeAudio: () => nativeAudio,
  source: () => soundPlayer.source,
  audioContext: () => soundPlayer.audioContext
}))
  Object.defineProperty(window, name, { configurable: true, get: read });
