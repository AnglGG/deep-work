const checks=[];
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw new Error(name);}
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const $=id=>document.getElementById(id);
try {
  window.webkit.messageHandlers.verifyLifecycle.postMessage('compact');await wait(250);
  {const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}
  check('Compact progress has no horizontal overflow',document.documentElement.scrollWidth<=innerWidth&&$('progress-view').scrollWidth<=$('progress-view').clientWidth);
  const remove=document.querySelector('.delete-session');
  remove?.scrollIntoView({block:'nearest'});
  const scrollDeadline=Date.now()+1500;while(remove&&remove.getBoundingClientRect().bottom>$('status-bar').getBoundingClientRect().top+.5&&Date.now()<scrollDeadline)await wait(25);
  check('Compact history delete can be scrolled into view',remove&&remove.getBoundingClientRect().right<=innerWidth&&remove.getBoundingClientRect().bottom<=$('status-bar').getBoundingClientRect().top+.5);
  $('history-options').querySelector('summary').click();await wait(80);
  check('Goal marker fits within chart',document.querySelector('.goal-line').getBoundingClientRect().right<=$('chart').getBoundingClientRect().right);
  const original=state.sessions.slice();
  const originalActive=state.active;
  const fixture=original[0];
  check('History fixture has a saved session',Boolean(fixture));
  const today=new Date(),yesterday=new Date(today);yesterday.setDate(yesterday.getDate()-1);
  state.active=null;
  state.sessions=Array.from({length:45},(_,i)=>({...fixture,id:`history-${i}`,objective:`Sesión ${i+1}`,elapsedMs:120000,endedAt:(i<25?today:yesterday).toISOString()}));
  {const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}
  check('History starts with twenty of the total',document.querySelectorAll('.history-row').length===20&&$('history-count').textContent==='Últimas 20 de 45'&&!$('history-more').hidden);
  const dayTotals=()=>Array.from(document.querySelectorAll('.chart-day-total'),node=>node.textContent);
  check('Every chart day shows its full total independently of history pagination',JSON.stringify(dayTotals())===JSON.stringify(['0 min','0 min','0 min','0 min','0 min','40 min','50 min']));
  check('Daily totals are visible and fit their columns',Array.from(document.querySelectorAll('.chart-day-total')).every(node=>getComputedStyle(node).display!=='none'&&node.getBoundingClientRect().height>0&&node.scrollWidth<=node.clientWidth));
  const chartDays=Array.from(document.querySelectorAll('.chart-day'));
  check('Each chart day exposes its complete local date and duration',chartDays.length===7&&chartDays.every((node,index)=>{
    const date=new Date(today);date.setDate(date.getDate()-6+index);
    return node.getAttribute('aria-label')===`${date.toLocaleDateString('es',{weekday:'long',day:'numeric',month:'long',year:'numeric'})}: ${dayTotals()[index]}`;
  }));
  check('Static daily totals add no keyboard stops',chartDays.every(node=>node.tabIndex===-1)&&!$('chart-labels').querySelector('button,a,input,[tabindex]'));
  $('history-more').click();
  check('History reveals the next twenty',document.querySelectorAll('.history-row').length===40&&$('history-count').textContent==='Últimas 40 de 45');
  $('history-more').click();
  check('History reaches every saved session',document.querySelectorAll('.history-row').length===45&&$('history-count').hidden&&$('history-count').textContent===''&&$('history-more').hidden);
  document.querySelectorAll('.delete-session')[44].click();await wait(150);
  check('An older session can be deleted',state.sessions.length===44&&!state.sessions.some(s=>s.id==='history-44'));
  check('Deleting a session updates its daily total',dayTotals()[5]==='38 min'&&dayTotals()[6]==='50 min');
  $('undo').click();await wait(150);
  check('Older session deletion remains reversible',state.sessions.length===45&&state.sessions[44].id==='history-44');
  check('Undo restores the daily total',dayTotals()[5]==='40 min'&&dayTotals()[6]==='50 min');
  state.version=2;document.querySelector('.delete-session').click();await wait(150);
  check('Failed history deletion restores the record and queue',state.sessions.length===45&&state.calendarDeletions.length===0&&$('storage-status').textContent.includes('No se ha podido guardar'));
  check('Failed deletion preserves daily totals',dayTotals()[5]==='40 min'&&dayTotals()[6]==='50 min');
  state.version=1;document.querySelector('.delete-session').click();await wait(150);
  state.version=2;$('undo').click();await wait(150);
  check('Failed history Undo preserves the acknowledged deletion',state.sessions.length===44&&$('storage-status').textContent.includes('No se ha podido guardar'));
  check('Failed Undo preserves the acknowledged daily total',dayTotals()[5]==='40 min'&&dayTotals()[6]==='48 min');
  state.version=1;
  state.sessions=original;state.active=originalActive;deepWork.checkpoint();{const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
