const { test } = require('node:test');
const assert = require('node:assert/strict');
const s = require('../../../web/session/session.js');
const { loadState } = require('../../../web/state/store.js');
const { createCalendarLedger } = require('../../../web/calendar/calendar-ledger.js');
const iso = n => new Date(n).toISOString();
const start = mode => s.start({ minutes: 20, mode }, 'Trabajo', 'session', 0);
function coherent(active, now) {
  const measured = active.segments.reduce((sum, seg) => sum + seg.elapsedMs, 0);
  assert.equal(measured, active.elapsedMs);
  assert.equal(s.elapsed(active, now), active.elapsedMs);
}
test('short pauses merge strictly below one minute, preserving effective time independently of wall time', () => {
  assert.equal(s.SHORT_PAUSE_MERGE_MS, 60000);
  let active = s.pause(start(), 10000);
  active = s.resume(active, 69999); active = s.pause(active, 79999);
  assert.equal(active.segments.length, 1); assert.equal(active.elapsedMs, 20000);
  assert.equal(active.segments[0].start, iso(0)); assert.equal(active.segments[0].end, iso(79999));
  coherent(active, 80000);
  active = s.resume(active, 139999); active = s.pause(active, 149999);
  assert.equal(active.segments.length, 2); coherent(active, 150000);
});
test('timer provisional ends use remaining effective time and stopwatch extends at most every five minutes', () => {
  let timer = s.resume(s.pause(start(), 10000), 80000);
  assert.equal(timer.segments.at(-1).provisionalEnd, iso(80000 + 1190000));
  let watch = start('stopwatch');
  assert.equal(watch.segments[0].provisionalEnd, iso(300000));
  assert.equal(s.extendSegment(watch, 299999), false);
  assert.equal(s.extendSegment(watch, 300000), true);
  assert.equal(s.extendSegment(watch, 300001), false);
  watch = s.pause(watch, 320000); coherent(watch, 320000);
  assert.equal(watch.segments[0].end, iso(320000));
});
test('checkpoint recovery closes both modes at persisted work, never counts crash downtime; old history unchanged', () => {
  for (const mode of ['timer', 'stopwatch']) {
    let active = start(mode); Object.assign(active, s.checkpoint(active, 15000));
    const old = { id: 'legacy', startedAt: iso(0), endedAt: iso(5000), elapsedMs: 2000 };
    const state = loadState({ settings: { calendarEnabled: true }, active, sessions: [old] }, () => null);
    assert.equal(state.active.phase, 'paused'); assert.equal(state.active.since, null);
    assert.equal(state.active.segments[0].end, iso(15000));
    assert.equal(state.active.segments[0].calendarPending, true);
    coherent(state.active, 999999); assert.equal(state.sessions[0], old); assert.ok(!old.segments);
  }
});
test('a delayed safety tick closes segment and effective duration at the cap', () => {
  for (const mode of ['timer', 'stopwatch']) {
    const active = start(mode), done = s.complete(active, true, active.targetMs + 999);
    assert.equal(done.segments[0].end, iso(active.targetMs)); coherent(done, active.targetMs + 999);
  }
});
function fixture(active = start()) {
  const state = { active, sessions: [], calendarDeletions: [] };
  return { state, ledger: createCalendarLedger(state) };
}
test('ledger preserves pending close when open acknowledgement arrives late and retries only the changed segment', () => {
  const f = fixture(); f.state.active.segments[0].calendarPending = true;
  const opening = f.ledger.pending(true)[0]; f.ledger.prepare(opening, 'write');
  f.state.active = s.pause(f.state.active, 10000);
  f.ledger.saved(opening, { eventID: 'one' });
  assert.equal(f.state.active.segments[0].calendarPending, true);
  const closing = f.ledger.pending(true)[0];
  assert.equal(closing.segmentOpen, false); assert.equal(closing.endedAt, iso(10000));
  f.ledger.saved(closing, { eventID: 'one' }); assert.equal(f.ledger.pending(true).length, 0);
  f.state.active = s.resume(f.state.active, 80000); f.state.active.segments[1].calendarPending = true;
  assert.deepEqual(f.ledger.pending(true).map(p => p.segmentIndex), [2]);
});
test('ledger deletes all segments, retries failures independently and restores after an in-flight deletion', () => {
  let active = s.pause(start(), 10000); active = s.resume(active, 80000);
  const record = s.complete(active, true, 90000);
  record.segments.forEach((seg, i) => { seg.calendarEvent = { eventID: String(i) }; seg.calendarPending = false; });
  const f = fixture(null); f.state.calendarDeletions.push(structuredClone(record));
  const deletions = f.ledger.deletions(); assert.equal(deletions.length, 2);
  f.ledger.deleted(deletions[0]); assert.equal(f.ledger.deletions().length, 1);
  f.state.sessions.push(structuredClone(record)); f.ledger.deleted(deletions[1]);
  assert.equal(f.state.calendarDeletions.length, 0);
  assert.equal(f.state.sessions[0].segments[1].calendarPending, true);
  assert.equal(f.ledger.pending(false).length, 1);
});
test('planned payload is used only for first segment and only the last carries the session summary', () => {
  let active = start(); active.plannedEvent = { eventID: 'plan' };
  active = s.resume(s.pause(active, 10000), 80000);
  const record = s.complete(active, true, 90000); record.result = 'Hecho';
  record.segments.forEach(seg => seg.calendarPending = true);
  const f = fixture(null); f.state.sessions.push(record);
  const [first, last] = f.ledger.pending(true);
  assert.equal(first.plannedEvent.eventID, 'plan'); assert.equal(first.result, undefined);
  assert.equal(last.plannedEvent, undefined); assert.equal(last.result, 'Hecho');
  assert.equal(last.sessionElapsedMs, 20000);
});

test('legacy Undo retains original marker and event reference without rewriting historical records', () => {
  const legacy = { id: 'old', phase: 'paused', targetMs: 60000, elapsedMs: 5000,
    startedAt: iso(0), endedAt: iso(8000), calendarEvent: { eventID: 'old-event' }, segmentBoundary: true };
  const resumed = s.resume(legacy, 10000);
  assert.equal(resumed.segments.length, 2);
  assert.equal(resumed.segments[0].legacyMarker, true);
  assert.equal(resumed.segments[0].calendarEvent.eventID, 'old-event');
  assert.ok(!legacy.segments);
  assert.equal(s.segmentsOf(legacy)[0].end, iso(8000));
});

test('ledger retains conflicts durably without retrying or claiming clean sync', () => {
  const f = fixture(); f.state.active.segments[0].calendarPending = true;
  const value = f.ledger.pending(true)[0];
  f.ledger.conflicted(value, 'conflicto: edición externa');
  assert.equal(f.ledger.pending(true).length, 0);
  assert.equal(f.ledger.conflicts().length, 1);
  assert.equal(f.ledger.isClean(), false);
  const restored = createCalendarLedger(JSON.parse(JSON.stringify(f.state)));
  assert.equal(restored.pending(true).length, 0);
  assert.equal(restored.conflicts().length, 1);
});
