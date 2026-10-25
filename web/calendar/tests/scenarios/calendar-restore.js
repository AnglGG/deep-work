const checks=[],$=id=>document.getElementById(id),wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
try{
  await wait(300);await deepWork.syncCalendar();
  check('Calendar choice survives process restart',deepWork.state.settings.calendarID==='local');
  check('Startup retries pending',!deepWork.state.sessions[0].calendarPending&&deepWork.state.sessions[0].calendarEvent.calendarID==='local');
  const before=await deepWork.calendarRequest('inspect');await deepWork.syncCalendar();
  check('Launch retry has no duplicates',(await deepWork.calendarRequest('inspect')).creates===before.creates);
  check('Startup does not ask permission',before.requests===3);
  await deepWork.calendarRequest('fixture',{values:{calendars:[{id:'google',title:'Trabajo',source:'Google'},{id:'default',title:'Personal',source:'En mi Mac'}],defaultID:'default'}});
  await deepWork.configureCalendar(false);
  check('Missing selected calendar falls back to default',deepWork.state.settings.calendarID==='default');
  check('Missing calendar warning is visible',$('storage-status').textContent.includes('ya no está disponible'));
  {const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}
  check('Fallback reflected in selector',$('calendar-choice').value==='default');
  deepWork.checkpoint();return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
