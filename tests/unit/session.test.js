const { test } = require('node:test');
const assert = require('node:assert/strict');
const session = require('../../web/session/session.js');
const legacy = {
  state: { active: null },
  elapsed: (now) => session.elapsed(legacy.state.active, now),
  endBlock: (now) => Object.assign(legacy.state.active, session.endBlock(legacy.state.active, now))
};
test('elapsed excludes pauses, clamps target and ignores backwards clock', () => {
  assert.equal(legacy.elapsed(1000), 0);
  legacy.state.active = {
    targetMs: 60000,
    elapsedMs: 10000,
    since: 1000,
    phase: 'running',
    longestBlockMs: 0,
    blockBaseMs: 10000,
    blockStartedAt: 1000
  };
  assert.equal(legacy.elapsed(500), 10000);
  assert.equal(legacy.elapsed(2000), 11000);
  assert.equal(legacy.elapsed(999999), 60000);
  legacy.endBlock(2000);
  assert.equal(legacy.state.active.longestBlockMs, 1000);
  assert.equal(legacy.state.active.since, null);
  legacy.state.active.phase = 'paused';
  assert.equal(legacy.elapsed(999999), 11000);
});

test('session lifecycle preserves timestamps, interruptions, blocks and review draft', () => {
  const state = { settings: { minutes: 45 }, sessions: [], active: null };
  const element = { value: '  Escribir  ' };
  const legacy = {
    state,
    start: () =>
      (state.active = session.start(state.settings, element.value.trim(), 'session-id', 10000)),
    distraction: () => (state.active = session.distraction(state.active)),
    pause: (_, now) => (state.active = session.pause(state.active, now)),
    resume: () => (state.active = session.resume(state.active, 10000)),
    finish: () => (state.active = session.finish(state.active, 10000)),
    continueWorking: () => (state.active = session.continueWorking(state.active, element.value)),
    saveReview: (quality) => {
      state.sessions.unshift(session.review(state.active, quality, element.value, false, 10000));
      state.active = null;
    }
  };
  legacy.start();
  assert.equal(legacy.state.active.id, 'session-id');
  assert.equal(legacy.state.active.objective, 'Escribir');
  assert.equal(legacy.state.active.phase, 'running');
  assert.equal(legacy.state.active.targetMs, 2700000);
  legacy.distraction();
  assert.equal(legacy.state.active.interruptions, 1);
  legacy.pause('sleep', 12000);
  assert.equal(legacy.state.active.elapsedMs, 2000);
  assert.equal(legacy.state.active.longestBlockMs, 2000);
  assert.equal(legacy.state.active.phase, 'paused');
  legacy.resume();
  assert.equal(legacy.state.active.blockBaseMs, 2000);
  legacy.finish();
  assert.equal(legacy.state.active.phase, 'review');
  element.value = 'draft';
  legacy.continueWorking();
  assert.equal(legacy.state.active.reviewDraft, 'draft');
  assert.equal(legacy.state.active.phase, 'paused');
  legacy.finish();
  element.value = '  Done  ';
  legacy.saveReview(3);
  assert.equal(legacy.state.active, null);
  assert.equal(legacy.state.sessions[0].quality, 3);
  assert.equal(legacy.state.sessions[0].result, 'Done');
});

test('duration accepts only decimal digits representing an integer from one to 1440', () => {
  const { validDuration } = session;
  for (const raw of ['1', '1440', ' 37 ', '0037']) assert.equal(validDuration(raw), true);
  for (const raw of ['', '0', '-1', '1.5', '1441', '1e2', '+1', 'Infinity'])
    assert.equal(validDuration(raw), false);
});

test('pure transitions leave inputs intact and reject transitions from other phases', () => {
  const active = session.start({ minutes: 1 }, '', 'one', 0);
  const copy = structuredClone(active);
  assert.equal(session.resume(active, 10), active);
  assert.equal(session.continueWorking(active, 'draft'), active);
  const paused = session.pause(active, 1000);
  assert.deepEqual(active, copy);
  assert.equal(session.distraction(paused), paused);
  assert.equal(session.pause(paused, 2000), paused);
  assert.equal(session.finish(null, 1000), null);
  const completed = session.finish(active, 999999);
  assert.equal(completed.elapsedMs, 60000);
  assert.equal(session.continueWorking(completed, 'draft'), completed);
  const saved = session.review(completed, 3, ' ok ', true, 10000);
  assert.equal(saved.calendarPending, true);
  assert.equal(saved.endedAt, '1970-01-01T00:00:10.000Z');
});

test('remaining uses configured duration before starting and stays zero at completion', () => {
  assert.equal(session.remaining(null, 1, 1000), 60000);
  assert.equal(session.remaining(null, 1440, 1000), 86400000);
  const active = session.start({ minutes: 1 }, '', 'one', 1000);
  assert.equal(session.remaining(active, 45, 2000), 59000);
  assert.equal(session.remaining(active, 45, 999999), 0);
  assert.equal(session.remaining(session.pause(active, 2000), 45, 999999), 59000);
});
