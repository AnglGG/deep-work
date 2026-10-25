const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createCalendarClient } = require('../../../web/calendar/calendar-client.js');
const { createCalendarLedger } = require('../../../web/calendar/calendar-ledger.js');
const { createSessionActions } = require('../../../web/session/session-actions.js');
const { createStateAccess } = require('../../../web/state/access.js');
const settle = () => new Promise(resolve => setImmediate(resolve));

function fixture(responder = () => ({})) {
  let now = Date.parse('2026-10-24T09:00:00Z'), cause = 'startup', writes = 0;
  const requests = [], renders = [], saves = [];
  const state = { settings: { calendarEnabled: true, calendarID: 'work', calendarVisibleIDs: ['work'], minutes: 30 },
    sessions: [], active: null, calendarDeletions: [] };
  const persist = () => { saves.push(cause); return true; };
  const client = createCalendarClient({ state: createStateAccess(state).calendar, ledger: createCalendarLedger(state),
    persist, calendarNotice() {}, clearFailureNotice() {}, renderCalendar: () => renders.push(cause),
    bridge: { has: () => true, post(_, request) {
      requests.push({ cause, ...structuredClone(request) });
      if (request.action === 'saveSegment') writes++;
      queueMicrotask(() => client.calendarResult({ requestId: request.requestId,
        ...(request.action === 'configure' ? { calendarID: 'work', calendars: [{ id: 'work' }] }
          : request.action === 'saveSegment' ? { event: { calendarID: 'work', eventID: 'actual' } }
          : { events: [{ calendarID: 'work', eventID: 'plan', title: `Revision ${writes}` }] }),
        ...responder(request) }));
    } } });
  const session = createSessionActions({ state, clock: () => now, identify: () => 'session', storage: { save: persist },
    sound: { prepareSession() {}, play() {}, pause() {} }, presentation: { notify() {}, clearCompletion() {}, started() {} },
    calendar: { sync: () => client.syncCalendar() }, onChange() {} });
  return { state, client, session, requests, renders, saves,
    at: (ms, reason) => { now += ms; cause = reason; } };
}

test('five simulated idle minutes retain minute reads and external refresh without checkpoint calendar work', async t => {
  const f = fixture();
  for (let second = 1; second <= 300; second++) {
    f.at(1000, 'tick'); f.session.tick(); await settle();
    if (second % 60 === 0) { f.at(0, 'minute'); await f.client.refreshUpcoming(); }
    if (second === 150) { f.at(0, 'external'); f.client.calendarChanged({ reason: 'storeChanged' }); await settle(); }
  }
  const counts = { queries: f.requests.length, renders: f.renders.length, persists: f.saves.length };
  t.diagnostic(JSON.stringify(counts));
  assert.deepEqual(counts, { queries: 6, renders: 12, persists: 0 });
  assert.equal(f.requests.filter(r => r.cause === 'minute').length, 5);
  assert.equal(f.requests.filter(r => r.cause === 'external').length, 1);
  assert.equal(f.requests.filter(r => r.cause === 'tick').length, 0);
});

test('sync retains both preparation reads around ledger writes and retries', async t => {
  for (const fail of [false, true]) await t.test(fail ? 'failed save retries' : 'successful save', async t => {
    const f = fixture(request => fail && request.action === 'saveSegment' ? { error: 'offline' } : {});
    f.session.start('Fixture'); await settle();
    const counts = () => ({ queries: f.requests.filter(r => r.action === 'upcoming').length,
      writes: f.requests.filter(r => r.action === 'saveSegment').length, renders: f.renders.length, persists: f.saves.length });
    t.diagnostic(JSON.stringify({ fail, afterStart: counts() }));
    const afterStart = counts();
    assert.equal(f.requests.at(-1).action, 'upcoming', 'read follows successful or failed write');
    assert.equal(f.client.getUpcoming().events[0].title, 'Revision 1');
    assert.equal(f.state.active.calendarPending, fail);
    f.at(16000, 'checkpoint'); f.session.checkpoint(); await settle();
    t.diagnostic(JSON.stringify({ fail, afterCheckpoint: counts() }));
    assert.equal(afterStart.queries, 2, 'writes retain their existing preparation reads');
    assert.equal(counts().queries, fail ? 4 : 2);
    assert.equal(counts().writes, fail ? 2 : 1);
    assert.equal(f.state.active.elapsedMs, 16000);
  });
});

test('clean sync preserves independent requested ranges and configure permission errors recover', async () => {
  let denied = false;
  const f = fixture(request => denied && request.action === 'configure' ? { error: 'sin permiso' } : {});
  const agenda = { start: '2026-10-24T00:00:00Z', end: '2026-10-26T00:00:00Z' };
  const schedule = { start: '2026-10-19T00:00:00Z', end: '2026-10-26T00:00:00Z' };
  await f.client.readRange(agenda); await f.client.readSchedule(schedule);
  f.requests.length = 0;
  await f.client.syncCalendar();
  assert.deepEqual(f.requests.map(r => [r.action, r.start]), [
    ['configure', undefined], ['upcoming', undefined],
    ['upcoming', require('../../../web/calendar/calendar.js').agendaRange().start], ['upcoming', schedule.start]
  ]);
  assert.equal(f.requests.filter(r => r.action === 'upcoming' && !r.start).length, 1, 'clean sync reuses its successful preparation read');
  assert.equal(f.client.getAgenda().status, 'ready');
  assert.deepEqual(f.client.getSchedule().range, schedule);
  denied = true; f.requests.length = 0;
  await f.client.syncCalendar();
  assert.deepEqual(f.requests.map(r => r.action), ['configure', 'upcoming']);
  assert.match(f.client.getSyncStatus(), /sin permiso/);
  denied = false; await f.client.syncCalendar();
  assert.equal(f.client.getUpcoming().status, 'ready');
  f.state.settings.calendarEnabled = false; f.requests.length = 0;
  await f.client.syncCalendar();
  assert.equal(f.requests.length, 0);
});

test('clean sync avoids a second identical read but failed preparation reads still recover', async t => {
  const clean = fixture();
  await clean.client.syncCalendar();
  const counts = { queries: clean.requests.filter(r => r.action === 'upcoming').length,
    renders: clean.renders.length, persists: clean.saves.length };
  t.diagnostic(JSON.stringify({ cleanSync: counts }));
  assert.deepEqual(counts, { queries: 1, renders: 3, persists: 1 });
  let reads = 0;
  const failing = fixture(request => request.action === 'upcoming' && ++reads === 1 ? { error: 'offline' } : {});
  await failing.client.syncCalendar();
  assert.equal(reads, 2, 'failed configuration read keeps the final recovery attempt');
  assert.equal(failing.client.getUpcoming().status, 'ready');
});
