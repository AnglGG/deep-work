const checks=[],$=id=>document.getElementById(id),wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
const request=(action,extra={})=>deepWork.calendarRequest(action,extra);
let phase='initial';
const sync=()=>Promise.race([deepWork.syncCalendar(),wait(8000).then(()=>{throw Error('Sync timeout: '+phase)})]);
async function until(fn){for(let i=0;i<150&&!fn();i++)await wait(20);check('Operation completes',fn());}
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
 const list=document.querySelector('#schedule-days ul'),box=list.getBoundingClientRect(),y=box.top+64*14;
 list.dispatchEvent(new PointerEvent('pointerdown',{pointerId:55,button:0,clientX:box.left+20,clientY:y,bubbles:true}));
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
 check('Recurrence defaults to only this',$('event-scope').value==='thisEvent'&&!$('event-scope-label').hidden);
 $('event-title').value='Serie revisada';$('event-scope').value='futureEvents';$('event-save').click();await until(()=>Boolean(button('Serie revisada')));
 check('Future scope edits later occurrences',(await request('inspect')).plannedEvents.later.title==='Serie revisada');
 $('schedule-undo').click();await until(()=>Boolean(button('Mi intención')));check('Undo restores future scope',(await request('inspect')).plannedEvents.later.title==='Mi intención');
 // A finite five-occurrence fixture exposes an exact three-occurrence tail receipt.
 // This exercises the fixture receipt, not EventKit's recurrence-rule reconstruction.
 const beforeLimited=(await request('inspect')).plannedEvents;
 const limited=Object.fromEntries(Array.from({length:5},(_,index)=>['limited-'+index,{...one,eventID:'limited',externalID:'limited-series',seriesID:'limited-series',
  recurrent:true,recurrenceCount:5,title:'Serie limitada',start:iso((index-2)*1440),end:iso((index-2)*1440+60)}]));
 await request('fixture',{values:{plannedEvents:{...beforeLimited,...limited}}});
 const limitedEvents=(await request('upcoming',{calendarID:'google',calendarVisibleIDs:['google'],start:iso(-2880),end:iso(4320)})).events;
 const selected=limitedEvents.find(event=>event.eventID==='limited'&&event.start===iso(0));
 const removedTail=await request('deleteOccurrence',{event:selected,expectedVersion:selected.version,scope:'futureEvents'});
 let finite=(await request('inspect')).plannedEvents;
 check('Finite series delete removes exactly the selected three-occurrence tail',!removedTail.error&&Object.keys(limited).filter(key=>finite[key]).length===2&&finite['limited-0']&&finite['limited-1']);
 check('Finite deletion receipt restores without adding occurrences',!(await request('undoOccurrence',{undoToken:removedTail.undoToken})).error&&Object.keys((await request('inspect')).plannedEvents).filter(key=>key.startsWith('limited-')).length===5);
 const updateTail=await request('updateOccurrence',{event:selected,expectedVersion:selected.version,scope:'futureEvents',fields:{title:'Cola editada',start:iso(15),end:iso(75)}});
 finite=(await request('inspect')).plannedEvents;
 check('Finite update changes only the three-occurrence tail',!updateTail.error&&finite['limited-1'].title==='Serie limitada'&&finite['limited-4'].title==='Cola editada'&&finite['limited-4'].start===iso(2895));
 const afterLimitedUpdate=(await request('inspect')).plannedEvents;
 const concurrentLimited=structuredClone(afterLimitedUpdate);concurrentLimited['limited-4'].title='Cambio externo posterior';
 await request('fixture',{values:{plannedEvents:concurrentLimited}});
 check('Fixture tail receipt rejects an external edit on a later occurrence',Boolean((await request('undoOccurrence',{undoToken:updateTail.undoToken})).error));
 check('Rejected tail undo preserves the later external edit',(await request('inspect')).plannedEvents['limited-4'].title==='Cambio externo posterior');
 await request('fixture',{values:{plannedEvents:afterLimitedUpdate}});
 check('Finite update receipt is accepted',!(await request('undoOccurrence',{undoToken:updateTail.undoToken})).error);
 finite=(await request('inspect')).plannedEvents;
 check('Restored finite tail matches all five original occurrences',Object.entries(limited).every(([key,event])=>['start','end','title'].every(field=>finite[key][field]===event[field])));
 await request('fixture',{values:{plannedEvents:beforeLimited}});
 // Week dragging can cross days without resizing the window on navigation.
 window.webkit.messageHandlers.verifyLifecycle.postMessage('wide');await wait(160);await deepWork.schedule.setMode('week');
 const draftBefore=Object.values((await request('inspect')).plannedEvents).find(e=>e.title==='Bloque nuevo');
 const column=button('Bloque nuevo').closest('.schedule-day').getBoundingClientRect();
 await dragNode(button('Bloque nuevo'),0,63,column.width);
 const draftAfter=Object.values((await request('inspect')).plannedEvents).find(e=>e.title==='Bloque nuevo');
 const nextDay=new Date(draftBefore.start);nextDay.setDate(nextDay.getDate()+1);
 check('Week pointer move crosses to the adjacent day',Date.parse(draftAfter.start)===+nextDay);
 $('schedule-undo').click();await wait(150);await deepWork.schedule.setMode('day');window.webkit.messageHandlers.verifyLifecycle.postMessage('compact');await wait(160);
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
