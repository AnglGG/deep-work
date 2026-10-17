import { selectionPlan, isCurrentStatus, playbackPlaying, audioSettingsPatches } from './sound.js';
export function createSoundPlayer({
  state,
  bridge,
  persist,
  notify,
  render,
  renderClock,
  renderSoundControl,
  renderMusic,
  renderYouTube,
  showAudioError,
  setAudioErrorHidden,
  showImported
}) {
  let audioContext, source, gain;
  const buffers = {};
  const nativeAudio = bridge.has('audio');
  let playAfterConnect = false;
  let audioRequest = 0,
    pendingPlayback = null,
    nativePlayback = {
      playing: false,
      tracks: [],
      trackID: '',
      trackName: '',
      volume: 20,
      error: '',
      currentTime: 0,
      duration: 0
    };
  function isPlaying() {
    return playbackPlaying(nativeAudio, pendingPlayback, nativePlayback, Boolean(source));
  }

  function requestAudio(action, extra = {}) {
    if (nativeAudio)
      bridge.post('audio', {
        action,
        sound: state.settings.sound,
        volume: state.settings.volume,
        trackID: state.settings.trackID,
        playlistURL: state.settings.youtubeURL,
        sessionID: state.active?.id || '',
        requestId: ++audioRequest,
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
    showAudioError(info);
    renderSoundControl();
    renderMusic();
    renderYouTube();
    renderClock();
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
    requestAudio('status');
    if (plan.selectTrack) requestAudio('select');
    if (state.active) state.active.audioPaused = false;
    if (wasPlaying || state.active?.phase === 'running') playSound();
    persist();
    render();
  }

  function musicImported(info) {
    if (info.trackID) state.settings.trackID = info.trackID;
    chooseSound('music');
    if (info.trackID) requestAudio('select', { trackID: info.trackID });
    showImported();
    if (info.message) notify(info.message);
  }

  function selectTrack(id) {
    state.settings.trackID = id;
    requestAudio('select', { trackID: id });
    persist();
    renderMusic();
  }

  function changeTrack(direction) {
    requestAudio(direction);
  }

  function noiseBuffer(type) {
    if (buffers[type]) return buffers[type];
    const rate = audioContext.sampleRate,
      length = rate * 10,
      fade = Math.floor(rate * 0.25),
      buffer = audioContext.createBuffer(1, length, rate),
      data = buffer.getChannelData(0),
      raw = new Float32Array(length + fade);
    let b0 = 0,
      b1 = 0,
      b2 = 0,
      b3 = 0,
      b4 = 0,
      b5 = 0,
      b6 = 0,
      last = 0;
    for (let i = 0; i < raw.length; i++) {
      const w = Math.random() * 2 - 1;
      if (type === 'pink') {
        b0 = 0.99886 * b0 + w * 0.0555179;
        b1 = 0.99332 * b1 + w * 0.0750759;
        b2 = 0.969 * b2 + w * 0.153852;
        b3 = 0.8665 * b3 + w * 0.3104856;
        b4 = 0.55 * b4 + w * 0.5329522;
        b5 = -0.7616 * b5 - w * 0.016898;
        raw[i] = b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362;
        b6 = w * 0.115926;
      } else if (type === 'brown') {
        last = (last + 0.02 * w) / 1.02;
        raw[i] = last;
      } else raw[i] = w;
    }
    // Crossfade the loop seam and normalise loudness so every colour sits at the same volume.
    data.set(raw.subarray(0, length));
    // Continue the generated tail at the start, then blend into the original head.
    // The last-to-first sample step now follows the same filter as the rest of the signal.
    for (let i = 0; i < fade; i++) {
      const k = i / fade;
      data[i] = raw[length + i] * (1 - k) + raw[i] * k;
    }
    let sum = 0;
    for (let i = 0; i < length; i++) sum += data[i] * data[i];
    const scale = 0.18 / Math.sqrt(sum / length);
    for (let i = 0; i < length; i++) data[i] *= scale;
    return (buffers[type] = buffer);
  }

  async function playSound() {
    if (nativeAudio) {
      if (state.settings.sound === 'silent') {
        stopSound();
        return;
      }
      pendingPlayback = true;
      requestAudio('play');
      renderSoundControl();
      renderClock();
      return;
    }
    if (['music', 'youtube'].includes(state.settings.sound)) {
      notify('Este sonido está disponible en la app del Mac.');
      return;
    }
    if (state.settings.sound === 'silent') {
      stopSound();
      return;
    }
    try {
      if (!audioContext) {
        audioContext = new AudioContext();
        gain = audioContext.createGain();
        gain.connect(audioContext.destination);
      }
      if (!source) {
        source = audioContext.createBufferSource();
        source.buffer = noiseBuffer(state.settings.sound);
        source.loop = true;
        source.connect(gain);
        source.start();
      }
      gain.gain.setValueAtTime(state.settings.volume / 100, audioContext.currentTime);
      await audioContext.resume();
      setAudioErrorHidden(true);
      renderSoundControl();
    } catch {
      stopSound();
      setAudioErrorHidden(false);
    }
  }

  function stopSound(managedOnly = false) {
    playAfterConnect = false;
    if (nativeAudio) {
      pendingPlayback = false;
      nativePlayback.playing = false;
      requestAudio('pause', { managedOnly });
      renderSoundControl();
      renderClock();
      return;
    }
    if (source) {
      source.stop();
      source.disconnect();
      source = null;
    }
    if (audioContext?.state === 'running') audioContext.suspend();
    renderSoundControl();
  }

  function toggleSound() {
    if (state.settings.sound === 'silent' || state.active?.phase === 'review') return;
    if (isPlaying()) {
      if (state.active) state.active.audioPaused = true;
      stopSound();
    } else {
      if (state.active) state.active.audioPaused = false;
      playSound();
    }
    persist();
    renderSoundControl();
    renderClock();
  }
  function connect() {
    playAfterConnect = state.active?.phase === 'running' && !state.active.audioPaused;
    requestAudio('connect');
  }
  function changeVolume() {
    if (nativeAudio) requestAudio('volume');
    else if (gain) gain.gain.setValueAtTime(state.settings.volume / 100, audioContext.currentTime);
  }
  function audioSnapshot() {
    return nativeAudio
      ? {
          ...nativePlayback,
          state: nativePlayback.playing ? 'running' : 'suspended',
          volume: nativePlayback.volume / 100
        }
      : {
          state: audioContext?.state || 'none',
          playing: Boolean(source),
          volume: gain?.gain.value || 0
        };
  }

  return {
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
    toggleSound,
    connect,
    changeVolume,
    audioSnapshot,
    getPlayback: () => nativePlayback,
    get source() {
      return source;
    },
    get audioContext() {
      return audioContext;
    }
  };
}
