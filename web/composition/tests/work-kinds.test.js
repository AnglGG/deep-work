const { test } = require('node:test');
const assert = require('node:assert/strict');
const { workKind, workKinds } = require('../../../web/shared/work-kinds.js');
const { loadState } = require('../../../web/state/store.js');
const { createStateAccess } = require('../../../web/state/access.js');
const { start, complete } = require('../../../web/session/session.js');
const { totals } = require('../../../web/progress/progress.js');
const { objectiveTotals } = require('../../../web/progress/objective-totals.js');
const { createProgressActions } = require('../../../web/progress/progress-actions.js');
const now = new Date(2026, 9, 22, 0, 0, 1).getTime();
const record = (id, kind, ms, date = now) => ({ id, kind, objective: 'Trabajo', elapsedMs: ms, endedAt: new Date(date).toISOString() });

test('legacy kind is interpreted on read without rewriting records or changing version', () => {
  const legacy = { id: 'old', elapsedMs: 60000, endedAt: new Date(now).toISOString(), unknown: 42 };
  const state = loadState({ version: 1, settings: {}, sessions: [legacy], active: null }, () => null);
  assert.equal(state.settings.kind, 'deep');
  assert.equal(workKind(legacy.kind).id, 'deep');
  assert.equal(workKind('invalid').id, 'deep');
  assert.equal(totals(state.sessions, 0, now).byKind.deep.total, 60000);
  assert.equal(Object.hasOwn(legacy, 'kind'), false);
  assert.equal(JSON.parse(JSON.stringify(state)).sessions[0].unknown, 42);
  assert.equal(state.version, 1);
  state.settings.kind = 'shallow';
  assert.equal(loadState(null, () => JSON.stringify(state)).settings.kind, 'shallow');
  assert.deepEqual(workKinds.map(k => k.id), ['deep', 'shallow']);
});

test('session start and completion preserve kind, with legacy active defaulting to deep', () => {
  const active = start({ minutes: 25, kind: 'shallow' }, '', 'new', now);
  assert.equal(active.kind, 'shallow');
  assert.equal(complete(active, false, now + 60000).kind, 'shallow');
  delete active.kind;
  assert.equal(complete(active, false, now + 60000).kind, 'deep');
});

test('per-kind daily totals use local end date at midnight and active kind today', () => {
  const sessions = [record('old', undefined, 60000, now - 2000), record('deep', 'deep', 120000), record('light', 'shallow', 180000)];
  const week = totals(sessions, 30000, now, 'shallow');
  assert.equal(week.byKind.deep.amounts[5], 60000);
  assert.equal(week.byKind.deep.amounts[6], 120000);
  assert.equal(week.byKind.shallow.amounts[6], 210000);
  assert.equal(week.total, 390000);
  assert.equal(week.amounts[6], 330000);
  assert.deepEqual(objectiveTotals(sessions, 'today', now).rows[0].byKind, { deep: 120000, shallow: 180000 });
  assert.equal(totals([], 0, now).total, 0);
});

test('saved kind correction persists, updates aggregates and rolls back failed writes including absent legacy kind', async () => {
  const legacy = record('old', undefined, 60000); delete legacy.kind;
  const state = loadState({ version: 1, settings: {}, sessions: [legacy], active: null }, () => null);
  let saved = true, stored, renders = 0;
  const actions = createProgressActions({ state: createStateAccess(state).progress,
    persist: () => { stored = JSON.stringify(state); return saved; }, render: () => renders++, notify() {}, elapsed: () => 0, clock: () => now });
  assert.equal(await actions.changeKind('old', 'bad'), false);
  assert.equal(await actions.changeKind('missing', 'shallow'), false);
  assert.equal(await actions.changeKind('old', 'shallow'), true);
  assert.equal(JSON.parse(stored).sessions[0].kind, 'shallow');
  assert.equal(actions.totals().byKind.deep.total, 0);
  assert.equal(actions.totals().byKind.shallow.total, 60000);
  saved = false;
  assert.equal(await actions.changeKind('old', 'deep'), false);
  assert.equal(state.sessions[0].kind, 'shallow');
  delete legacy.kind;
  assert.equal(await actions.changeKind('old', 'shallow'), false);
  assert.equal(Object.hasOwn(legacy, 'kind'), false);
  assert.equal(renders, 3);
});
