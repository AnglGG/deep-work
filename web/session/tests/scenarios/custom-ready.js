const checks=[];const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const $=id=>document.getElementById(id);
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw Error(name);}
try{
  window.webkit.messageHandlers.verifyLifecycle.postMessage('compact');await wait(150);
  check('Ready duration is accessible and editable',$('dial').getAttribute('role')==='slider'&&$('dial').tabIndex===0&&$('clock').getAttribute('aria-label')===`Duración: ${deepWork.state.settings.minutes} minutos. Clic para escribir`);
  check('Ready duration uses only the sphere editor',!deepWork.state.active&&!document.querySelector('.duration')&&$('clock').textContent===deepWork.state.settings.minutes+':00');
  check('Ready dial fits the 420×520 window without horizontal overflow',innerWidth===420&&innerHeight===520&&document.documentElement.scrollWidth<=innerWidth&&$('clock').getBoundingClientRect().right<=innerWidth);
  check('Manufactured clock renders in the isolated WKWebView', $('dial-object').dataset.available==='true'&&$('dial').classList.contains('rendered'));
  return {passed:checks.every(c=>c.passed),checks,size:[innerWidth,innerHeight]};
}catch(error){return {passed:false,checks,error:String(error)};}
