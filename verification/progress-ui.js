const checks=[], $=id=>document.getElementById(id),wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
try {
  const now=new Date().toISOString();
  deepWork.state.sessions=Array.from({length:25},(_,i)=>({id:'quick-'+i,objective:'Objetivo '+i,startedAt:now,endedAt:now,elapsedMs:60000,kind:'deep'}));
  $('progress-tab').click();
  check('Pagination limits initial rows without losing total',document.querySelectorAll('.history-row').length===20&&$('week-total').textContent==='25 min');
  const day=[...document.querySelectorAll('.chart-day')].at(-1);
  day.focus();day.dispatchEvent(new FocusEvent('focus'));deepWork.tick();
  check('Refresh retains the focused day and duration',document.activeElement===day&&$('week-total').textContent==='25 min');
  day.dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowLeft',bubbles:true}));
  check('Keyboard moves between real chart controls',document.activeElement===day.previousElementSibling);
  $('history-more').click();check('More reveals remaining rows',document.querySelectorAll('.history-row').length===25);
  document.querySelector('[data-period=today]').click();
  check('Objective filter changes selected state',document.querySelector('[data-period=today]').getAttribute('aria-pressed')==='true');
  document.querySelector('.delete-session').click();await wait(120);
  check('Deletion updates local count and readout',deepWork.state.sessions.length===24&&$('week-total').textContent==='24 min');
  $('undo').click();await wait(120);
  check('Undo restores local count and total',deepWork.state.sessions.length===25&&$('week-total').textContent==='25 min');
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
