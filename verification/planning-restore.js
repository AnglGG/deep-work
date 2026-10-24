const checks=[], $=id=>document.getElementById(id),wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
try{
  $('calendar-tab').click();await deepWork.schedule.refresh();await wait(80);
  const saved=Object.values(deepWork.state.settings.calendarPlans||{})[0];
  check('Priority expectation and reviewed outcome survive restart',saved.priority&&saved.expectation==='Acceso terminado'&&saved.outcome==='complete');
  check('Restored progress is not counted twice',$('planning-count').textContent.startsWith('1 de 1')&&deepWork.state.sessions.length===1);
  check('Source event still has its external change',(await deepWork.calendarRequest('inspect')).plannedEvents.priority.title==='Cambio externo');
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
