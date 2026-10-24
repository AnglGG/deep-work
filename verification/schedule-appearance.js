const checks=[],$=id=>document.getElementById(id),wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
try{
 const surface=verificationDirectory.split('-').at(-1),wide=surface==='week';
 window.webkit.messageHandlers.verifyLifecycle.postMessage(wide?'wide':'compact');await wait(150);
 deepWork.state.settings.sound='silent';deepWork.state.settings.calendarEnabled=true;await deepWork.configureCalendar();
 const day=new Date();day.setHours(9,0,0,0);const iso=n=>new Date(+day+n*60000).toISOString();
 const events={essay:{eventID:'essay',seriesID:'essay',calendarID:'google',calendarTitle:'Trabajo',title:'Escribir el ensayo',isOwn:true,editable:true,recurrent:true,notes:'Plan de escritura',start:iso(0),end:iso(90)},review:{eventID:'review',seriesID:'review',calendarID:'google',calendarTitle:'Trabajo',title:'Revisión con el equipo',isOwn:true,hasOtherAttendees:true,start:iso(150),end:iso(210)},read:{eventID:'read',seriesID:'read',calendarID:'google',title:'Lectura y notas',isOwn:true,start:iso(270),end:iso(330)}};
 if(wide){const monday=new Date(day);monday.setDate(monday.getDate()-(monday.getDay()+6)%7);for(let n=0;n<7;n++){const start=new Date(monday);start.setDate(start.getDate()+n);if(start.getDate()===day.getDate())continue;events['day'+n]={...events.essay,eventID:'day'+n,title:n%2?'Trabajo de investigación':'Preparar la próxima sesión',start:start.toISOString(),end:new Date(+start+5400000).toISOString()};}}
 await deepWork.calendarRequest('fixture',{values:{plannedEvents:events}});$('calendar-tab').click();await deepWork.schedule.refresh();
 if(wide){await wait(100);await deepWork.schedule.setMode('week');}
 const button=title=>[...document.querySelectorAll('#schedule-days li>button')].find(node=>node.textContent.includes(title));
 check('No horizontal overflow',document.documentElement.scrollWidth<=innerWidth&&$('calendar-view').scrollWidth<=$('calendar-view').clientWidth);
 check('Timeline opens near the current hour',Math.abs($('schedule-scroll').scrollTop-Math.min($('schedule-scroll').scrollHeight-$('schedule-scroll').clientHeight,Math.max(0,(new Date().getHours()+new Date().getMinutes()/60-1)*64)))<3);
 check('Today has a visible current-time reference',Boolean(document.querySelector('.schedule-now')));
 check('Navigation exposes all three views',[...document.querySelectorAll('.view-selector button')].length===3);
 check('Correct adaptive range',document.querySelectorAll('#schedule-days ul').length===(wide?7:1)&&$('schedule-modes').hidden===!wide);
 if(surface==='editor'||surface==='readonly'){button(surface==='readonly'?events.review.title:events.essay.title).click();await wait(80);
   check('Event popover fits viewport',$('event-editor').getBoundingClientRect().bottom<=innerHeight&&$('event-editor').getBoundingClientRect().top>=0);
   check('Popover labels every edit field',['event-title','event-start','event-end'].every(id=>$(id).labels.length));
 }
 if(surface==='active'){$('session-tab').click();$('start').click();await wait(100);$('calendar-tab').click();await deepWork.schedule.refresh();check('Mini clock available during active session',!$('session-mini').hidden);}
 if(surface==='conflict'){
   button(events.essay.title).click();$('event-title').value='Ensayo terminado';
   events.essay.title='Ensayo · cambio desde Calendario';await deepWork.calendarRequest('fixture',{values:{plannedEvents:events}});$('event-save').click();
   for(let i=0;i<100&&$('schedule-conflict').hidden;i++)await wait(20);$('event-close').click();await wait(80);
   check('Conflict offers explicit choices',!$('schedule-conflict').hidden&&$('conflict-calendar').textContent==='Mantener lo del Calendario'&&$('conflict-deepwork').textContent==='Aplicar lo de Deep Work');
 }
 check('Calendar uses flat timeline',getComputedStyle(document.querySelector('.schedule-events')).backdropFilter==='none');
 return {passed:true,checks,theme:matchMedia('(prefers-color-scheme:dark)').matches?'dark':'light',surface};
}catch(error){return {passed:false,checks,error:String(error)};}
