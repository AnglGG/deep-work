const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  retargetPending,
  pendingSessions,
  eventSession
} = require('../../../web/calendar/calendar.js');

test('configuration retargets only pending writes whose original calendar disappeared', () => {
  const sessions = [
    { id: 'missing', calendarPending: true, calendarTarget: 'gone' },
    { id: 'kept', calendarPending: true, calendarTarget: 'local' },
    { id: 'saved', calendarTarget: 'gone' }
  ];
  const changed = sessions.map((session) => retargetPending(session, [{ id: 'local' }], 'local'));
  assert.equal(changed[0].calendarTarget, 'local');
  assert.equal(changed[1].calendarTarget, 'local');
  assert.equal(changed[2].calendarTarget, 'gone');
  assert.equal(sessions[0].calendarTarget, 'gone');
});

test('disabled calendar still restores pending undo writes and preserves event data', () => {
  const session = {
    id: 'restore',
    calendarPending: true,
    calendarRestore: true,
    objective: 'Write',
    startedAt: '2026-10-17T09:00:00.000Z',
    endedAt: '2026-10-17T09:12:00.000Z',
    elapsedMs: 720000,
    quality: 3,
    result: 'Done'
  };
  const sessions = [session, { id: 'wait', calendarPending: true }];
  assert.deepEqual(pendingSessions(sessions, false), [session]);
  assert.equal(pendingSessions(sessions, true).length, 2);
  const event = eventSession(session, 'local');
  assert.equal(event.calendarTarget, 'local');
  assert.equal(event.startedAt, session.startedAt);
  assert.equal(event.endedAt, session.endedAt);
  assert.equal(event.elapsedMs, 720000);
  assert.equal(session.calendarTarget, undefined);
  assert.equal(
    eventSession({ ...session, calendarTarget: 'original' }, 'local').calendarTarget,
    'original'
  );
});

test('a failed deletion does not block unrelated pending restores and requests stay serialized', async () => {
  const { createCalendarClient } = require('../../../web/calendar/calendar-client.js');
  const state = {
    settings: { calendarEnabled: false, calendarID: 'local' },
    calendarDeletions: [{ id: 'removed' }],
    sessions: [{ id: 'other', calendarPending: true, calendarRestore: true }]
  };
  const requests = [];
  const noop = () => {};
  const client = createCalendarClient({
    state: require('../../../web/state/access.js').createStateAccess(state).calendar,
    ledger: require('../../../web/calendar/calendar-ledger.js').createCalendarLedger(state),
    persist: noop,
    calendarNotice: noop,
    renderCalendar: noop,
    clearFailureNotice: noop,
    bridge: {
      has: () => true,
      post: (_, request) => {
        requests.push(request);
        queueMicrotask(() =>
          client.calendarResult({
            requestId: request.requestId,
            ...(request.action === 'delete'
              ? { error: 'try later' }
              : { event: { calendarID: 'local' } })
          })
        );
      }
    }
  });
  await client.syncCalendar();
  assert.deepEqual(
    requests.map((request) => request.action),
    ['delete', 'save']
  );
  assert.equal(requests[1].session.id, 'other');
  assert.equal(state.calendarDeletions.length, 1);
  assert.equal(state.sessions[0].calendarPending, false);
});


test('planned duration uses the remaining block and never silently clamps a day-long event', () => {
  const { plannedMinutes } = require('../../../web/calendar/calendar.js');
  const event = { eventID: 'one', calendarID: 'local', start: '2026-10-21T09:00:00.000Z', end: '2026-10-21T10:30:00.000Z' };
  assert.equal(plannedMinutes(event, Date.parse(event.start)), 90);
  assert.equal(plannedMinutes({ ...event, end: '2026-10-21T09:00:01.000Z' }, Date.parse(event.start)), 1);
  for (const bad of [null, {}, { ...event, end: event.start }, { ...event, end: 'invalid' }, { ...event, end: '2026-10-23T09:00:00.000Z' }])
    assert.equal(plannedMinutes(bad, Date.parse(event.start)), null);
  assert.equal(retargetPending({ plannedEvent: event, calendarPending: true, calendarTarget: 'gone' }, [], 'new').calendarTarget, 'gone');
});

const { eventKind, eventWorkKind, setEventOverride, plannedMinutes, calendarContext, eventKey } = require('../../../web/calendar/calendar.js');
const now = Date.parse('2026-10-21T16:00:00Z');
const block = { eventID:'one', calendarID:'work', externalID:'series', title:'Escribir', isOwn:true,
  start:new Date(now-15*60000).toISOString(), end:new Date(now+45*60000).toISOString() };
