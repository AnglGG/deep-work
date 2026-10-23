const { test } = require('node:test');
const assert = require('node:assert/strict');
const { scheduleRange, scheduleEvents, segmentEvents, readOnlyReason } = require('../../web/calendar/schedule.js');
const { createSegmentActions } = require('../../web/session/segment-actions.js');
const { createScheduleController } = require('../../web/calendar/schedule-controller.js');
const { createCalendarLedger } = require('../../web/calendar/calendar-ledger.js');
const iso = n => new Date(Date.UTC(2026,9,23,8,n)).toISOString();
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
 const {conflictOccurrence}=require('../../web/calendar/calendar-selection.js');
 const events=[{eventID:'shared',occurrenceKey:'first',start:iso(0)},{eventID:'shared',occurrenceKey:'second',start:iso(1440)}];
 assert.equal(conflictOccurrence(events,{reference:{eventID:'shared'},occurrenceKey:'second'}),events[1]);
 assert.equal(conflictOccurrence(events,{reference:{eventID:'shared'},occurrenceKey:'deleted'}),undefined);
 assert.equal(conflictOccurrence(events,{reference:{eventID:'shared',writtenStart:iso(1440)}}),events[1]);
 assert.equal(conflictOccurrence(events,{reference:{eventID:'shared',writtenStart:iso(2880)}}),undefined);
});
