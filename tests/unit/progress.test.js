const { test } = require('node:test');
const assert = require('node:assert/strict');
const progress = require('../../web/progress/progress.js');
const state = { settings: { dailyGoalMin: 180 }, sessions: [], active: null };
const legacy = {
  state,
  dayKey: progress.dayKey,
  days: () => progress.days(Date.now()),
  totals: () => progress.totals(state.sessions, state.active?.elapsedMs || 0, Date.now()),
  suggestion: () => progress.suggestion(state.sessions),
  goalText: () => progress.goalText(state.settings)
};
test('calendar keys use local unpadded dates; week includes today and active elapsed', () => {
  assert.equal(legacy.dayKey(new Date(2026, 0, 2)), '2026-1-2');
  const dates = legacy.days();
  assert.equal(dates.length, 7);
  assert.equal(dates[0].getHours(), 0);
  state.sessions = [
    { endedAt: dates[0].toISOString(), elapsedMs: 60000 },
    { endedAt: dates[6].toISOString(), elapsedMs: 120000 },
    { endedAt: 'invalid', elapsedMs: 999 }
  ];
  state.active = { phase: 'paused', targetMs: 900000, elapsedMs: 30000 };
  assert.deepEqual(Array.from(legacy.totals().amounts), [60000, 0, 0, 0, 0, 0, 150000]);
  assert.equal(legacy.totals().total, 210000);
});
test('training steps up, down, preserves custom duration and chooses stable ties', () => {
  const session = (minutes, ratio = 1, quality = 3) => ({
    targetMs: minutes * 60000,
    elapsedMs: minutes * 60000 * ratio,
    quality
  });
  state.sessions = [];
  assert.equal(legacy.suggestion(), null);
  state.sessions = [session(45), session(45)];
  assert.equal(legacy.suggestion().minutes, 60);
  state.sessions = [session(60, 0.59)];
  assert.equal(legacy.suggestion().minutes, 45);
  state.sessions = [session(90, 1, 1)];
  assert.equal(legacy.suggestion().minutes, 60);
  state.sessions = [session(37, 1, 1)];
  assert.equal(legacy.suggestion().minutes, 37);
  state.sessions = [session(45, 0.6, 2)];
  assert.equal(legacy.suggestion().minutes, 45);
  state.settings.dailyGoalMin = 30;
  // rareza registrada: TECH-DEBT WEB-01, metas menores de una hora muestran 0 h.
  assert.equal(legacy.goalText(), '0 h 30');
});

test('midnight boundaries use each saved session end date, and active work belongs to today', () => {
  const now = new Date(2026, 9, 18, 0, 0, 1).getTime();
  const sessions = [
    { endedAt: new Date(2026, 9, 17, 23, 59, 59).toISOString(), elapsedMs: 60000 },
    { endedAt: new Date(2026, 9, 18, 0, 0, 0).toISOString(), elapsedMs: 120000 },
    { endedAt: new Date(2026, 9, 10, 23, 59, 59).toISOString(), elapsedMs: 999999 }
  ];
  const week = progress.totals(sessions, 180000, now);
  assert.equal(week.amounts[5], 60000);
  // rareza registrada: TECH-DEBT WEB-03, todo el tiempo activo se suma a hoy.
  assert.equal(week.amounts[6], 300000);
  assert.equal(week.total, 360000);
  assert.equal(week.keys[6], '2026-10-18');
});

test('weeks remain calendar days across DST and month/year boundaries', () => {
  for (const now of [
    new Date(2026, 2, 29, 12).getTime(),
    new Date(2026, 9, 25, 12).getTime(),
    new Date(2027, 0, 2, 12).getTime()
  ]) {
    const dates = progress.days(now);
    assert.equal(new Set(dates.map(progress.dayKey)).size, 7);
    assert.equal(progress.dayKey(dates[6]), progress.dayKey(new Date(now)));
    for (let index = 1; index < dates.length; index++) {
      const next = new Date(dates[index - 1]);
      next.setDate(next.getDate() + 1);
      assert.equal(progress.dayKey(next), progress.dayKey(dates[index]));
    }
  }
});

test('recent objectives are unique in history order, capped at eight; exports preserve data', () => {
  const sessions = [
    { objective: '' },
    ...Array.from({ length: 12 }, (_, index) => ({ objective: `Goal ${Math.floor(index / 2)}` })),
    ...Array.from({ length: 8 }, (_, index) => ({ objective: `Other ${index}` }))
  ];
  assert.deepEqual(progress.recentObjectives(sessions), [
    'Goal 0',
    'Goal 1',
    'Goal 2',
    'Goal 3',
    'Goal 4',
    'Goal 5',
    'Other 0',
    'Other 1'
  ]);
  assert.deepEqual(JSON.parse(progress.exportText(sessions, 0)), {
    version: 1,
    exportedAt: '1970-01-01T00:00:00.000Z',
    sessions
  });
});
