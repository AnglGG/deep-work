const { test } = require('node:test');
const assert = require('node:assert/strict');
const { scheduleRange, scheduleEvents, segmentEvents, readOnlyReason, selectedInterval } = require('../../../web/calendar/schedule.js');
const { createSegmentActions } = require('../../../web/session/segment-actions.js');
const { createScheduleController } = require('../../../web/calendar/schedule-controller.js');
const { createCalendarLedger } = require('../../../web/calendar/calendar-ledger.js');
const iso = n => new Date(Date.UTC(2026,9,23,8,n)).toISOString();
test('selection shows the same interval in either drag direction and snaps to five minutes', () => {
  const day=new Date(2026,9,24);
  const forward=selectedInterval(day,600,690),backward=selectedInterval(day,690,600);
  assert.deepEqual(backward,forward);
  assert.equal(new Date(forward.start).getHours(),10);assert.equal(new Date(forward.end).getHours(),11);
  assert.equal(new Date(forward.end).getMinutes(),30);
  assert.equal(Date.parse(forward.end)-Date.parse(forward.start),5400000);
  assert.equal(Date.parse(selectedInterval(day,602,602).end)-Date.parse(selectedInterval(day,602,602).start),300000);
});
test('a click creates a thirty-minute draft and midnight bounds never create a negative interval', () => {
  const day=new Date(2026,9,24),click=selectedInterval(day,600),late=selectedInterval(day,1440);
  assert.equal(Date.parse(click.end)-Date.parse(click.start),1800000);
  assert.equal(new Date(late.start).getHours(),23);assert.equal(new Date(late.start).getMinutes(),55);
  assert.equal(new Date(late.end).getDate(),25);assert.equal(Date.parse(late.end)-Date.parse(late.start),300000);
  assert.equal(selectedInterval(day,NaN),null);assert.equal(selectedInterval(day,600,Infinity),null);
});
function fixture() {
 const segment = {start:iso(0),end:iso(40),elapsedMs:1800000,calendarEvent:{eventID:'own',calendarID:'write'},calendarPending:false};
 const record = {id:'s',objective:'Essay',kind:'deep',phase:'finished',startedAt:segment.start,endedAt:segment.end,elapsedMs:segment.elapsedMs,segments:[segment]};
 const state = {settings:{calendarEnabled:true,calendarID:'write'},sessions:[record],active:null,calendarDeletions:[]};
 const actions = createSegmentActions({state,persist:()=>true,sync:()=>{},changed:()=>{}});
 return {state,record,segment,actions,event:()=>segmentEvents(state)[0]};
}
test('calendar range uses local day boundaries and week starts Monday, including DST',()=>{
 const range=scheduleRange(new Date(2026,9,25,12),'week');
 assert.equal(new Date(range.start).getDay(),1);assert.equal(new Date(range.start).getHours(),0);
 assert.equal(new Date(range.end).getDay(),1);assert.equal(new Date(range.end).getDate(),26);
});
test('session interval extension never invents effective minutes; shrink and undo restore them',async()=>{
 const f=fixture(); let result=await f.actions.edit(f.event(),{title:'Essay',start:iso(0),end:iso(60)});
 assert.equal(f.record.elapsedMs,1800000);assert.equal(f.segment.elapsedMs,1800000);
 result=await f.actions.edit(f.event(),{title:'Essay',start:iso(0),end:iso(10)});
 assert.equal(f.record.elapsedMs,600000);assert.equal(f.segment.elapsedMs,600000);
 assert.deepEqual(await f.actions.undo(result.undo),{});assert.equal(f.record.elapsedMs,1800000);
});
test('deleted segment preserves marker index and queues only that interval; undo restores',async()=>{
 const f=fixture();f.record.segments.push({start:iso(60),end:iso(80),elapsedMs:600000,calendarEvent:{eventID:'two'}});f.record.elapsedMs+=600000;
 const result=await f.actions.edit(f.event(),null,true);
 assert.equal(f.record.segments.length,2);assert.equal(f.record.elapsedMs,600000);assert.equal(segmentEvents(f.state)[0].segmentIndex,1);
 const ledger=createCalendarLedger(f.state);assert.equal(ledger.deletions().length,1);
 ledger.deleted(ledger.deletions()[0]);assert.equal(f.segment.calendarPending,false);
 await f.actions.undo(result.undo);assert.equal(f.record.elapsedMs,2400000);assert.equal(segmentEvents(f.state).length,2);
});
test('open segments, stale edits and overlapping intervals cannot be edited',async()=>{
 const f=fixture(),old=f.event();f.segment.end=null;
 assert.match((await f.actions.edit(old,{title:'x',start:iso(0),end:iso(5)})).error,/curso/);
 f.segment.end=iso(40);f.record.objective='changed';assert.match((await f.actions.edit(old,{title:'x',start:iso(0),end:iso(5)})).error,/conflicto/);
 f.record.segments.push({start:iso(60),end:iso(80),elapsedMs:600000});
 assert.match((await f.actions.edit(f.event(),{title:'x',start:iso(55),end:iso(70)})).error,/solaparse/);
});
test('schedule merges owned intervals once, keeps hidden and read-only occurrences',()=>{
 const f=fixture();f.state.settings.calendarOverrides={'write:series:hidden':'hidden'};
 const events=scheduleEvents({events:[{eventID:'own',calendarID:'write'},{eventID:'hidden',calendarID:'write',start:iso(0),end:iso(60),hasOtherAttendees:true}]},f.state);
 assert.equal(events.length,2);assert.equal(events.find(e=>e.eventID==='hidden').kind,'hidden');
});
test('conflict resolution explicitly rereads and applies against the new version; undo uses its receipt',async()=>{
 const event={occurrenceKey:'e',version:'v1',ownedWithoutGuests:true};let current=event, requests=[],fail=true;
 const client={readSchedule:async()=>{},getSchedule:()=>({events:[current]}),getDestination:()=> 'write',refreshUpcoming:async()=>{},calendarRequest:async(action,payload)=>{
 requests.push({action,...payload});return fail ? {error:'conflicto: changed'} : {undoToken:'u'};
 }};
 const controller=createScheduleController({client,changed:()=>{}});
 await controller.mutate(event,{title:'x'});assert.ok(controller.snapshot().conflict);
 current={...event,version:'v2'};fail=false;await controller.resolveConflict(false);
 assert.equal(requests.at(-1).expectedVersion,'v2');await controller.undoLast();assert.equal(requests.at(-1).undoToken,'u');
});

