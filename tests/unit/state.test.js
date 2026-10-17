const { test } = require('node:test');
const assert = require('node:assert/strict');
const { loadState } = require('../../web/state/store.js');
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
  const { createStore } = require('../../web/state/store.js');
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
  const { createStore } = require('../../web/state/store.js');
  let notice = '';
  const store = createStore({ storage: { getItem: () => null }, bridge: { has: () => true, post() {} }, notify: text => notice = text });
  const first = store.persist(), second = store.persist();
  store.storageResult(false); assert.equal(await first, true);
  store.storageResult(true); assert.equal(await second, false);
  assert.match(notice, /No se ha podido guardar/);
});
