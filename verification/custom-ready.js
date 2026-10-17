const checks=[];const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const $=id=>document.getElementById(id);
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw Error(name);}
try{
  window.webkit.messageHandlers.verifyLifecycle.postMessage('compact');await wait(150);
  check('Ready duration is accessible and editable',$('clock').getAttribute('role')==='button'&&$('clock').tabIndex===0&&$('clock').getAttribute('aria-label')===`Duración: ${deepWork.state.settings.minutes} minutos. Pulsa para cambiar`);
  check('No session leaves the quick presets visible and exact',!deepWork.state.active&&!document.querySelector('.duration').hidden&&$('clock').textContent===deepWork.state.settings.minutes+':00');
  check('Ready dial fits the 420×520 window without horizontal overflow',innerWidth===420&&innerHeight===520&&document.documentElement.scrollWidth<=innerWidth&&$('clock').getBoundingClientRect().right<=innerWidth);
  return {passed:checks.every(c=>c.passed),checks,size:[innerWidth,innerHeight]};
}catch(error){return {passed:false,checks,error:String(error)};}
