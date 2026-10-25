const checks=[];
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw new Error(name);}
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const click=id=>document.getElementById(id).click();
const $=id=>document.getElementById(id);
try {
  click('pause');
  await wait(500);
  const before=$('clock').textContent;
  window.webkit.messageHandlers.verifyLifecycle.postMessage('hide');
  await wait(2500);
  check('Session keeps running with app hidden',deepWork.state.active.phase==='running');
  check('Hidden app updates the clock',$('clock').textContent!==before);
  check('Hidden app keeps sound playing',deepWork.audio.playing&&deepWork.audio.state==='running');
  return {passed:checks.every(c=>c.passed),checks,expectedMenuBar:$('clock').textContent};
}catch(error){return {passed:false,checks,error:String(error)};}
