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

test('session lifecycle preserves timestamps, interruptions, blocks and review draft', () => {
  const legacy=characterize(['elapsed','endBlock','start','pause','resume','distraction','finish','continueWorking','saveReview']);
  const element={value:'  Escribir  ',focus(){},close(){},reset(){}};
  Object.assign(legacy,{durationEditor:null,nativeAudio:true,crypto:{randomUUID:()=> 'session-id'},$:()=>element});
  for(const name of ['notify','persist','playSound','stopSound','render','animateDial','sleepSoon','showReview','requestAudio','syncCalendar']) legacy[name]=()=>{};
  legacy.suggestion=()=>null;
  legacy.Date=class extends Date { constructor(...args){super(...(args.length?args:[10000]));} static now(){return 10000;} };
  legacy.start();
  assert.equal(legacy.state.active.id,'session-id');
  assert.equal(legacy.state.active.objective,'Escribir');
  assert.equal(legacy.state.active.phase,'running');
  assert.equal(legacy.state.active.targetMs,2700000);
  legacy.distraction();assert.equal(legacy.state.active.interruptions,1);
  legacy.pause('sleep',12000);
  assert.equal(legacy.state.active.elapsedMs,2000);
  assert.equal(legacy.state.active.longestBlockMs,2000);
  assert.equal(legacy.state.active.phase,'paused');
  legacy.resume();assert.equal(legacy.state.active.blockBaseMs,2000);
  legacy.finish();assert.equal(legacy.state.active.phase,'review');
  element.value='draft';legacy.continueWorking();
  assert.equal(legacy.state.active.reviewDraft,'draft');
  assert.equal(legacy.state.active.phase,'paused');
  legacy.finish();element.value='  Done  ';legacy.saveReview(3);
  assert.equal(legacy.state.active,null);
  assert.equal(legacy.state.sessions[0].quality,3);
  assert.equal(legacy.state.sessions[0].result,'Done');
});

test('duration accepts only decimal digits representing an integer from one to 1440', () => {
  const fs=require('node:fs');
  const source=fs.readFileSync('web/app.js','utf8');
  const expression=source.match(/minutes=Number\(value\),valid=(.*);/)[1];
  const validDuration=new Function('raw',`const value=raw.trim(),minutes=Number(value); return ${expression};`);
  for(const raw of ['1','1440',' 37 ','0037']) assert.equal(validDuration(raw),true);
  for(const raw of ['','0','-1','1.5','1441','1e2','+1','Infinity']) assert.equal(validDuration(raw),false);
});
