const checks=[], $=id=>document.getElementById(id), wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
async function idle(){await wait(120);await deepWork.syncCalendar();await wait(60);}
async function inspect(){return await deepWork.calendarRequest('inspect');}
async function fixture(values){return await deepWork.calendarRequest('fixture',{values});}
function save(goal='Escribir capítulo') {
  $('objective').value=goal;$('start').click();
  deepWork.state.active.startedAt='2026-10-17T09:00:00.000Z';
  deepWork.state.active.segments[0].start=deepWork.state.active.startedAt;
  deepWork.state.active.segments[0].elapsedMs=12*60000;
  deepWork.state.active.elapsedMs=12*60000;
  deepWork.state.active.reviewDraft='Borrador terminado';
  $('finish').click();
}
try{
  deepWork.state.settings.sound='silent';
  check('Disabled by default',deepWork.state.settings.calendarEnabled===false);
  save('Sin calendario');await idle();
  check('Disabled saves local session',deepWork.state.sessions.length===1);
  check('Disabled never requests permission or creates', (await inspect()).requests===0&&(await inspect()).creates===0);
  {const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}$('history-options').querySelector('summary').click();await wait(80);$('calendar-enabled').click();await idle();
  check('First enabling requests access',(await inspect()).requests===1);
  check('Google source is preferred',deepWork.state.settings.calendarID==='google');
  check('Editable calendars appear in selector',$('calendar-choice').options.length===2);
  check('Old session not backfilled',(await inspect()).creates===0&&!deepWork.state.sessions[0].calendarPending);
  {const target=$('session-tab');if(target.hidden)$('progress-tab').click();target.click();}save();await idle();
  let session=deepWork.state.sessions[0], event=(await inspect()).events[session.id];
  check('Review creates exactly one event',(await inspect()).creates===1);
  check('Correct title',event.title==='Deep work · Escribir capítulo');
  check('Real wall dates including pauses',event.start===session.startedAt&&event.end===session.endedAt);
  check('Effective minutes in notes',event.notes.includes('Minutos efectivos: 12,0'));
  check('New event has result without quality or distractions',!event.notes.includes('Valoración:')&&!event.notes.includes('Distracciones:')&&event.notes.includes('Borrador terminado'));
  check('No alarms',event.alarms.length===0);
  check('External and local references stored',session.calendarEvent.externalID&&session.calendarEvent.eventID&&session.calendarEvent.calendarID==='google'&&!session.calendarPending);
  deepWork.command('finish');deepWork.tick();await idle();
  check('Repeated finish never duplicates event',(await inspect()).creates===1);
  {const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}
  const beforeFailedDelete=await inspect();deepWork.state.version=2;
  document.querySelector('.delete-session').click();await idle();
  const afterFailedDelete=await inspect();
  check('Rejected local deletion keeps its session and external event',deepWork.state.sessions.includes(session)&&deepWork.state.calendarDeletions.length===0&&Boolean(afterFailedDelete.events[session.id])&&afterFailedDelete.deletes===beforeFailedDelete.deletes);
  deepWork.state.version=1;document.querySelector('.delete-session').click();await idle();
  check('History deletion removes event',!(await inspect()).events[session.id]);
  check('Undo survives async calendar response',Boolean($('undo')));$('undo').click();await idle();
  check('Undo recreates one event',(await inspect()).creates===2&&Boolean((await inspect()).events[session.id]));
  session=deepWork.state.sessions[0];session.calendarPending=true;deepWork.checkpoint();await idle();
  check('Retry after lost acknowledgement is idempotent',(await inspect()).creates===2&&!session.calendarPending);
  await fixture({allowed:false});{const target=$('session-tab');if(target.hidden)$('progress-tab').click();target.click();}save('',2);await idle();
  let denied=deepWork.state.sessions[0];
  check('Permission denial preserves saved session',denied.objective===''&&!('quality' in denied)&&!deepWork.state.active);
  check('Permission denial remains pending',denied.calendarPending===true);
  check('Honest permission failure visible',$('storage-status').textContent.includes('No se pudo guardar en Calendario: sin permiso'));
  await fixture({allowed:true});{const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}$('calendar-enabled').click();$('calendar-enabled').click();await idle();
  check('Reenabling retries pending only',!denied.calendarPending&&(await inspect()).creates===3);
  check('Empty objective has generic title',(await inspect()).events[denied.id].title==='Deep work');
  check('New records have no invented rating',!(await inspect()).events[denied.id].notes.includes('Valoración:'));
  await fixture({failSave:true});{const target=$('session-tab');if(target.hidden)$('progress-tab').click();target.click();}save('Fallo de guardado',1);await idle();
  check('Save failure is pending and visible',deepWork.state.sessions[0].calendarPending&&$('storage-status').textContent.includes('falló el guardado'));
  await fixture({failSave:false});await idle();
  check('Save failure recovers once',(await inspect()).creates===4&&!deepWork.state.sessions[0].calendarPending);
  check('Failed saves also omit rating',!(await inspect()).events[deepWork.state.sessions[0].id].notes.includes('Valoración:'));
  // Queue an operation while deleting and immediately undoing through the real controls.
  {const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}document.querySelector('.delete-session').click();await wait(80);$('undo').click();await idle();
  check('Undo after local acknowledgement is serialized without duplicates',Object.keys((await inspect()).events).length===3&&deepWork.state.calendarDeletions.length===0);
  await fixture({allowed:false});document.querySelector('.delete-session').click();await idle();
  check('Failed deletion retained for retry',deepWork.state.calendarDeletions.length===1&&Boolean($('undo')));
  $('undo').click();await fixture({allowed:true});await idle();
  check('Failed delete plus Undo recovers',deepWork.state.calendarDeletions.length===0&&Object.keys((await inspect()).events).length===3);
  $('calendar-enabled').click();document.querySelector('.delete-session').click();await idle();$('undo').click();await idle();
  check('Undo recreates linked event even with setting disabled',Object.keys((await inspect()).events).length===3);
  $('calendar-enabled').click();await idle();
  $('calendar-choice').value='local';$('calendar-choice').dispatchEvent(new Event('change'));
  check('Chosen calendar persisted in settings',deepWork.state.settings.calendarID==='local');
  await fixture({calendars:[]});{const target=$('session-tab');if(target.hidden)$('progress-tab').click();target.click();}save('Calendario ausente');await idle();
  check('Missing calendar preserves session as pending',deepWork.state.sessions[0].calendarPending&&$('storage-status').textContent.includes('el calendario no existe'));
  await fixture({calendars:[{id:'local',title:'Personal',source:'En mi Mac'},{id:'google',title:'Trabajo',source:'Google · angel@example.com'}]});await idle();
  check('Calendar returning retries saved session',!deepWork.state.sessions[0].calendarPending);
  {const target=$('session-tab');if(target.hidden)$('progress-tab').click();target.click();}save('Deshacer cierre');await idle();
  const closed=deepWork.state.sessions[0], createsBeforeUndo=(await inspect()).creates;
  $('undo').click();await idle();
  check('Undo close retains the linked Calendar event',deepWork.state.active?.phase==='paused'&&deepWork.state.active.id===closed.id&&deepWork.state.active.reviewDraft==='Borrador terminado'&&Boolean((await inspect()).events[closed.id])&&deepWork.state.calendarDeletions.length===0);
  $('pause').click();await wait(80);$('finish').click();await idle();
  check('Refinishing restores one event with the same session ID',Boolean((await inspect()).events[closed.id])&&(await inspect()).creates===createsBeforeUndo+1&&deepWork.state.sessions.filter(s=>s.id===closed.id).length===1);
  const refinished=deepWork.state.sessions.find(record=>record.id===closed.id);
  check('Refinished event uses the new close date after resuming',new Date(refinished.endedAt)>new Date(closed.endedAt)&&(await inspect()).events[closed.id+'/2'].end===refinished.segments.at(-1).end);
  // Leave a pending save to exercise launch retry in the next process.
  await fixture({allowed:false});{const target=$('session-tab');if(target.hidden)$('progress-tab').click();target.click();}save('Pendiente al reiniciar');await idle();await fixture({allowed:true});
  deepWork.checkpoint();
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
