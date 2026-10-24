const checks=[], $=id=>document.getElementById(id), wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
async function until(test){for(let n=0;n<70;n++){if(test())return;await wait(30);}throw Error('Timeout: '+test);}
const inspect=()=>deepWork.calendarRequest('inspect');
const originalNow=Date.now;
// Keep both nonoverlapping events on one local day, even when verification runs near midnight.
const fixtureDay=new Date(originalNow());fixtureDay.setHours(12,0,0,0);
let now=fixtureDay.getTime();
try{
  Date.now=()=>now;
  deepWork.state.settings.sound='silent';deepWork.state.settings.calendarEnabled=true;await deepWork.configureCalendar(false);
  const start=new Date(now+300000).toISOString(),end=new Date(now+3900000).toISOString();
  deepWork.state.settings.calendarVisibleIDs=['local'];
  const plan={eventID:'priority',externalID:'priority-external',calendarID:'local',title:'Pantalla de acceso',start,end,isOwn:true,editable:true,notes:'Compromiso original'};
  await deepWork.calendarRequest('fixture',{values:{plannedEvents:{priority:plan}}});
  $('calendar-tab').click();await deepWork.schedule.refresh();
  const button=()=>[...document.querySelectorAll('#schedule-days li>button')].find(node=>node.textContent.includes(plan.title)&&!node.parentElement.dataset.actual.includes('true'));
  button().click();$('plan-priority').click();
  await until(()=>!$('plan-priority').disabled&&Object.values(deepWork.state.settings.calendarPlans||{}).some(entry=>entry.priority));
  $('plan-expectation').value='Acceso terminado';$('plan-expectation').dispatchEvent(new Event('change'));
  await until(()=>!$('plan-expectation').disabled&&Object.values(deepWork.state.settings.calendarPlans)[0].expectation==='Acceso terminado');
  check('Priority and expected result persist locally without changing Calendar',((await inspect()).updates||0)===0&&(await inspect()).plannedEvents.priority.notes===plan.notes);
  $('plan-expectation').focus();$('plan-expectation').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',metaKey:true,bubbles:true,cancelable:true}));
  check('Enter in the local goal never starts a session or submits the external event',!deepWork.state.active&&$('event-editor').matches(':popover-open')&&((await inspect()).updates||0)===0);
  $('event-start-block').click();await until(()=>deepWork.state.active);await deepWork.syncCalendar();
  const active=deepWork.state.active;now=active.since+120000;Date.now=()=>now;
  $('finish').click();await until(()=>!deepWork.state.active);await deepWork.syncCalendar();
  const record=deepWork.state.sessions[0],before=record.elapsedMs;
  check('Finishing records time without declaring the result complete',!Object.values(deepWork.state.settings.calendarPlans)[0].outcome&&before>=120000);
  let fake=await inspect();
  check('Source plan remains intact while the real segment has its own event',fake.plannedEvents.priority.start===start&&fake.plannedEvents.priority.end===end&&fake.plannedEvents.priority.notes===plan.notes&&fake.events[record.id]&&record.calendarEvent.separate==='true');
  $('review-plan').click();await deepWork.schedule.refresh();
  check('Day view separates planned and actual columns',document.querySelectorAll('.schedule-column-labels span').length===2&&document.querySelector('#schedule-days li[data-actual=true]')&&document.querySelector('#schedule-days li[data-actual=false]'));
  check('Actual work follows its visible plan even with a separate hidden write calendar',record.calendarTarget==='google'&&deepWork.state.settings.calendarVisibleIDs.join()==='local'&&document.querySelector('#schedule-days li[data-actual=true]'));
  check('Optional result panel uses the expected outcome and real saved time',!$('planning-review').hidden&&$('planning-heading').textContent.includes('Acceso terminado')&&$('planning-recorded').textContent.includes('min'));
  const choose=value=>$('planning-outcomes').querySelector('[data-outcome="'+value+'"]');
  choose('complete').click();await until(()=>$('planning-count').textContent.startsWith('1 de 1'));
  check('Completion confirms the selected priority with the approved accent',choose('complete').getAttribute('aria-pressed')==='true'&&$('planning-feedback').classList.contains('achieved'));
  choose('complete').click();await wait(60);
  check('Repeated completion adds no sessions or minutes',deepWork.state.sessions.length===1&&deepWork.state.sessions[0].elapsedMs===before);
  choose('partial').click();await until(()=>$('planning-count').textContent.startsWith('0 de 1'));
  check('Correcting to partial reverses progress and keeps work',record.elapsedMs===before&&$('planning-feedback').textContent.includes('Avance conservado'));
  choose('missed').click();await until(()=>!choose('missed').disabled&&choose('missed').getAttribute('aria-pressed')==='true');
  check('Not done remains explicit without removing recorded work',$('planning-feedback').textContent.includes('No hecho')&&record.elapsedMs===before);
  $('planning-clear').click();await until(()=>!choose('complete').disabled&&!Object.values(deepWork.state.settings.calendarPlans)[0].outcome);
  check('A result can return to pending review',choose('complete').getAttribute('aria-pressed')==='false');
  choose('complete').click();await until(()=>$('planning-count').textContent.startsWith('1 de 1'));
  const date=deepWork.schedule.snapshot().range;
  fake=await inspect();fake.plannedEvents.priority.title='Cambio externo';
  await deepWork.calendarRequest('fixture',{values:{plannedEvents:fake.plannedEvents}});await deepWork.schedule.refresh();
  check('External changes preserve the original comparison and local outcome',button()&&Object.values(deepWork.state.settings.calendarPlans)[0].outcome==='complete'&&(await inspect()).plannedEvents.priority.title==='Cambio externo');
  check('Result buttons remain above music with no horizontal overflow',$('planning-outcomes').getBoundingClientRect().bottom<$('status-bar').getBoundingClientRect().top&&document.documentElement.scrollWidth<=innerWidth);
  window.webkit.messageHandlers.verifyLifecycle.postMessage('wide');await wait(120);await deepWork.schedule.setMode('week');
  const weekRows=[...document.querySelectorAll('#schedule-days li[data-actual]')];
  check('Week never treats earlier actual work as overlapping a later nonoverlapping plan',deepWork.schedule.snapshot().mode==='week'&&weekRows.length===2&&weekRows.every(row=>row.style.width.includes('100%')));
  await deepWork.schedule.setMode('day');window.webkit.messageHandlers.verifyLifecycle.postMessage('normal');await wait(80);
  await deepWork.checkpoint();return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}finally{Date.now=originalNow;}
