const { test } = require('node:test');
const assert = require('node:assert/strict');
const session = require('../../../web/session/session.js');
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
  assert.equal(legacy.state.active.since, null);
  legacy.state.active.phase = 'paused';
  assert.equal(legacy.elapsed(999999), 11000);
});

test('duration accepts only decimal digits representing an integer from one to 1440', () => {
  const { validDuration } = session;
  for (const raw of ['1', '1440', ' 37 ', '0037']) assert.equal(validDuration(raw), true);
  for (const raw of ['', '0', '-1', '1.5', '1441', '1e2', '+1', 'Infinity'])
    assert.equal(validDuration(raw), false);
});

test('completion is pure, uses effective time and preserves the legacy note', () => {
  const active = session.start({ minutes: 1 }, '', 'one', 0);
  const copy = structuredClone(active);
  const completed = session.complete(active, true, 1000);
  assert.deepEqual(active, copy);
  assert.equal(completed.elapsedMs, 1000);
  assert.equal(completed.calendarPending, true);
  assert.equal(completed.phase, 'finished');
  assert.equal(completed.endedAt, '1970-01-01T00:00:01.000Z');
  assert.ok(!('quality' in completed));
  const old = session.complete({ ...copy, phase: 'review', elapsedMs: 500, reviewDraft: ' nota ' }, false, 999999);
  assert.equal(old.result, 'nota'); assert.equal(old.elapsedMs, 500);
});

test('remaining uses configured duration before starting and stays zero at completion', () => {
  assert.equal(session.remaining(null, 1, 1000), 60000);
  assert.equal(session.remaining(null, 1440, 1000), 86400000);
  const active = session.start({ minutes: 1 }, '', 'one', 1000);
  assert.equal(session.remaining(active, 45, 2000), 59000);
  assert.equal(session.remaining(active, 45, 999999), 0);
  assert.equal(session.remaining(session.pause(active, 2000), 45, 999999), 59000);
});
