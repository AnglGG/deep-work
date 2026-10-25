const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createSessionActions } = require('../../../web/session/session-actions.js');
function fixture() {
  let now = 10000, sequence = 0, save = () => true, undo, note;
  const calls = [];
  const state = { settings: { minutes: 1, pauseSound: true }, sessions: [], active: null, calendarDeletions: [] };
  const actions = createSessionActions({ state, clock: () => now, identify: () => 'id-' + ++sequence,
    storage: { save: () => { calls.push('persist'); return save(); } },
    sound: { prepareSession() {}, play: () => calls.push('play'), pause: forced => calls.push(['pause', forced]), finish: () => calls.push('stop') },
    presentation: { notify: text => calls.push(['notice', text]), started() {}, resumed() {},
      finished: (record, restore, update) => { calls.push('confirmed'); undo = restore; note = update; },
      clearObjective() {}, clearCompletion() {}, continued: () => calls.push('continued') },
    calendar: { sync: () => calls.push('calendar') }, onChange: () => calls.push('render') });
  return { state, calls, actions, at: value => now = value, save: fn => save = fn,
    undo: () => undo(), note: value => note(value) };
}
test('pause preserves identity and effective time; forced stops and manual sound intention survive resume', () => {
  const f = fixture(); f.actions.start('  Write  '); const active = f.state.active;
  f.at(12000); f.actions.pause('sleep');
  assert.equal(f.state.active, active); assert.equal(active.elapsedMs, 2000);
  assert.ok(f.calls.some(call => Array.isArray(call) && call[0] === 'pause' && call[1] === true));
  active.audioPaused = true; f.calls.length = 0; f.at(20000); f.actions.resume();
  assert.ok(!f.calls.includes('play')); f.at(23000); f.actions.pause('close');
  assert.equal(active.elapsedMs, 5000); assert.equal(active.objective, 'Write');
});
test('manual and natural finish persist once by ID and never fabricate quality or interruptions', async () => {
  for (const natural of [false, true]) {
    const f = fixture(); f.actions.start(''); f.at(natural ? 70000 : 13000);
    if (natural) { f.actions.tick(); await Promise.resolve(); } else await f.actions.finish();
    await f.actions.finish(); f.actions.tick();
    assert.equal(f.state.active, null); assert.equal(f.state.sessions.length, 1);
    assert.equal(f.state.sessions[0].elapsedMs, natural ? 60000 : 3000);
    assert.equal(f.state.sessions[0].startedAt, '1970-01-01T00:00:10.000Z');
    assert.ok(!('quality' in f.state.sessions[0])); assert.ok(!('interruptions' in f.state.sessions[0]));
    assert.equal(f.calls.filter(call => call === 'confirmed').length, 1);
  }
});
test('confirmation and calendar wait for the write acknowledgement; repeated finish cannot duplicate', async () => {
  const f = fixture(); f.actions.start(''); let acknowledge;
  f.save(() => new Promise(resolve => acknowledge = resolve));
  const pending = f.actions.finish();
  const renders = f.calls.filter(call => call === 'render').length;
  f.actions.refresh();
  assert.equal(f.calls.filter(call => call === 'render').length, renders, 'no intermediate ready status before acknowledgement');
  await f.actions.finish(); f.actions.start('another'); f.actions.tick();
  assert.ok(!f.calls.includes('confirmed')); assert.ok(!f.calls.includes('calendar'));
  acknowledge(true); await pending;
  assert.equal(f.state.sessions.length, 1); assert.ok(f.calls.indexOf('confirmed') < f.calls.indexOf('calendar'));
});
test('write failure is visible and recovers paused elapsed and note for a retry', async () => {
  const f = fixture(); f.actions.start(''); f.state.active.reviewDraft = 'Borrador'; f.at(14000);
  f.save(() => false); assert.equal(await f.actions.finish(), false);
  assert.equal(f.state.active.phase, 'paused'); assert.equal(f.state.active.elapsedMs, 4000);
  assert.equal(f.state.active.reviewDraft, 'Borrador'); assert.equal(f.state.sessions.length, 0);
  assert.ok(!f.calls.includes('confirmed')); assert.ok(f.calls.at(-1)[1].includes('No se ha podido guardar'));
  f.save(() => true); await f.actions.finish(); assert.equal(f.state.sessions[0].result, 'Borrador');
});
test('recover old review once by ID, preserving legacy metadata and draft', async () => {
  for (const alreadySaved of [false, true]) {
    const f = fixture(); const old = { id: 'old', phase: 'review', elapsedMs: 12345, targetMs: 60000,
      reviewDraft: 'Nota antigua', quality: 2, interruptions: 4, startedAt: '2026-10-01T10:00:00Z' };
    f.state.active = old;
    if (alreadySaved) f.state.sessions.push({ ...old, endedAt: '2026-10-01T11:00:00Z', result: 'guardada' });
    await f.actions.recover(); await f.actions.recover();
    assert.equal(f.state.sessions.length, 1); assert.equal(f.state.active, null);
    assert.equal(f.state.sessions[0].elapsedMs, 12345); assert.equal(f.state.sessions[0].interruptions, 4);
    assert.equal(f.state.sessions[0].result, alreadySaved ? 'guardada' : 'Nota antigua');
  }
});
test('Undo restores paused time and note without deleting calendar segments', async () => {
  const f = fixture(); f.state.settings.calendarEnabled = true;
  f.actions.start('Write'); f.at(12000); await f.actions.finish();
  await f.note('Mi nota'); const saved = f.state.sessions[0];
  saved.calendarEvent = { eventID: 'event', calendarID: 'google' }; saved.calendarPending = false;
  assert.equal(await f.undo(), true);
  assert.equal(f.state.active.id, saved.id); assert.equal(f.state.active.phase, 'paused');
  assert.equal(f.state.active.elapsedMs, 2000); assert.equal(f.state.active.reviewDraft, 'Mi nota');
  assert.equal(f.state.sessions.length, 0); assert.equal(f.state.calendarDeletions.length, 0);
  assert.equal(f.state.active.calendarEvent.eventID, 'event');
  f.at(20000); f.actions.resume(); f.at(25000);
  await f.actions.finish(); assert.equal(f.state.sessions.length, 1); assert.equal(f.state.sessions[0].id, saved.id);
  assert.equal(f.state.sessions[0].elapsedMs, 7000);
  assert.equal(f.state.sessions[0].endedAt, '1970-01-01T00:00:25.000Z');
});
test('tick uses supplied time, strict 15-second checkpoint and keeps active identity', async () => {
  const f = fixture(); f.actions.start(''); const active = f.state.active;
  f.actions.tick(25000); assert.equal(active.elapsedMs, 0);
  f.actions.tick(25001); assert.equal(active.elapsedMs, 15001); assert.equal(f.state.active, active);
  f.actions.tick(70000); await Promise.resolve(); assert.equal(f.state.sessions[0].elapsedMs, 60000);
});
test('short work and repeated long blocks preserve the chosen duration', async () => {
  const f = fixture(); f.state.settings.minutes = 60;
  for (const at of [11000, 4000000, 8000000]) {
    f.actions.start(''); f.at(at); await f.actions.finish(); assert.equal(f.state.settings.minutes, 60);
  }
});

