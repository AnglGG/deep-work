const {test} = require('node:test');
const assert = require('node:assert/strict');
const progress = require('../../web/progress/progress.js');
const {elapsed} = require('./legacy.cjs').characterize(['elapsed']);
const state={settings:{dailyGoalMin:180},sessions:[],active:null};
const legacy={state, dayKey:progress.dayKey, days:()=>progress.days(Date.now()), totals:()=>progress.totals(state.sessions,state.active?.elapsedMs||0,Date.now()), suggestion:()=>progress.suggestion(state.sessions), goalText:()=>progress.goalText(state.settings)};
test('calendar keys use local unpadded dates; week includes today and active elapsed', () => {
  assert.equal(legacy.dayKey(new Date(2026,0,2)), '2026-1-2');
  const dates=legacy.days();
  assert.equal(dates.length,7);
  assert.equal(dates[0].getHours(),0);
  state.sessions=[{endedAt:dates[0].toISOString(),elapsedMs:60000},{endedAt:dates[6].toISOString(),elapsedMs:120000},{endedAt:'invalid',elapsedMs:999}];
  state.active={phase:'paused',targetMs:900000,elapsedMs:30000};
  assert.deepEqual(Array.from(legacy.totals().amounts),[60000,0,0,0,0,0,150000]);
  assert.equal(legacy.totals().total,210000);
});
test('training steps up, down, preserves custom duration and chooses stable ties', () => {
  const session=(minutes,ratio=1,quality=3)=>({targetMs:minutes*60000,elapsedMs:minutes*60000*ratio,quality});
  state.sessions=[]; assert.equal(legacy.suggestion(),null);
  state.sessions=[session(45),session(45)]; assert.equal(legacy.suggestion().minutes,60);
  state.sessions=[session(60,.59)]; assert.equal(legacy.suggestion().minutes,45);
  state.sessions=[session(90,1,1)]; assert.equal(legacy.suggestion().minutes,60);
  state.sessions=[session(37,1,1)]; assert.equal(legacy.suggestion().minutes,37);
  state.sessions=[session(45,.6,2)]; assert.equal(legacy.suggestion().minutes,45);
  state.settings.dailyGoalMin=30;
  // rareza registrada: TECH-DEBT WEB-01, metas menores de una hora muestran 0 h.
  assert.equal(legacy.goalText(),'0 h 30');
});
