const { test } = require('node:test');
const assert = require('node:assert/strict');
const { objectiveTotals, objectiveDuration } = require('../../../web/progress/objective-totals.js');
const now = new Date(2026, 9, 22, 12).getTime();
const saved = (objective, elapsedMs, day = 22, hour = 10) => ({ objective, elapsedMs, endedAt: new Date(2026, 9, day, hour).toISOString() });

test('normalizes case and whitespace without merging distinct objectives or changing saved names', () => {
  const sessions = [saved('  Proyecto   ÁRBOL ', 60000), saved('proyecto árbol', 120000), saved('Proyecto árboles', 30000), saved('', 20000), saved(' \t ', 10000)];
  const before = structuredClone(sessions);
  const result = objectiveTotals(sessions, 'week', now);
  assert.deepEqual(result.rows.map(r => [r.name, r.elapsedMs]), [['Proyecto ÁRBOL', 180000], ['Proyecto árboles', 30000], ['Sin objetivo', 30000]]);
  assert.equal(result.total, 240000);
  assert.equal(result.rows[0].percent, 75);
  assert.deepEqual(sessions, before);
});

test('midnight uses end date, full elapsed duration and local inclusive calendar days', () => {
  const sessions = [saved('Before', 1000, 21, 23), saved('Midnight', 9000000, 22, 0), saved('Future', 1000, 23, 0), saved('Week edge', 2000, 16, 0), saved('Older', 4000, 15, 23), saved('Month edge', 8000, -7, 0)];
  assert.equal(objectiveTotals(sessions, 'today', now).total, 9000000);
  assert.equal(objectiveTotals(sessions, 'week', now).total, 9003000);
  assert.equal(objectiveTotals(sessions, 'month', now).total, 9015000);
});

test('deleted records disappear, calendar sessions retain recorded objective, empty is safe', () => {
  const sessions = [{ ...saved('Título al trabajar', 8100000), plannedEvent: { title: 'Título anterior' } }, saved('Borrada', 120000)];
  assert.equal(objectiveTotals(sessions, 'week', now).total, 8220000);
  assert.deepEqual(objectiveTotals(sessions.slice(0, 1), 'week', now).rows, [{ name: 'Título al trabajar', elapsedMs: 8100000, byKind: { deep: 8100000, shallow: 0 }, percent: 100 }]);
  assert.deepEqual(objectiveTotals([], 'week', now), { total: 0, rows: [] });
  assert.deepEqual(objectiveTotals([saved('Vieja', 60000, 1), saved('Mal', -1), { endedAt: 'invalid', elapsedMs: 1000 }], 'today', now), { total: 0, rows: [] });
  assert.equal(objectiveDuration(0), '0 min');
  assert.equal(objectiveDuration(8100000), '2 h 15 min');
  assert.equal(objectiveDuration(3600000), '1 h');
  assert.equal(objectiveDuration(30000), '30 s');
});

test('period preference defaults, validates and survives persisted state loading', () => {
  const { loadState } = require('../../../web/state/store.js');
  const { createStateAccess } = require('../../../web/state/access.js');
  const { createProgressActions } = require('../../../web/progress/progress-actions.js');
  const state = loadState(null, () => null);
  assert.equal(state.settings.objectivePeriod, 'week');
  let persisted;
  const actions = createProgressActions({ state: createStateAccess(state).progress, persist: () => { persisted = JSON.stringify(state); }, render: () => {} });
  actions.changeObjectivePeriod('month');
  assert.equal(loadState(null, () => persisted).settings.objectivePeriod, 'month');
  actions.changeObjectivePeriod('invalid');
  assert.equal(state.settings.objectivePeriod, 'month');
  state.settings.objectivePeriod = 'invalid';
  assert.equal(loadState(state, () => null).settings.objectivePeriod, 'week');
});
