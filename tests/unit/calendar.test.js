const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  retargetPending,
  pendingSessions,
  eventSession
} = require('../../web/calendar/calendar.js');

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
  const { createCalendarClient } = require('../../web/calendar/calendar-client.js');
  const state = {
    settings: { calendarEnabled: false, calendarID: 'local' },
    calendarDeletions: [{ id: 'removed' }],
    sessions: [{ id: 'other', calendarPending: true, calendarRestore: true }]
  };
  const requests = [];
  const noop = () => {};
  const client = createCalendarClient({
    state,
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
