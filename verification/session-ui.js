const checks=[], $=id=>document.getElementById(id);
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
function key(node,value){node.dispatchEvent(new KeyboardEvent('keydown',{key:value,bubbles:true,cancelable:true}));}
try {
  deepWork.state.settings.sound='silent';
  $('clock').click();
  let input=$('clock').querySelector('input');
  check('Duration opens with a focused editable value',input&&document.activeElement===input);
  const original=deepWork.state.settings.minutes;
  input.value='37';key(input,'Enter');
  check('Enter commits duration and closes editor',deepWork.state.settings.minutes===37&&!$('clock').querySelector('input'));
  $('clock').click();input=$('clock').querySelector('input');input.value='99';key(input,'Escape');
  check('Escape discards the duration draft',deepWork.state.settings.minutes===37&&!$('clock').querySelector('input'));
  document.querySelector('[data-mode=stopwatch]').click();
  check('Mode changes immediately without starting',document.body.dataset.mode==='stopwatch'&&!deepWork.state.active);
  document.querySelector('[data-mode=timer]').click();
  $('objective').value='Prueba rápida';$('start').click();
  check('Start uses the accepted duration and objective',deepWork.state.active?.targetMs===37*60000&&deepWork.state.active.objective==='Prueba rápida');
  $('pause').click();
  check('Pause exposes the real resume action',deepWork.state.active.phase==='paused'&&$('pause').textContent==='Continuar');
  const paused=deepWork.state.active;$('objective').focus();deepWork.tick();
  check('A paused render keeps the same active block',deepWork.state.active===paused);
  const mutations = [], observer = new MutationObserver(records => mutations.push(...records));
  for (const id of ['clock', 'dial-label', 'today-text']) observer.observe($(id), {childList:true,characterData:true,subtree:true});
  for (let i=0;i<120;i++) deepWork.tick();
  mutations.push(...observer.takeRecords()); observer.disconnect();
  check('120 paused clock refreshes preserve clock, label and daily summary DOM',mutations.length===0);
  $('pause').click();check('Resume returns to running',deepWork.state.active.phase==='running');
  $('pause').click();deepWork.state.settings.minutes=original;
  // Calendar preparation must accept the same visible kind selector before Start.
  $('finish').click();
  for(let i=0;i<150&&!$('add-note');i++)await new Promise(resolve=>setTimeout(resolve,20));
  check('The free session is saved before preparing a plan',Boolean($('add-note')));
  const now=Date.now(),iso=minutes=>new Date(now+minutes*60000).toISOString();
  const plan={eventID:'kind-plan',externalID:'kind-series',calendarID:'google',title:'Bloque de prueba',isOwn:true,notes:'',start:iso(0),end:iso(45)};
  await deepWork.calendarRequest('fixture',{values:{plannedEvents:{'kind-plan':plan}}});
  $('upcoming-refresh').click();
  for(let i=0;i<150&&($('upcoming').hidden||$('upcoming-refresh').disabled);i++)await new Promise(resolve=>setTimeout(resolve,20));
  check('Session shows a prepared calendar block before Start',!$('upcoming').hidden&&!deepWork.state.active);
  const superficial=document.querySelector('#work-kind [data-kind=shallow]'),preference=deepWork.state.settings.kind;
  const rect=superficial.getBoundingClientRect(),x=rect.x+rect.width/2,y=rect.y+rect.height/2;
  const hit=document.elementFromPoint(x,y);
  check('Superficial is the pointer target and is enabled before Start',hit===superficial&&!superficial.disabled);
  hit.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true,pointerId:1,button:0,clientX:x,clientY:y}));hit.click();
  check('Prepared click selects Superficial without changing the free preference',superficial.getAttribute('aria-pressed')==='true'&&deepWork.state.settings.kind===preference);
  document.querySelector('#work-kind [data-kind=deep]').click();
  check('Prepared selection can return to Profundo',document.querySelector('#work-kind [data-kind=deep]').getAttribute('aria-pressed')==='true');
  superficial.click();$('upcoming-refresh').click();
  for(let i=0;i<150&&$('upcoming-refresh').disabled;i++)await new Promise(resolve=>setTimeout(resolve,20));
  check('Calendar refresh preserves Superficial',superficial.getAttribute('aria-pressed')==='true'&&!superficial.disabled);
  document.querySelector('[data-minutes="25"]').click();
  check('Custom duration keeps the planned kind and selection enabled',superficial.getAttribute('aria-pressed')==='true'&&!superficial.disabled);
  $('start').click();for(let i=0;i<150&&!deepWork.state.active;i++)await new Promise(resolve=>setTimeout(resolve,20));
  check('Start uses the selected superficial kind and preserves the calendar link',deepWork.state.active?.kind==='shallow'&&deepWork.state.active.plannedEvent?.eventID===plan.eventID);
  check('Running still locks the kind selector',[...$('work-kind').children].every(button=>button.disabled));
  $('pause').click();
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