test('failed Undo and note writes preserve the saved record and calendar queue for retry', async () => {
  for (const throws of [false, true]) {
    const f = fixture(); f.actions.start('Write'); f.at(12000); await f.actions.finish();
    const record = f.state.sessions[0];
    record.calendarEvent = { eventID: 'event', calendarID: 'google' };
    record.result = 'Original';
    f.save(() => { if (throws) throw Error('disk'); return false; });
    assert.equal(await f.undo(), false);
    assert.equal(f.state.active, null); assert.equal(f.state.sessions[0], record);
    assert.deepEqual(f.state.calendarDeletions, []);
    const beforeNote = structuredClone(record);
    assert.equal(await f.note('Changed'), false);
    assert.deepEqual(record, beforeNote);
    f.save(() => true);
    assert.equal(await f.note('Saved'), true);
    assert.equal(await f.undo(), true);
    assert.equal(f.state.active.reviewDraft, 'Saved');
  }
});

test('stopwatch uses elapsed timestamps, pauses, resumes and saves real work with Calendar and Undo', async () => {
  const f = fixture(); f.state.settings.mode = 'stopwatch'; f.state.settings.calendarEnabled = true;
  f.actions.start('Sin límite'); f.at(100000); f.actions.pause();
  f.at(900000); assert.equal(f.actions.elapsed(), 90000);
  f.actions.resume(); f.at(930000); await f.actions.finish();
  assert.equal(f.state.sessions[0].elapsedMs, 120000);
  assert.equal(f.state.sessions[0].mode, 'stopwatch');
  assert.equal(f.state.sessions[0].calendarPending, true);
  assert.ok(f.calls.includes('calendar'));
  await f.undo(); assert.equal(f.state.active.mode, 'stopwatch');
  assert.equal(f.state.active.elapsedMs, 120000); assert.equal(f.state.active.phase, 'paused');
});
test('stopwatch finishes once at twelve effective hours even when the next tick arrives late', async () => {
  const f = fixture(); f.state.settings.mode = 'stopwatch'; f.actions.start('');
  f.at(43275000); f.actions.tick(); await Promise.resolve();
  assert.equal(f.state.active, null); assert.equal(f.state.sessions.length, 1);
  assert.equal(f.state.sessions[0].elapsedMs, 43200000);
  assert.equal(f.state.sessions[0].endedAt, '1970-01-01T12:00:10.000Z');
  f.actions.tick(); await f.actions.finish(); assert.equal(f.state.sessions.length, 1);
});
test('a sub-second stopwatch follows the same saving rule as the timer', async () => {
  const f = fixture(); f.state.settings.mode = 'stopwatch'; f.actions.start('');
  f.at(10123); await f.actions.finish(); assert.equal(f.state.sessions[0].elapsedMs, 123);
});

