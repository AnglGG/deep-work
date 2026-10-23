const { test } = require('node:test');
const assert = require('node:assert/strict');
const { visibleCalendarIDs, visibleEvents, calendarSyncText } = require('../../web/calendar/calendar-selection.js');
const { createCalendarClient } = require('../../web/calendar/calendar-client.js');
const { createStateAccess } = require('../../web/state/access.js');
function fixture(settings = {}, responder = () => ({})) {
  const state = { settings: { calendarEnabled: true, calendarID: 'write', ...settings } };
  const requests = [], renders = [];
  const client = createCalendarClient({state: createStateAccess(state).calendar,
    ledger: {retarget() {}, needsStartup: () => false}, persist() {}, calendarNotice() {}, clearFailureNotice() {},
    renderCalendar: () => renders.push(client.getUpcoming()), bridge: {has: () => true, post(channel, request) {
      requests.push(request);
      queueMicrotask(() => client.calendarResult({requestId: request.requestId,
        ...(request.action === 'configure' ? {calendars: [{id: 'write'}, {id: 'other'}, {id: 'read', writable: 'false'}], calendarID: 'write'} : {events: []}),
        ...responder(request)}));
    }} });
  return {state, client, requests, renders};
}
const settle = () => new Promise(resolve => setImmediate(resolve));
test('visibility migrates legacy settings without changing write destination or explicit empty choices', async () => {
  const f = fixture(); await f.client.configureCalendar();
  assert.equal(f.state.settings.calendarID, 'write');
  assert.deepEqual(f.state.settings.calendarVisibleIDs, ['write']);
  assert.deepEqual(f.requests.at(-1).calendarVisibleIDs, ['write']);
  assert.equal(f.requests.at(-1).refreshSources, true);
  const empty = fixture({calendarVisibleIDs: []}); await empty.client.configureCalendar();
  assert.deepEqual(empty.state.settings.calendarVisibleIDs, []);
});
test('visibility supports readable calendars and stays independent of write destination', async () => {
  const f = fixture(); await f.client.configureCalendar();
  f.client.selectVisibleCalendar('read', true); await settle();
  assert.deepEqual(f.requests.at(-1).calendarVisibleIDs, ['write', 'read']);
  f.client.selectCalendar('read'); await settle();
  assert.equal(f.state.settings.calendarID, 'write');
  f.client.selectCalendar('other'); await settle();
  assert.deepEqual(f.state.settings.calendarVisibleIDs, ['write', 'read']);
  f.client.selectVisibleCalendar('write', false); f.client.selectVisibleCalendar('read', false); await settle();
  assert.deepEqual(f.requests.at(-1).calendarVisibleIDs, []);
  assert.equal(f.state.settings.calendarID, 'other');
  assert.deepEqual(visibleCalendarIDs({calendarVisibleIDs: ['a', 'a', null, 4, '']}), ['a']);
  assert.deepEqual(visibleEvents([{calendarID: 'a'}, {calendarID: 'b'}], {calendarVisibleIDs: ['b']}), [{calendarID: 'b'}]);
});
test('changed notices refetch without source loops; foreground requests sources and disconnected stays lazy', async () => {
  const f = fixture();
  f.client.calendarChanged({reason: 'storeChanged'}); await settle();
  assert.equal(f.requests.at(-1).refreshSources, false);
  f.client.calendarChanged({reason: 'foreground'}); await settle();
  assert.equal(f.requests.at(-1).refreshSources, true);
  const count = f.requests.length;
  f.client.calendarChanged({reason: 'bad'}); f.state.settings.calendarEnabled = false;
  f.client.calendarChanged({reason: 'foreground'}); await settle();
  assert.equal(f.requests.length, count);
});
test('range is transported unchanged and loading retains events; errors keep the last successful sync time', async () => {
  let fail = false;
  const event = {calendarID: 'write', eventID: 'one'};
  const f = fixture({}, () => fail ? {error: 'offline'} : {events: [event]});
  await f.client.refreshUpcoming();
  const last = f.client.getUpcoming().updatedAt;
  fail = true;
  await f.client.refreshUpcoming({start: '2026-10-23T00:00:00Z', end: '2026-10-24T00:00:00Z'});
  assert.equal(f.requests.at(-1).start, '2026-10-23T00:00:00Z');
  assert.equal(f.requests.at(-1).end, '2026-10-24T00:00:00Z');
  assert.deepEqual(f.renders.at(-2).events, [event]);
  assert.equal(f.renders.at(-2).status, 'loading');
  assert.equal(f.client.getUpcoming().updatedAt, last);
  assert.match(calendarSyncText(f.client.getUpcoming()), /offline/);
  assert.equal(calendarSyncText({status: 'ready', updatedAt: 0}, 120000), 'Actualizado hace 2 min');
});

test('range query has independent events, status and revision from upcoming preparation', async () => {
  const f = fixture({}, request => ({events:[{eventID: request.start ? 'agenda' : 'preparation'}]}));
  await f.client.refreshUpcoming();
  await f.client.readRange({start:'2026-10-23T00:00:00Z',end:'2026-10-25T00:00:00Z'});
  assert.equal(f.client.getUpcoming().events[0].eventID, 'preparation');
  assert.equal(f.client.getAgenda().events[0].eventID, 'agenda');
  await f.client.refreshUpcoming();
  assert.equal(f.client.getAgenda().events[0].eventID, 'agenda');
});

test('tab range never replaces agenda or preparation, including after store change', async () => {
  const f = fixture({}, request => ({events:[{eventID: request.start || 'preparation'}]}));
  await f.client.refreshUpcoming();
  await f.client.readRange({start:'2026-10-23T00:00:00Z',end:'2026-10-25T00:00:00Z'});
  await f.client.readSchedule({start:'2026-10-19T00:00:00Z',end:'2026-10-26T00:00:00Z'});
  f.client.calendarChanged({reason:'storeChanged'}); await settle();
  assert.equal(f.client.getUpcoming().events[0].eventID,'preparation');
  assert.equal(f.client.getAgenda().events[0].eventID,require('../../web/calendar/calendar.js').agendaRange().start);
  assert.equal(f.client.getSchedule().events[0].eventID,'2026-10-19T00:00:00Z');
});
