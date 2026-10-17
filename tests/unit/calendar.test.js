const {test} = require('node:test');
const assert = require('node:assert/strict');
const {characterize} = require('./legacy.cjs');

test('configuration retargets only pending writes whose original calendar disappeared', async () => {
  const legacy=characterize(['configureCalendar']);
  legacy.state.sessions=[{id:'missing',calendarPending:true,calendarTarget:'gone'},{id:'kept',calendarPending:true,calendarTarget:'local'},{id:'saved',calendarTarget:'gone'}];
  Object.assign(legacy,{calendarRequest:async()=>({calendars:[{id:'local'}],calendarID:'local'}),persist(){},renderCalendar(){},calendarNotice(){}});
  assert.equal(await legacy.configureCalendar(),true);
  assert.equal(legacy.state.sessions[0].calendarTarget,'local');
  assert.equal(legacy.state.sessions[1].calendarTarget,'local');
  assert.equal(legacy.state.sessions[2].calendarTarget,'gone');
});

test('disabled calendar still restores pending undo writes and preserves event data', async () => {
  const legacy=characterize(['syncCalendar']);
  const session={id:'restore',calendarPending:true,calendarRestore:true,objective:'Write',startedAt:'2026-10-17T09:00:00.000Z',endedAt:'2026-10-17T09:12:00.000Z',elapsedMs:720000,quality:3,result:'Done'};
  legacy.state.settings.calendarID='local';
  legacy.state.sessions=[session,{id:'wait',calendarPending:true}];
  legacy.state.calendarDeletions=[];
  const requests=[];
  Object.assign(legacy,{calendarSyncing:false,calendarAgain:false,calendarRequest:async(action,payload)=>{requests.push({action,payload:structuredClone(payload)});return {event:{calendarID:'local'}};},persist(){},calendarNotice(){},$:()=>null});
  await legacy.syncCalendar();
  assert.equal(requests.length,1);
  assert.equal(requests[0].payload.session.calendarTarget,'local');
  assert.equal(requests[0].payload.session.startedAt,session.startedAt);
  assert.equal(requests[0].payload.session.elapsedMs,720000);
  assert.equal(session.calendarPending,false);
  assert.equal(session.calendarRestore,undefined);
});
