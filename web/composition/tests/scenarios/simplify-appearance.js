const checks=[], $=id=>document.getElementById(id), wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
const rect=()=>{const r=$('dial').getBoundingClientRect();return {x:r.x,y:r.y,width:r.width,height:r.height};};
const equal=(a,b)=>Object.keys(a).every(key=>Math.abs(a[key]-b[key])<.5);
const report=()=>({passed:true,checks,theme:matchMedia('(prefers-color-scheme:dark)').matches?'dark':'light',size:[innerWidth,innerHeight],rects});
let rects={};
try {
  const compact=verificationDirectory.includes('-compact-'),surface=verificationDirectory.match(/-(ready|session|close|history(?:-hover|-objectives)?)$/)[1];
  window.webkit.messageHandlers.verifyLifecycle.postMessage(compact?'compact':'normal');await wait(120);
  deepWork.state.settings.sound='silent';
  $('clock').dispatchEvent(new MouseEvent('dblclick',{bubbles:true}));const editor=$('clock').querySelector('input');editor.value='37';editor.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}));
  rects.ready=rect();
  check('Requested viewport',innerWidth===(compact?420:560)&&innerHeight===(compact?520:660));
  check('Single integrated editor with uncluttered ready face',document.querySelectorAll('[data-minutes]').length===3&&$('dial-label').textContent==='');
  check('Secondary history access',!$('progress-tab').hidden&&!$('session-tab').hidden&&!$('calendar-tab').hidden&&$('session-tab').getAttribute('aria-current')==='page'&&$('progress-tab').textContent==='Historial');
  check('No horizontal overflow in preparation',document.documentElement.scrollWidth<=innerWidth);
  // Exercise the real shipping focus selectors without activating a native window.
  const sheet=new CSSStyleSheet();sheet.replaceSync(verificationStylesheet.replaceAll(':focus-visible','[data-verification-focus]'));
  const restingTrack=getComputedStyle($('dial').querySelector('.track')).stroke;
  document.adoptedStyleSheets=[sheet];$('dial').dataset.verificationFocus='true';
  check('Duration keeps a visible focus mark',getComputedStyle($('dial').querySelector('.track')).stroke!==restingTrack);
  delete $('dial').dataset.verificationFocus;
  const kindButtons=[...$('work-kind').querySelectorAll('button')];
  check('Quiet kind selector fits beside the mode',kindButtons.length===2&&kindButtons[1].getBoundingClientRect().right<=innerWidth&&$('work-kind').getBoundingClientRect().height<=35);
  kindButtons[1].click();check('Shallow selection is remembered',deepWork.state.settings.kind==='shallow'&&kindButtons[1].getAttribute('aria-pressed')==='true');
  if(surface==='ready')return report();
  $('start').click();await wait(120);rects.running=rect();
  check('Sphere size and centre stay fixed when starting without objective',equal(rects.ready,rects.running));
  check('Only pause and finish accompany the timer',!$('running-controls').hidden&&$('running-controls').querySelectorAll('button').length===2);
  check('Session and footer fit',document.documentElement.scrollWidth<=innerWidth&&$('finish').getBoundingClientRect().bottom<=$('status-bar').getBoundingClientRect().top);
  check('Running session retains shallow kind in the dial',deepWork.state.active.kind==='shallow'&&$('dial-label').textContent.includes('superficial'));
  if(surface==='session')return report();
  $('pause').click();rects.paused=rect();
  check('Sphere stays fixed on pause',equal(rects.ready,rects.paused));
  deepWork.state.active.elapsedMs=250;
  $('finish').click();const deadline=Date.now()+4000;while(!$('undo')&&Date.now()<deadline)await wait(25);
  rects.closed=rect();
  check('Saved close returns to the same sphere',equal(rects.ready,rects.closed)&&!deepWork.state.active&&Boolean($('undo')));
  check('Close is inline and does not focus the note',!document.querySelector('dialog')&&Boolean($('add-note'))&&$('note-form').hidden&&document.activeElement!==$('result'));
  check('Short confirmation has honest duration and no trailing punctuation',$('storage-status').firstChild.textContent==='Guardado · menos de 1 s ');
  check('Confirmation fits', $('storage-status').getBoundingClientRect().bottom<=innerHeight&&document.documentElement.scrollWidth<=innerWidth);
  $('add-note').click();
  const correction=$('completion-kind').querySelector('.kind-correction');
  check('Saved session type remains editable in confirmation',correction&&correction.value==='shallow');
  correction.value='deep';correction.dispatchEvent(new Event('change'));await wait(150);
  check('Confirmation type correction is saved',deepWork.state.sessions[0].kind==='deep');
  $('cancel-note').click();
  if(surface==='close')return report();
  // Seed history as data, then traverse the visible navigation and disclosure controls.
  deepWork.state.sessions.unshift({id:'legacy-visual',objective:'Una tarea larga que mantiene todo su texto disponible en el historial de sesiones',elapsedMs:2220000,endedAt:new Date().toISOString(),quality:2,interruptions:3,result:'Nota antigua conservada para consultar después.'});
  $('progress-tab').click();
  check('History has total, seven days and all records',$('week-total').textContent&&document.querySelectorAll('.chart-day').length===7&&document.querySelectorAll('.history-row').length===2);
  check('Complete history omits redundant pagination text',$('history-count').hidden&&$('history-count').textContent==='');
  check('Chart and days expose accessible roles and names',$('chart').getAttribute('role')==='group'&&[...document.querySelectorAll('.chart-day')].every(day=>day.tagName==='BUTTON'&&day.getAttribute('aria-label')));
  check('Settings and legacy details are secondary',!$('history-options').open&&!document.querySelector('.history-details').open&&!$('tally')&&!$('goal-days'));
  check('History and long titles do not overflow',document.documentElement.scrollWidth<=innerWidth&&$('progress-view').scrollWidth<=$('progress-view').clientWidth);
  check('Old metadata stays out of the primary row',document.querySelector('.history-row small').textContent.indexOf('A ratos')<0&&document.querySelector('.history-details').textContent.includes('A ratos'));
  const remove=document.querySelector('.delete-session');remove.scrollIntoView({block:'nearest'});
  const scrollDeadline=Date.now()+1500;while(remove.getBoundingClientRect().bottom>$('status-bar').getBoundingClientRect().top+.5&&Date.now()<scrollDeadline)await wait(25);
  check('History delete remains visible after scrolling',remove.getBoundingClientRect().bottom<=$('status-bar').getBoundingClientRect().top+.5);
  deepWork.state.sessions=Array.from({length:9},(_,i)=>({id:`objective-visual-${i}`,kind:i%2?'shallow':'deep',objective:i===0?'Una tarea larga que conserva su nombre completo al truncarse en el desglose por objetivo':i===1?'Calendario · Preparar la siguiente entrega':i===2?'':`Proyecto ${i+1}`,elapsedMs:[8100000,4500000,1800000,1500000,1200000,900000,600000,300000,120000][i],endedAt:(d=>{if(i)d.setDate(d.getDate()-1);return d.toISOString()})(new Date())}));
  $('session-tab').click();$('progress-tab').click();
  check('Objective top six and remainder fit',document.querySelectorAll('#objective-rows .objective-row').length===6&&$('objective-others-summary').textContent.includes('Otros (3)')&&$('progress-view').scrollWidth<=$('progress-view').clientWidth);
  const name=document.querySelector('.objective-name');
  check('Long objective keeps full title with ellipsis',name.title===deepWork.state.sessions[0].objective&&getComputedStyle(name).textOverflow==='ellipsis'&&name.scrollWidth>name.clientWidth);
  const period=document.querySelector('[data-period=week]');period.focus();period.dataset.verificationFocus='true';
  check('Period exposes selection and keyboard focus',period.getAttribute('aria-pressed')==='true'&&getComputedStyle(period).outlineStyle==='solid');
  $('objective-others-summary').click();
  check('Other objectives are available via native disclosure',$('objective-others').open&&$('objective-other-rows').children.length===3);
  $('objective-others-summary').click();
  $('progress-view').scrollTop=0;
  // Keep the complete breakdown in the snapshot at compact and normal widths.
  if(surface==='history-objectives')document.querySelector('.objective-breakdown').scrollIntoView({block:'start'});
  else {
    delete period.dataset.verificationFocus; period.blur();
    if(surface==='history-hover')document.querySelectorAll('.chart-day')[6].dispatchEvent(new PointerEvent('pointerenter'));
    check('Weekly readout follows requested rest or hover state',$('week-label').textContent===(surface==='history-hover'?new Date().toLocaleDateString('es',{weekday:'long',day:'numeric'}).replace(/^./,s=>s.toUpperCase()):'Últimos 7 días')&&$('week-total').textContent===(surface==='history-hover'?'2 h 15 min':'5 h 17 min'));
  }
  await wait(180);
  // Offscreen WebKit suspends animation frames: snapshot the finished readout.
  $('week-total').getAnimations().forEach(animation=>animation.finish());
  check('Readout snapshot has full text opacity',Number(getComputedStyle($('week-total')).opacity)===1);
  check('Objective controls fit the viewport',period.getBoundingClientRect().top>=0&&document.querySelector('.objective-breakdown').getBoundingClientRect().right<=innerWidth);
  return report();
}catch(error){return {passed:false,checks,error:String(error),rects};}
