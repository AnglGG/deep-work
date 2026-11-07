const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

async function runRestoreScenario({ advances = true } = {}) {
  const source = fs.readFileSync(path.join(__dirname, 'scenarios/music-restore.js'), 'utf8');
  let now = 0;
  let result;
  let requestedPlay = false;
  const timers = [];
  const audio = { tracks: [{ id: 'local:fixture' }], trackID: 'local:fixture', playing: false, currentTime: 0 };
  const schedule = (callback, delay) => timers.push({ callback, at: now + delay });
  const context = {
    deepWork: { state: { settings: { trackID: 'local:fixture' }, active: { phase: 'paused' } }, audio },
    Date: { now: () => now },
    setTimeout: schedule,
    window: { webkit: { messageHandlers: { verifyLifecycle: { postMessage() {
      requestedPlay = !requestedPlay;
      if (requestedPlay) {
        schedule(() => { audio.playing = true; }, 334);
        // Native startup followed by its one-second status publication exceeds 1250 ms.
        if (advances) schedule(() => { audio.currentTime = 0.9; }, 1334);
      } else {
        schedule(() => { audio.playing = false; }, 300);
      }
    } } } } }
  };
  vm.runInNewContext('(async () => {' + source + '})()', context).then(value => { result = value; });
  for (let step = 0; step < 400; step += 1) {
    await Promise.resolve();
    await Promise.resolve();
    if (result) return result;
    timers.sort((left, right) => left.at - right.at);
    const next = timers.shift();
    if (next) { now = next.at; next.callback(); }
  }
  throw Error('Restore scenario did not settle within its bounded deadline');
}

test('test_shouldObserveRestoredPlayback_whenNativeStatusArrivesAfterStartup', async () => {
  const result = await runRestoreScenario();
  assert.equal(result.passed, true, result.error);
  assert.equal(result.checks.length, 4);
});

test('test_shouldFailRestore_whenPlaybackNeverAdvances', async () => {
  const result = await runRestoreScenario({ advances: false });
  assert.equal(result.passed, false);
  assert.match(result.error, /Notch plays the copied music/);
});
