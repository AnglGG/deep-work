const checks=[],$=id=>document.getElementById(id),wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
try {
  const compact=verificationDirectory.includes('compact');
  window.webkit.messageHandlers.verifyLifecycle.postMessage(compact?'compact':'normal');await wait(100);
  deepWork.state.settings.sound='silent';
  const start=new Date();start.setHours(18,0,0,0);if(+start<Date.now())start.setTime(Date.now()+1800000);
  const tomorrow=new Date();tomorrow.setDate(tomorrow.getDate()+1);tomorrow.setHours(10,0,0,0);
  const events={today:{eventID:'today',externalID:'today',calendarID:'google',calendarTitle:'Trabajo',title:'Preparar la presentación',start:start.toISOString(),end:new Date(+start+3600000).toISOString(),isOwn:true},tomorrow:{eventID:'tomorrow',externalID:'tomorrow',calendarID:'google',calendarTitle:'Trabajo',title:'Revisión del proyecto con el equipo',start:tomorrow.toISOString(),end:new Date(+tomorrow+1800000).toISOString(),isOwn:false,hasOtherAttendees:true}};
  await deepWork.calendarRequest('fixture',{values:{plannedEvents:events}});
  deepWork.state.settings.calendarEnabled=true;await deepWork.configureCalendar();
  if (!$('agenda').open) $('agenda-summary').click();for(let i=0;i<200&&(document.querySelectorAll('#agenda-list li').length<2||$('agenda-refresh').disabled);i++)await wait(25);
  check('Agenda query settles before evaluating its retained rows',!$('agenda-refresh').disabled);
  const panel=document.querySelector('.agenda-panel');panel.scrollIntoView({block:'end'});await wait(50);const box=panel.getBoundingClientRect();
  check('Agenda shows both days and actionable blocks',document.querySelectorAll('#agenda-list li').length===2&&document.querySelectorAll('#agenda-list li button').length===2);
  check('Agenda panel fits the viewport',box.left>=0&&box.right<=innerWidth&&box.top>=0&&box.bottom<=innerHeight&&panel.scrollWidth<=panel.clientWidth);
  check('Agenda scroll stays below header and never overlays the dial',$('session-view').getBoundingClientRect().top>=document.querySelector('header').getBoundingClientRect().bottom&&box.top>=$('dial').getBoundingClientRect().bottom);
  check('Page has no overflow',document.documentElement.scrollWidth<=innerWidth&&document.documentElement.scrollHeight<=innerHeight);
  check('Sync status is visible outside options',$('agenda-sync').textContent.includes('Actualizado hace')&&!$('app-menu').open);
  const select=document.querySelector('#agenda-list select');select.focus();
  check('Series classification uses a labelled native select',document.activeElement===select&&select.options.length===3&&select.getAttribute('aria-label').includes('serie'));
  const sheet=new CSSStyleSheet();sheet.replaceSync(verificationStylesheet.replaceAll(':focus-visible','[data-verification-focus]'));document.adoptedStyleSheets=[sheet];select.dataset.verificationFocus='true';
  check('Shipping focus remains visible',getComputedStyle(select).outlineStyle==='solid');
  return {passed:true,checks,theme:matchMedia('(prefers-color-scheme:dark)').matches?'dark':'light'};
}catch(error){return {passed:false,checks,error:String(error)};}
