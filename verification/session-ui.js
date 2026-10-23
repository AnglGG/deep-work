const checks=[], $=id=>document.getElementById(id);
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
function key(node,value){node.dispatchEvent(new KeyboardEvent('keydown',{key:value,bubbles:true,cancelable:true}));}
try {
  deepWork.state.settings.sound='silent';
  $('clock').click();
  let input=$('clock').querySelector('input');
  check('Duration opens with a focused editable value',input&&document.activeElement===input);
  const original=deepWork.state.settings.minutes;
  input.value='37';key(input,'Enter');
  check('Enter commits duration and closes editor',deepWork.state.settings.minutes===37&&!$('clock').querySelector('input'));
  $('clock').click();input=$('clock').querySelector('input');input.value='99';key(input,'Escape');
  check('Escape discards the duration draft',deepWork.state.settings.minutes===37&&!$('clock').querySelector('input'));
  document.querySelector('[data-mode=stopwatch]').click();
  check('Mode changes immediately without starting',document.body.dataset.mode==='stopwatch'&&!deepWork.state.active);
  document.querySelector('[data-mode=timer]').click();
  $('objective').value='Prueba rápida';$('start').click();
  check('Start uses the accepted duration and objective',deepWork.state.active?.targetMs===37*60000&&deepWork.state.active.objective==='Prueba rápida');
  $('pause').click();
  check('Pause exposes the real resume action',deepWork.state.active.phase==='paused'&&$('pause').textContent==='Continuar');
  const paused=deepWork.state.active;$('objective').focus();deepWork.tick();
  check('A paused render keeps the same active block',deepWork.state.active===paused);
  $('pause').click();check('Resume returns to running',deepWork.state.active.phase==='running');
  // This isolated smoke leaves a paused session; persistence/recovery stay in core.
  $('pause').click();deepWork.state.settings.minutes=original;
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
