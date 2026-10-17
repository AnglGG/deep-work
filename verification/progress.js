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
  const fixture=original[0];
  check('History fixture has a saved session',Boolean(fixture));
  state.sessions=Array.from({length:45},(_,i)=>({...fixture,id:`history-${i}`,objective:`Sesión ${i+1}`}));
  {const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}
  check('History starts with twenty of the total',document.querySelectorAll('.history-row').length===20&&$('history-count').textContent==='Últimas 20 de 45'&&!$('history-more').hidden);
  $('history-more').click();
  check('History reveals the next twenty',document.querySelectorAll('.history-row').length===40&&$('history-count').textContent==='Últimas 40 de 45');
  $('history-more').click();
  check('History reaches every saved session',document.querySelectorAll('.history-row').length===45&&$('history-count').hidden&&$('history-count').textContent===''&&$('history-more').hidden);
  document.querySelectorAll('.delete-session')[44].click();await wait(150);
  check('An older session can be deleted',state.sessions.length===44&&!state.sessions.some(s=>s.id==='history-44'));
  $('undo').click();await wait(150);
  check('Older session deletion remains reversible',state.sessions.length===45&&state.sessions[44].id==='history-44');
  state.version=2;document.querySelector('.delete-session').click();await wait(150);
  check('Failed history deletion restores the record and queue',state.sessions.length===45&&state.calendarDeletions.length===0&&$('storage-status').textContent.includes('No se ha podido guardar'));
  state.version=1;document.querySelector('.delete-session').click();await wait(150);
  state.version=2;$('undo').click();await wait(150);
  check('Failed history Undo preserves the acknowledged deletion',state.sessions.length===44&&$('storage-status').textContent.includes('No se ha podido guardar'));
  state.version=1;
  state.sessions=original;deepWork.checkpoint();{const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
