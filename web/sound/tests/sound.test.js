const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  selectionPlan,
  isCurrentStatus,
  playbackPlaying,
  audioSettingsPatches,
  validSound
} = require('../../../web/sound/sound.js');
const { createPlaybackIntent } = require('../../../web/sound/playback-intent.js');
const fakeEngine = (request) => ({ reportsPlayback: true, request, isPlaying: () => false,
  prepareSession() {}, snapshot: playback => ({ ...playback, volume: playback.volume / 100 }) });

test('sound selection ignores unknown/current values and selects a configured music track', () => {
  const settings = { sound: 'white', trackID: 'track' };
  assert.equal(selectionPlan(settings, null, 'missing', false), null);
  assert.equal(selectionPlan(settings, null, 'white', false), null);
  assert.deepEqual(selectionPlan(settings, null, 'pink', false), {
    sound: 'pink',
    selectTrack: false
  });
  assert.deepEqual(selectionPlan(settings, { phase: 'running' }, 'music', false), {
    sound: 'music',
    selectTrack: true
  });
  // rareza registrada: TECH-DEBT WEB-02, el mapa admite propiedades heredadas.
  assert.equal(validSound('toString'), true);
  assert.equal(selectionPlan(settings, null, 'toString', false).sound, 'toString');
});

test('stale audio replies are ignored; unsolicited replies and YouTube resume data are accepted', () => {
  assert.equal(isCurrentStatus({ requestId: 4 }, 5), false);
  assert.equal(isCurrentStatus({ requestId: 0 }, 5), true);
  assert.equal(playbackPlaying(true, false, { playing: true }, false), false);
  assert.equal(playbackPlaying(true, null, { playing: true }, false), true);
  assert.equal(playbackPlaying(false, true, { playing: true }, false), false);
  assert.deepEqual(audioSettingsPatches({ sound: 'music', trackID: 'old' }, { trackID: 'new' }), [
    { trackID: 'new' }
  ]);
  const [patch] = audioSettingsPatches(
    { sound: 'youtube' },
    { engine: 'youtube', playlistIndex: 3, resumeTime: 42, shuffle: { bag: ['one'] } }
  );
  assert.equal(patch.youtubeIndex, 3);
  assert.equal(patch.youtubeTime, 42);
  assert.equal(patch.youtubeShuffle.bag[0], 'one');
});

test('native player preserves selection effects and merges accepted status without DOM', () => {
  const state = {
    settings: { sound: 'white', trackID: 'track' },
    active: { phase: 'running', audioPaused: true }
  };
  const requests = [];
  const noop = () => {};
  const player = createPlaybackIntent({
    state,
    setAudioPaused: value => { if (state.active) state.active.audioPaused = value; },
    engine: fakeEngine(request => requests.push(request.action)),
    persist: noop,
    notify: noop,
    onChange: noop
  });
  player.chooseSound('music');
  assert.deepEqual(requests, ['pause', 'status', 'select', 'play']);
  assert.equal(state.active.audioPaused, false);
  assert.equal(player.isPlaying(), true);
  player.audioStatus({ requestId: 1, playing: false });
  assert.equal(player.isPlaying(), true);
  player.audioStatus({ requestId: 4, playing: true, trackID: 'new', volume: 7 });
  assert.equal(state.settings.trackID, 'new');
  assert.equal(player.audioSnapshot().volume, 0.07);
});

test('selection rechecks the session phase after stopping audio can complete the timer', () => {
  const state = {
    settings: { sound: 'white', trackID: '' },
    active: { phase: 'running', audioPaused: true }
  };
  const requests = [];
  const noop = () => {};
  const player = createPlaybackIntent({
    state,
    setAudioPaused: value => { if (state.active) state.active.audioPaused = value; },
    engine: fakeEngine(request => requests.push(request.action)),
    persist: noop,
    notify: noop,
    onChange: () => { state.active.phase = 'review'; }
  });
  player.chooseSound('pink');
  assert.deepEqual(requests, ['pause', 'status']);
});

test('connect replays only accepted connected YouTube status and cancels on pause or error', () => {
  const state = { settings: { sound: 'youtube' }, active: { phase: 'running', audioPaused: false } };
  const requests = [];
  const noop = () => {};
  const player = createPlaybackIntent({ state, setAudioPaused: value => { if (state.active) state.active.audioPaused = value; }, engine: fakeEngine(payload => requests.push(payload)),
    persist: noop, notify: noop, onChange: noop });
  player.connect();
  player.audioStatus({ requestId: 1, engine: 'youtube', connected: true });
  assert.deepEqual(requests.map(p => p.action), ['connect', 'play']);
  player.audioStatus({ requestId: 1, playing: false });
  assert.equal(player.isPlaying(), true);
  player.stopSound(true);
  assert.equal(requests.at(-1).managedOnly, true);
  player.audioStatus({ requestId: 3, engine: 'youtube', connected: true, playing: false });
  assert.equal(requests.length, 3);
  player.connect(); player.audioStatus({ requestId: 4, engine: 'youtube', error: 'offline' });
  player.audioStatus({ engine: 'youtube', connected: true, error: '' });
  assert.equal(requests.length, 4);
});


test('local engine uses the same intention interface without native requests', async () => {
  const state = { settings: { sound: 'white', volume: 7 }, active: null };
  const effects = [];
  let playing = false;
  const engine = {
    reportsPlayback: false, isPlaying: () => playing,
    play: () => { playing = true; effects.push('play'); },
    pause: () => { playing = false; effects.push('pause'); },
    prepareSession: () => effects.push('prepare'), changeVolume: () => effects.push('volume'),
    snapshot: () => ({ playing }), request: () => assert.fail('local request')
  };
  const player = createPlaybackIntent({ state, setAudioPaused: value => { if (state.active) state.active.audioPaused = value; }, engine, persist: () => {}, notify: () => {}, onChange: () => {} });
  player.prepareSession(); await player.playSound();
  assert.equal(player.isPlaying(), true);
  player.toggleSound(); assert.equal(player.isPlaying(), false);
  player.changeVolume(); player.finish();
  assert.deepEqual(effects, ['prepare', 'play', 'pause', 'volume', 'pause']);
});
