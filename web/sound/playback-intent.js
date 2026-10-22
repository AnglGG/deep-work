import { StateKeys, AudioActions, Commands, CommandPrefixes } from '../shared/protocol.js';
import { selectionPlan, isCurrentStatus, playbackPlaying, audioSettingsPatches } from './sound.js';
export function createPlaybackIntent({ state, engine, persist, notify, onChange, setAudioPaused }) {
  let playAfterConnect = false;
  let audioRequest = 0,
    pendingPlayback = null,
    nativePlayback = {
      [StateKeys.playing]: false,
      [StateKeys.tracks]: [],
      [StateKeys.trackID]: '',
      [StateKeys.trackName]: '',
      [StateKeys.volume]: 20,
      [StateKeys.error]: '',
      [StateKeys.currentTime]: 0,
      [StateKeys.duration]: 0
    };
  function isPlaying() {
    return playbackPlaying(engine.reportsPlayback, pendingPlayback, nativePlayback, engine.isPlaying());
  }

  function requestAudio(action, extra = {}) {
    if (engine.reportsPlayback)
      engine.request({
        [StateKeys.action]: action,
        [StateKeys.sound]: state.settings.sound,
        [StateKeys.volume]: state.settings.volume,
        [StateKeys.trackID]: state.settings.trackID,
        [StateKeys.playlistURL]: state.settings.youtubeURL,
        [StateKeys.youtubeShuffleEnabled]: state.settings.youtubeShuffleEnabled !== false,
        [StateKeys.sessionID]: state.active?.id || '',
        [StateKeys.requestId]: ++audioRequest,
        ...extra
      });
  }

  function audioStatus(info) {
    if (!isCurrentStatus(info, audioRequest)) return;
    pendingPlayback = null;
    nativePlayback = { ...nativePlayback, ...info };
    for (const patch of audioSettingsPatches(state.settings, info)) {
      Object.assign(state.settings, patch);
      persist();
    }
    onChange({ status: info });
    if (playAfterConnect && info.engine === 'youtube' && info.connected && !info.error) {
      playAfterConnect = false;
      playSound();
    } else if (info.error) playAfterConnect = false;
  }

  function chooseSound(sound) {
    const wasPlaying = isPlaying();
    const plan = selectionPlan(state.settings, state.active, sound, wasPlaying);
    if (!plan) return;
    playAfterConnect = false;
    stopSound();
    state.settings.sound = sound;
    requestAudio(AudioActions.status);
    if (plan.selectTrack) requestAudio(AudioActions.select);
    setAudioPaused(false);
    if (wasPlaying || state.active?.phase === 'running') playSound();
    persist();
    onChange({ full: true });
  }

  function musicImported(info) {
    if (info.trackID) state.settings.trackID = info.trackID;
    chooseSound('music');
    if (info.trackID) requestAudio(AudioActions.select, { trackID: info.trackID });
    onChange({ imported: true, scope: 'import' });
    if (info.message) notify(info.message);
  }

  function selectTrack(id) {
    state.settings.trackID = id;
    requestAudio(AudioActions.select, { trackID: id });
    persist();
    onChange({ scope: 'music' });
  }

  function changeTrack(direction) {
    requestAudio(direction);
  }

  function playSound() {
    if (state.settings.sound === 'silent') { stopSound(); return; }
    if (engine.reportsPlayback) {
      pendingPlayback = true;
      requestAudio(AudioActions.play);
      onChange({});
    } else return engine.play();
  }
  function stopSound(managedOnly = false) {
    playAfterConnect = false;
    if (engine.reportsPlayback) {
      pendingPlayback = false;
      nativePlayback.playing = false;
      requestAudio(AudioActions.pause, { managedOnly });
      onChange({});
    } else engine.pause();
  }
  function toggleSound() {
    if (state.settings.sound === 'silent' || state.active?.phase === 'review') return;
    if (isPlaying()) {
      setAudioPaused(true);
      stopSound();
    } else {
      setAudioPaused(false);
      playSound();
    }
    persist();
    onChange({});
  }
  function connect() {
    playAfterConnect = state.active?.phase === 'running' && !state.active.audioPaused;
    requestAudio(AudioActions.connect);
  }
  function changeVolume() {
    if (engine.reportsPlayback) requestAudio(AudioActions.volume);
    else engine.changeVolume();
  }
  function setVolume(value) {
    state.settings.volume = Math.max(0, Math.min(100, Number(value) || 0));
    changeVolume(); persist(); onChange({ settings: true });
  }
  function setPauseSound(value) {
    state.settings.pauseSound = value;
    if (state.active?.phase === 'paused' && value) stopSound();
    persist();
  }
  function setShuffle(value) {
    state.settings.youtubeShuffleEnabled = value;
    requestAudio(AudioActions.shuffleMode); persist();
  }
  function command(name) {
    if (name.startsWith(CommandPrefixes.musicTrack)) {
      state.settings.trackID = name.slice(CommandPrefixes.musicTrack.length);
      chooseSound('music');
      if (!isPlaying()) requestAudio(AudioActions.select, { trackID: state.settings.trackID });
    }
    if (name.startsWith(CommandPrefixes.sound)) chooseSound(name.slice(CommandPrefixes.sound.length));
    if (name.startsWith(CommandPrefixes.track)) selectTrack(name.slice(CommandPrefixes.track.length));
    if (name === Commands.next || name === Commands.previous) changeTrack(name);
    if (name.startsWith(CommandPrefixes.volume)) setVolume(name.slice(CommandPrefixes.volume.length));
    if (name === Commands.sound) toggleSound();
  }
  return {
    command, setVolume, setPauseSound, setShuffle,
    isPlaying, requestAudio, audioStatus, chooseSound, musicImported, selectTrack, changeTrack,
    playSound, stopSound, toggleSound, connect, changeVolume,
    prepareSession: () => engine.prepareSession(),
    finish: () => { stopSound(); requestAudio(AudioActions.stop); },
    audioSnapshot: () => engine.snapshot(nativePlayback),
    getPlayback: () => nativePlayback
  };
}
