const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createSessionPreparation } = require('../../web/calendar/session-preparation.js');

function fixture() {
  const settings = { calendarID: 'work', minutes: 50, mode: 'timer' };
  const event = { eventID: 'focus', calendarID: 'work', isOwn: true, title: 'Escribir',
    start: '2026-10-21T15:45:00Z', end: '2026-10-21T16:40:00Z' };
  let upcoming = { status: 'ready', events: [event] }, active = false, refresh = async () => {};
  const preparation = createSessionPreparation({ getSettings: () => settings, getUpcoming: () => upcoming,
    refreshUpcoming: () => refresh(), isActive: () => active,
    clock: () => Date.parse('2026-10-21T16:00:00Z') });
  return { preparation, settings, event, refresh: fn => refresh = fn,
    events: value => upcoming = value, active: value => active = value };
}

test('preparation normalizes plan duration and preserves a detached free duration', async () => {
  const f = fixture();
  assert.equal(f.preparation.durationMinutes(), 40);
  assert.deepEqual(await f.preparation.requestStart(), { plannedEvent: f.event, minutes: 40, kind: 'deep' });
  f.preparation.detachDuration();
  assert.equal(f.preparation.durationMinutes(), null);
  assert.equal((await f.preparation.requestStart()).minutes, 50);
  f.settings.mode = 'stopwatch';
  assert.equal((await f.preparation.requestStart()).minutes, 40);
});

test('refresh rejects changed, missing or unavailable plans, and cannot start over an active session', async () => {
  for (const change of ['changed', 'missing', 'error', 'active']) {
    const f = fixture();
    f.refresh(async () => {
      if (change === 'changed') f.event.title = 'Editado externamente';
      if (change === 'missing') f.events({ status: 'ready', events: [] });
      if (change === 'error') f.events({ status: 'error', events: [f.event] });
      if (change === 'active') f.active(true);
    });
    const result = await f.preparation.requestStart();
    if (change === 'active') assert.equal(result, null);
    else assert.match(result.error, /ha cambiado/);
  }
});

test('objective preparation restores free text on dismiss but preserves user edits', async () => {
  for (const edited of [false, true]) {
    const f = fixture();
    assert.equal(f.preparation.objective('Mi tarea libre'), 'Escribir');
    f.preparation.dismiss();
    assert.equal(f.preparation.objective(edited ? 'Mi edición' : 'Escribir'), edited ? 'Mi edición' : 'Mi tarea libre');
    // Free start must remain synchronous: immediate Pause/Finish uses this contract.
    assert.deepEqual(f.preparation.requestStart(), {});
  }
});

test('start data is detached from later provider mutations', async () => {
  const f = fixture();
  const result = await f.preparation.requestStart();
  f.event.title = 'Otro título';
  assert.equal(result.plannedEvent.title, 'Escribir');
});


test('default preparation clock follows temporal transitions without reloading controls', () => {
  const originalNow = Date.now;
  const base = Date.parse('2026-10-21T16:00:00Z');
  const settings = { calendarID: 'work', minutes: 50, mode: 'stopwatch' };
  const event = { eventID: 'temporal', calendarID: 'work', title: 'Foco', isOwn: true,
    start: new Date(base + 11*60000).toISOString(), end: new Date(base + 40*60000).toISOString() };
  try {
    Date.now = () => base;
    const preparation = createSessionPreparation({ getSettings: () => settings,
      getUpcoming: () => ({status: 'ready', events: [event]}), isActive: () => false });
    assert.equal(preparation.context().focus, null);
    Date.now = () => base + 2*60000;
    assert.equal(preparation.context().focus, event);
    assert.equal(preparation.durationMinutes(), null);
    Date.now = () => base + 41*60000;
    assert.equal(preparation.context().focus, null);
  } finally { Date.now = originalNow; }
});

 test('preparation considers all visible calendars while respecting explicit exclusions', () => {
  const now = Date.now(), settings = { calendarID: 'write', calendarVisibleIDs: ['read'], minutes: 50 };
  const event = {calendarID: 'read', eventID: 'one', title: 'Visible', isOwn: true,
    start: new Date(now - 60000).toISOString(), end: new Date(now + 600000).toISOString()};
  const preparation = createSessionPreparation({getSettings: () => settings,
    getUpcoming: () => ({events: [event]}), isActive: () => false, clock: () => now});
  assert.equal(preparation.context().focus, event);
  settings.calendarVisibleIDs = [];
  assert.equal(preparation.context().focus, null);
});

test('live writes removing the planned occurrence preserve preparation layout throughout the active session', () => {
  const f = fixture(); const context = f.preparation.context();
  f.active(true); f.events({ status: 'ready', events: [] });
  assert.equal(f.preparation.context(), context);
  f.active(false); assert.equal(f.preparation.context().focus, null);
});

test('agenda can start a later visible meeting with its series kind after revalidation', async () => {
  const f = fixture();
  const later = { ...f.event, eventID: 'later', externalID: 'series', isOwn: false,
    start: '2026-10-22T08:00:00Z', end: '2026-10-22T08:30:00Z' };
  f.settings.calendarOverrides = { 'work:series:series': 'shallow' };
  f.events({status:'ready',events:[f.event,later]});
  const request = await f.preparation.startEvent(later);
  assert.equal(request.plannedEvent.eventID, 'later'); assert.equal(request.kind, 'shallow'); assert.equal(request.minutes, 30);
  f.active(true); assert.equal(f.preparation.startEvent(later), null);
});
