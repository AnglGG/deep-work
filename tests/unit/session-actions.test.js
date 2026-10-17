const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createSessionActions } = require('../../web/session/session-actions.js');

test('discard without an active session never reads the review DOM or runs effects', () => {
  const previous = global.document;
  global.document = { getElementById() { throw Error('review accessed without a session'); } };
  try {
    const actions = createSessionActions({ state: { active: null } });
    assert.doesNotThrow(() => actions.discardReview());
  } finally { global.document = previous; }
});

function fixture() {
  let now = 10000;
  const calls = [];
  const state = { settings: { minutes: 1, pauseSound: true }, sessions: [], active: null };
  const nodes = Object.fromEntries(['objective', 'result', 'pause', 'review', 'review-form'].map(id => [id, {
    value: id === 'objective' ? '  Write  ' : ' draft ',
    focus: () => calls.push('focus:' + id), close: () => calls.push('close'), reset: () => calls.push('reset')
  }]));
  const previous = { document: global.document, now: Date.now };
  global.document = { getElementById: id => nodes[id] };
  Date.now = () => now;
  let undo;
  const actions = createSessionActions({
    state, isEditing: () => false, nativeAudio: false,
    notify: text => calls.push(['notice', text]),
    stopSound: forced => calls.push(['pauseAudio', forced]),
    playSound: () => calls.push('playAudio'), persist: () => calls.push('persist'),
    render: () => calls.push('render'), animateDial: name => calls.push(name),
    sleepSoon: () => calls.push('idle'), requestAudio: name => calls.push(name),
    showReview: () => calls.push('review'), view: name => calls.push(name),
    offerUndo: (_, callback) => { undo = callback; }, suggestion: () => ({ minutes: 25 }),
    syncCalendar: () => calls.push('calendar')
  });
  return { state, calls, nodes, actions, at: value => now = value, undo: () => undo(),
    restore() { global.document = previous.document; Date.now = previous.now; } };
}

test('session effects preserve active identity, pause timing, forced stop and finish ordering', () => {
  const f = fixture();
  try {
    f.actions.start();
    const active = f.state.active;
    assert.equal(active.objective, 'Write');
    assert.deepEqual(f.calls, [['notice', ''], ['pauseAudio', undefined], 'persist', 'playAudio', 'render', 'enter', 'focus:pause', 'idle']);
    f.calls.length = 0;
    f.at(12000); f.actions.pause('sleep');
    assert.equal(f.state.active, active);
    assert.equal(active.elapsedMs, 2000);
    assert.deepEqual(f.calls, [['pauseAudio', true], 'persist', 'render', ['notice', 'Sesión pausada al suspender el Mac.']]);
    f.calls.length = 0;
    f.actions.pause('close');
    assert.deepEqual(f.calls, [['pauseAudio', true]]);
    f.at(20000); f.actions.resume();
    f.at(23000); f.calls.length = 0; f.actions.finish();
    assert.equal(active.elapsedMs, 5000);
    assert.equal(active.longestBlockMs, 3000);
    assert.deepEqual(f.calls, [['pauseAudio', undefined], 'stop', 'persist', 'render', 'done', 'review']);
    f.actions.continueWorking();
    assert.equal(active.reviewDraft, ' draft ');
    assert.equal(active.phase, 'paused');
    f.actions.finish(); f.actions.discardReview(); f.undo();
    assert.equal(f.state.active.reviewDraft, ' draft ');
    f.actions.saveReview(3);
    assert.equal(f.state.sessions[0].result, 'draft');
    assert.equal(f.state.sessions[0].endedAt, '1970-01-01T00:00:23.000Z');
    assert.equal(f.state.settings.minutes, 25);
    assert.equal(f.calls.at(-1), 'calendar');
  } finally { f.restore(); }
});

test('manual sound pause survives timer resume; keeping sound only yields to forced pause', () => {
  const f = fixture();
  try {
    f.actions.start(); f.state.settings.pauseSound = false; f.calls.length = 0;
    f.actions.pause();
    assert.ok(!f.calls.some(call => Array.isArray(call) && call[0] === 'pauseAudio'));
    f.state.active.audioPaused = true; f.calls.length = 0; f.actions.resume();
    assert.ok(!f.calls.includes('playAudio'));
    f.calls.length = 0; f.actions.pause('close');
    assert.deepEqual(f.calls[0], ['pauseAudio', true]);
  } finally { f.restore(); }
});
