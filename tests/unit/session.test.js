const {test} = require('node:test');
const assert = require('node:assert/strict');
const {characterize} = require('./legacy.cjs');
const legacy=characterize(['elapsed','endBlock']);
test('elapsed excludes pauses, clamps target and ignores backwards clock', () => {
  assert.equal(legacy.elapsed(1000),0);
  legacy.state.active={targetMs:60000,elapsedMs:10000,since:1000,phase:'running',longestBlockMs:0,blockBaseMs:10000,blockStartedAt:1000};
  assert.equal(legacy.elapsed(500),10000);
  assert.equal(legacy.elapsed(2000),11000);
  assert.equal(legacy.elapsed(999999),60000);
  legacy.endBlock(2000);
  assert.equal(legacy.state.active.longestBlockMs,1000);
  assert.equal(legacy.state.active.since,null);
  legacy.state.active.phase='paused';
  assert.equal(legacy.elapsed(999999),11000);
});
