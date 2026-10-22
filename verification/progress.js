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
  const chartDays=Array.from(document.querySelectorAll('.chart-day'));
  const dayTotals=()=>chartDays.map(day=>day.getAttribute('aria-label').split(': ').at(-1));
  check('Weekly readout counts all saved sessions beyond history pagination',$('week-label').textContent==='Últimos 7 días'&&$('week-total').textContent==='1 h 30 min');
  check('Bars do not duplicate the principal readout',!document.querySelector('.chart-day-total')&&chartDays.every(day=>!day.title));
  check('Every chart day exposes its full total independently of history pagination',JSON.stringify(dayTotals())===JSON.stringify(['0 min','0 min','0 min','0 min','0 min','40 min','50 min']));
  const before=$('week-total').getBoundingClientRect();
  chartDays[5].dispatchEvent(new PointerEvent('pointerenter'));
  check('Hover selects the daily readout',$('week-total').textContent==='40 min'&&$('week-label').textContent===yesterday.toLocaleDateString('es',{weekday:'long',day:'numeric'}).replace(/^./,s=>s.toUpperCase()));
  chartDays[5].dispatchEvent(new PointerEvent('pointerleave'));
  check('Leaving a bar restores the weekly total',$('week-total').textContent==='1 h 30 min');
  // Hidden WKWebView updates activeElement but suppresses native focus/blur events.
  chartDays[6].focus();chartDays[6].dispatchEvent(new FocusEvent('focus'));
  check('Keyboard focus selects the same readout',$('week-total').textContent==='50 min'&&document.activeElement===chartDays[6]);
  chartDays[6].dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowLeft',bubbles:true}));
  chartDays[6].dispatchEvent(new FocusEvent('blur'));document.activeElement.dispatchEvent(new FocusEvent('focus'));
  check('Arrow keys move between days',document.activeElement===chartDays[5]&&$('week-total').textContent==='40 min');
  chartDays[5].dispatchEvent(new KeyboardEvent('keydown',{key:'Home',bubbles:true}));
  chartDays[5].dispatchEvent(new FocusEvent('blur'));document.activeElement.dispatchEvent(new FocusEvent('focus'));
  check('Empty day shows zero',document.activeElement===chartDays[0]&&$('week-total').textContent==='0 min');
  chartDays[0].blur();chartDays[0].dispatchEvent(new FocusEvent('blur'));
  const after=$('week-total').getBoundingClientRect();
  check('Readout has stable width and height and returns on blur',before.width===after.width&&before.height===after.height&&$('week-total').textContent==='1 h 30 min');
  check('Daily chart controls expose full dates and durations',chartDays.length===7&&chartDays.every((node,index)=>{
    const date=new Date(today);date.setDate(date.getDate()-6+index);
    return node.tagName==='BUTTON'&&node.getAttribute('aria-label')===`${date.toLocaleDateString('es',{weekday:'long',day:'numeric',month:'long',year:'numeric'})}: ${dayTotals()[index]}`;
  }));
  check('Objective breakdown counts all saved sessions beyond history pagination',document.querySelectorAll('#objective-rows .objective-row').length===6&&$('objective-others-summary').textContent.includes('Otros (39)')&&$('objective-total').textContent.startsWith('1 h 30 min'));
  $('objective-others').querySelector('summary').click();
  check('Other objectives expand without truncating their count',$('objective-others').open&&$('objective-other-rows').children.length===39);
  document.querySelector('[data-period=today]').click();
  check('Today filter updates pressed state and totals',state.settings.objectivePeriod==='today'&&document.querySelector('[data-period=today]').getAttribute('aria-pressed')==='true'&&$('objective-total').textContent.startsWith('50 min'));
  document.querySelector('[data-period=month]').click();
  check('Thirty-day filter changes the saved preference',state.settings.objectivePeriod==='month'&&$('objective-total').textContent.startsWith('1 h 30 min'));
  document.querySelector('[data-period=week]').click();
  $('history-more').click();
  check('History reveals the next twenty',document.querySelectorAll('.history-row').length===40&&$('history-count').textContent==='Últimas 40 de 45');
  $('history-more').click();
  check('History reaches every saved session',document.querySelectorAll('.history-row').length===45&&$('history-count').hidden&&$('history-count').textContent===''&&$('history-more').hidden);
  document.querySelectorAll('.delete-session')[44].click();await wait(150);
  check('An older session can be deleted',state.sessions.length===44&&!state.sessions.some(s=>s.id==='history-44'));
  check('Deleting updates objective total',$('objective-total').textContent.startsWith('1 h 28 min'));
  check('Deleting a session updates its daily total',dayTotals()[5]==='38 min'&&dayTotals()[6]==='50 min');
  $('undo').click();await wait(150);
  check('Older session deletion remains reversible',state.sessions.length===45&&state.sessions[44].id==='history-44');
  check('Undo restores objective total',$('objective-total').textContent.startsWith('1 h 30 min'));
  check('Undo restores the daily total',dayTotals()[5]==='40 min'&&dayTotals()[6]==='50 min');
  state.version=2;document.querySelector('.delete-session').click();await wait(150);
  check('Failed history deletion restores the record and queue',state.sessions.length===45&&state.calendarDeletions.length===0&&$('storage-status').textContent.includes('No se ha podido guardar'));
  check('Failed deletion preserves daily totals',dayTotals()[5]==='40 min'&&dayTotals()[6]==='50 min');
  state.version=1;document.querySelector('.delete-session').click();await wait(150);
  state.version=2;$('undo').click();await wait(150);
  check('Failed history Undo preserves the acknowledged deletion',state.sessions.length===44&&$('storage-status').textContent.includes('No se ha podido guardar'));
  check('Failed Undo preserves the acknowledged daily total',dayTotals()[5]==='40 min'&&dayTotals()[6]==='48 min');
  state.version=1;
  state.sessions=[];
  document.querySelector('[data-period=today]').click();
  check('Empty objective period explains absence without stale rows',$('objective-total').textContent==='Aún no hay sesiones guardadas en este periodo.'&&!$('objective-rows').children.length&&$('objective-others').hidden);
  document.querySelector('[data-period=week]').click();
  state.sessions=original;state.active=originalActive;deepWork.checkpoint();{const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error),readout:{label:$('week-label').textContent,value:$('week-total').textContent,focused:document.activeElement?.outerHTML}};}
