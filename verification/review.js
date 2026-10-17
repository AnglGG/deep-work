async function closed(){const deadline=Date.now()+4000;while((!document.getElementById('undo')||document.getElementById('clock').getAttribute('role')!=='button')&&Date.now()<deadline)await new Promise(r=>setTimeout(r,25));}
const checks=[],wait=ms=>new Promise(r=>setTimeout(r,ms)),$=id=>document.getElementById(id);
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw Error(name);}
try {
  window.webkit.messageHandlers.verifyLifecycle.postMessage('compact');await wait(250);
  {const target=$('session-tab');if(target.hidden)$('progress-tab').click();target.click();}$('finish').focus();$('finish').click();await closed();
  const record=deepWork.state.sessions[0];
  check('Close saves and offers reversible confirmation',!deepWork.state.active&&Boolean($('undo'))&&Boolean($('add-note')));
  check('Closing transfers focus to the visible start button',document.activeElement===$('start'));
  const box=$('storage-status').getBoundingClientRect();
  check('Compact confirmation fits viewport',box.left>=0&&box.right<=innerWidth&&box.bottom<=innerHeight);
  $('progress-tab').click();$('undo').click();await wait(150);
  check('Undo returns to the visible paused session with focus',!$('session-view').hidden&&document.activeElement===$('pause'));
  check('Undo restores the same paused block and time',deepWork.state.active.id===record.id&&deepWork.state.active.phase==='paused'&&deepWork.elapsed()===record.elapsedMs&&!deepWork.state.sessions.some(s=>s.id===record.id));
  deepWork.state.active.reviewDraft='Nota para recuperar';
  // Real native persistence failure in this isolated fixture: StateStore rejects version != 1.
  deepWork.state.version=2;$('finish').click();await wait(150);
  check('Write failure stays visible instead of confirming success',$('storage-status').textContent.includes('No se ha podido guardar')&&!$('undo')&&deepWork.state.active?.phase==='paused');
  deepWork.state.version=1;$('finish').click();await wait(150);
  check('Retry saves once and preserves draft',!deepWork.state.active&&deepWork.state.sessions.filter(s=>s.id===record.id).length===1&&deepWork.state.sessions[0].result==='Nota para recuperar');
  $('add-note').click();
  check('Adding a note has no forced focus',!$('note-form').hidden&&document.activeElement!==$('result'));
  $('result').focus();$('result').value='Nota final';$('note-form').requestSubmit();await wait(150);
  check('Note persists without a rating',deepWork.state.sessions[0].result==='Nota final'&&!('quality' in deepWork.state.sessions[0]));
  check('Saving the note restores the ordinary actions',getComputedStyle($('start')).visibility==='visible'&&getComputedStyle($('status-bar')).visibility==='visible');
  check('Saving the note restores focus to its visible action',document.activeElement===$('add-note'));
  // Leave an old review already saved by ID for a genuine process-restart recovery.
  Object.assign(deepWork.state.sessions[0],{quality:2,interruptions:4,legacyExtra:{keep:true}});
  deepWork.state.active={...deepWork.state.sessions[0],phase:'review',reviewDraft:'Nota final'};
  deepWork.checkpoint();await wait(150);
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
