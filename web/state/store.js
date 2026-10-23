import { workKind } from '../shared/work-kinds.js';
import { StateKeys } from '../shared/protocol.js';
import { Channels } from '../shared/protocol.js';
import { DEFAULT_YOUTUBE_URL, parseYouTubeSource, restoreYouTubeLibrary } from '../sound/youtube-list.js';
import { validSound } from '../sound/sound.js';
const initial = {
  [StateKeys.version]: 1,
  [StateKeys.settings]: {
    [StateKeys.minutes]: 45,
    [StateKeys.mode]: 'timer',
    kind: 'deep',
    [StateKeys.appearance]: 'system',
    [StateKeys.sound]: 'white',
    [StateKeys.trackID]: '',
    [StateKeys.youtubeURL]: DEFAULT_YOUTUBE_URL,
    [StateKeys.youtubeShuffleEnabled]: true,
    [StateKeys.volume]: 20,
    [StateKeys.pauseSound]: true,
    [StateKeys.dailyGoalMin]: 180,
    objectivePeriod: 'week',
    [StateKeys.calendarEnabled]: false,
    [StateKeys.calendarID]: ''
  },
  [StateKeys.sessions]: [],
  [StateKeys.active]: null
};

export function loadState(nativeState, readStored) {
  let state;
  try {
    state = nativeState || JSON.parse(readStored()) || structuredClone(initial);
  } catch {
    state = structuredClone(initial);
  }
  state.settings = { ...initial.settings, ...state.settings };
  if (state.settings.youtubeURL === 'https://www.youtube.com/playlist?list=PLXEg1KA5o1XlTxYy2_rX72MiQcsJzqdHi')
    state.settings.youtubeURL = initial.settings.youtubeURL;
  state.settings.youtubeURL = parseYouTubeSource(state.settings.youtubeURL)?.url || DEFAULT_YOUTUBE_URL;
  state.settings.youtubeLibrary = restoreYouTubeLibrary(state.settings.youtubeLibrary, state.settings.youtubeURL);
  state.settings.youtubeShuffleEnabled = state.settings.youtubeShuffleEnabled !== false;
  state.settings.calendarOverrides = Object.fromEntries(Object.entries(state.settings.calendarOverrides || {}).filter(([, value]) => ['focus', 'meeting', 'deep', 'shallow', 'hidden'].includes(value)));
  delete state.settings.theme;
  if (!['today', 'week', 'month'].includes(state.settings.objectivePeriod)) state.settings.objectivePeriod = 'week';
  if (!['system', 'light', 'dark'].includes(state.settings.appearance)) state.settings.appearance = 'system';
  if (
    !Number.isInteger(state.settings.minutes) ||
    state.settings.minutes < 1 ||
    state.settings.minutes > 1440
  )
    state.settings.minutes = 45;
  if (!validSound(state.settings.sound)) state.settings.sound = 'white';
  state.settings.kind = workKind(state.settings.kind).id;
  state.settings.mode = state.settings.mode === 'stopwatch' ? 'stopwatch' : 'timer';
  state.sessions = Array.isArray(state.sessions) ? state.sessions : [];
  // New segmented sessions recover only acknowledged checkpoint time, never crash downtime.
  if (state.active?.phase === 'running' && Array.isArray(state.active.segments)) {
    const segment = state.active.segments.at(-1);
    if (segment?.end === null) {
      segment.end = state.active.checkpointAt || new Date(state.active.since).toISOString();
      segment.calendarPending = Boolean(state.settings.calendarEnabled || segment.calendarEvent || segment.calendarPending || segment.calendarAttempt);
      state.active.calendarPending = segment.calendarPending;
    }
    state.active.phase = 'paused'; state.active.since = null;
  }
  // Legacy timers retain paused recovery. Stopwatch timestamps recover the running block.
  if (state.active?.phase === 'running' && state.active.mode !== 'stopwatch') {
    state.active.phase = 'paused';
    state.active.since = null;
  }
  state.calendarDeletions = Array.isArray(state.calendarDeletions) ? state.calendarDeletions : [];
  return state;
}

export function createStore({ nativeState, storage, bridge, notify }) {
  const state = loadState(nativeState, () => storage.getItem('deep-work-v1'));
  const pendingWrites = [];
  function storageResult(failed) {
    if (failed) notify('No se ha podido guardar. Mantén la app abierta.');
    pendingWrites.shift()?.(!failed);
  }
  function persist() {
    try {
      const serialized = JSON.stringify(state);
      if (bridge.has(Channels.store)) {
        return new Promise(resolve => {
          pendingWrites.push(resolve);
          try { bridge.post(Channels.store, serialized); }
          catch {
            pendingWrites.splice(pendingWrites.indexOf(resolve), 1);
            notify('No se ha podido guardar. Mantén la app abierta.');
            resolve(false);
          }
        });
      }
      else storage.setItem('deep-work-v1', serialized);
      return true;
    } catch {
      notify('No se ha podido guardar. Mantén la app abierta.');
      return false;
    }
  }
  return { state, persist, storageResult };
}
