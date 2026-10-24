const checks=[], $=id=>document.getElementById(id),wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
try{
  const active=deepWork.state.active;
  check('Visible calendars survive restart independently of destination',deepWork.state.settings.calendarVisibleIDs.includes('local')&&deepWork.state.settings.calendarVisibleIDs.includes('google')&&deepWork.state.settings.calendarID==='google');
  check('Manual classification survives restart',Object.values(deepWork.state.settings.calendarOverrides).includes('deep'));
  check('Restored linked plan retains original dates and reference',active?.phase==='paused'&&active.plannedEvent.eventID==='plan-1'&&active.calendarEvent.calendarID==='google'&&active.plannedEvent.notes==='Notas originales');
  check('Upcoming remains hidden while a session is restored',$('upcoming').hidden||$('upcoming').inert);
  $('pause').click();$('finish').click();await wait(100);await deepWork.syncCalendar();
  const fake=await deepWork.calendarRequest('inspect'),record=deepWork.state.sessions[0];
  check('Restored conflict stays protected while the resumed segment is saved',record.calendarPending&&record.segments[0].calendarConflict&&record.segments.at(-1).calendarEvent&&fake.creates===6&&fake.plannedEvents['plan-1'].start===active.plannedEvent.start);
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
