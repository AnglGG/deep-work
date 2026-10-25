import fs from 'node:fs';
import assert from 'node:assert/strict';
import { loadState } from '../../../../web/state/store.js';
const document = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const state = loadState(document, () => null);
assert.equal(state.version, 1);
assert.equal(state.active, null);
assert.equal(state.sessions[0].id, 'native-fixture');
assert.equal(state.sessions[0].elapsedMs, 19000);
assert.equal(state.sessions[0].segments.length, 2);
assert.equal(state.settings.minutes, 37);
assert.equal(state.settings.kind, 'shallow');
assert.equal(state.fixtureUnknown.keep, true);
console.log('Swift JSON restored through legacy loadState without data loss');

const rules = await import('../../../../web/session/session.js');
let now = 1792872000000;
let active = rules.start({ minutes: 37, mode: 'timer', kind: 'shallow' }, 'Primer recorrido', 'native-fixture', now);
now += 12000; active = rules.pause(active, now);
now += 59000; active = rules.resume(active, now);
now += 3000; active = rules.pause(active, now);
now += 60000; active = rules.resume(active, now);
now += 4000; Object.assign(active, rules.checkpoint(active, now));
const expected = rules.complete(active, false, now);
// Compare semantic fields; the adapter retains unrelated envelope/metadata separately.
for (const key of Object.keys(expected)) assert.deepEqual(state.sessions[0][key], expected[key], key);
console.log('Swift timer trace matches legacy session rules field by field');
