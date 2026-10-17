import {$} from '../shared/dom.js';
import * as session from './session.js';
export function createSessionActions({state,isEditing,finishDurationEdit,notify,nativeAudio,stopSound,persist,playSound,render,animateDial,sleepSoon,requestAudio,showReview,view,offerUndo,suggestion,syncCalendar}) {
function start(){
  if(state.active)return;
  if(isEditing()&&!finishDurationEdit(true))return;
  const objective=$('objective').value.trim();
  notify('');if(!nativeAudio)stopSound();
  state.active=session.start(state.settings,objective,crypto.randomUUID(),Date.now());
  persist();playSound();render();animateDial('enter');$('pause').focus();sleepSoon();
}

function pause(reason,at=Date.now()){
  const a=state.active,forced=reason==='sleep'||reason==='close';
  if(!a||a.phase!=='running'){if(forced)stopSound(true);return;}
  Object.assign(a,session.pause(a,at));
  if(state.settings.pauseSound||forced)stopSound(forced);persist();render();
  if(reason==='sleep')notify('Sesión pausada al suspender el Mac.');
  if(reason==='close')notify('Sesión pausada al cerrar la ventana.');
}

function resume(){const a=state.active;if(!a||a.phase!=='paused')return;Object.assign(a,session.resume(a,Date.now()));notify('');persist();if(!a.audioPaused)playSound();render();sleepSoon();}

function distraction(){const a=state.active;if(a?.phase!=='running')return;Object.assign(a,session.distraction(a));persist();render();}

function finish(){
  const a=state.active;if(!a||a.phase==='review')return;
  Object.assign(a,session.finish(a,Date.now()));stopSound();requestAudio('stop');persist();render();animateDial('done');showReview();
}

function endBlock(now=Date.now()) { if(state.active) Object.assign(state.active,session.endBlock(state.active,now)); }

function continueWorking(){
  const a=state.active;if(!a||a.phase!=='review'||a.elapsedMs>=a.targetMs)return;
  Object.assign(a,session.continueWorking(a,$('result').value));
  $('review').close();persist();render();$('pause').focus();
}

function discardReview(){
  const discarded={...state.active,reviewDraft:$('result').value};
  if(!state.active)return;
  state.active=null;persist();$('review').close();$('review-form').reset();render();$('objective').focus();
  offerUndo('Sesión descartada.',()=>{state.active=discarded;view('session');showReview();});
}

function saveReview(quality){
  const a=state.active;if(!a||!quality)return;
  state.sessions.unshift(session.review(a,quality,$('result').value,state.settings.calendarEnabled,Date.now()));
  state.active=null;
  const next=suggestion();if(next)state.settings.minutes=next.minutes;
  persist();$('review').close();$('review-form').reset();$('objective').value='';notify('Sesión guardada. Ahora, un descanso.');render();$('objective').focus();syncCalendar();
}
return {start,pause,resume,distraction,finish,endBlock,continueWorking,discardReview,saveReview};
}