test('pausing a stopwatch at its safety boundary completes it instead of leaving it active', async () => {
  const f = fixture(); f.state.settings.mode = 'stopwatch'; f.actions.start('');
  f.at(43225000); await f.actions.pause('sleep');
  assert.equal(f.state.active, null); assert.equal(f.state.sessions[0].elapsedMs, 43200000);
  assert.equal(f.state.sessions[0].endedAt, '1970-01-01T12:00:10.000Z');
});

test('linked focus starts with remaining duration without overwriting free preferences', () => {
  const f=fixture(); f.at(Date.parse('2026-10-21T16:00:00Z'));
  f.state.settings.minutes=50;f.state.settings.mode='stopwatch';
  const plan={eventID:'focus',calendarID:'work',title:'Escribir',start:'2026-10-21T15:45:00Z',end:'2026-10-21T16:40:00Z'};
  f.actions.start(plan.title,{ plannedEvent: plan, minutes: 40 });
  assert.equal(f.state.active.targetMs,40*60000);
  assert.equal(f.state.active.mode,'timer');
  assert.equal(f.state.settings.minutes,50);assert.equal(f.state.settings.mode,'stopwatch');
  plan.title='Changed';assert.equal(f.state.active.plannedEvent.title,'Escribir');
});

 test('custom duration preserves the calendar link and the original plan', () => {
  const f=fixture(); f.at(Date.parse('2026-10-21T16:00:00Z'));
  const plan={eventID:'focus',calendarID:'work',title:'Escribir',start:'2026-10-21T15:45:00Z',end:'2026-10-21T16:40:00Z'};
  f.actions.start(plan.title,{ plannedEvent: plan, minutes: 25 });
  assert.equal(f.state.active.targetMs,25*60000);
  assert.deepEqual(f.state.active.plannedEvent,plan);
 });

test('kind preference drives new work, stays locked while active and calendar focus starts deep', async () => {
  const f = fixture();
  assert.equal(f.actions.setKind('shallow'), true);
  assert.equal(f.actions.setKind('unknown'), false);
  f.actions.start('Correo');
  assert.equal(f.state.active.kind, 'shallow');
  assert.equal(f.actions.setKind('deep'), false);
  f.at(12000); await f.actions.finish();
  assert.equal(f.state.sessions[0].kind, 'shallow');
  f.actions.start('Foco', { plannedEvent: { eventID: 'event', calendarID: 'calendar' }, minutes: 25 });
  assert.equal(f.state.active.kind, 'deep');
  assert.equal(f.state.settings.kind, 'shallow');
});

test('live writes follow opening, sleep/close and resume without blocking time; note marks only last segment', async () => {
  const f = fixture(); f.state.settings.calendarEnabled = true;
  f.actions.start('Tramos'); assert.ok(f.calls.includes('calendar'));
  assert.equal(f.state.active.segments[0].calendarPending, true);
  f.at(12000); f.actions.pause('sleep');
  assert.equal(f.state.active.segments[0].end, '1970-01-01T00:00:12.000Z');
  f.at(80000); f.actions.resume(); f.at(85000); f.actions.pause('close');
  assert.equal(f.state.active.segments.length, 2);
  assert.equal(f.state.active.segments.reduce((sum, seg) => sum + seg.elapsedMs, 0), 7000);
  await f.actions.finish();
  const record = f.state.sessions[0];
  record.segments.forEach((seg, i) => { seg.calendarEvent = { eventID: String(i) }; seg.calendarPending = false; });
  record.calendarPending = false;
  await f.note('Resultado');
  assert.deepEqual(record.segments.map(seg => seg.calendarPending), [false, true]);
  await f.undo(); f.actions.resume();
  assert.equal(f.state.active.segments.length, 3);
  assert.equal(f.state.calendarDeletions.length, 0);
});

test('disabling calendar during work retains a pending real close for reenabling', async () => {
  const f = fixture(); f.state.settings.calendarEnabled = true; f.actions.start('');
  f.state.active.segments[0].calendarEvent = { eventID: 'live' };
  f.state.active.segments[0].calendarPending = false; f.state.active.calendarPending = false;
  f.state.settings.calendarEnabled = false; f.calls.length = 0; f.at(14000); f.actions.pause();
  assert.equal(f.state.active.segments[0].calendarPending, true);
  assert.ok(!f.calls.includes('calendar'));
  await f.actions.finish();
  assert.equal(f.state.sessions[0].calendarPending, true);
});
