const checks=[],session={id:crypto.randomUUID(),objective:'Prueba de Calendario (temporal)',startedAt:new Date().toISOString(),endedAt:new Date(Date.now()+60000).toISOString(),elapsedMs:60000,quality:3,interruptions:0,result:'Prueba de integración. Se elimina al terminar.'};
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
let error;
try{
  check('Full access and selected calendar available',await deepWork.configureCalendar(true));
  session.calendarTarget=deepWork.state.settings.calendarID;
  // A durable cleanup record is retained if the process is interrupted.
  deepWork.state.calendarDeletions.push(session);deepWork.checkpoint();
  const result=await deepWork.calendarRequest('save',{session});
  check('One minute test event saved',!result.error&&Boolean(result.event));
  session.calendarEvent=result.event;deepWork.checkpoint();
  check('EventKit finds saved event',(await deepWork.calendarRequest('exists',{session})).exists===true);
}catch(e){error=String(e);}
finally{
  if(session.calendarTarget){
    const removed=await deepWork.calendarRequest('delete',{session});
    checks.push({name:'Test event deleted',passed:!removed.error});
    const absent=await deepWork.calendarRequest('exists',{session});
    checks.push({name:'EventKit confirms deletion',passed:absent.exists===false});
    if(!removed.error&&absent.exists===false){deepWork.state.calendarDeletions=[];deepWork.checkpoint();}
  }
}
return {passed:!error&&checks.every(c=>c.passed),checks,error:error||'',testSession:session};
