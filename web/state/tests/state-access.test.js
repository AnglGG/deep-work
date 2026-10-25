const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createStateAccess } = require('../../../web/state/access.js');
const { createCalendarLedger } = require('../../../web/calendar/calendar-ledger.js');
const { createProgressActions } = require('../../../web/progress/progress-actions.js');
const { createPlaybackIntent } = require('../../../web/sound/playback-intent.js');
function fixture() {
  return { settings: { minutes: 45, mode: 'timer', dailyGoalMin: 180, volume: 20, sound: 'white', pauseSound: true },
    active: { id: 'active', phase: 'running', audioPaused: false },
    sessions: [{ id: 'saved', objective: 'Write', calendarPending: true }], calendarDeletions: [] };
}

test('read models reject nested edits, array mutation and replacement while observing current state', () => {
  const state = fixture(), access = createStateAccess(state);
  assert.throws(() => { access.view.settings.volume = 90; }, TypeError);
  assert.throws(() => access.view.sessions.push({ id: 'injected' }), TypeError);
  assert.throws(() => { delete access.view.sessions[0].objective; }, TypeError);
  assert.throws(() => { access.view.active = null; }, TypeError);
  state.active = null; state.sessions = [{ id: 'replacement' }];
  assert.equal(access.view.active, null);
  assert.equal(access.view.sessions[0].id, 'replacement');
  assert.equal(state.settings.volume, 20);
});

test('feature ports expose only their write capabilities and read-only foreign settings', () => {
  const state = fixture(), access = createStateAccess(state);
  access.session.settings.minutes = 60;
  access.sound.settings.volume = 7;
  assert.equal(state.settings.minutes, 60); assert.equal(state.settings.volume, 7);
  assert.throws(() => { access.session.settings.calendarEnabled = true; }, TypeError);
  assert.throws(() => { access.sound.active.audioPaused = true; }, TypeError);
  // Reflect.set also catches accidental additions from non-strict CommonJS callers.
  assert.equal(Reflect.set(access.calendar, 'sessions', []), false);
  assert.equal(Reflect.set(access.progress.settings, 'sound', 'silent'), false);
  assert.equal(access.progress.active.id, 'active');
  assert.throws(() => { access.progress.active.phase = 'paused'; }, TypeError);
});

test('history delete and undo preserve calendar compensation through scoped state', async () => {
  const state = fixture(), access = createStateAccess(state);
  let undo, syncs = 0;
  const actions = createProgressActions({ state: access.progress, persist: () => true,
    render() {}, notify() {}, elapsed: () => 0, syncCalendar: () => { syncs++; },
    offerUndo: (_, callback) => { undo = callback; } });
  assert.equal(await actions.deleteSession('unknown'), undefined);
  assert.equal(await actions.deleteSession('saved'), true);
  assert.equal(state.sessions.length, 0); assert.equal(state.calendarDeletions[0].id, 'saved');
  assert.equal(await undo(), true);
  assert.equal(state.sessions[0].calendarRestore, true);
  assert.equal(syncs, 2);
  actions.changeGoal(1000); assert.equal(state.settings.dailyGoalMin, 600);
  actions.changeGoal(-1000); assert.equal(state.settings.dailyGoalMin, 30);
});

test('history rollback preserves records, rejects overlapping deletes and does not offer false Undo', async () => {
  const state = fixture(); let acknowledge, undoOffered = false;
  const actions = createProgressActions({ state: createStateAccess(state).progress,
    persist: () => new Promise(resolve => { acknowledge = resolve; }), render() {}, notify() {},
    elapsed: () => 0, syncCalendar: () => assert.fail('failed write cannot sync'),
    offerUndo: () => { undoOffered = true; } });
  const pending = actions.deleteSession('saved');
  assert.equal(actions.isSaving(), true);
  assert.equal(await actions.deleteSession('saved'), undefined);
  acknowledge(false); assert.equal(await pending, false);
  assert.equal(state.sessions[0].id, 'saved'); assert.equal(state.calendarDeletions.length, 0);
  assert.equal(undoOffered, false); assert.equal(actions.isSaving(), false);
});

test('calendar ledger ignores late saves after deletion and marks a restored record for compensation', () => {
  const state = fixture(), ledger = createCalendarLedger(state), record = state.sessions[0];
  ledger.prepare(record, 'local'); assert.equal(record.calendarTarget, 'local');
  const deleted = structuredClone(record); state.calendarDeletions.push(deleted); state.sessions = [];
  ledger.saved(record, { eventID: 'late' }); assert.equal(state.sessions.length, 0);
  state.sessions.push({ ...record }); ledger.deleted(deleted);
  assert.equal(state.sessions[0].calendarRestore, true);
  assert.equal(state.calendarDeletions.length, 0);
  ledger.saved(state.sessions[0], { eventID: 'restored' });
  assert.equal(state.sessions[0].calendarPending, false); assert.equal(ledger.isClean(), true);
  assert.equal(state.sessions[0].objective, 'Write');
});

test('sound commands use owned preferences and request session audio intent through its callback', () => {
  const state = fixture(), requests = [], changes = [];
  const player = createPlaybackIntent({ state: createStateAccess(state).sound,
    engine: { reportsPlayback: true, request: value => requests.push(value), isPlaying: () => false },
    persist() {}, notify() {}, onChange: value => changes.push(value),
    setAudioPaused: value => { state.active.audioPaused = value; } });
  player.setVolume(9); player.setShuffle(false); player.toggleSound();
  assert.equal(state.settings.volume, 9); assert.equal(state.settings.youtubeShuffleEnabled, false);
  assert.equal(changes[0].settings, true);
  assert.equal(requests[0].action, 'volume'); assert.equal(requests[1].action, 'shuffleMode');
  assert.equal(state.active.audioPaused, false);
  player.toggleSound(); assert.equal(state.active.audioPaused, true);
  assert.equal(requests.at(-1).action, 'pause');
});


test('failed history Undo removes only its attempted restoration and keeps deletion pending', async () => {
  const state = fixture(); let undo, saved = true;
  const actions = createProgressActions({ state: createStateAccess(state).progress,
    persist: () => saved, render() {}, notify() {}, elapsed: () => 0, syncCalendar() {},
    offerUndo: (_, callback) => { undo = callback; } });
  await actions.deleteSession('saved'); saved = false;
  state.sessions.push({ id: 'other' });
  assert.equal(await undo(), false);
  assert.deepEqual(state.sessions.map(record => record.id), ['other']);
  assert.equal(state.calendarDeletions[0].id, 'saved');
  assert.equal(actions.isSaving(), false);
});
