const checks=[], $=id=>document.getElementById(id), wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
async function until(test){for(let i=0;i<15;i++){if(test())return;await wait(50);}throw Error('Timeout: '+test+' · '+$('storage-status').textContent);}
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
  check('Completion behavior is available in tooltip',$('start').title.includes('actualiza este evento'));
  $('app-menu').open=true;
  const override=[...document.querySelectorAll('#event-overrides select')].find(select=>select.getAttribute('aria-label').includes(event.title));
  override.value='meeting';override.dispatchEvent(new Event('change'));
  check('Manual meeting override removes focus chip',$('upcoming').hidden);
  const restoreOverride=[...document.querySelectorAll('#event-overrides select')].find(select=>select.getAttribute('aria-label').includes(event.title));
  restoreOverride.value='focus';restoreOverride.dispatchEvent(new Event('change'));
  check('Manual focus override restores focus chip',!$('upcoming').hidden);
  $('app-menu').open=false;
  const preferences={minutes:deepWork.state.settings.minutes,mode:deepWork.state.settings.mode};
  const before=await inspect();
  $('start').click();$('start').click();await until(()=>deepWork.state.active);
  const active=deepWork.state.active;
  check('Start uses the entire planned block and title',active.objective===event.title&&active.targetMs===90*60000&&active.mode==='timer');
  check('Start preserves free-session preferences',deepWork.state.settings.minutes===preferences.minutes&&deepWork.state.settings.mode===preferences.mode);
  check('Start keeps immutable plan and original reference',active.plannedEvent.start===event.start&&active.calendarTarget==='google'&&active.calendarEvent.eventID===event.eventID);
  check('Start writes nothing to Calendar',(await inspect()).updates===before.updates&&(await inspect()).creates===0);
  check('Active session hides upcoming and prevents a second start',$('upcoming').inert&&getComputedStyle($('upcoming')).visibility==='hidden'&&deepWork.state.active===active);
  active.elapsedMs=12*60000;$('finish').click();await idle();
  let record=deepWork.state.sessions[0], saved=(await inspect()).plannedEvents['plan-1'];
  check('Finish updates one existing event without a new event',(await inspect()).creates===0&&saved.start===record.startedAt&&saved.end===record.endedAt&&!record.calendarPending);
  check('Finish preserves unrelated event fields and planned notes',saved.title===event.title&&saved.url===event.url&&saved.alarms[0]==='original'&&saved.notes.includes('Notas originales')&&saved.notes.includes(event.start)&&saved.notes.includes('Minutos efectivos: 12,0'));
  $('undo').click();await idle();
  saved=(await inspect()).plannedEvents['plan-1'];
  check('Undo close restores original plan and paused session',saved.start===event.start&&saved.end===event.end&&saved.notes===event.notes&&deepWork.state.active?.phase==='paused');
  $('pause').click();$('finish').click();await idle();
  record=deepWork.state.sessions[0];
  check('Refinish reuses the same event',(await inspect()).creates===0&&!record.calendarPending&&(await inspect()).plannedEvents['plan-1'].start===record.startedAt);
  $('progress-tab').click();document.querySelector('.delete-session').click();await idle();
  check('Deleting history restores plan rather than deleting the owner event',(await inspect()).plannedEvents['plan-1'].start===event.start&&(await inspect()).deletes===0);
  $('undo').click();await idle();
  check('Undo history deletion reapplies real times once',(await inspect()).plannedEvents['plan-1'].start===record.startedAt&&(await inspect()).creates===0);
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
  await fixture({plannedEvents:{'plan-1':{...event,notes:'Cambio externo'}}});
  $('finish').click();await idle();
  check('External edits are preserved and stay pending',deepWork.state.sessions[0].calendarPending&&(await inspect()).plannedEvents['plan-1'].notes==='Cambio externo'&&(await inspect()).creates===0);
  await fixture({plannedEvents:{}});await idle();
  check('Missing linked event stays pending and is never recreated',deepWork.state.sessions[0].calendarPending&&(await inspect()).creates===0);
  await fixture({plannedEvents:{'plan-1':event},failSave:true});await idle();
  check('Failed update preserves local history',deepWork.state.sessions[0].id===linked.id&&deepWork.state.sessions[0].calendarPending);
  await fixture({failSave:false});await idle();
  check('Retry updates original without duplication',!deepWork.state.sessions[0].calendarPending&&(await inspect()).creates===0);
  $('undo').click();await idle();
  check('Linked session can remain paused across restart',deepWork.state.active?.plannedEvent.eventID==='plan-1'&&deepWork.state.active.phase==='paused');
  await deepWork.checkpoint();
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
