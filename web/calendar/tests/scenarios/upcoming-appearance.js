const checks=[], $=id=>document.getElementById(id),wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
function report(){return {passed:true,checks,theme:matchMedia('(prefers-color-scheme:dark)').matches?'dark':'light'};}
async function until(test){for(let i=0;i<100;i++){if(test())return;await wait(25);}throw Error('Timeout '+test);}
try{
  const compact=verificationDirectory.includes('compact');
  const surface=verificationDirectory.includes('-focus-meeting')?'focus-meeting':verificationDirectory.includes('-meeting')?'meeting':verificationDirectory.includes('-empty')?'empty':verificationDirectory.includes('-music')?'music':'focus';
  const hasFocus=surface==='focus'||surface==='focus-meeting';
  window.webkit.messageHandlers.verifyLifecycle.postMessage(compact?'compact':'normal');await wait(100);
  const base=Date.now(), iso=n=>new Date(base+n*60000).toISOString();
  const event={eventID:'one',externalID:'external-one',calendarID:'google',title:surface==='meeting'?'Daily — Cutmax':'Preparar la presentación del proyecto con un título muy largo que debe caber',start:iso(surface==='meeting'?45:-15),end:iso(90),notes:'',allDay:false,isOwn:true,hasOtherAttendees:surface==='meeting'};
  await deepWork.calendarRequest('fixture',{values:{plannedEvents:!hasFocus&&surface!=='meeting'?{}:{one:event,...(surface==='focus-meeting'?{meeting:{...event,eventID:'meeting',externalID:'meeting',title:'Daily — Cutmax',hasOtherAttendees:true,start:iso(45)}}:{})}}});
  deepWork.state.settings.sound='silent';deepWork.state.settings.minutes=60;
  $('upcoming-refresh').click();await until(()=>deepWork.state.settings.calendarEnabled&&!$('upcoming-refresh').disabled);
  await deepWork.syncCalendar();
  const box=id=>$(id).getBoundingClientRect();
  check('Page has no horizontal or vertical overflow',document.documentElement.scrollWidth<=innerWidth&&document.documentElement.scrollHeight<=innerHeight);
  check('Clock remains the largest element',box('dial').width>=244&&box('dial').height>=244);
  check('Primary and audio actions remain separated',box('start').bottom+8<=box('sound-toggle').top);
  check('Header total and menu fit',box('today-text').left>=0&&box('app-menu').right<=innerWidth);
  check('Objective truncates with an ellipsis when not editing',getComputedStyle($('objective')).textOverflow==='ellipsis');
  if(!hasFocus) check('Absent chip leaves no reserved row',getComputedStyle(document.querySelector('.focus-slot')).display==='none'&&box('dial').top-box('session-mode').bottom<=9);
  check('Objective is a visible field',getComputedStyle($('objective')).backgroundColor!=='rgba(0, 0, 0, 0)'&&$('objective').placeholder==='¿En qué vas a trabajar?');
  if(hasFocus){
    const realNow=Date.now;
    document.querySelector('button[data-mode="stopwatch"]').click();
    Date.now=()=>base-26*60000;deepWork.tick();
    check('Stopwatch has no empty duration row',document.querySelector('.duration-context').hidden);
    check('Before focus window, stopwatch controls agree',$('upcoming').hidden&&document.body.dataset.mode==='stopwatch'&&document.querySelector('button[data-mode="stopwatch"]').getAttribute('aria-pressed')==='true');
    Date.now=()=>base;deepWork.tick();
    check('Focus arrival keeps stopwatch consistent',!$('upcoming').hidden&&$('clock').textContent==='0:00'&&document.body.dataset.mode==='stopwatch'&&!document.querySelector('button[data-mode="timer"]').disabled);
    const dialBefore=box('dial').top;
    $('start').click();await until(()=>deepWork.state.active);
    check('Starting from stopwatch reflects timer and disables modes',document.body.dataset.mode==='timer'&&document.querySelector('button[data-mode="timer"]').getAttribute('aria-pressed')==='true'&&document.querySelector('button[data-mode="stopwatch"]').disabled);
    check('Dial stays fixed on linked start',Math.abs(box('dial').top-dialBefore)<1);
    $('pause').click();
    check('Dial stays fixed on pause',Math.abs(box('dial').top-dialBefore)<1);
    deepWork.state.active=null;deepWork.tick();
    Date.now=()=>base+91*60000;deepWork.tick();
    check('Focus expiry restores controls',$('upcoming').hidden&&$('start').textContent.startsWith('Empezar ')&&document.body.dataset.mode==='stopwatch');
    Date.now=realNow;deepWork.tick();
    document.querySelector('button[data-mode="timer"]').click();
    await deepWork.calendarRequest('fixture',{values:{plannedEvents:{one:{...event,title:'Título actualizado'}}}});
    $('upcoming-refresh').click();await until(()=>!$('upcoming-refresh').disabled);
    check('Same occurrence rename updates untouched objective',$('objective').value==='Título actualizado');
    $('objective').value='Personal';$('objective').dispatchEvent(new Event('input'));
    await deepWork.calendarRequest('fixture',{values:{plannedEvents:{one:event,...(surface==='focus-meeting'?{meeting:{...event,eventID:'meeting',externalID:'meeting',title:'Daily — Cutmax',hasOtherAttendees:true,start:iso(45)}}:{})}}});
    $('upcoming-refresh').click();await until(()=>!$('upcoming-refresh').disabled);
    check('Rename preserves edited objective',$('objective').value==='Personal');
    $('objective').value=event.title;$('objective').dispatchEvent(new Event('input'));
    check('Focus preloads title and remaining minutes',$('objective').value===event.title&&$('clock').textContent==='90:00');
    check('Focus has one primary action',$('start').textContent.includes('Empezar bloque')&&!$('upcoming').hidden&&$('meeting-warning').hidden===(surface==='focus'));
    check('Chip is content sized, centered and adjacent to dial',box('upcoming').width<=box('dial').width+16&&Math.abs((box('upcoming').left+box('upcoming').right)/2-(box('dial').left+box('dial').right)/2)<1&&box('dial').top-box('upcoming').bottom<=9);
    check('Default chip avoids repeating objective',$('upcoming-title').textContent==='🎯 Bloque del calendario');
    if(surface==='focus-meeting'){
      const adjusted=Number($('meeting-adjust').textContent.match(/\d+/)?.[0]);
      $('meeting-adjust').click();
      check('Focus meeting adjustment retains event and updates duration',!$('upcoming').hidden&&$('clock').textContent===adjusted+':00'&&$('meeting-warning').hidden);
      // A new occurrence below restores its default duration.
    }
    check('Presets remain available with focus',!$('duration-presets').hidden);
    document.querySelector('[data-minutes="25"]').click();
    check('Focus preset detaches duration but keeps chip',$('clock').textContent==='25:00'&&!$('upcoming').hidden&&$('upcoming').title.includes('Duración personalizada'));
    $('duration-edit').click();
    check('Focus allows editing minutes',Boolean($('clock').querySelector('input')));
    $('clock').querySelector('input').dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
    $('objective').value='Mi objetivo';$('objective').dispatchEvent(new Event('input'));
    check('Edited objective reveals event title',$('upcoming-title').textContent.includes(event.title));
    check('Long title fits chip',box('upcoming-title').right<=box('focus-dismiss').left&&box('upcoming').bottom<=box('dial').top);
    $('focus-dismiss').click();
    check('Dismiss restores free mode', $('upcoming').hidden&&$('start').textContent.startsWith('Empezar '));
    $('upcoming-refresh').click();await until(()=>!$('upcoming-refresh').disabled);
    check('Refresh does not reoffer dismissed occurrence',$('upcoming').hidden);
    await deepWork.calendarRequest('fixture',{values:{plannedEvents:{second:{...event,eventID:'second'}}}});
    $('upcoming-refresh').click();await until(()=>!$('upcoming-refresh').disabled);
    document.querySelector('[data-minutes="25"]').click();
    $('start').click();await until(()=>deepWork.state.active);
    check('Preset starts with custom duration and event link',deepWork.state.active.targetMs===25*60000&&Boolean(deepWork.state.active.plannedEvent));
    check('Single CTA starts the linked block',deepWork.state.active.plannedEvent.eventID==='second'&&deepWork.state.active.targetMs<=90*60000);
    $('finish').click();await until(()=>!deepWork.state.active);await deepWork.syncCalendar();
    $('undo').click();await until(()=>deepWork.state.active?.phase==='paused');await deepWork.syncCalendar();
    check('Undo finish retains the actual event and source plan',(await deepWork.calendarRequest('inspect')).events[deepWork.state.active.id].start===deepWork.state.active.segments[0].start&&(await deepWork.calendarRequest('inspect')).plannedEvents.second.start===event.start);
    // Return to preparation with a fresh occurrence for the final capture.
    deepWork.state.active=null;deepWork.state.sessions=[];
    await deepWork.calendarRequest('fixture',{values:{plannedEvents:{capture:{...event,eventID:'capture'},...(surface==='focus-meeting'?{meeting:{...event,eventID:'meeting',externalID:'meeting',title:'Daily — Cutmax',hasOtherAttendees:true,start:iso(45)}}:{})}}});
    await deepWork.syncCalendar();deepWork.tick();
  }else if(surface==='meeting'){
    const offered=Number($('meeting-adjust').textContent.match(/\d+/)?.[0]);
    check('Overlap warning offers at least five real minutes of margin',!$('meeting-warning').hidden&&offered>=39&&offered<=40&&Date.parse(event.start)-Date.now()-offered*60000>=300000&&$('upcoming').hidden);
    check('Meeting warning is visibly between dial and primary action',box('meeting-warning').top>=box('dial').bottom&&box('meeting-warning').bottom<=box('start').top&&!$('duration-presets').hidden&&box('duration-presets').bottom<=box('meeting-warning').top);
    $('meeting-adjust').click();deepWork.tick();
    check('Adjustment updates timer and removes overlap',deepWork.state.settings.minutes===offered&&$('meeting-warning').hidden);
    deepWork.state.settings.minutes=60;deepWork.tick();
  }else{
    check('Empty calendar keeps only free start',$('upcoming').hidden&&$('meeting-warning').hidden&&$('start').textContent.startsWith('Empezar '));
    document.querySelector('[data-minutes="25"]').click();
    check('Preset sets real duration',deepWork.state.settings.minutes===25&&$('clock').textContent==='25:00');
    $('start').click();check('Free start has no calendar link',deepWork.state.active&&!deepWork.state.active.plannedEvent);
    $('finish').click();await until(()=>!deepWork.state.active);await deepWork.syncCalendar();
    for(let i=0;i<180&&$('undo');i++)await wait(50);
    check('Saved confirmation expires before the empty-state capture',!$('undo'));
  }
  if(surface==='music'){
    document.querySelector('[data-sound="music"]').click();$('sound-toggle').click();await wait(120);
    check('Music is enabled in capture',!$('sound-toggle').disabled&&$('sound-name').textContent==='Música'&&$('sound-toggle').getAttribute('aria-pressed')==='true');
  }else{
    check('Silence exposes a legible music chooser',!$('sound-toggle').disabled&&$('sound-name').textContent==='Música');
    $('sound-toggle').click();check('Silent button opens sources',$('sound-menu').open);$('sound-menu').open=false;
  }
  const luminance=color=>{
    const channels=color.match(/[\d.]+/g).slice(0,3).map(Number).map(n=>n/255).map(n=>n<=.04045?n/12.92:((n+.055)/1.055)**2.4);
    return channels.reduce((sum,n,i)=>sum+n*[.2126,.7152,.0722][i],0);
  };
  const probe=document.createElement('span');document.body.append(probe);
  const values=['--fg','--muted','--control-top','--control-bottom','--bg','--soft'].map(token=>{probe.style.color=`var(${token})`;return luminance(getComputedStyle(probe).color);});probe.remove();
  const contrast=(a,b)=>(Math.max(a,b)+.05)/(Math.min(a,b)+.05);
  check('Music, context and presets meet AA text contrast',contrast(values[0],values[2])>=4.5&&contrast(values[0],values[3])>=4.5&&contrast(values[1],values[4])>=4.5&&contrast(values[1],values[5])>=4.5);
  window.scrollTo(0,0);
  check('Final capture keeps header and controls in view',box('today-text').top>=0&&box('sound-toggle').bottom<=innerHeight&&document.documentElement.scrollHeight<=innerHeight);
  if(!verificationDirectory.includes('-keyboard')){document.activeElement?.blur();return report();}
  $('start').focus();
  check('Primary accepts page keyboard focus',document.activeElement===$('start'));
  const sheet=new CSSStyleSheet();sheet.replaceSync(verificationStylesheet.replaceAll(':focus-visible','[data-verification-focus]'));
  document.adoptedStyleSheets=[sheet];$('start').dataset.verificationFocus='true';
  check('Keyboard focus has a visible outline',getComputedStyle($('start')).outlineStyle==='solid');
  return report();
}catch(error){return {passed:false,checks,error:String(error)};}