test('failed persistence rolls back interval, objective, effective time and pending flags',async()=>{
 const f=fixture(),before=structuredClone(f.record);let saves=0;
 const actions=createSegmentActions({state:f.state,persist:()=>{saves++;return false},sync:()=>{throw Error('must not sync')},changed:()=>{}});
 assert.ok((await actions.edit(f.event(),{title:'Renamed',start:iso(0),end:iso(10)})).error);
 assert.deepEqual(f.record,before);assert.equal(saves,1);
});

test('deletion conflicts resolve on the tombstone rather than the still-owned removed segment',async()=>{
 const f=fixture();await f.actions.edit(f.event(),null,true);
 const ledger=createCalendarLedger(f.state), deletion=ledger.deletions()[0];
 ledger.conflicted(deletion,'conflicto: external');
 assert.equal(f.segment.calendarConflict,undefined);assert.equal(ledger.deletions().length,0);
 const entry=ledger.conflictEntries()[0];assert.equal(entry.deleting,true);
 assert.equal(ledger.resolveConflict(entry,{eventID:'own',calendarID:'write',start:iso(0),end:iso(40),title:'External'},true),true);
 assert.equal(f.state.calendarDeletions.length,0);assert.equal(f.segment.removed,true);
});

test('resolving a separate invited-source segment preserves its separate write contract',()=>{
 const f=fixture();f.segment.calendarEvent.separate='true';f.segment.calendarConflict='conflicto: changed';
 f.record.plannedEvent={eventID:'invited',title:'Invited',start:iso(0),end:iso(60)};
 const plan=structuredClone(f.record.plannedEvent),ledger=createCalendarLedger(f.state);
 assert.equal(ledger.resolveConflict(ledger.conflictEntries()[0],{eventID:'own',calendarID:'write',start:iso(0),end:iso(40),title:'External'},false),true);
 assert.equal(f.segment.calendarEvent.separate,'true');assert.deepEqual(f.record.plannedEvent,plan);
});

test('owned segment inherits current calendar guest restrictions rather than displaying editing handles',()=>{
 const f=fixture();const event=scheduleEvents({events:[{eventID:'own',calendarID:'write',ownedWithoutGuests:false,hasOtherAttendees:true}]},f.state)[0];
 assert.equal(event.segment,true);assert.match(readOnlyReason(event),/invitados/);
});
test('conflict resolution identifies the occurrence in a recurring series and rejects ambiguity',()=>{
 const {conflictOccurrence}=require('../../../web/calendar/calendar-selection.js');
 const events=[{eventID:'shared',occurrenceKey:'first',start:iso(0)},{eventID:'shared',occurrenceKey:'second',start:iso(1440)}];
 assert.equal(conflictOccurrence(events,{reference:{eventID:'shared'},occurrenceKey:'second'}),events[1]);
 assert.equal(conflictOccurrence(events,{reference:{eventID:'shared'},occurrenceKey:'deleted'}),undefined);
 assert.equal(conflictOccurrence(events,{reference:{eventID:'shared',writtenStart:iso(1440)}}),events[1]);
 assert.equal(conflictOccurrence(events,{reference:{eventID:'shared',writtenStart:iso(2880)}}),undefined);
});

