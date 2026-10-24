const checks=[],$=id=>document.getElementById(id),wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
const request=(action,extra={})=>deepWork.calendarRequest(action,extra);
let phase='initial';
const sync=()=>Promise.race([deepWork.syncCalendar(),wait(8000).then(()=>{throw Error('Sync timeout: '+phase)})]);
async function until(fn){for(let i=0;i<150&&!fn();i++)await wait(20);check('Operation completes',fn());}
function adjacentWeekDrag(node,start){
 const column=node.closest('.schedule-day'),columns=[...column.parentElement.children];
 const index=columns.indexOf(column),direction=index<columns.length-1?1:-1;
 const neighbor=columns[index+direction];
 if(index<0||!neighbor)throw Error('Week drag needs a visible adjacent day');
 const source=column.getBoundingClientRect(),target=neighbor.getBoundingClientRect();
 const expectedStart=new Date(start);expectedStart.setDate(expectedStart.getDate()+direction);
 return {dx:target.left-source.left,expectedStart};
}
try {
 deepWork.state.settings.sound='silent';deepWork.state.settings.calendarEnabled=true;
 await deepWork.configureCalendar();
 const day=new Date();day.setHours(10,0,0,0);const iso=n=>new Date(+day+n*60000).toISOString();
 const one={eventID:'one',seriesID:'series',calendarID:'google',calendarTitle:'Trabajo',title:'Escribir el ensayo',isOwn:true,editable:true,notes:'Plan',start:iso(0),end:iso(60)};
 const guests={...one,eventID:'guests',seriesID:'guests',title:'Revisión con invitados',start:iso(90),end:iso(120),hasOtherAttendees:true};
 await request('fixture',{values:{events:{},plannedEvents:{one,guests}}});
 const size=[innerWidth,innerHeight];document.dispatchEvent(new KeyboardEvent('keydown',{key:'3',metaKey:true,bubbles:true}));await wait(100);
 let query=await deepWork.schedule.refresh();
 check('Command 3 opens calendar without resizing',!$('calendar-view').hidden&&size[0]===innerWidth&&size[1]===innerHeight);
 check('Narrow calendar has day list and no week toggle',$('schedule-days').dataset.mode==='day'&&$('schedule-modes').hidden&&document.querySelectorAll('#schedule-days ul').length===1);
 const button=title=>[...document.querySelectorAll('#schedule-days li>button')].find(node=>node.textContent.includes(title));
 check('Events are a chronological accessible list',Boolean(button(one.title))&&document.querySelector('#schedule-days ul').getAttribute('aria-labelledby'));
 const now = new Date(), nowLine = document.querySelector('.schedule-now');
 check('Today marks the current local time across both columns',nowLine&&Math.abs(parseFloat(nowLine.style.top)-(now.getHours()+now.getMinutes()/60)*64)<2&&nowLine.textContent.includes('Ahora')&&getComputedStyle(nowLine).pointerEvents==='none');
 const scroller=$('schedule-scroll'), manualScroll=120;scroller.scrollTop=manualScroll;await deepWork.schedule.refresh();
 check('Clock renders preserve manual scrolling',Math.abs(scroller.scrollTop-manualScroll)<1);
 $('schedule-today').click();await wait(100);
 check('Today returns to the current hour',Math.abs(scroller.scrollTop-Math.min(scroller.scrollHeight-scroller.clientHeight,Math.max(0,(new Date().getHours()+new Date().getMinutes()/60-1)*64)))<3);
 await deepWork.schedule.navigate(1);
 check('Other days never show a current-time marker',!document.querySelector('.schedule-now'));
 await deepWork.schedule.navigate(0);
 button(guests.title).click();
 check('Invited event explains read-only and has no editing handles',$('event-reason').textContent.includes('invitados')&&$('event-save').hidden&&button(guests.title).parentElement.querySelectorAll('.event-handle').length===0);
 $('event-close').click();await wait(30);
 let unsafe=query.events.find(e=>e.eventID==='guests');
 for(const action of ['updateOccurrence','deleteOccurrence'])check('Native rejects invited '+action,Boolean((await request(action,{event:unsafe,expectedVersion:unsafe.version,fields:one})).error));
 button(one.title).click();$('event-title').value='Ensayo revisado';$('event-save').click();await until(()=>Boolean(button('Ensayo revisado')));
 check('Rename writes through native fixture',(await request('inspect')).plannedEvents.one.title==='Ensayo revisado');
 const movedBefore=(await request('inspect')).plannedEvents.one.start;
 button('Ensayo revisado').dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowDown',altKey:true,bubbles:true,cancelable:true}));
 await until(()=>Date.parse((button('Ensayo revisado')?.getAttribute('aria-label')||'').slice(0,0))||!$('schedule-undo').disabled);await wait(100);
 check('Option down moves fifteen minutes',Date.parse((await request('inspect')).plannedEvents.one.start)-Date.parse(movedBefore)===900000);
 document.dispatchEvent(new KeyboardEvent('keydown',{key:'z',metaKey:true,bubbles:true,cancelable:true}));await wait(120);
 check('Command Z restores previous interval',(await request('inspect')).plannedEvents.one.start===movedBefore);
 button('Ensayo revisado').dispatchEvent(new KeyboardEvent('keydown',{key:'Delete',bubbles:true,cancelable:true}));
 check('Delete requires explicit confirmation',!$('event-delete-confirm').hidden&&(await request('inspect')).plannedEvents.one);
 $('event-delete-yes').click();await until(()=>!button('Ensayo revisado'));
 $('schedule-undo').focus();window.webkit.messageHandlers.verifyLifecycle.postMessage('undoEdit');await until(()=>Boolean(button('Ensayo revisado')));
 check('Deleting and undo preserve invited occurrence',(await request('inspect')).plannedEvents.guests.title===guests.title);
 // Create by dragging a gap; dispatches DOM PointerEvents without taking host input.
 let list,box,y;
 function currentGap(){list=document.querySelector('#schedule-days ul');box=list.getBoundingClientRect();y=box.top+64*14;}
 currentGap();
 const plansBeforeDraft=JSON.stringify((await request('inspect')).plannedEvents);
 function pointer(type,id,x,y){return new PointerEvent(type,{pointerId:id,button:0,clientX:x,clientY:y,bubbles:true});}
 currentGap();list.dispatchEvent(pointer('pointerdown',41,box.left+20,y));
 check('A click immediately paints its prospective interval',Boolean(document.querySelector('.schedule-selection')));
 document.dispatchEvent(pointer('pointerup',41,box.left+20,y));await wait(30);
 check('Single click opens the title and a visible thirty-minute draft',$('event-editor').matches(':popover-open')&&document.querySelector('.schedule-selection')&&Date.parse($('event-end').value)-Date.parse($('event-start').value)===1800000);
 $('event-close').click();await wait(30);
 check('Cancel removes the draft without creating an event',!document.querySelector('.schedule-selection')&&JSON.stringify((await request('inspect')).plannedEvents)===plansBeforeDraft);
 currentGap();list.dispatchEvent(pointer('pointerdown',42,box.left+20,y));
 document.dispatchEvent(pointer('pointermove',42,box.left+20,y+96));
 const ghost=document.querySelector('.schedule-selection');
 check('Dragging draws the exact visible start and end on the grid',ghost&&Math.abs(parseFloat(ghost.style.top)-14*64)<1&&Math.abs(parseFloat(ghost.style.height)-96)<1&&ghost.textContent.includes('1 h 30'));
 await deepWork.schedule.refresh();
 check('A source refresh cannot replace the captured list while dragging',list.isConnected&&document.querySelector('.schedule-selection')===ghost);
 document.dispatchEvent(pointer('pointerup',42,box.left+20,y+96));await wait(30);
 check('The selected interval stays visible after release',Boolean(document.querySelector('.schedule-selection'))&&$('event-range').textContent.includes('1 h 30'));
 const initialEnd=$('event-end').value;$('event-end').value=initialEnd.slice(0,11)+'16:00';$('event-end').dispatchEvent(new Event('input'));
 check('Editing time updates the visual range without saving',Math.abs(parseFloat(document.querySelector('.schedule-selection').style.height)-128)<1&&JSON.stringify((await request('inspect')).plannedEvents)===plansBeforeDraft);
 $('event-close').click();await wait(30);
 currentGap();list.dispatchEvent(pointer('pointerdown',43,box.left+20,y+64));document.dispatchEvent(pointer('pointermove',43,box.left+20,y+32));document.dispatchEvent(pointer('pointerup',43,box.left+20,y+32));await wait(30);
 check('Dragging upward ends at the initial anchor rather than adding an extra thirty minutes',Date.parse($('event-end').value)-Date.parse($('event-start').value)===1800000&&$('event-end').value.endsWith('15:00'));
 $('event-close').click();await wait(30);
 currentGap();list.dispatchEvent(pointer('pointerdown',44,box.left+20,y));document.dispatchEvent(pointer('pointermove',44,box.left+20,y+32));document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true,cancelable:true}));document.dispatchEvent(pointer('pointerup',44,box.left+20,y+32));
 check('Escape cancels a selection without opening the editor',!document.querySelector('.schedule-selection')&&!$('event-editor').matches(':popover-open'));
 currentGap();list.dispatchEvent(pointer('pointerdown',45,box.left+box.width*.75,y));document.dispatchEvent(pointer('pointerup',45,box.left+box.width*.75,y));
 check('Blank Realizado never creates a planned event',!$('event-editor').matches(':popover-open')&&!document.querySelector('.schedule-selection'));
 currentGap();list.dispatchEvent(new PointerEvent('pointerdown',{pointerId:55,button:0,clientX:box.left+20,clientY:y,bubbles:true}));
 document.dispatchEvent(new PointerEvent('pointermove',{pointerId:55,clientX:box.left+20,clientY:y+32,bubbles:true}));
 document.dispatchEvent(new PointerEvent('pointerup',{pointerId:55,clientX:box.left+20,clientY:y+32,bubbles:true}));
 check('Dragging a gap opens a thirty minute draft',$('event-editor').matches(':popover-open')&&Date.parse($('event-end').value)-Date.parse($('event-start').value)===1800000);
 $('event-title').value='Bloque nuevo';$('event-save').click();await until(()=>Boolean(button('Bloque nuevo')));
 check('New block uses configured destination',Object.values((await request('inspect')).plannedEvents).find(e=>e.title==='Bloque nuevo').calendarID===deepWork.state.settings.calendarID);
 // Move and stretch existing blocks with synthetic pointers, then restore via undo.
 async function dragNode(node,delta,id,dx=0){const box=node.getBoundingClientRect(),y=box.top+12;
 node.dispatchEvent(new PointerEvent('pointerdown',{pointerId:id,button:0,clientX:box.left+20,clientY:y,bubbles:true}));
 document.dispatchEvent(new PointerEvent('pointermove',{pointerId:id,clientX:box.left+20+dx,clientY:y+delta,bubbles:true}));
 document.dispatchEvent(new PointerEvent('pointerup',{pointerId:id,clientX:box.left+20+dx,clientY:y+delta,bubbles:true}));await wait(150);}
 const beforeDrag=(await request('inspect')).plannedEvents.one;
 await dragNode(button('Ensayo revisado'),16,61);
 check('Pointer move shifts the occurrence fifteen minutes',Date.parse((await request('inspect')).plannedEvents.one.start)-Date.parse(beforeDrag.start)===900000);
 $('schedule-undo').click();await wait(150);
 await dragNode(button('Ensayo revisado').parentElement.querySelector('.event-handle.end'),16,62);
 check('Pointer end handle stretches without moving the start',(await request('inspect')).plannedEvents.one.start===beforeDrag.start&&Date.parse((await request('inspect')).plannedEvents.one.end)-Date.parse(beforeDrag.end)===900000);
 $('schedule-undo').click();await wait(150);
 // Compare-and-swap conflict, followed by each explicit resolution choice.
 button('Ensayo revisado').click();$('event-title').value='Mi intención';
 let stored=(await request('inspect')).plannedEvents;stored.one.title='Edición externa';await request('fixture',{values:{plannedEvents:stored}});
 $('event-save').click();await until(()=>!$('schedule-conflict').hidden);
 check('Concurrent write is never overwritten',(await request('inspect')).plannedEvents.one.title==='Edición externa');
 $('event-close').click();$('conflict-calendar').click();await until(()=>$('schedule-conflict').hidden);
 check('Keep calendar preserves external title',(await request('inspect')).plannedEvents.one.title==='Edición externa');
 button('Edición externa').click();$('event-title').value='Mi intención';stored=(await request('inspect')).plannedEvents;stored.one.title='Otra edición externa';await request('fixture',{values:{plannedEvents:stored}});
 $('event-save').click();await until(()=>!$('schedule-conflict').hidden);$('event-close').click();$('conflict-deepwork').click();await until(()=>$('schedule-conflict').hidden);
 check('Apply Deep Work explicitly accepts and writes new baseline',(await request('inspect')).plannedEvents.one.title==='Mi intención');
 stored=(await request('inspect')).plannedEvents;stored.one.recurrent=true;stored.one.seriesID='repeat';stored.later={...stored.one,eventID:'later',start:iso(1440),end:iso(1500)};
 await request('fixture',{values:{plannedEvents:stored}});await deepWork.schedule.refresh();button('Mi intención').click();
 check('Recurrence offers only this and explains macOS Calendar',$('event-scope').value==='thisEvent'&&$('event-scope').options.length===1&&$('event-scope').disabled&&$('event-reason').textContent.includes('Calendario de macOS')&&!$('event-save').disabled);
 check('Recurrent deletion is absent',$('event-delete').hidden);
 const beforeBlocked=JSON.stringify((await request('inspect')).plannedEvents);
 button('Mi intención').dispatchEvent(new KeyboardEvent('keydown',{key:'Delete',bubbles:true,cancelable:true}));
 $('event-delete-yes').click();await wait(80);
 check('Keyboard and forged confirmation cannot delete recurrence',$('event-delete-confirm').hidden&&JSON.stringify((await request('inspect')).plannedEvents)===beforeBlocked);
 const recurring=(await deepWork.schedule.refresh()).events.find(e=>e.eventID==='one');
 for(const action of ['createOccurrence','updateOccurrence','deleteOccurrence','moveOccurrence','saveSegment','deleteSegment']) {
  const denied=await request(action,{event:{...recurring,recurrent:false},expectedVersion:recurring.version,scope:'futureEvents',fields:one,calendarID:'google'});
  check('Future scope rejects before writes: '+action,Boolean(denied.error)&&!denied.undoToken&&JSON.stringify((await request('inspect')).plannedEvents)===beforeBlocked);
 }
 const denied=await request('deleteOccurrence',{event:{...recurring,recurrent:false},expectedVersion:recurring.version,scope:'thisEvent'});
 check('Native fixture uses actual recurrence for deletion',Boolean(denied.error)&&!denied.undoToken&&JSON.stringify((await request('inspect')).plannedEvents)===beforeBlocked);
 $('event-title').value='Solo esta revisada';$('event-save').click();await until(()=>Boolean(button('Solo esta revisada')));
 check('Individual recurrent update preserves later occurrence',(await request('inspect')).plannedEvents.later.title==='Mi intención');
 $('schedule-undo').click();await until(()=>Boolean(button('Mi intención')));
 check('Individual recurrence undo remains available',(await request('inspect')).plannedEvents.one.title==='Mi intención');
 // Legacy move is a single-occurrence update. Planned deleteSegment restores fields,
 // rather than removing an EventKit occurrence; preserve that Session contract.
 const plan=(await request('inspect')).plannedEvents.one;
 const moved=await request('moveOccurrence',{event:plan,start:iso(15),end:iso(75)});
 check('Legacy move preserves recurrence and later occurrence',!moved.error&&(await request('inspect')).plannedEvents.one.recurrent&&(await request('inspect')).plannedEvents.later.start===iso(1440));
 await request('moveOccurrence',{event:moved.event,start:plan.start,end:plan.end});
 const plannedSession={id:'recurring-session',plannedEvent:plan,segmentIndex:1,startedAt:iso(10),endedAt:iso(40),elapsedMs:1800000};
 const savedPlan=await request('saveSegment',{session:plannedSession});
 check('Session saves a single recurring plan without deleting it',!savedPlan.error&&(await request('inspect')).plannedEvents.one.recurrent);
 const restoredPlan=await request('deleteSegment',{session:{...plannedSession,calendarEvent:savedPlan.event}});
 check('Deleting a planned segment restores its interval and leaves the recurrence',!restoredPlan.error&&(await request('inspect')).plannedEvents.one.start===plan.start&&(await request('inspect')).plannedEvents.one.end===plan.end&&(await request('inspect')).plannedEvents.later.start===iso(1440));
 const managedSession={id:'managed-recurrent',calendarTarget:'google',startedAt:iso(180),endedAt:iso(210),elapsedMs:1800000,segmentIndex:1};
 const managed=await request('saveSegment',{session:managedSession});
 const managedEvents=(await request('inspect')).events;managedEvents[managedSession.id].recurrent=true;
 await request('fixture',{values:{events:managedEvents}});
 const beforeManaged=JSON.stringify((await request('inspect')).events);
 const blockedSegment=await request('deleteSegment',{session:{...managedSession,calendarEvent:managed.event}});
 check('Actual segment removal also rejects recurrence with zero writes',Boolean(blockedSegment.error)&&!blockedSegment.undoToken&&JSON.stringify((await request('inspect')).events)===beforeManaged);
 await request('fixture',{values:{events:{}}});
 // Week dragging can cross days without resizing the window on navigation.
 window.webkit.messageHandlers.verifyLifecycle.postMessage('wide');await wait(160);await deepWork.schedule.setMode('week');
 const draftBefore=Object.values((await request('inspect')).plannedEvents).find(e=>e.title==='Bloque nuevo');
 const weekDrag=adjacentWeekDrag(button('Bloque nuevo'),draftBefore.start);
 await dragNode(button('Bloque nuevo'),0,63,weekDrag.dx);
 const draftAfter=Object.values((await request('inspect')).plannedEvents).find(e=>e.title==='Bloque nuevo');
 check('Week pointer move crosses to the adjacent day',Date.parse(draftAfter.start)===+weekDrag.expectedStart&&Date.parse(draftAfter.end)-Date.parse(draftAfter.start)===Date.parse(draftBefore.end)-Date.parse(draftBefore.start));
 $('schedule-undo').click();await wait(150);
 const draftRestored=Object.values((await request('inspect')).plannedEvents).find(e=>e.title==='Bloque nuevo');
 check('Week pointer undo restores the exact original interval',draftRestored.start===draftBefore.start&&draftRestored.end===draftBefore.end);
 await deepWork.schedule.setMode('day');window.webkit.messageHandlers.verifyLifecycle.postMessage('compact');await wait(160);
 // An active session remains visible from Calendar and History; open interval cannot be edited.
 stored=(await request('inspect')).plannedEvents;
 stored.startBlock={...guests,eventID:'startBlock',seriesID:'startBlock',title:'Bloque para empezar',start:new Date(Date.now()+60000).toISOString(),end:new Date(Date.now()+2760000).toISOString()};
 await request('fixture',{values:{plannedEvents:stored}});await deepWork.schedule.refresh();button('Bloque para empezar').click();$('event-start-block').click();await until(()=>Boolean(deepWork.state.active));
 check('Calendar start reuses the validated plan and preserves the invited source',deepWork.state.active.plannedEvent.eventID==='startBlock'&&(await request('inspect')).plannedEvents.startBlock.title==='Bloque para empezar');
 $('calendar-tab').click();await wait(100);
 check('Active session mini clock stays visible',!$('session-mini').hidden&&$('session-mini-time').textContent.includes(':'));
 const open=[...document.querySelectorAll('#schedule-days li>button')].find(button=>button.textContent.includes('en curso'));
 check('Open segment has no drag handles',open&&open.parentElement.querySelectorAll('.event-handle').length===0);
 $('progress-tab').click();check('History keeps mini clock visible',!$('session-mini').hidden);$('session-mini').click();
 check('Mini clock returns to session and Pause',!$('session-view').hidden&&document.activeElement===$('pause'));
 $('pause').click();await sync();$('calendar-tab').click();await deepWork.schedule.refresh();
 const active=deepWork.state.active, segment=active.segments[0],effective=segment.elapsedMs;
 const ownedButton=()=>document.querySelector(`[data-occurrence-key="session:${active.id}:0"]`);
 ownedButton().dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowDown',altKey:true,shiftKey:true,bubbles:true,cancelable:true}));await wait(250);await sync();
 check('Closed interval edit belongs to Session and never adds effective time',segment.elapsedMs===effective&&Date.parse(segment.end)-Date.parse(active.pausedAt||segment.start)>=900000);
 let native=(await request('inspect')).events;const key=active.id;
 check('Closed interval synchronizes through segment ledger',key&&native[key].end===segment.end);
 // A2 conflict: preserve an external edit, then explicitly apply the session intention.
 phase='external segment conflict';
 native[key].title='Edición externa del tramo';await request('fixture',{values:{events:native}});
 ownedButton().dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowDown',altKey:true,bubbles:true,cancelable:true}));await wait(250);await sync();
 check('Segment synchronization conflict is visible',!$('schedule-conflict').hidden&&segment.calendarConflict);
 phase='keep external segment';$('conflict-calendar').click();await until(()=>!segment.calendarConflict);
 check('Keep Calendar acknowledges external segment version',(await request('inspect')).events[key].title==='Edición externa del tramo'&&!segment.calendarPending);
 await deepWork.schedule.refresh();
 check('Keep Calendar shows external title and interval while Session retains effective time',ownedButton().textContent.includes('Edición externa del tramo')&&segment.elapsedMs===effective);
 ownedButton().click();
 check('Accepted external interval is visible in the editor',Math.floor(Date.parse($('event-start').value)/60000)===Math.floor(Date.parse(native[key].start)/60000)&&Math.floor(Date.parse($('event-end').value)/60000)===Math.floor(Date.parse(native[key].end)/60000));
 $('event-close').click();
 native=(await request('inspect')).events;native[key].title='Otra edición del tramo';await request('fixture',{values:{events:native}});
 ownedButton().dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowDown',altKey:true,bubbles:true,cancelable:true}));await wait(250);await sync();
 phase='apply session segment';$('conflict-deepwork').click();await until(()=>!segment.calendarConflict);await sync();
 check('Apply Deep Work writes session intention after explicit acceptance',(await request('inspect')).events[key].start===segment.start&&!segment.calendarPending);
 return {passed:true,checks};
}catch(error){return {passed:false,checks,error:phase+': '+String(error)};}
