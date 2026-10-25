const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createDayPlanning, planKey } = require('../../../web/calendar/planning.js');
const { createStateAccess } = require('../../../web/state/access.js');
const { createCalendarLedger } = require('../../../web/calendar/calendar-ledger.js');
const event = { eventID:'plan', externalID:'external', calendarID:'work', title:'Acceso', start:'2026-10-24T09:00:00Z', end:'2026-10-24T10:00:00Z' };
const range = {start:'2026-10-24T00:00:00Z',end:'2026-10-25T00:00:00Z'};
function fixture() {
  const state = {settings:{calendarID:'work'},sessions:[],active:null,calendarDeletions:[]};
  let save = () => true;
  const access = createStateAccess(state);
  const planning = createDayPlanning({state:access.calendar,getRecords:()=>access.view.sessions,getActive:()=>access.view.active,
    persist:()=>save(),changed(){},clock:()=>Date.parse(event.end)});
  return {state,planning,save:fn=>save=fn};
}
test('priorities and explicit results persist through the calendar port without fabricating session time', async()=>{
  const f=fixture(); await f.planning.update(event,{priority:true,expectation:'Terminar acceso'});
  assert.equal(f.planning.entries([event],range)[0].outcome,null);
  await f.planning.update(event,{outcome:'complete'}); await f.planning.update(event,{outcome:'complete'});
  assert.equal(f.planning.entries([event],range)[0].outcome,'complete');
  assert.equal(f.planning.entries([event],range)[0].elapsedMs,0);
  assert.equal(f.state.sessions.length,0);
  await f.planning.update(event,{outcome:'partial'});
  assert.equal(f.planning.entries([event],range)[0].outcome,'partial');
  assert.equal(f.state.settings.calendarPlans[planKey(event)].expectation,'Terminar acceso');
  assert.ok((await f.planning.update(event,{outcome:'nonsense'})).error);
});
test('failed writes roll back and concurrent updates cannot erase a pending result',async()=>{
  const f=fixture();await f.planning.update(event,{priority:true});const before=JSON.stringify(f.state.settings.calendarPlans);
  let acknowledge;f.save(()=>new Promise(resolve=>acknowledge=resolve));
  const pending=f.planning.update(event,{outcome:'complete'});
  assert.equal(f.planning.entries([event],range)[0].outcome,null,'never announce completion before acknowledgement');
  assert.ok((await f.planning.update(event,{outcome:'missed'})).error);
  acknowledge(false);assert.ok((await pending).error);assert.equal(JSON.stringify(f.state.settings.calendarPlans),before);
});
test('session snapshots recover the original plan and preserve totals when the calendar moves it',()=>{
  const f=fixture();f.state.sessions=[{id:'two',plannedEvent:{...event,start:'2026-10-24T09:05:00Z'},elapsedMs:5000},{id:'one',plannedEvent:event,elapsedMs:10000}];
  const rows=f.planning.entries([{...event,eventID:'new-local-id',start:'2026-10-24T11:00:00Z',end:'2026-10-24T12:00:00Z'}],range);
  assert.equal(rows.length,1);assert.equal(rows[0].event.start,event.start);
  assert.equal(rows[0].elapsedMs,15000);assert.equal(rows[0].changedExternally,true);assert.equal(rows[0].outcome,null);
  assert.equal(f.planning.entries([],range).length,1);
  f.state.active={id:'three',plannedEvent:{...event,start:'2026-10-24T09:15:00Z'},elapsedMs:0};
  assert.equal(f.planning.entries([],range)[0].event.start,event.start,'an active continuation cannot replace the first plan');
  f.state.settings.calendarVisibleIDs=[];assert.equal(f.planning.entries([],range).length,0);
});
test('recurring occurrences remain independent and future days never count in this range',async()=>{
  const f=fixture(), first={...event,recurrent:true,originalStart:event.start},next={...first,start:'2026-10-25T09:00:00Z',end:'2026-10-25T10:00:00Z',originalStart:'2026-10-25T09:00:00Z'};
  assert.notEqual(planKey(first),planKey(next));await f.planning.update(first,{outcome:'missed'});
  assert.equal(f.planning.entries([first,next],range).length,1);
  assert.equal(f.planning.entries([first,next],{start:'2026-10-25T00:00:00Z',end:'2026-10-26T00:00:00Z'})[0].outcome,null);
});
test('the existing separate-event path carries original plans without targeting the source occurrence',()=>{
  const f=fixture();f.state.sessions=[{id:'new',plannedEvent:event,calendarEvent:{separate:'true'},calendarTarget:'work',calendarPending:true,
    segments:[{start:event.start,end:event.end,elapsedMs:10000,calendarPending:true}]}];
  const payload=createCalendarLedger(f.state).pending(true)[0];
  assert.equal(payload.plannedEvent.eventID,'plan');assert.deepEqual(payload.calendarEvent,{separate:'true'});
  assert.equal(payload.calendarEvent.eventID,undefined);
});
