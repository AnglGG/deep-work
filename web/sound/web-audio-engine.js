export function createWebAudioEngine({ state, notify, onChange }) {
  let audioContext, source, gain;
  const buffers = {};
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

  async function play() {
    if (['music', 'youtube'].includes(state.settings.sound)) {
      notify('Este sonido está disponible en la app del Mac.');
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
      onChange({ scope: 'control', errorHidden: true });
    } catch {
      pause();
      onChange({ scope: 'error', errorHidden: false });
    }
  }

  function pause() {
    if (source) { source.stop(); source.disconnect(); source = null; }
    if (audioContext?.state === 'running') audioContext.suspend();
    onChange({ scope: 'control' });
  }
  return {
    reportsPlayback: false,
    request() {}, play, pause,
    prepareSession: pause,
    isPlaying: () => Boolean(source),
    changeVolume() {
      if (gain) gain.gain.setValueAtTime(state.settings.volume / 100, audioContext.currentTime);
    },
    snapshot: () => ({ state: audioContext?.state || 'none', playing: Boolean(source), volume: gain?.gain.value || 0 }),
    get source() { return source; },
    get audioContext() { return audioContext; }
  };
}
