const checks=[], $=id=>document.getElementById(id), wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
async function idle(){await wait(100);await deepWork.syncCalendar();await wait(60);}
const inspect=()=>deepWork.calendarRequest('inspect');
const originalNow=Date.now;
let now=originalNow();
try {
  deepWork.state.settings.sound='silent';
  deepWork.state.settings.calendarEnabled=true;
  await deepWork.configureCalendar(false);
  await deepWork.calendarRequest('fixture',{values:{notifyOwnChanges:true}});
  Date.now=()=>now;
  $('objective').value='Tramos en directo';$('start').click();await idle();
  const id=deepWork.state.active.id;
  let fake=await inspect();
  check('Opening creates one event while session keeps running',fake.creates===1&&fake.events[id].notes==='En curso'&&deepWork.state.active.phase==='running');
  check('Segment URL is stable and timer end is provisional',fake.events[id].url===`deepwork://session/${id}/1`&&fake.events[id].end===deepWork.state.active.segments[0].provisionalEnd);
  now+=120000;$('pause').click();await idle();fake=await inspect();
  check('Pause closes event at the real boundary',fake.events[id].end===new Date(now).toISOString()&&fake.events[id].notes.includes('2,0')&&fake.events[id].notes.includes('Tramo: 1'));
  now+=30000;$('pause').click();await idle();
  check('Short pause reopens the same event',(await inspect()).creates===1&&deepWork.state.active.segments.length===1);
  now+=60000;window.webkit.messageHandlers.verifyLifecycle.postMessage('close');await wait(160);await idle();
  check('Window close closes and pauses the segment',deepWork.state.active.phase==='paused'&&deepWork.state.active.segments.at(-1).end!==null);
  // Native lifecycle supplies host time; restore a later deterministic clock for the next segment.
  now=Math.max(now,Date.parse(deepWork.state.active.segments.at(-1).end))+61000;
  $('pause').click();await idle();fake=await inspect();
  check('Long pause creates a second event without changing first',fake.creates===2&&fake.events[id+'/2'].notes==='En curso'&&deepWork.state.active.segments.length===2);
  now+=60000;$('finish').click();await idle();
  let record=deepWork.state.sessions[0];fake=await inspect();
  check('Finish closes last segment and keeps one history record',deepWork.state.sessions.length===1&&!deepWork.state.active&&!record.calendarPending&&fake.events[id+'/2'].end===record.segments[1].end);
  check('Only final segment has session summary',!fake.events[id].notes.includes('Sesión:')&&fake.events[id+'/2'].notes.includes('Sesión:'));
  const beforeReads=fake.reads;await wait(1300);
  const afterOwn=(await inspect()).reads;
  check('Own writes coalesce to at most one read without a reset loop',afterOwn>=beforeReads&&afterOwn<=beforeReads+1);
  await wait(600);check('Read does not trigger another notification',(await inspect()).reads===afterOwn);
  $('undo').click();await idle();
  check('Undo finish keeps all existing events',deepWork.state.active.phase==='paused'&&Object.keys((await inspect()).events).length===2);
  $('pause').click();await idle();now+=1000;$('finish').click();await idle();
  record=deepWork.state.sessions[0];
  check('Resuming undone finish opens another segment even immediately',record.segments.length===3&&(await inspect()).creates===3&&!(await inspect()).events[id+'/2'].notes.includes('Sesión:'));
  $('progress-tab').click();document.querySelector('.delete-session').click();await idle();
  check('History delete removes every segment',Object.keys((await inspect()).events).length===0&&deepWork.state.calendarDeletions.length===0);
  $('undo').click();await idle();fake=await inspect();
  check('Undo history delete recreates all segments once',fake.creates===6&&Object.keys(fake.events).length===3&&deepWork.state.sessions.length===1);
  return {passed:true,checks};
} catch(error){return {passed:false,checks,error:String(error)};}
finally { Date.now=originalNow; }
