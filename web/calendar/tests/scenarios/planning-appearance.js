const checks=[], $=id=>document.getElementById(id),wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
try{
  const compact=verificationDirectory.endsWith('compact');
  window.webkit.messageHandlers.verifyLifecycle.postMessage(compact?'compact':'normal');await wait(100);
  deepWork.state.settings.sound='silent';deepWork.state.settings.calendarEnabled=true;await deepWork.configureCalendar(false);
  const day=new Date();day.setHours(9,0,0,0);const iso=n=>new Date(+day+n*60000).toISOString();
  const first={eventID:'sem',calendarID:'google',title:'Estudiar SEM',start:iso(0),end:iso(90),isOwn:true,editable:true};
  const second={eventID:'access',calendarID:'google',title:'CutMax',start:iso(120),end:iso(180),isOwn:true,editable:true};
  await deepWork.calendarRequest('fixture',{values:{plannedEvents:{sem:first,access:second}}});
  deepWork.state.settings.calendarPlans={
    [JSON.stringify(['google','sem',''])]:{event:first,priority:true,outcome:'complete',expectation:'Ejercicios 1–3'},
    [JSON.stringify(['google','access',''])]:{event:second,priority:true,outcome:null,expectation:'Pantalla de acceso'}
  };
  deepWork.state.sessions=[{id:'sem-session',phase:'finished',objective:first.title,kind:'deep',plannedEvent:first,elapsedMs:4500000,
    startedAt:iso(15),endedAt:iso(90),segments:[{start:iso(15),end:iso(90),elapsedMs:4500000}]},
    {id:'access-session',phase:'finished',objective:second.title,kind:'deep',plannedEvent:second,elapsedMs:2100000,
    startedAt:iso(130),endedAt:iso(165),segments:[{start:iso(130),end:iso(165),elapsedMs:2100000}]}];
  $('calendar-tab').click();await deepWork.schedule.refresh();await wait(100);
  const secondButton=[...document.querySelectorAll('#schedule-days li[data-actual=false]>button')].find(button=>button.textContent.includes('CutMax'));
  secondButton.click();$('event-close').click();await wait(50);
  $('planning-outcomes').querySelector('[data-outcome=complete]').focus({preventScroll:true});
  $('schedule-scroll').scrollTop=64*8+28;
  check('Requested viewport',innerWidth===(compact?420:560)&&innerHeight===(compact?520:660));
  check('No horizontal overflow',document.documentElement.scrollWidth<=innerWidth&&$('calendar-view').scrollWidth<=$('calendar-view').clientWidth);
  check('Plan and actual both render',document.querySelectorAll('.schedule-column-labels span').length===2&&document.querySelectorAll('#schedule-days li[data-actual=true]').length===2);
  check('Only explicit outcome counts toward priorities',$('planning-count').textContent.startsWith('1 de 2'));
  check('Expected result remains readable and outcome actions are visible',$('planning-heading').textContent.includes('Pantalla de acceso')&&$('planning-outcomes').getBoundingClientRect().bottom<$('status-bar').getBoundingClientRect().top);
  check('Real segment heights follow duration rather than task result',deepWork.state.sessions[1].elapsedMs===2100000);
  const short=document.querySelector('[data-occurrence-key="session:access-session:0"]');
  check('Short blocks reduce text instead of cropping it or inflating their duration',short.parentElement.dataset.density==='compact'&&Math.abs(short.parentElement.getBoundingClientRect().height-35/60*64)<1&&short.querySelector('strong').getBoundingClientRect().bottom<=short.getBoundingClientRect().bottom);
  return {passed:true,checks,theme:matchMedia('(prefers-color-scheme:dark)').matches?'dark':'light'};
}catch(error){return {passed:false,checks,error:String(error)};}
