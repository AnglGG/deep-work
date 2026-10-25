const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../../../web/calendar/tests/scenarios/upcoming.js'), 'utf8');
const helpers = source.slice(0, source.indexOf('async function refresh('));
const setup = source.slice(source.indexOf('  const linked='), source.indexOf("  $('finish').click();await idle();\n  check('External plan"));

test('Failure injection waits for delayed creation and acknowledged segment reference', async () => {
  const linked = { id: 'actual-5', calendarPending: true, segments: [{ calendarPending: true }] };
  let polls = 0;
  const injections = [], checks = [];
  const context = {
    document: { getElementById: () => ({ textContent: 'pending' }) },
    deepWork: {
      state: { active: linked },
      calendarRequest: async (action, extra) => {
        if (action === 'fixture') {
          assert.ok(polls >= 4, 'must observe creation, event and acknowledgement before injection');
          injections.push(extra.values);
          return {};
        }
        polls++;
        // Count alone, then event presence alone, must not release the precondition.
        if (polls === 1) return { creates: 4, events: {} };
        if (polls === 2) return { creates: 5, events: {} };
        const saved = { calendarID: 'google', notes: 'En curso' };
        if (polls >= 4) {
          linked.calendarPending = linked.segments[0].calendarPending = false;
          linked.calendarEvent = linked.segments[0].calendarEvent = {
            eventID: 'local-actual-5', calendarID: 'google', separate: 'true'
          };
        }
        return { creates: 5, events: { 'actual-5': saved } };
      }
    },
    setTimeout: resolve => { resolve(); },
    event: { notes: 'Original' },
  };
  await vm.runInNewContext(`(async()=>{${helpers}\n${setup}\nreturn checks;})()`, context).then(result => checks.push(...result));
  assert.ok(checks.some(check => check.passed && check.name.includes('before failure injection')));
  assert.equal(injections[0].plannedEvents['plan-1'].notes, 'Cambio externo');
  assert.equal(injections[1].failSave, true);
});

test('Async polling evaluates false results and times out explicitly', async () => {
  let polls = 0, clock = 0;
  const context = {
    document: { getElementById: () => ({ textContent: 'pending' }) },
    Date: { now: () => clock },
    setTimeout: resolve => { clock += 50; resolve(); },
    predicate: async () => { polls++; return false; },
  };
  await assert.rejects(vm.runInNewContext(`(async()=>{${helpers}\nawait until(predicate,100);})()`, context), /Timeout:/);
  assert.ok(polls >= 2, 'a Promise resolving false cannot satisfy the wait');
  assert.ok(clock <= 150, 'the explicit deadline bounds the wait');
});
