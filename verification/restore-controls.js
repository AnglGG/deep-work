const checks=[];
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw new Error(name);}
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const click=id=>document.getElementById(id).click();
const $=id=>document.getElementById(id);
try {
  check('Audio preference survives restart',deepWork.state.settings.pauseSound===false);
  check('Manual sound pause survives restart',deepWork.state.active.audioPaused===true);
  click('pause');await wait(300);
  check('Recovered session resumes silently when requested',deepWork.state.active.phase==='running'&&!deepWork.audio.playing);
  click('sound-toggle');
  const soundDeadline=Date.now()+4000;
  while(!deepWork.audio.playing&&Date.now()<soundDeadline)await wait(50);
  check('Sound can restart after app relaunch',deepWork.audio.playing&&deepWork.audio.state==='running');
  $('sound-menu').open=true;await wait(350);
  check('Sound menu opens with choices',document.querySelectorAll('[data-sound]').length===6&&$('volume').getBoundingClientRect().width>0);
  return {passed:checks.every(c=>c.passed),checks,expectedMenuBar:$('clock').textContent};
}catch(error){return {passed:false,checks,error:String(error)};}
