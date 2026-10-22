const checks=[];
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw new Error(name);}
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const click=id=>document.getElementById(id).click();
const $=id=>document.getElementById(id);
try {
  check('Ready dial exposes editing instructions to assistive technology',$('dial').getAttribute('aria-describedby')==='dial-help'&&$('dial-help').textContent.includes('clic en la cifra')&&$('clock').getAttribute('aria-label').includes('Clic para escribir'));
  if(!matchMedia('(prefers-color-scheme: dark)').matches)
    check('Light secondary text uses the reviewed contrast token',getComputedStyle($('today-text')).color==='rgb(97, 97, 97)');
  check('Empty history on first launch',deepWork.state.sessions.length===0);
  check('White noise is the requested default sound',deepWork.state.settings.sound==='white'&&$('sound-name').textContent==='Ruido blanco');
  $('clock').click();
  check('Clicking the clock opens a selected minutes field',document.activeElement===$('clock').querySelector('input')&&document.activeElement.selectionEnd===document.activeElement.value.length);
  $('clock').querySelector('input').value='25';$('clock').querySelector('input').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}));
  check('Duration selection updates clock',$('clock').textContent==='25:00');
  click('sound-toggle');
  const soundDeadline=Date.now()+4000;
  while(!deepWork.audio.playing&&Date.now()<soundDeadline)await wait(50);
  check('Sound button plays before a session',deepWork.audio.playing&&deepWork.audio.state==='running'&&deepWork.audio.volume>0);
  click('sound-toggle');await wait(100);
  check('Sound button stops',!deepWork.audio.playing);
  $('objective').value='Comprobar concentración <img src=x>';
  click('start');
  const sessionDeadline=Date.now()+4000;
  while((deepWork.state.active?.phase!=='running'||$('clock').textContent==='25:00')&&Date.now()<sessionDeadline)await wait(50);
  check('Session starts and countdown advances',deepWork.state.active.phase==='running'&&$('clock').textContent!=='25:00');
  check('Audio starts with the session',deepWork.audio.playing&&deepWork.audio.state==='running');
  check('Elapsed indicator was removed',!$('elapsed-indicator')&&!$('theme'));
  // Start intentionally focuses Pause. Idle fading now requires leaving the controls.
  document.activeElement.blur();
  await wait(2700);
  check('Controls fade out while working',document.body.dataset.idle==='true');
  document.dispatchEvent(new MouseEvent('mousemove'));
  check('Moving the mouse reveals controls',document.body.dataset.idle==='false');
  click('pause');const paused=deepWork.elapsed();await wait(1100);
  check('Pause excludes elapsed wall time',Math.abs(deepWork.elapsed()-paused)<5&&!deepWork.audio.playing);
  check('Paused view stays awake',document.body.dataset.idle==='false'&&document.body.dataset.phase==='paused');
  click('pause');await wait(300);
  check('Distraction control is removed',!$('distraction')&&!('interruptions' in deepWork.state.active));
  click('finish');await wait(150);
  check('Finishing saves effective time and stops sound',!deepWork.state.active&&!deepWork.audio.playing&&deepWork.state.sessions.length===1);
  const finishedTime=deepWork.state.sessions[0].elapsedMs;
  check('Close confirmation offers Undo and optional note',Boolean($('undo'))&&Boolean($('add-note'))&&!$('review'));
  check('Note receives no automatic focus',document.activeElement!==$('result')&&$('note-form').hidden);
  click('add-note');$('result').value='Nota conservada';$('note-form').requestSubmit();await wait(150);
  check('Optional note is saved separately',deepWork.state.sessions[0].result==='Nota conservada');
  {const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}
  check('Progress displays saved session safely',document.querySelector('.history-row strong').textContent==='Comprobar concentración <img src=x>'&&document.querySelectorAll('#history img').length===0);
  const savedSession=deepWork.state.sessions[0],remove=document.querySelector('.delete-session');
  check('Delete action is visible and keyboard accessible',remove.textContent==='Eliminar'&&remove.getAttribute('aria-label').includes(savedSession.objective)&&remove.tabIndex===0&&getComputedStyle(remove).opacity==='1');
  remove.click();await wait(150);check('History deletion updates totals and offers undo',deepWork.state.sessions.length===0&&Boolean($('undo'))&&Boolean(document.querySelector('.empty')));
  click('undo');await wait(150);check('Undo history deletion restores original session',deepWork.state.sessions.length===1&&deepWork.state.sessions[0].id===savedSession.id&&document.querySelector('.history-row strong').textContent===savedSession.objective);
  check('Saved objectives populate datalist',$('objective').getAttribute('list')==='recent-objectives'&&$('recent-objectives').options[0].value===savedSession.objective);
  const originalSessions=deepWork.state.sessions;
  deepWork.state.sessions=[...Array.from({length:10},(_,i)=>({...savedSession,objective:'Objetivo '+Math.floor(i/2)})),...Array.from({length:8},(_,i)=>({...savedSession,objective:'Otro '+i}))];
  {const target=$('session-tab');if(target.hidden)$('progress-tab').click();target.click();}
  check('Recent objectives are unique, newest first and capped at eight',[...$('recent-objectives').options].map(o=>o.value).join('|')==='Objetivo 0|Objetivo 1|Objetivo 2|Objetivo 3|Objetivo 4|Otro 0|Otro 1|Otro 2');
  deepWork.state.sessions=originalSessions;{const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}
  $('history-options').querySelector('summary').click();await wait(80);
  check('Chart has seven days and a goal line',document.querySelectorAll('.chart-day').length===7&&document.querySelectorAll('.chart-labels span').length===7&&document.querySelector('.goal-line'));
  check('Redundant goal score and tally are removed',!$('goal-days')&&!$('tally')&&$('goal-value').textContent==='3 h');
  check('Chart goal is a labelled solid edge marker',document.querySelector('.goal-line').textContent==='3 h'&&getComputedStyle(document.querySelector('.goal-line')).borderTopStyle==='none');
  click('goal-up');
  check('Daily goal can be raised',deepWork.state.settings.dailyGoalMin===210&&$('goal-value').textContent==='3 h 30'&&$('today-text').textContent.includes('profundo')&&$('today-text').textContent.endsWith('total'));
  {const target=$('session-tab');if(target.hidden)$('progress-tab').click();target.click();}
  $('sound-menu').open=true;document.querySelector('[data-sound="pink"]').click();
  check('Sound colour can change',deepWork.state.settings.sound==='pink'&&$('sound-name').textContent==='Ruido rosa');
  $('volume').value='17';$('volume').dispatchEvent(new Event('input'));$('sound-menu').open=false;
  $('objective').value='Recuperación tras cierre inesperado';click('start');await wait(1100);deepWork.checkpoint();
  check('Running session checkpoints before crash',deepWork.state.active.elapsedMs>=1000);
  await wait(300);
  return {passed:checks.every(c=>c.passed),checks,audio:deepWork.audio,session:deepWork.state.sessions[0]};
}catch(error){return {passed:false,checks,error:String(error)};}
