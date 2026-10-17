const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createPlaybackIntent } = require('../../web/sound/playback-intent.js');
const { nativeStatus } = require('../../web/shared/native-status.js');

test('bridge audio requests retain exact wire keys values and sequence', () => {
  const requests = [];
  const intent = createPlaybackIntent({
    state: { settings: { sound: 'youtube', volume: 23, trackID: 'a', youtubeURL: 'https://example.com' }, active: { id: 'session' } },
    engine: { reportsPlayback: true, request: value => requests.push(value) },
    persist() {}, notify() {}, onChange() {}
  });
  intent.requestAudio('play');
  intent.stopSound(true);
  assert.deepEqual(requests, [
    { action: 'play', sound: 'youtube', volume: 23, trackID: 'a', playlistURL: 'https://example.com', sessionID: 'session', requestId: 1 },
    { action: 'pause', sound: 'youtube', volume: 23, trackID: 'a', playlistURL: 'https://example.com', sessionID: 'session', requestId: 2, managedOnly: true }
  ]);
});

test('native status retains exact wire shape including ready defaults', () => {
  assert.deepEqual(nativeStatus({ active: null, elapsed: 0, remaining: 60000, today: 'Hoy',
    settings: { sound: 'white', volume: 20, trackID: '' }, playback: { trackName: '', tracks: [] }, audio: false }), {
    text: '◒', tooltip: 'Deep Work · Hoy', running: false, phase: 'ready', remaining: '01:00', progress: 0,
    objective: 'Deep work', interruptions: 0, audio: false, worked: '0 min', sound: 'white', volume: 20,
    trackName: '', tracks: [], trackID: '', audioError: false
  });
});