test('calendar classification respects precedence, exclusions and video calls', () => {
  assert.equal(eventKind(block), 'focus');
  assert.equal(eventKind({...block,isOwn:false}), 'meeting');
  for (const url of ['https://meet.google.com/abc', 'https://us02.zoom.us/j/1', 'https://teams.microsoft.com/l/meetup'])
    for (const field of ['location','notes','url']) assert.equal(eventKind({...block,[field]:url}), 'meeting');
  assert.equal(eventKind({...block,hasOtherAttendees:true}), 'meeting');
  assert.equal(eventKind({...block,eventType:'focusTime',hasOtherAttendees:true}), 'focus');
  for (const calendarTitle of ['Foco','Focus',' foco ']) assert.equal(eventKind({...block,calendarTitle,hasOtherAttendees:true}), 'focus');
  for (const title of ['🎯 Trabajo','Trabajo 🎯 profundo','Trabajo 🎯'])
    assert.equal(eventKind({...block,title,hasOtherAttendees:true}), 'focus');
  for (const excluded of [{allDay:true},{status:'cancelled'},{declined:true},{responseStatus:'declined'}])
    assert.equal(eventKind({...block,...excluded},setEventOverride({},block,'focus')),null);
});
test('manual overrides persist within a series and isolate homonymous series', () => {
  const overrides=JSON.parse(JSON.stringify(setEventOverride({},block,'shallow')));
  assert.equal(eventWorkKind({...block,eventID:'next',start:'2026-10-22T16:00:00Z'},overrides),'shallow');
  assert.equal(eventWorkKind({...block,externalID:'other'},overrides),'deep');
  assert.equal(eventWorkKind({...block,eventID:'other',externalID:undefined},overrides),'deep');
  const anonymous={title:'Escribir',calendarID:'work',isOwn:true};
  assert.equal(eventWorkKind(anonymous,setEventOverride({},anonymous,'shallow')),'shallow');
  assert.equal(eventWorkKind({...block,seriesID:'other'},overrides),'deep');
  assert.equal(eventWorkKind({...block,title:'Different'},overrides),'shallow');
  assert.equal(eventWorkKind({...block,calendarID:'other'},overrides),'deep');
});
test('remaining duration and focus window use now or future start', () => {
  assert.equal(plannedMinutes(block,now),45);
  assert.equal(plannedMinutes({...block,start:new Date(now+5*60000).toISOString()},now),40);
  assert.equal(plannedMinutes(block,now+45*60000),null);
  assert.equal(calendarContext([block],{now}).button,'Empezar bloque');
  const later={...block,start:new Date(now+11*60000).toISOString()};
  assert.equal(calendarContext([later],{now}).focus,null);
  assert.equal(calendarContext([block],{now,dismissed:new Set([eventKey(block)])}).button,'Empezar');
});
test('meeting warning appears only for overlap and preserves a five minute margin', () => {
  const meeting={...block,hasOtherAttendees:true,start:new Date(now+45*60000).toISOString(),end:new Date(now+60*60000).toISOString()};
  assert.equal(calendarContext([meeting],{now,minutes:45}).meeting,null);
  const result=calendarContext([meeting],{now,minutes:50});
  assert.equal(result.startsIn,45);assert.equal(result.adjustMinutes,40);assert.equal(result.button,'Empezar');
  assert.equal(calendarContext([meeting],{now:now+30000,minutes:50}).adjustMinutes,39);
  assert.equal(calendarContext([meeting,block],{now,minutes:90}).meeting,null); // starts exactly at focus end
  assert.equal(calendarContext([meeting,{...block,end:new Date(now+60*60000).toISOString()}],{now,minutes:25}).meeting,meeting);
  assert.equal(calendarContext([meeting],{now:now+30000,minutes:50}).startsIn,44);
  assert.equal(calendarContext([],{now}).button,'Empezar');
  assert.equal(calendarContext([{...meeting,start:new Date(now+4*60000).toISOString()}],{now}).adjustMinutes,null);
});

test('series classification is independent of derived focus and supports hiding without deletion', () => {
  const overrides = setEventOverride({}, block, 'shallow');
  assert.equal(eventKind(block, overrides), 'focus');
  assert.equal(eventWorkKind({...block,isOwn:false}, overrides), 'shallow');
  assert.equal(eventKind(block, setEventOverride(overrides, block, 'hidden')), null);
});

test('hiding a series removes its start offer but still protects its occupied time', () => {
  const next = {...block, eventID:'next', externalID:'next', start:new Date(now+20*60000).toISOString(), end:new Date(now+40*60000).toISOString()};
  const result = calendarContext([next], {now, minutes:50, overrides:setEventOverride({},next,'hidden')});
  assert.equal(result.focus, null); assert.equal(result.meeting, next); assert.equal(result.adjustMinutes, 15);
});
