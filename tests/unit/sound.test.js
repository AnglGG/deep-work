const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  selectionPlan,
  isCurrentStatus,
  playbackPlaying,
  audioSettingsPatches,
  validSound
} = require('../../web/sound/sound.js');
const { createSoundPlayer } = require('../../web/sound/sound-player.js');

test('sound selection ignores unknown/current values and restarts only playing or running sessions', () => {
  const settings = { sound: 'white', trackID: 'track' };
  assert.equal(selectionPlan(settings, null, 'missing', false), null);
  assert.equal(selectionPlan(settings, null, 'white', false), null);
  assert.deepEqual(selectionPlan(settings, null, 'pink', false), {
    sound: 'pink',
    selectTrack: false,
    play: false
  });
  assert.deepEqual(selectionPlan(settings, { phase: 'running' }, 'music', false), {
    sound: 'music',
    selectTrack: true,
    play: true
  });
  assert.equal(selectionPlan(settings, { phase: 'paused' }, 'pink', true).play, true);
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
  const player = createSoundPlayer({
    state,
    bridge: { has: () => true, post: (_, request) => requests.push(request.action) },
    persist: noop,
    notify: noop,
    render: noop,
    renderClock: noop,
    renderSoundControl: noop,
    renderMusic: noop,
    renderYouTube: noop,
    showAudioError: noop,
    setAudioErrorHidden: noop,
    showImported: noop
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
  const player = createSoundPlayer({
    state,
    bridge: { has: () => true, post: (_, request) => requests.push(request.action) },
    persist: noop,
    notify: noop,
    render: noop,
    renderClock: () => {
      state.active.phase = 'review';
    },
    renderSoundControl: noop,
    renderMusic: noop,
    renderYouTube: noop,
    showAudioError: noop,
    setAudioErrorHidden: noop,
    showImported: noop
  });
  player.chooseSound('pink');
  assert.deepEqual(requests, ['pause', 'status']);
});
