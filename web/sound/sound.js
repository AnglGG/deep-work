import { StateKeys, Sounds } from '../shared/protocol.js';
export const SOUND_NAMES = {
  [Sounds.brown]: 'Ruido marrón',
  [Sounds.pink]: 'Ruido rosa',
  [Sounds.white]: 'Ruido blanco',
  [Sounds.music]: 'Música',
  [Sounds.youtube]: 'YouTube',
  [Sounds.silent]: 'Silencio'
};

export function validSound(sound) {
  return Boolean(SOUND_NAMES[sound]);
}

export function selectionPlan(settings, active, sound, wasPlaying) {
  if (!validSound(sound) || settings.sound === sound) return null;
  return {
    sound,
    selectTrack: sound === 'music' && Boolean(settings.trackID)
  };
}

export function isCurrentStatus(info, requestID) {
  return !(info.requestId && info.requestId < requestID);
}

export function playbackPlaying(nativeAudio, pending, playback, sourcePlaying) {
  return nativeAudio ? (pending ?? playback.playing) : sourcePlaying;
}

// Compare JSON audio preferences by value: native dictionary key order is not stable.
function sameAudioSetting(a, b) {
  if (a === b) return true;
  if (!a || !b || typeof a !== 'object' || typeof b !== 'object') return false;
  if (Array.isArray(a) !== Array.isArray(b)) return false;
  const keys = Object.keys(a);
  return keys.length === Object.keys(b).length &&
    keys.every(key => Object.hasOwn(b, key) && sameAudioSetting(a[key], b[key]));
}

// Keep the legacy persistence boundaries only when their preferences actually change.
export function audioSettingsPatches(settings, info) {
  const patches = [];
  if (info.trackID && settings.sound === 'music' && settings.trackID !== info.trackID)
    patches.push({ trackID: info.trackID });
  if (info.engine === 'youtube' && info.playlistURL && info.playlistURL !== settings.youtubeURL)
    patches.push({ youtubeURL: info.playlistURL });
  if (info.engine === 'youtube' && info.playlistIndex !== undefined) {
    const patch = {
      [StateKeys.youtubeIndex]: info.playlistIndex,
      [StateKeys.youtubeTime]: info.resumeTime,
      ...(info.shuffle ? { youtubeShuffle: info.shuffle } : {})
    };
    if (Object.entries(patch).some(([key, value]) => !sameAudioSetting(settings[key], value)))
      patches.push(patch);
  }
  return patches;
}
