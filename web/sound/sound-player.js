import { Channels } from '../shared/protocol.js';
import { createPlaybackIntent } from './playback-intent.js';
import { createNativeAudioEngine } from './native-audio-engine.js';
import { createWebAudioEngine } from './web-audio-engine.js';

export function createSoundPlayer({ state, bridge, persist, notify, onChange, setAudioPaused }) {
  const engine = bridge.has(Channels.audio)
    ? createNativeAudioEngine(bridge)
    : createWebAudioEngine({ state, notify, onChange });
  const intent = createPlaybackIntent({ state, engine, persist, notify, onChange, setAudioPaused });
  return {
    ...intent,
    get source() { return engine.source; },
    get audioContext() { return engine.audioContext; }
  };
}
