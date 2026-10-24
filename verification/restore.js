const checks=[];
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw new Error(name);}
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
async function untilPaused(){
  const deadline=Date.now()+5000;
  // Native audio preparation can delay delivery of the lifecycle message.
  while((deepWork.state.active.phase!=='paused'||deepWork.audio.playing)&&Date.now()<deadline)await wait(20);
}
const click=id=>document.getElementById(id).click();
const $=id=>document.getElementById(id);
try {
  check('History survives app process restart',deepWork.state.sessions.length===1&&!('quality' in deepWork.state.sessions[0]));
  check('Settings survive restart',deepWork.state.settings.volume===17&&deepWork.state.settings.minutes===25&&deepWork.state.settings.sound==='pink'&&deepWork.state.settings.dailyGoalMin===210);
  check('Unexpected exit restores session paused',deepWork.state.active.phase==='paused'&&deepWork.elapsed()<10000&&!deepWork.audio.playing);
  click('pause');await wait(250);window.webkit.messageHandlers.verifyLifecycle.postMessage('sleep');await untilPaused();
  check('Sleep pause stops clock and audio',deepWork.state.active.phase==='paused'&&!deepWork.audio.playing);
  click('pause');await wait(250);window.webkit.messageHandlers.verifyLifecycle.postMessage('close');await untilPaused();
  check('Close pause stops clock and audio',deepWork.state.active.phase==='paused'&&!deepWork.audio.playing);
  click('pause');await wait(100);
  const actualNow=Date.now, targetMs=deepWork.state.active.targetMs;
  Date.now=()=>actualNow()+targetMs+1000;
  await wait(400);Date.now=actualNow;
  check('Target completion saves and returns to preparation',!deepWork.state.active&&deepWork.state.sessions.length===2&&Boolean($('undo')));
  check('Elapsed time is capped at target',deepWork.state.sessions[0].elapsedMs===deepWork.state.sessions[0].targetMs);
  const count=deepWork.state.sessions.length;deepWork.tick();deepWork.command('finish');await wait(100);
  check('Repeated ticks and finish save only once',deepWork.state.sessions.length===count);
  await wait(8200);check('Undo expires after eight seconds',!$('undo')&&deepWork.state.active===null);
  check('Training contract and suggestion are removed',!('suggestion' in deepWork)&&!$('suggestion'));
  check('Chosen duration survives short and completed blocks',deepWork.state.settings.minutes===25);
  const style=getComputedStyle($('start')), dark=matchMedia('(prefers-color-scheme: dark)').matches;
  check('Primary button follows system appearance with its tactile gradient',style.backgroundImage.includes(dark?'rgb(250, 250, 250)':'rgb(41, 41, 41)')&&style.color===(dark?'rgb(17, 17, 17)':'rgb(250, 250, 250)'));
  return {passed:checks.every(c=>c.passed),checks};
}catch(error){return {passed:false,checks,error:String(error)};}
