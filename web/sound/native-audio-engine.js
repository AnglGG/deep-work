export function createNativeAudioEngine(bridge) {
  return {
    reportsPlayback: true,
    request: (payload) => bridge.post('audio', payload),
    prepareSession() {},
    isPlaying: () => false,
    snapshot: (playback) => ({
      ...playback,
      state: playback.playing ? 'running' : 'suspended',
      volume: playback.volume / 100
    })
  };
}
