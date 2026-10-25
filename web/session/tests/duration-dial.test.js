const { test } = require('node:test');
const assert = require('node:assert/strict');
const { dialMinutes, pointerAngle, beginDialDrag, moveDialDrag, wheelStep,
  keyboardMinutes, durationHaptic } = require('../../../web/session/duration-dial.js');

test('dial maps clockwise angles from twelve to five-minute steps with physical stops', () => {
  assert.equal(pointerAngle(0, -1), 0);
  assert.equal(pointerAngle(1, 0), 90);
  assert.equal(pointerAngle(0, 1), 180);
  assert.equal(pointerAngle(-1, 0), 270);
  for (const [angle, minutes] of [[0,5],[10,5],[14,5],[15,10],[50,25],[90,45],[120,60],[180,90],[359,180],[360,180],[720,360],[2880,1440],[3000,1440],[-20,5]])
    assert.equal(dialMinutes(angle), minutes);
});
test('continuous drag crosses zero without wrapping and reverses immediately at either stop', () => {
  let drag = beginDialDrag(350, 1435);
  drag = moveDialDrag(drag, 2);
  assert.equal(drag.position, 2880); assert.equal(dialMinutes(drag.position), 1440);
  drag = moveDialDrag(drag, 20);
  assert.equal(drag.position, 2880);
  drag = moveDialDrag(drag, 10);
  assert.equal(drag.position, 2870);
  drag = moveDialDrag(beginDialDrag(12, 5), 355);
  assert.equal(drag.position, 2);
  drag = moveDialDrag(drag, 5);
  assert.equal(drag.position, 12);
  assert.equal(beginDialDrag(0, 45).position, 90);
  assert.equal(beginDialDrag(0, 240).position, 480);
});
test('wheel accumulates small trackpad deltas and bounds large wheel events', () => {
  let remainder = 0;
  for (let i=0; i<3; i++) {
    const next = wheelStep(remainder, -10); remainder = next.remainder;
    assert.equal(next.step, 0);
  }
  assert.deepEqual(wheelStep(remainder, -10), {step:1,remainder:0});
  assert.deepEqual(wheelStep(0, 400), {step:-1,remainder:0});
  assert.deepEqual(wheelStep(0, -3, 1), {step:1,remainder:0});
  assert.deepEqual(wheelStep(0, -1, 2), {step:1,remainder:0});
  assert.equal(wheelStep(30, -20).step, 0);
});
test('keyboard supports four arrows fine adjustments stops and unrelated keys', () => {
  for (const key of ['ArrowUp','ArrowRight']) {
    assert.equal(keyboardMinutes(45,key),50); assert.equal(keyboardMinutes(45,key,true),46);
  }
  for (const key of ['ArrowDown','ArrowLeft']) {
    assert.equal(keyboardMinutes(45,key),40); assert.equal(keyboardMinutes(45,key,true),44);
  }
  assert.equal(keyboardMinutes(5,'ArrowDown'),1);
  assert.equal(keyboardMinutes(180,'ArrowUp'),185);
  assert.equal(keyboardMinutes(1440,'ArrowDown'),1435);
  assert.equal(keyboardMinutes(1,'ArrowDown'),1);
  assert.equal(keyboardMinutes(37,'Home'),5); assert.equal(keyboardMinutes(37,'End'),180);
  assert.equal(keyboardMinutes(37,'Enter'),null);
});
test('haptics mark changed five-minute steps and the four deliberate detents only', () => {
  for (const n of [25,45,60,90]) assert.equal(durationHaptic(n-5,n),'detent');
  assert.equal(durationHaptic(45,50),'step');
  assert.equal(durationHaptic(37,42),'step');
  assert.equal(durationHaptic(45,45),null);
  assert.equal(durationHaptic(45,46,true),null);
});

test('regrab starts at the presented angle, including exact durations beyond three hours', () => {
  const held = beginDialDrag(42, 110, 223.4);
  assert.equal(moveDialDrag(held, 42).position, 223.4);
  assert.equal(moveDialDrag(held, 40).position, 221.4);
  assert.equal(beginDialDrag(20, 1440).position, 2880);
});
