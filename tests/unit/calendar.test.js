const {test} = require('node:test');
const assert = require('node:assert/strict');
const {retargetPending,pendingSessions,eventSession} = require('../../web/calendar/calendar.js');

test('configuration retargets only pending writes whose original calendar disappeared', () => {
  const sessions=[{id:'missing',calendarPending:true,calendarTarget:'gone'},{id:'kept',calendarPending:true,calendarTarget:'local'},{id:'saved',calendarTarget:'gone'}];
  const changed=sessions.map(session=>retargetPending(session,[{id:'local'}],'local'));
  assert.equal(changed[0].calendarTarget,'local');
  assert.equal(changed[1].calendarTarget,'local');
  assert.equal(changed[2].calendarTarget,'gone');
  assert.equal(sessions[0].calendarTarget,'gone');
});

test('disabled calendar still restores pending undo writes and preserves event data', () => {
  const session={id:'restore',calendarPending:true,calendarRestore:true,objective:'Write',startedAt:'2026-10-17T09:00:00.000Z',endedAt:'2026-10-17T09:12:00.000Z',elapsedMs:720000,quality:3,result:'Done'};
  const sessions=[session,{id:'wait',calendarPending:true}];
  assert.deepEqual(pendingSessions(sessions,false),[session]);
  assert.equal(pendingSessions(sessions,true).length,2);
  const event=eventSession(session,'local');
  assert.equal(event.calendarTarget,'local');
  assert.equal(event.startedAt,session.startedAt);
  assert.equal(event.endedAt,session.endedAt);
  assert.equal(event.elapsedMs,720000);
  assert.equal(session.calendarTarget,undefined);
  assert.equal(eventSession({...session,calendarTarget:'original'},'local').calendarTarget,'original');
});
