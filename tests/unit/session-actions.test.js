const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createSessionActions } = require('../../web/session/session-actions.js');

test('discard without an active session never reads the review DOM or runs effects', () => {
  const previous = global.document;
  global.document = { getElementById() { throw Error('review accessed without a session'); } };
  try {
    const actions = createSessionActions({ state: { active: null } });
    assert.doesNotThrow(() => actions.discardReview());
  } finally { global.document = previous; }
});
