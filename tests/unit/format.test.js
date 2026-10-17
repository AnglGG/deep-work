const { test } = require('node:test');
const assert = require('node:assert/strict');
const { clockText, hm, recordFormat } = require('../../web/shared/format.js');
test('clock rounds up and clamps negatives, including custom duration extremes', () => {
  for (const [input, expected] of [
    [-1, '00:00'],
    [0, '00:00'],
    [1, '00:01'],
    [60000, '01:00'],
    [86400000, '1440:00']
  ])
    assert.equal(clockText(input), expected);
});
test('history rounds seconds but floors minutes and pads the remaining minutes', () => {
  for (const [input, expected] of [
    [-1, 'menos de 1 s'],
    [0, 'menos de 1 s'],
    [499, 'menos de 1 s'],
    [999, 'menos de 1 s'],
    [1000, '1 s'],
    [59499, '59 s'],
    [59999, '60 s'],
    [60000, '1 min'],
    [3600000, '1 h'],
    [3660000, '1 h 01']
  ])
    assert.equal(recordFormat(input), expected);
  assert.equal(hm(3599999), '59 min');
});
