const checks=[], $=id=>document.getElementById(id), wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
async function until(test,timeoutMs=750){
  const deadline=Date.now()+timeoutMs;
  do{if(await test())return true;await wait(50);}while(Date.now()<deadline);
  throw Error('Timeout: '+test+' · '+$('storage-status').textContent);
}
const request=(action,extra={})=>deepWork.calendarRequest(action,extra);
const fixture=values=>request('fixture',{values}), inspect=()=>request('inspect');
async function refresh(){ $('upcoming-refresh').click();await until(()=>$('upcoming-refresh').disabled===false); }
async function idle(){await wait(80);await deepWork.syncCalendar();await wait(80);}
const base=Date.now()+300000, iso=n=>new Date(base+n*60000).toISOString();
const event={eventID:'plan-1',externalID:'external-plan-1',calendarID:'google',title:'Preparar <presentación>',start:iso(0),end:iso(90),isOwn:true,notes:'Notas originales',url:'https://example.test/plan',alarms:['original'],allDay:false};
try{
  deepWork.state.settings.sound='silent';
  check('Disconnected calendar never requests access',(await inspect()).requests===0);
  const events={
    later:{...event,eventID:'later',start:iso(120),end:iso(150)},
    allDay:{...event,eventID:'allDay',start:iso(-60),allDay:true},
    other:{...event,eventID:'other',start:iso(-60),calendarID:'local'},
    own:{...event,eventID:'own',start:iso(-60),url:'deepwork://session/own'},
    expired:{...event,eventID:'expired',start:iso(-120),end:iso(-65)},
    distant:{...event,eventID:'distant',start:iso(8*1440),end:iso(8*1440+90)},
    'plan-1':event
  };
  await fixture({plannedEvents:events});
  $('upcoming-refresh').click();await until(()=>$('upcoming').hidden===false);
  check('Connect is explicit and prefers the existing Google destination',(await inspect()).requests===1&&deepWork.state.settings.calendarID==='google');
  check('Nearest timed event is real text, not HTML',$('upcoming').title.includes(event.title)&&!$('upcoming-title').children.length);
  check('Plan-preserving behavior is available in tooltip',$('start').title.includes('tramos separados'));
  $('app-menu').open=true;
  const override=[...document.querySelectorAll('#event-overrides select')].find(select=>select.getAttribute('aria-label').includes(event.title));
  override.value='hidden';override.dispatchEvent(new Event('change'));
  check('Hidden series is not offered for focus',$('upcoming').hidden);
  const restoreOverride=[...document.querySelectorAll('#event-overrides select')].find(select=>select.getAttribute('aria-label').includes(event.title));
  restoreOverride.value='deep';restoreOverride.dispatchEvent(new Event('change'));
  check('Restoring deep series offers its derived focus again',!$('upcoming').hidden);
  $('app-menu').open=false;
  const preferences={minutes:deepWork.state.settings.minutes,mode:deepWork.state.settings.mode};
  const before=await inspect();
  $('start').click();$('start').click();await until(()=>deepWork.state.active);
  const active=deepWork.state.active;
  check('Start uses the entire planned block and title',active.objective===event.title&&active.targetMs===90*60000&&active.mode==='timer');
  check('Start preserves free-session preferences',deepWork.state.settings.minutes===preferences.minutes&&deepWork.state.settings.mode===preferences.mode);
  check('Start keeps immutable plan and uses a separate actual event',active.plannedEvent.start===event.start&&active.calendarTarget==='google'&&active.calendarEvent.separate==='true');
  await idle();
  check('Start leaves the source plan intact and writes a live actual segment',(await inspect()).creates===1&&(await inspect()).events[active.id].notes==='En curso'&&(await inspect()).plannedEvents['plan-1'].notes===event.notes);
  await wait(1100);
  check('Active session hides upcoming and prevents a second start',$('upcoming').inert&&getComputedStyle($('upcoming')).visibility==='hidden'&&deepWork.state.active===active);
  const runningReads=(await inspect()).reads, runningObjective=$('objective').value;
  await request('notifyChange');await request('notifyChange');await wait(450);
  check('Store changes reread while the session is running',(await inspect()).reads===runningReads+1);
  check('Running sync preserves the session and objective',deepWork.state.active===active&&active.phase==='running'&&$('objective').value===runningObjective);
  active.elapsedMs=12*60000;active.segments[0].elapsedMs=12*60000;$('finish').click();await idle();
  let record=deepWork.state.sessions[0], saved=(await inspect()).events[active.id], source=(await inspect()).plannedEvents['plan-1'];
  check('Finish updates the same actual event without changing the plan',(await inspect()).creates===1&&saved.start===record.startedAt&&saved.end===record.endedAt&&!record.calendarPending&&source.start===event.start&&source.end===event.end);
  check('Finish preserves all unrelated source fields and records effective time separately',source.title===event.title&&source.url===event.url&&source.alarms[0]==='original'&&source.notes==='Notas originales'&&saved.notes.includes('Minutos efectivos: 12,0'));
  $('undo').click();await idle();
  saved=(await inspect()).events[active.id];
  check('Undo close retains actual first segment and paused session',saved.start===record.segments[0].start&&saved.end===record.segments[0].end&&deepWork.state.active?.phase==='paused');
  $('pause').click();$('finish').click();await idle();
  record=deepWork.state.sessions[0];
  check('Refinish adds only the resumed actual segment',(await inspect()).creates===2&&!record.calendarPending&&(await inspect()).plannedEvents['plan-1'].start===event.start);
  $('progress-tab').click();document.querySelector('.delete-session').click();await idle();
  check('Deleting history removes actual segments while preserving the owner plan',(await inspect()).plannedEvents['plan-1'].start===event.start&&(await inspect()).deletes===2);
  $('undo').click();await idle();
  check('Undo history deletion recreates both actual segments once',(await inspect()).plannedEvents['plan-1'].start===event.start&&(await inspect()).creates===4);
  $('session-tab').click();
  // A changed event must be re-read before starting; a disappeared event never starts from stale UI.
  await fixture({plannedEvents:{'plan-1':event}});await refresh();
  await fixture({plannedEvents:{}});$('start').click();await wait(150);
  check('Removed event cannot start a stale session',!deepWork.state.active&&$('upcoming').hidden);
  await fixture({allowed:false});await refresh();
  check('Permission failure is visible without another permission request',$('calendar-notice').textContent.includes('sin permiso')&&(await inspect()).requests===1);
  await fixture({allowed:true,plannedEvents:{'plan-1':event}});await refresh();
  $('start').click();await until(()=>deepWork.state.active);
  const linked=deepWork.state.active;
  // Failure must affect an UPDATE, after native creation and its local acknowledgement.
  check('Actual segment is created and synchronized before failure injection',await until(async()=>{
    const current=await inspect(), segment=linked.segments[0], reference=segment.calendarEvent;
    return current.creates===5&&Boolean(current.events[linked.id])&&!linked.calendarPending&&!segment.calendarPending
      &&reference?.eventID==='local-'+linked.id&&reference.calendarID==='google'&&reference.separate==='true'
      &&linked.calendarEvent?.eventID===reference.eventID;
  },3000));
  const createdActual=JSON.stringify((await inspect()).events[linked.id]);
  await fixture({plannedEvents:{'plan-1':{...event,notes:'Cambio externo'}}});
  await fixture({failSave:true});
  $('finish').click();await idle();
  check('External plan edits are preserved while a failed real-segment write stays pending',deepWork.state.sessions[0].calendarPending&&(await inspect()).plannedEvents['plan-1'].notes==='Cambio externo'&&(await inspect()).creates===5);
  check('Failed update preserves local history',deepWork.state.sessions[0].id===linked.id&&deepWork.state.sessions[0].calendarPending);
  check('Failed update retains the already created actual event',JSON.stringify((await inspect()).events[linked.id])===createdActual);
  await fixture({failSave:false});await idle();
  check('Retry updates the same actual event without duplicating or overwriting the plan',!deepWork.state.sessions[0].calendarPending&&(await inspect()).creates===5&&(await inspect()).plannedEvents['plan-1'].notes==='Cambio externo');
  check('Retry acknowledges the same actual event with the finished segment',deepWork.state.sessions[0].segments[0].calendarEvent.eventID==='local-'+linked.id&&(await inspect()).events[linked.id].end===deepWork.state.sessions[0].segments[0].end&&JSON.stringify((await inspect()).events[linked.id])!==createdActual);
  const actualEvents=(await inspect()).events;actualEvents[linked.id].notes='Cambio externo del tramo';
  await fixture({events:actualEvents});
  $('add-note').click();$('result').value='Resultado local';$('note-form').dispatchEvent(new Event('submit',{bubbles:true,cancelable:true}));await idle();
  check('External changes to the actual segment produce a protected conflict',deepWork.state.sessions[0].calendarPending&&deepWork.state.sessions[0].segments[0].calendarConflict&&(await inspect()).events[linked.id].notes==='Cambio externo del tramo');
  await fixture({plannedEvents:{}});await idle();
  check('Missing linked plan is never recreated while actual conflict stays pending',deepWork.state.sessions[0].calendarPending&&(await inspect()).creates===5);
  await fixture({plannedEvents:{'plan-1':event}});await idle();
  check('Conflict does not retry even after external data returns',deepWork.state.sessions[0].calendarPending&&deepWork.state.sessions[0].segments.some(segment=>segment.calendarConflict)&&(await inspect()).creates===5);
  $('undo').click();await idle();
  check('Linked session can remain paused across restart',deepWork.state.active?.plannedEvent.eventID==='plan-1'&&deepWork.state.active.phase==='paused');
  // F1: separate read selection, bounded range and the real native debounce seam while active.
  const localEvent={...event,eventID:'visible-local',calendarID:'local',title:'Reunión visible',isOwn:false,hasOtherAttendees:true};
  await fixture({plannedEvents:{'plan-1':event,'visible-local':localEvent}});
  $('calendar-tab').click();await deepWork.schedule.refresh();$('schedule-calendars').open=true;
  const choices=[...document.querySelectorAll('#calendar-visible-choices input')];
  check('Visible selection defaults to write calendar',choices.length===2&&choices.filter(input=>input.checked).length===1&&deepWork.state.settings.calendarVisibleIDs[0]==='google');
  choices[0].focus();choices[0].click();await wait(100);
  check('Changing visibility preserves the checkbox and its keyboard focus',choices[0].isConnected&&document.activeElement===choices[0]);
  check('Read selection leaves write destination intact',deepWork.state.settings.calendarID==='google'&&deepWork.state.settings.calendarVisibleIDs.includes('local'));
  check('Overrides include all visible calendars',[...document.querySelectorAll('#event-overrides select')].some(select=>select.getAttribute('aria-label').includes(localEvent.title)));
  const selectedInput=document.querySelector('#calendar-visible-choices input');selectedInput.focus();
  const paused=deepWork.state.active, readBefore=(await inspect()).reads, refreshBefore=(await inspect()).refreshes;
  await wait(1100);
  await request('notifyChange');await request('notifyChange');await request('notifyChange');
  await wait(450);
  const notified=await inspect();
  check('Native store changes debounce to one automatic read',notified.reads===readBefore+2&&notified.refreshes===refreshBefore);
  check('Automatic read preserves active session and focused menu control',deepWork.state.active===paused&&paused.phase==='paused'&&document.activeElement===selectedInput&&$('schedule-calendars').open);
  const range=await request('upcoming',{calendarID:'google',calendarVisibleIDs:['local'],start:iso(-1),end:iso(91)});
  check('Explicit range returns only selected calendar',range.events.length===1&&range.events[0].calendarID==='local');
  const missing=await request('upcoming',{calendarID:'google',calendarVisibleIDs:['local','missing'],start:iso(-1),end:iso(91)});
  check('Missing visible calendar is omitted with warning',!missing.error&&missing.events.length===1&&Boolean(missing.warning));
  const empty=await request('upcoming',{calendarID:'google',calendarVisibleIDs:[],start:iso(-1),end:iso(91)});
  check('Empty visible list never reads every calendar',empty.events.length===0);
  check('Invalid range fails safely',Boolean((await request('upcoming',{calendarID:'google',start:'bad'})).error));
  deepWork.calendarChanged({reason:'foreground'});await wait(100);
  check('Foreground requests real source refresh',(await inspect()).refreshes===refreshBefore+1);
  $('session-tab').click();
  const forcedBefore=(await inspect()).refreshes;await refresh();
  check('Refresh button requests sources and exposes status',(await inspect()).refreshes===forcedBefore+1&&$('calendar-sync-status').textContent.includes('Actualizado hace'));
  $('app-menu').open=false;
  await deepWork.checkpoint();
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
