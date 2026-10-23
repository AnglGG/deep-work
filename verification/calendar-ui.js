const checks=[], $=id=>document.getElementById(id),wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
async function ready(){const end=Date.now()+3000;do {await wait(20);} while((!deepWork.state.settings.calendarEnabled||$('upcoming-refresh').disabled||!$('calendar-sync-status').textContent.includes('Actualizado hace'))&&Date.now()<end);check('Refresh completes',deepWork.state.settings.calendarEnabled&&!$('upcoming-refresh').disabled&&$('calendar-sync-status').textContent.includes('Actualizado hace'));}
const request=(action,extra={})=>deepWork.calendarRequest(action,extra);
try {
  deepWork.state.settings.sound='silent';
  $('app-menu').open=true;$('upcoming-refresh').click();await ready();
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
  check('Native changes debounce to one read',(await request('inspect')).reads===reads+1);
  check('Background sync preserves active block, controls and focus',deepWork.state.active===active&&active.phase==='paused'&&input.isConnected&&document.activeElement===input&&$('app-menu').open);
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
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
