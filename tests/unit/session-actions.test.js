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
    state, clock: () => now,
    storage: { save: () => calls.push('persist') },
    sound: {
      prepareSession: () => calls.push(['pauseAudio', undefined]),
      play: () => calls.push('playAudio'), pause: forced => calls.push(['pauseAudio', forced]),
      finish: () => { calls.push(['pauseAudio', undefined]); calls.push('stop'); }
    },
    presentation: {
      notify: text => calls.push(['notice', text]),
      started: () => calls.push('enter', 'focus:pause', 'idle'),
      resumed: () => calls.push('idle'), finished: () => calls.push('done', 'review'),
      closeReview: () => calls.push('close'), continued: () => calls.push('focus:pause'),
      clearReview: () => calls.push('close', 'reset'), ready: () => calls.push('focus:objective'),
      clearObjective: () => {}, restoreReview: () => calls.push('session', 'review'),
      offerUndo: (_, callback) => { undo = callback; }
    },
    calendar: { sync: () => calls.push('calendar') },
    onChange: () => calls.push('render')
  });
  return { state, calls, nodes, actions, at: value => now = value, undo: () => undo(),
    restore() { global.document = previous.document; Date.now = previous.now; } };
}

test('session effects preserve active identity, pause timing, forced stop and finish ordering', () => {
  const f = fixture();
  try {
    f.actions.start(f.nodes.objective.value);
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
    assert.deepEqual(f.calls, [['pauseAudio', undefined], 'stop', 'persist', 'render', 'done', 'review']);
    f.actions.continueWorking(f.nodes.result.value);
    assert.equal(active.reviewDraft, ' draft ');
    assert.equal(active.phase, 'paused');
    f.actions.finish(); f.actions.discardReview(f.nodes.result.value); f.undo();
    assert.equal(f.state.active.reviewDraft, ' draft ');
    f.actions.saveReview(3, f.nodes.result.value);
    assert.equal(f.state.sessions[0].result, 'draft');
    assert.equal(f.state.sessions[0].endedAt, '1970-01-01T00:00:23.000Z');
    assert.equal(f.state.settings.minutes, 1);
    assert.equal(f.calls.at(-1), 'calendar');
  } finally { f.restore(); }
});

test('manual sound pause survives timer resume; keeping sound only yields to forced pause', () => {
  const f = fixture();
  try {
    f.actions.start(f.nodes.objective.value); f.state.settings.pauseSound = false; f.calls.length = 0;
    f.actions.pause();
    assert.ok(!f.calls.some(call => Array.isArray(call) && call[0] === 'pauseAudio'));
    f.state.active.audioPaused = true; f.calls.length = 0; f.actions.resume();
    assert.ok(!f.calls.includes('playAudio'));
    f.calls.length = 0; f.actions.pause('close');
    assert.deepEqual(f.calls[0], ['pauseAudio', true]);
  } finally { f.restore(); }
});


test('tick owns completion and strict fifteen-second checkpoint without replacing active identity', () => {
  const f = fixture();
  try {
    f.actions.start(''); const active = f.state.active;
    f.at(25000); f.calls.length = 0; f.actions.tick();
    assert.equal(active.elapsedMs, 0);
    f.at(25001); f.actions.tick();
    assert.equal(active.elapsedMs, 15001);
    assert.equal(active.since, 25001);
    assert.equal(f.state.active, active);
    f.at(70000); f.actions.tick();
    assert.equal(active.phase, 'review');
    assert.equal(active.elapsedMs, 60000);
    assert.deepEqual(f.calls.slice(-6), [['pauseAudio', undefined], 'stop', 'persist', 'render', 'done', 'review']);
    const count = f.calls.filter(call => call === 'done').length;
    f.actions.tick(); assert.equal(f.calls.filter(call => call === 'done').length, count);
  } finally { f.restore(); }
});

test('all pause toggles cross the same command interface', () => {
  const f = fixture();
  try {
    f.actions.start(''); f.at(12000); f.actions.command('toggle');
    assert.equal(f.state.active.phase, 'paused');
    f.at(20000); f.actions.command('toggle');
    assert.equal(f.state.active.phase, 'running');
    assert.equal(f.state.active.elapsedMs, 2000);
  } finally { f.restore(); }
});

test('default clock observes replacement of Date.now used by verification', () => {
  const previous = Date.now;
  try {
    Date.now = () => 1000;
    const actions = createSessionActions({ state: { active: null, settings: { minutes: 1 } } });
    Date.now = () => 2000;
    assert.equal(actions.snapshot().remaining, 60000);
    // A running session must also see the replacement, rather than the captured function.
    const state = { active: { phase: 'running', targetMs: 60000, elapsedMs: 0, since: 1000 } };
    const running = createSessionActions({ state });
    Date.now = () => 3000;
    assert.equal(running.elapsed(), 2000);
  } finally { Date.now = previous; }
});


test('tick uses its supplied time for both completion detection and final elapsed', () => {
  const f = fixture();
  try {
    f.actions.start('');
    f.actions.tick(70000);
    assert.equal(f.state.active.phase, 'review');
    assert.equal(f.state.active.elapsedMs, 60000);
  } finally { f.restore(); }
});


test('closing short work or two long blocks never changes the selected duration', () => {
  const f = fixture();
  try {
    f.state.settings.minutes = 60;
    for (const duration of [1000, 3600000, 3600000]) {
      f.actions.start(''); f.at(Date.now() + duration); f.actions.finish(); f.actions.saveReview(3);
      assert.equal(f.state.settings.minutes, 60);
    }
    assert.ok(!('longestBlockMs' in f.state.sessions[0]));
  } finally { f.restore(); }
});
