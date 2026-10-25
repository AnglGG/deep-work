const { test } = require('node:test');
const assert = require('node:assert/strict');
const session = require('../../../web/session/session.js');
const { loadState } = require('../../../web/state/store.js');
const { exportText } = require('../../../web/progress/progress.js');

test('effective work survives checkpoint, pause and restoration without counting the absence', () => {
  let active = session.start({ minutes: 37 }, 'Escribir', 'stable-id', 1000);
  active = session.pause(active, 61000);
  const restored = loadState({ version: 1, settings: { minutes: 37 }, sessions: [], active }, () => null);
  assert.equal(session.elapsed(restored.active, 9999999), 60000);
  active = session.resume(restored.active, 10000000);
  active = session.pause(active, 10030000);
  assert.equal(active.elapsedMs, 90000);
  assert.equal(active.id, 'stable-id');
  assert.equal(active.startedAt, '1970-01-01T00:00:01.000Z');
  assert.equal(active.targetMs, 37 * 60000);
  assert.equal(restored.settings.minutes, 37);
});

test('legacy export preserves interruptions, quality, notes and unknown fields without version migration', () => {
  const record = { id: 'old', elapsedMs: 42000, targetMs: 60000, interruptions: 4,
    quality: 2, result: 'Mi nota', longestBlockMs: 21000, customLegacy: { keep: true } };
  const restored = loadState({ version: 1, settings: { minutes: 37 }, sessions: [record], active: null }, () => null);
  assert.deepEqual(JSON.parse(exportText(restored.sessions, 0)).sessions, [record]);
  assert.equal(restored.version, 1);
});
