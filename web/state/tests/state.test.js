const { test } = require('node:test');
const assert = require('node:assert/strict');
const { loadState } = require('../../../web/state/store.js');
const load = (nativeState, stored) => loadState(nativeState, () => stored);
test('native state takes precedence; migration fills defaults and pauses unattended running time', () => {
  const state = load(
    {
      settings: { minutes: 37, theme: 'dark', sound: 'music' },
      sessions: [],
      active: { phase: 'running', since: 123, elapsedMs: 42 }
    },
    '{"settings":{"minutes":90}}'
  );
  assert.equal(state.settings.minutes, 37);
  assert.equal(state.settings.sound, 'music');
  assert.equal(state.settings.theme, undefined);
  assert.equal(state.settings.volume, 20);
  assert.equal(state.active.phase, 'paused');
  assert.equal(state.active.since, null);
  assert.equal(state.active.elapsedMs, 42);
});
test('storage fallback, malformed JSON and invalid settings retain current defaults', () => {
  assert.equal(load(null, '{"settings":{"minutes":1}}').settings.minutes, 1);
  assert.equal(load(null, '{"settings":{"minutes":1440}}').settings.minutes, 1440);
  assert.equal(load(null, 'broken').settings.minutes, 45);
  for (const minutes of [0, -1, 1.5, 1441, '45', null])
    assert.equal(
      load({ settings: { minutes, sound: 'missing' }, sessions: 'bad' }, null).settings.minutes,
      45
    );
  assert.equal(
    load({ settings: { sound: 'missing' }, sessions: 'bad' }, null).settings.sound,
    'white'
  );
  assert.equal(load({ settings: {}, sessions: 'bad' }, null).sessions.length, 0);
});

test('restoration preserves the inherited sound-name quirk', () => {
  // rareza registrada: TECH-DEBT WEB-02.
  assert.equal(
    load({ settings: { sound: 'toString' }, sessions: [] }, null).settings.sound,
    'toString'
  );
});

test('store persists through the selected adapter and reports write failures', () => {
  const { createStore } = require('../../../web/state/store.js');
  const writes = [];
  const native = createStore({
    nativeState: null,
    storage: { getItem: () => null },
    bridge: {
      has: () => true,
      post: (channel, value) => writes.push([channel, JSON.parse(value)])
    },
    notify: assert.fail
  });
  native.state.settings.minutes = 37;
  native.persist();
  assert.equal(writes[0][0], 'store');
  assert.equal(writes[0][1].settings.minutes, 37);
  const local = createStore({
    nativeState: null,
    storage: {
      getItem: () => '{"settings":{"minutes":90}}',
      setItem: (key, value) => writes.push([key, JSON.parse(value)])
    },
    bridge: { has: () => false },
    notify: assert.fail
  });
  local.persist();
  assert.equal(writes[1][0], 'deep-work-v1');
  assert.equal(writes[1][1].settings.minutes, 90);
  let notice = '';
  const failing = createStore({
    nativeState: null,
    storage: {
      getItem: () => null,
      setItem: () => {
        throw new Error('full');
      }
    },
    bridge: { has: () => false },
    notify: (message) => (notice = message)
  });
  failing.persist();
  assert.equal(notice, 'No se ha podido guardar. Mantén la app abierta.');
});


test('native persistence resolves each FIFO acknowledgement and exposes failures', async () => {
  const { createStore } = require('../../../web/state/store.js');
  let notice = '';
  const store = createStore({ storage: { getItem: () => null }, bridge: { has: () => true, post() {} }, notify: text => notice = text });
  const first = store.persist(), second = store.persist();
  store.storageResult(false); assert.equal(await first, true);
  store.storageResult(true); assert.equal(await second, false);
  assert.match(notice, /No se ha podido guardar/);
});

test('playlist migration replaces only the old default and preserves other state', () => {
  const nextURL = 'https://www.youtube.com/playlist?list=PLvTv1sBOFIoBibm2iAEN9dAg8erjl6FHe';
  const oldURL = 'https://www.youtube.com/playlist?list=PLXEg1KA5o1XlTxYy2_rX72MiQcsJzqdHi';
  const customURL = 'https://www.youtube.com/playlist?list=PLcustomPlaylist123';
  for (const youtubeURL of [oldURL, customURL, undefined]) {
    const settings = { volume: 37, customSetting: 'keep' };
    if (youtubeURL !== undefined) settings.youtubeURL = youtubeURL;
    const saved = { version: 1, settings, sessions: [{ id: 'keep' }] };
    for (const state of [load(structuredClone(saved), null), load(null, JSON.stringify(saved))]) {
      assert.equal(state.settings.youtubeURL, youtubeURL === customURL ? customURL : nextURL);
      assert.equal(state.version, 1);
      assert.equal(state.settings.volume, 37);
      assert.equal(state.settings.customSetting, 'keep');
      assert.deepEqual(state.sessions, [{ id: 'keep' }]);
    }
  }
});

test('legacy modes default to timer and stopwatch recovery retains running and paused timestamps', () => {
  assert.equal(load({settings: {}, sessions: []}).settings.mode, 'timer');
  assert.equal(load({settings: {mode: 'unknown'}, sessions: []}).settings.mode, 'timer');
  for (const phase of ['running', 'paused']) {
    const active = {mode: 'stopwatch', phase, since: phase === 'running' ? 12345 : null, elapsedMs: 6789, targetMs: 43200000};
    const state = load(JSON.parse(JSON.stringify({settings: {mode: 'stopwatch'}, sessions: [], active})));
    assert.equal(state.settings.mode, 'stopwatch'); assert.deepEqual(state.active, active);
  }
});

test('appearance preference survives storage and invalid values follow the system', () => {
  for (const appearance of ['light', 'dark', 'system']) {
    assert.equal(load(null, JSON.stringify({ settings: { appearance, minutes: 37 } })).settings.appearance, appearance);
  }
  for (const appearance of [undefined, null, 'sepia', {}, 1]) {
    const state = load({ settings: { appearance, minutes: 37 } }, null);
    assert.equal(state.settings.appearance, 'system');
    assert.equal(state.settings.minutes, 37);
  }
});

test('calendar series choices survive restart alongside legacy keys without data loss', () => {
  const overrides = { oldFocus:'focus', oldMeeting:'meeting', a:'deep', b:'shallow', c:'hidden', invalid:'unknown' };
  const restored = loadState({settings:{calendarOverrides:overrides}});
  assert.deepEqual(restored.settings.calendarOverrides, {oldFocus:'focus',oldMeeting:'meeting',a:'deep',b:'shallow',c:'hidden'});
});