test('linked recurrence hides only its occurrence and inherits only its calendar permissions',()=>{
 const f=fixture();f.state.settings.calendarVisibleIDs=['write','other'];
 const first={eventID:'series',externalID:'shared',calendarID:'write',occurrenceKey:'first',start:iso(0),end:iso(40),ownedWithoutGuests:true};
 const second={...first,occurrenceKey:'second',start:iso(1440),end:iso(1480),ownedWithoutGuests:false,hasOtherAttendees:true};
 const other={...first,calendarID:'other',ownedWithoutGuests:false};
 f.segment.calendarEvent={eventID:'series',externalID:'shared',calendarID:'write',writtenStart:first.start,occurrenceKey:'first'};
 let events=scheduleEvents({events:[second,other,first]},f.state);
 assert.equal(events.length,3);
 assert.equal(events.filter(e=>!e.segment).length,2);
 assert.equal(events.find(e=>e.segment).ownedWithoutGuests,true);
 assert.ok(events.find(e=>e.occurrenceKey==='second'));
 assert.ok(events.find(e=>e.calendarID==='other'));
 delete f.segment.calendarEvent.occurrenceKey;
 events=scheduleEvents({events:[second,other,first]},f.state);
 assert.equal(events.length,3);assert.equal(events.find(e=>e.segment).ownedWithoutGuests,true);
 // Even a unique remaining sibling is not evidence that it represents the linked date.
 events=scheduleEvents({events:[second]},f.state);
 assert.equal(events.length,2);assert.equal(events.find(e=>e.segment).ownedWithoutGuests,true);
});

test('keep Calendar displays the accepted external interval/title without changing Session time',()=>{
 const f=fixture(),before=structuredClone(f.record),ledger=createCalendarLedger(f.state);
 f.segment.calendarConflict='conflicto: external';
 const external={eventID:'own',calendarID:'write',occurrenceKey:'own@original',originalStart:iso(0),title:'External accepted',start:iso(60),end:iso(120),ownedWithoutGuests:true};
 ledger.resolveConflict(ledger.conflictEntries()[0],external,true);
 for(const query of [{events:[external]},{events:[{...external,title:'Stale read',start:iso(0),end:iso(40)}]},{events:[]}]){
  const event=scheduleEvents(query,f.state).find(e=>e.segment);
  assert.equal(event.title,external.title);assert.equal(event.start,external.start);assert.equal(event.end,external.end);
 }
 assert.equal(f.segment.start,before.segments[0].start);assert.equal(f.segment.end,before.segments[0].end);
 assert.equal(f.record.objective,before.objective);assert.equal(f.record.elapsedMs,before.elapsedMs);
 assert.equal(f.segment.elapsedMs,before.segments[0].elapsedMs);
 f.segment.calendarPending=true;
 assert.equal(scheduleEvents({events:[external]},f.state).find(e=>e.segment).start,f.segment.start);
 const value=ledger.pending(true)[0];ledger.saved(value,{eventID:'own',calendarID:'write',writtenTitle:'Deep work · Essay',writtenStart:f.segment.start,writtenEnd:f.segment.end});
 assert.equal(scheduleEvents({events:[external]},f.state).find(e=>e.segment).title,f.record.objective);
});

test('unsupported recurrence writes never reach the bridge; individual and normal CRUD remain available',async()=>{
 const requests=[];
 const client={readSchedule:async()=>{},refreshUpcoming:async()=>{},getDestination:()=> 'write',calendarRequest:async(action,payload)=>{requests.push({action,payload});return {undoToken:'receipt'};}};
 const controller=createScheduleController({client,changed:()=>{}}), event={ownedWithoutGuests:true,recurrent:true};
 for(const options of [{scope:'futureEvents'},{deleting:true},{deleting:true,scope:'futureEvents'}]) {
  assert.match((await controller.mutate(event,{},options)).error,/Calendario de macOS/);
 }
 assert.equal(requests.length,0);assert.equal(controller.snapshot().canUndo,false);
 await controller.mutate(event,{title:'Only this'});
 await controller.mutate({...event,recurrent:false},null,{deleting:true});
 await controller.mutate(null,{title:'New'});await controller.undoLast();
 assert.deepEqual(requests.map(r=>r.action),['updateOccurrence','deleteOccurrence','createOccurrence','undoOccurrence']);
});

test('linked actual work stays beside a visible plan when its write destination is hidden', () => {
  const f=fixture();f.state.settings.calendarVisibleIDs=['read-only'];
  f.record.plannedEvent={eventID:'source',calendarID:'read-only',start:iso(0),end:iso(60)};
  const events=scheduleEvents({events:[]},f.state);
  assert.equal(events.length,1);assert.equal(events[0].sessionID,'s');
  f.state.settings.calendarVisibleIDs=[];assert.equal(scheduleEvents({events:[]},f.state).length,0);
});
