const checks=[], $=id=>document.getElementById(id),wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
async function ready(){const end=Date.now()+3000;do {await wait(20);} while((!deepWork.state.settings.calendarEnabled||$('upcoming-refresh').disabled||!$('calendar-sync-status').textContent.includes('Actualizado hace'))&&Date.now()<end);check('Refresh completes',deepWork.state.settings.calendarEnabled&&!$('upcoming-refresh').disabled&&$('calendar-sync-status').textContent.includes('Actualizado hace'));}
const request=(action,extra={})=>deepWork.calendarRequest(action,extra);
try {
  deepWork.state.settings.sound='silent';
  $('app-menu').open=true;$('upcoming-refresh').click();await ready();
  $('calendar-tab').click();$('schedule-calendars').open=true;await wait(150);
  const choices=[...document.querySelectorAll('#calendar-visible-choices input')];
  check('Native calendar choices have accessible labels',choices.length===2&&choices.every(node=>node.labels.length===1));
  const input=choices.find(node=>!node.checked),destination=deepWork.state.settings.calendarID;
  input.focus();input.click();await ready();
  check('Visibility preserves node, focus and write destination',input.isConnected&&document.activeElement===input&&deepWork.state.settings.calendarID===destination&&deepWork.state.settings.calendarVisibleIDs.includes(input.value));
  const free=$('start');free.click();check('Starts a local active session',Boolean(deepWork.state.active));
  $('pause').click();const active=deepWork.state.active;
  // A change immediately after a read/write must be delivered without a one-second blind spot.
  await deepWork.syncCalendar();await ready();
  input.focus();const reads=(await request('inspect')).reads;
  await request('notifyChange');await request('notifyChange');await wait(450);
  check('Native changes debounce to one read',(await request('inspect')).reads===reads+2);
  check('Background sync preserves active block, controls and focus',deepWork.state.active===active&&active.phase==='paused'&&input.isConnected&&document.activeElement===input&&$('schedule-calendars').open);
  $('upcoming-refresh').click();await ready();
  check('Explicit refresh preserves the paused session',deepWork.state.active===active&&$('calendar-sync-status').textContent.includes('Actualizado hace'));
  const start=new Date().toISOString(),end=new Date(Date.now()+600000).toISOString();
  for (const [id,isOwn,hasOtherAttendees] of [['invited',true,true],['foreign',false,false]]) {
    const original={eventID:id,calendarID:'google',title:id,start,end,notes:'original',isOwn,hasOtherAttendees};
    await request('fixture',{values:{plannedEvents:{[id]:original}}});
    const result=await request('saveSegment',{session:{id,segmentIndex:1,startedAt:start,endedAt:end,plannedEvent:original,calendarTarget:'google'}});
    const stored=await request('inspect');
    check('Unsafe planned event remains intact: '+id,Object.keys(original).every(key=>stored.plannedEvents[id][key]===original[key])&&result.event.separate==='true'&&stored.events[id]);
    const edited={...stored.events[id],title:'External edit'};
    await request('fixture',{values:{events:{...stored.events,[id]:edited}}});
    const conflict=await request('saveSegment',{session:{id,segmentIndex:1,startedAt:start,endedAt:end,calendarTarget:'google',calendarEvent:result.event}});
    check('External title edit is a conflict: '+id,conflict.error?.includes('conflicto:')&&(await request('inspect')).events[id].title==='External edit');
  }
  $('session-tab').click();$('finish').click(); await deepWork.syncCalendar();
  deepWork.state.active=null; deepWork.state.sessions=[]; deepWork.tick();
  const base=Date.now(),iso=n=>new Date(base+n*60000).toISOString();
  const next={eventID:'next',externalID:'series-next',calendarID:'google',title:'Preparar informe',start:iso(20),end:iso(50),notes:'',isOwn:true};
  const tomorrow=new Date();tomorrow.setDate(tomorrow.getDate()+1);tomorrow.setHours(10,0,0,0);
  const later={...next,eventID:'tomorrow',externalID:'series-tomorrow',title:'Revisión con equipo',isOwn:false,hasOtherAttendees:true,start:tomorrow.toISOString(),end:new Date(+tomorrow+1800000).toISOString()};
  await request('fixture',{values:{events:{},plannedEvents:{next,tomorrow:later}}});
  $('upcoming-refresh').click(); await ready(); deepWork.tick();
  check('Overlap offers primary adjust and guarded secondary move',!$('meeting-warning').hidden&&!$('meeting-adjust').hidden&&!$('meeting-move').hidden&&$('meeting-warning').getAttribute('aria-live')==='polite');
  $('meeting-move').click();
  check('Move requires confirmation and focuses it',!$('move-confirmation').hidden&&document.activeElement===$('move-confirm')&&$('move-description').textContent.includes('Solo esta ocurrencia'));
  $('move-confirmation').dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
  check('Escape cancels without moving and restores focus',document.activeElement===$('meeting-move')&&!(await request('inspect')).moves);
  $('meeting-move').click();$('move-confirm').click();
  for(let i=0;i<100&&$('move-undo').hidden;i++)await wait(20);
  check('Move changes only the selected occurrence and offers Undo',!$('move-undo').hidden&&(await request('inspect')).plannedEvents.tomorrow.start===later.start&&Date.parse((await request('inspect')).plannedEvents.next.start)>Date.parse(next.start));
  $('move-undo').click();
  for(let i=0;i<100&&!$('move-undo').hidden;i++)await wait(20);
  check('Undo restores original occurrence',Date.parse((await request('inspect')).plannedEvents.next.start)===Date.parse(next.start));
  const denied=await request('moveOccurrence',{event:later,start:iso(100),end:iso(130)});
  check('Native boundary rejects moving events with guests',Boolean(denied.error));
  if (!$('agenda').open) $('agenda-summary').click();
  for(let i=0;i<100&&document.querySelectorAll('#agenda-list li').length<2;i++)await wait(20);
  check('Agenda includes today and tomorrow from visible web list',document.querySelectorAll('#agenda-list li').length===2&&$('agenda-list').textContent.includes('Mañana'));
  const row=[...document.querySelectorAll('#agenda-list li')].find(row=>row.textContent.includes(later.title));
  row.querySelector('select').value='shallow';row.querySelector('select').dispatchEvent(new Event('change'));
  const startLater=[...document.querySelectorAll('#agenda-list li')].find(row=>row.textContent.includes(later.title)).querySelector('button');
  startLater.click();for(let i=0;i<100&&!deepWork.state.active;i++)await wait(20);
  check('Any agenda block starts with its plan and series classification',deepWork.state.active?.plannedEvent.eventID==='tomorrow'&&deepWork.state.active.kind==='shallow'&&deepWork.state.active.targetMs===1800000);
  await deepWork.syncCalendar();
  check('Invited agenda block creates separate segment and preserves source',(await request('inspect')).plannedEvents.tomorrow.start===later.start&&deepWork.state.active.segments[0].calendarEvent.separate==='true');
  check('Agenda start hands keyboard focus to Pause',document.activeElement===$('pause'));
  if (!$('agenda').open) $('agenda-summary').click();await wait(100);
  check('Agenda cannot start a second session', [...document.querySelectorAll('#agenda-list li button')].every(button=>button.disabled)&&!$('agenda-active').hidden);
  await request('fixture',{values:{allowed:false}});await deepWork.syncCalendar();await wait(20);
  let notices=0;const observer=new MutationObserver(()=>notices++);observer.observe($('calendar-notice'),{childList:true,subtree:true,characterData:true});
  check('Permission failure is visible outside options',$('agenda-sync').textContent.includes('sin permiso'));
  const afterFirst=notices;await deepWork.syncCalendar();await wait(20);
  check('Repeated synchronization does not repeat the same error notice',notices===afterFirst);observer.disconnect();
  await request('fixture',{values:{allowed:true}});
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
