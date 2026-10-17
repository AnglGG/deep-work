const checks=[];
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw new Error(name);}
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const click=id=>document.getElementById(id).click();
const $=id=>document.getElementById(id);
try {
  check('History survives app process restart',deepWork.state.sessions.length===1&&deepWork.state.sessions[0].quality===3);
  check('Settings survive restart',deepWork.state.settings.volume===17&&deepWork.state.settings.minutes===25&&deepWork.state.settings.sound==='pink'&&deepWork.state.settings.dailyGoalMin===210);
  check('Unexpected exit restores session paused',deepWork.state.active.phase==='paused'&&deepWork.elapsed()<10000&&!deepWork.audio.playing);
  click('pause');await wait(250);window.webkit.messageHandlers.verifyLifecycle.postMessage('sleep');await wait(250);
  check('Sleep pause stops clock and audio',deepWork.state.active.phase==='paused'&&!deepWork.audio.playing);
  click('pause');await wait(250);window.webkit.messageHandlers.verifyLifecycle.postMessage('close');await wait(250);
  check('Close pause stops clock and audio',deepWork.state.active.phase==='paused'&&!deepWork.audio.playing);
  click('pause');await wait(100);
  const actualNow=Date.now;
  Date.now=()=>actualNow()+deepWork.state.active.targetMs+1000;
  await wait(400);Date.now=actualNow;
  check('Target completion opens review',$('review').open&&deepWork.state.active.phase==='review');
  check('Elapsed time is capped at target',deepWork.state.active.elapsedMs===deepWork.state.active.targetMs);
  check('Completed review hides continue working',$('continue-working').hidden);
  click('discard');check('Discard keeps saved history',deepWork.state.active===null&&deepWork.state.sessions.length===1);
  await wait(8200);check('Undo expires after eight seconds',!$('undo')&&deepWork.state.active===null);
  const saved=deepWork.state.sessions, full=(m,q)=>({targetMs:m*60000,elapsedMs:m*60000,quality:q,endedAt:new Date().toISOString(),objective:'x',interruptions:0});
  deepWork.state.sessions=[full(45,3),full(45,3)];
  check('Two full deep sessions suggest a longer block',deepWork.suggestion().minutes===60&&deepWork.suggestion().reason.length>0);
  deepWork.state.sessions=[{...full(60,2),elapsedMs:20*60000},full(45,3)];
  check('An abandoned session suggests a shorter block',deepWork.suggestion().minutes===45);
  deepWork.state.sessions=[full(45,2)];
  check('Otherwise the last duration is kept silently',deepWork.suggestion().minutes===45&&deepWork.suggestion().reason==='');
  deepWork.state.sessions=saved;
  const style=getComputedStyle($('start')), dark=matchMedia('(prefers-color-scheme: dark)').matches;
  check('Primary button follows system appearance',style.backgroundColor===(dark?'rgb(237, 237, 237)':'rgb(22, 22, 22)'));
  return {passed:checks.every(c=>c.passed),checks};
}catch(error){return {passed:false,checks,error:String(error)};}
