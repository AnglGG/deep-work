const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

// Exercise the fixture's actual selection/date calculation without freezing the app clock.
const source = fs.readFileSync(path.join(__dirname, '../../../web/calendar/tests/scenarios/schedule-ui.js'), 'utf8');
const helper = source.slice(source.indexOf('function adjacentWeekDrag('), source.indexOf('\ntry {'));
const adjacentWeekDrag = vm.runInNewContext(`${helper}\nadjacentWeekDrag`, { Date });
process.env.TZ = 'Europe/Madrid';

function nodeAt(index) {
 const parentElement = { children: [] };
 parentElement.children = Array.from({ length: 7 }, (_, day) => ({
  parentElement, getBoundingClientRect: () => ({ left: 40 + day * 120, width: 120 })
 }));
 return { closest: () => parentElement.children[index] };
}

test('Sunday moves left to visible Saturday, preserving local time across autumn DST', () => {
 const result = adjacentWeekDrag(nodeAt(6), new Date(2026, 9, 25, 14, 30).toISOString());
 assert.equal(result.dx, -120);
 assert.equal(+result.expectedStart, +new Date(2026, 9, 24, 14, 30));
 assert.equal(+result.expectedStart - +new Date(2026, 9, 25, 14, 30), -25 * 3600000);
});

test('Interior Wednesday moves right to visible Thursday at the exact local time', () => {
 const result = adjacentWeekDrag(nodeAt(2), new Date(2026, 9, 21, 14, 30).toISOString());
 assert.equal(result.dx, 120);
 assert.equal(+result.expectedStart, +new Date(2026, 9, 22, 14, 30));
});

test('Sunday moves left across spring DST using the local date, not fixed hours', () => {
 const result = adjacentWeekDrag(nodeAt(6), new Date(2026, 2, 29, 14, 30).toISOString());
 assert.equal(result.dx, -120);
 assert.equal(+result.expectedStart, +new Date(2026, 2, 28, 14, 30));
 assert.equal(+result.expectedStart - +new Date(2026, 2, 29, 14, 30), -23 * 3600000);
});
