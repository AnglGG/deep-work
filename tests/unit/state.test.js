const {test} = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const source = fs.readFileSync('web/app.js','utf8');
function load(nativeState,stored) {
  const context = vm.createContext({window:{__NATIVE_STATE__:nativeState}, localStorage:{getItem:()=>stored}, structuredClone, SOUND_NAMES:{white:'White',music:'Music'}});
  const start=source.indexOf('const initial =');
  const end=source.indexOf('let lastProgress');
  return vm.runInContext(source.slice(start,end)+'\nstate;', context);
}
test('native state takes precedence; migration fills defaults and pauses unattended running time', () => {
  const state=load({settings:{minutes:37,theme:'dark',sound:'music'},sessions:[],active:{phase:'running',since:123,elapsedMs:42}},'{"settings":{"minutes":90}}');
  assert.equal(state.settings.minutes,37);
  assert.equal(state.settings.sound,'music');
  assert.equal(state.settings.theme,undefined);
  assert.equal(state.settings.volume,20);
  assert.equal(state.active.phase,'paused');
  assert.equal(state.active.since,null);
  assert.equal(state.active.elapsedMs,42);
});
test('storage fallback, malformed JSON and invalid settings retain current defaults', () => {
  assert.equal(load(null,'{"settings":{"minutes":1}}').settings.minutes,1);
  assert.equal(load(null,'{"settings":{"minutes":1440}}').settings.minutes,1440);
  assert.equal(load(null,'broken').settings.minutes,45);
  for(const minutes of [0,-1,1.5,1441,'45',null]) assert.equal(load({settings:{minutes,sound:'missing'},sessions:'bad'},null).settings.minutes,45);
  assert.equal(load({settings:{sound:'missing'},sessions:'bad'},null).settings.sound,'white');
  assert.equal(load({settings:{},sessions:'bad'},null).sessions.length,0);
});
