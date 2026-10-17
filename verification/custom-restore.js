const checks=[];const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const $=id=>document.getElementById(id);
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw Error(name);}
try {
  check('Custom minutes and anonymous session survive app restart',deepWork.state.settings.minutes===37&&deepWork.state.active.targetMs===37*60000&&deepWork.state.active.objective===''&&deepWork.state.active.phase==='paused');
  $('finish').click();const deadline=Date.now()+4000;while($('dial').getAttribute('role')!=='slider'&&Date.now()<deadline)await wait(25);
  check('Saved custom duration returns to the editable clock',$('clock').textContent==='37:00'&&$('dial').getAttribute('role')==='slider'&&!$('objective').hidden);
  document.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',metaKey:true,bubbles:true,cancelable:true}));await wait(100);
  check('Keyboard shortcut also starts without an objective',deepWork.state.active?.phase==='running'&&deepWork.state.active.objective==='');
  $('finish').click();while($('dial').getAttribute('role')!=='slider'&&Date.now()<deadline+4000)await wait(25);
  window.webkit.messageHandlers.verifyLifecycle.postMessage('compact');await wait(200);
  $('clock').dispatchEvent(new MouseEvent('dblclick',{bubbles:true}));await wait(50);
  check('Clock editor fits the compact window',Boolean($('clock').querySelector('input'))&&$('clock').querySelector('input').inputMode==='numeric'&&document.documentElement.scrollWidth<=innerWidth&&$('clock').getBoundingClientRect().right<=innerWidth&&$('start').getBoundingClientRect().bottom<=innerHeight);
  return {passed:checks.every(c=>c.passed),checks};
}catch(error){return {passed:false,checks,error:String(error)};}
