const { test } = require('node:test');
const assert = require('node:assert/strict');
const { visibleCalendarIDs, visibleEvents, calendarSyncText } = require('../../../web/calendar/calendar-selection.js');
const { createCalendarClient } = require('../../../web/calendar/calendar-client.js');
const { createStateAccess } = require('../../../web/state/access.js');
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
  assert.equal(f.client.getAgenda().events[0].eventID,require('../../../web/calendar/calendar.js').agendaRange().start);
  assert.equal(f.client.getSchedule().events[0].eventID,'2026-10-19T00:00:00Z');
});

test('in-flight segment write retains rename and effective-time changes, then persists the second intention',async()=>{
 const {createCalendarLedger}=require('../../../web/calendar/calendar-ledger.js');
 const {createSegmentActions}=require('../../../web/session/segment-actions.js');
 const {segmentEvents}=require('../../../web/calendar/schedule.js');
 for(const change of ['rename','trim','effective-time','summary-time']){
  const start='2026-10-23T08:00:00.000Z',end='2026-10-23T09:00:00.000Z';
  const segment={start,end,elapsedMs:1800000,calendarPending:true};
  const record={id:'flight',objective:'Before',kind:'deep',phase:'finished',startedAt:start,endedAt:end,elapsedMs:1800000,segments:[segment]};
  const state={settings:{calendarEnabled:true,calendarID:'write'},sessions:[record],active:null,calendarDeletions:[]};
  const ledger=createCalendarLedger(state),writes=[];let release,first;
  const arrived=new Promise(resolve=>first=resolve);
  const client=createCalendarClient({state:createStateAccess(state).calendar,ledger,persist:()=>true,calendarNotice:()=>{},renderCalendar:()=>{},clearFailureNotice:()=>{},bridge:{has:()=>true,post(channel,request){
   const reply=result=>client.calendarResult({requestId:request.requestId,...result});
   if(request.action==='saveSegment'){
    writes.push(structuredClone(request.session));
    const result={event:{eventID:'saved',calendarID:'write',writtenStart:start,writtenEnd:end}};
    if(writes.length===1){release=()=>reply(result);first();}else queueMicrotask(()=>reply(result));
   }else queueMicrotask(()=>reply(request.action==='configure'?{calendars:[{id:'write'}],calendarID:'write'}:{events:[]}));
  }}});
  const syncing=client.syncCalendar();await arrived;
  if(change==='rename'||change==='trim'){
   const actions=createSegmentActions({state,persist:()=>true,sync:()=>{void client.syncCalendar()},changed:()=>{}});
   assert.equal((await actions.edit(segmentEvents(state)[0],{title:change==='rename'?'After':'Before',start,end:change==='trim'?'2026-10-23T08:10:00.000Z':end})).error,undefined);
  }else{
   if(change==='effective-time'){segment.elapsedMs=600000;record.elapsedMs=600000;}
   else record.elapsedMs=2400000;
   segment.calendarPending=true;client.syncCalendar();
  }
  release();await syncing;
  assert.equal(writes.length,2,change);
  assert.equal(writes[1].objective,record.objective);assert.equal(writes[1].elapsedMs,segment.elapsedMs);
  assert.equal(writes[1].sessionElapsedMs,record.elapsedMs);assert.equal(segment.calendarPending,false);
  assert.equal(ledger.pending(true).length,0);
 }
});
