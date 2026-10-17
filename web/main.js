import {hm, recordFormat, clockText} from './shared/format.js';
'use strict';
const $ = id => document.getElementById(id);
const native = Boolean(window.webkit?.messageHandlers?.store);
const STEPS = [25,45,60,90];
const SOUND_NAMES = {brown:'Ruido marrón',pink:'Ruido rosa',white:'Ruido blanco',music:'Música',youtube:'YouTube',silent:'Silencio'};
const initial = {version:1,settings:{minutes:45,sound:'white',trackID:'',youtubeURL:'https://www.youtube.com/playlist?list=PLXEg1KA5o1XlTxYy2_rX72MiQcsJzqdHi',volume:20,pauseSound:true,dailyGoalMin:180,calendarEnabled:false,calendarID:""},sessions:[],active:null};
let state;
try { state = window.__NATIVE_STATE__ || JSON.parse(localStorage.getItem('deep-work-v1')) || structuredClone(initial); }
catch { state = structuredClone(initial); }
state.settings = {...initial.settings,...state.settings};
delete state.settings.theme;
if(!Number.isInteger(state.settings.minutes)||state.settings.minutes<1||state.settings.minutes>1440)state.settings.minutes=45;
if(!SOUND_NAMES[state.settings.sound]) state.settings.sound = 'white';
state.sessions = Array.isArray(state.sessions) ? state.sessions : [];
// A crash or a quit must never turn an unattended night into focused time.
if(state.active?.phase === 'running') { state.active.phase='paused';state.active.since=null; }
let lastProgress=0, lastCheckpoint=Date.now(), audioContext, source, gain, lastNativeStatus='', idleTimer, durationEditor=null, durationErrorTimer, clockHovered=false, clockFocused=false;
const buffers = {};
const nativeAudio=Boolean(window.webkit?.messageHandlers?.audio);
let playAfterConnect=false;
let audioRequest=0, pendingPlayback=null, nativePlayback={playing:false,tracks:[],trackID:'',trackName:'',volume:20,error:'',currentTime:0,duration:0};
function isPlaying(){return nativeAudio?(pendingPlayback??nativePlayback.playing):Boolean(source);}
function requestAudio(action,extra={}){if(nativeAudio)window.webkit.messageHandlers.audio.postMessage({action,sound:state.settings.sound,volume:state.settings.volume,trackID:state.settings.trackID,playlistURL:state.settings.youtubeURL,sessionID:state.active?.id||'',requestId:++audioRequest,...extra});}
function audioStatus(info){
  if(info.requestId&&info.requestId<audioRequest)return;
  pendingPlayback=null;nativePlayback={...nativePlayback,...info};
  if(info.trackID&&state.settings.sound==='music'&&state.settings.trackID!==info.trackID){state.settings.trackID=info.trackID;persist();}
  if(info.engine==='youtube'&&info.playlistIndex!==undefined){state.settings.youtubeIndex=info.playlistIndex;state.settings.youtubeTime=info.resumeTime;if(info.shuffle)state.settings.youtubeShuffle=info.shuffle;persist();}
  $('audio-error').hidden=!info.error||state.settings.sound==='youtube';$('audio-error').textContent=info.error||'';
  renderSoundControl();renderMusic();renderYouTube();renderClock();
  if(playAfterConnect&&info.engine==='youtube'&&info.connected&&!info.error){playAfterConnect=false;playSound();}
  else if(info.error)playAfterConnect=false;
}
function renderMusic(){
  const tracks=nativePlayback.tracks||[], select=$('music-track');
  if(!select)return;
  const signature=JSON.stringify(tracks.map(t=>[t.id,t.title]));
  if(select.dataset.tracks!==signature){select.replaceChildren(...tracks.map(t=>Object.assign(document.createElement('option'),{value:t.id,textContent:t.title})));select.dataset.tracks=signature;}
  select.value=state.settings.trackID||nativePlayback.trackID||tracks[0]?.id||'';
  $('music-library').hidden=state.settings.sound!=='music';
  select.disabled=!tracks.length;
  $('previous-track').disabled=$('next-track').disabled=tracks.length<2;
  $('music-empty').hidden=tracks.length>0;
  const selected=tracks.find(t=>t.id===select.value);
  $('music-credit').textContent=selected?[selected.artist,selected.license].filter(Boolean).join(' · '):'';
}
function renderYouTube(){
  $('youtube-panel').hidden=state.settings.sound!=='youtube';
  const yt=nativePlayback.engine==='youtube';
  const text=yt?(nativePlayback.error||(nativePlayback.connected?(nativePlayback.playing?'Reproduciendo tu lista.':'Pulsa Reproducir sonido para continuar.'):'Pulsa Reproducir sonido para escuchar tu lista.')):'Pulsa Reproducir sonido para escuchar tu lista.';
  if($('youtube-status').textContent!==text)$('youtube-status').textContent=text;
  $('connect-youtube').textContent='Reintentar YouTube';
  $('youtube-previous').disabled=$('youtube-next').disabled=!yt||!nativePlayback.connected;
}
function chooseSound(sound){
  if(!SOUND_NAMES[sound])return;
  if(state.settings.sound===sound)return;
  const wasPlaying=isPlaying();playAfterConnect=false;stopSound();state.settings.sound=sound;requestAudio('status');
  if(sound==='music'&&state.settings.trackID)requestAudio('select');
  if(state.active)state.active.audioPaused=false;
  if(wasPlaying||state.active?.phase==='running')playSound();
  persist();render();
}
function musicImported(info){
  if(info.trackID)state.settings.trackID=info.trackID;
  chooseSound('music');if(info.trackID)requestAudio('select',{trackID:info.trackID});$('sound-menu').open=true;wake();
  if(info.message)notify(info.message);
}
function selectTrack(id){state.settings.trackID=id;requestAudio('select',{trackID:id});persist();renderMusic();}
function changeTrack(direction){requestAudio(direction);}

// Calendar operations are serialized. Pending writes and deletion tombstones survive a crash.
state.calendarDeletions = Array.isArray(state.calendarDeletions) ? state.calendarDeletions : [];
let calendarSequence=0, calendarChain=Promise.resolve(), calendarWaiters=new Map(), calendarOptions=[], calendarSyncing=false, calendarAgain=false, calendarCompletion=Promise.resolve();
function calendarRequest(action,extra={}){
  const run=()=>new Promise(resolve=>{
    if(!window.webkit?.messageHandlers?.calendar){resolve({error:'disponible en la app del Mac.'});return;}
    const requestId=++calendarSequence;calendarWaiters.set(requestId,resolve);
    window.webkit.messageHandlers.calendar.postMessage({action,requestId,...extra});
  });
  const result=calendarChain.then(run);calendarChain=result.catch(()=>{});return result;
}
function calendarResult(info){const resolve=calendarWaiters.get(info.requestId);calendarWaiters.delete(info.requestId);resolve?.(info);}
function calendarNotice(message){
  // Calendar failures must preserve the eight-second Undo action.
  let text=$('calendar-notice');if(!text){text=document.createElement('span');text.id='calendar-notice';$('storage-status').append(text);}
  text.textContent=' '+message;
}
function renderCalendar(){
  $('calendar-enabled').checked=Boolean(state.settings.calendarEnabled);
  const select=$('calendar-choice');
  select.replaceChildren(...calendarOptions.map(c=>Object.assign(document.createElement('option'),{value:c.id,textContent:`${c.title} · ${c.source}`})));
  select.value=state.settings.calendarID||'';
  select.disabled=!state.settings.calendarEnabled||!calendarOptions.length;
  $('calendar-selection').hidden=!state.settings.calendarEnabled;
}
async function configureCalendar(ask=false){
  const result=await calendarRequest('configure',{ask,calendarID:state.settings.calendarID||''});
  if(result.error){calendarNotice('No se pudo guardar en Calendario: '+result.error);renderCalendar();return false;}
  calendarOptions=result.calendars;state.settings.calendarID=result.calendarID;
  for(const session of state.sessions.filter(s=>s.calendarPending)){
    if(session.calendarTarget&&!calendarOptions.some(c=>c.id===session.calendarTarget))session.calendarTarget=result.calendarID;
  }
  persist();renderCalendar();
  if(result.warning)calendarNotice(result.warning);
  return true;
}
function syncCalendar(){
  if(calendarSyncing){calendarAgain=true;return calendarCompletion;}
  calendarSyncing=true;
  calendarCompletion=(async()=>{
  let calendarChanged=false;
  try {
    if(state.settings.calendarEnabled)await configureCalendar(false);
    do {
      calendarAgain=false;
      for(const deletion of [...state.calendarDeletions]){
        const result=await calendarRequest('delete',{session:deletion});
        if(result.error){calendarNotice('No se pudo eliminar de Calendario: '+result.error);continue;}
        calendarChanged=true;
        state.calendarDeletions=state.calendarDeletions.filter(s=>s!==deletion);
        const restored=state.sessions.find(s=>s.id===deletion.id);
        if(restored){restored.calendarPending=true;restored.calendarRestore=true;}
        persist();
      }
      for(const session of [...state.sessions].filter(s=>s.calendarPending&&(state.settings.calendarEnabled||s.calendarRestore))){
        if(!state.sessions.includes(session)||state.calendarDeletions.some(s=>s.id===session.id))continue;
        // Preserve the original destination of an attempted save, to find it after a crash.
        session.calendarTarget ||= state.settings.calendarID;
        persist();
        const result=await calendarRequest('save',{session});
        if(result.error){calendarNotice('No se pudo guardar en Calendario: '+result.error);continue;}
        calendarChanged=true;
        if(state.sessions.includes(session)){session.calendarEvent=result.event;session.calendarPending=false;delete session.calendarRestore;persist();}
      }
    } while(calendarAgain);
    if(calendarChanged&&!state.sessions.some(s=>s.calendarPending)&&!state.calendarDeletions.length&&$('calendar-notice')?.textContent.includes('No se pudo'))$('calendar-notice').remove();
  } finally {calendarSyncing=false;}
  })();
  return calendarCompletion;
}
async function enableCalendar(){
  state.settings.calendarEnabled=$('calendar-enabled').checked;persist();renderCalendar();
  if(state.settings.calendarEnabled){await configureCalendar(true);await syncCalendar();}
}
async function calendarStartup(){
  if(state.settings.calendarEnabled)await configureCalendar(false);
  if(state.calendarDeletions.length||state.settings.calendarEnabled||state.sessions.some(s=>s.calendarRestore))await syncCalendar();
}

let undoTimer, undoAction;

function clearUndo(){clearTimeout(undoTimer);undoAction=null;}
function notify(message){clearUndo();$('storage-status').textContent=message;}
function offerUndo(message,restore){
  notify(message+' ');undoAction=restore;
  const button=document.createElement('button');button.id='undo';button.type='button';button.textContent='Deshacer';
  button.addEventListener('click',()=>{const action=undoAction;notify('');if(action){action();persist();render();}});
  $('storage-status').append(button);
  undoTimer=setTimeout(()=>{notify('');},8000);
}
function recentObjectives(){
  const objectives=[...new Set(state.sessions.map(s=>s.objective).filter(Boolean))].slice(0,8);
  $('recent-objectives').replaceChildren(...objectives.map(value=>Object.assign(document.createElement('option'),{value})));
}
function persist(){
  try {
    const serialized=JSON.stringify(state);
    if(native) window.webkit.messageHandlers.store.postMessage(serialized);
    else localStorage.setItem('deep-work-v1',serialized);
  } catch { notify('No se ha podido guardar. Mantén la app abierta.'); }
}
window.addEventListener('storage-result',event=>{if(event.detail) notify('No se ha podido guardar. Mantén la app abierta.');});

function elapsed(at=Date.now()) {const a=state.active;return a ? Math.min(a.targetMs,a.elapsedMs+(a.phase==='running'?Math.max(0,at-a.since):0)) : 0;}
function checkpoint(){if(state.active?.phase==='running'){state.active.elapsedMs=elapsed();state.active.since=Date.now();}lastCheckpoint=Date.now();persist();}
function goalText(){const m=state.settings.dailyGoalMin;return m%60?`${Math.floor(m/60)} h ${m%60}`:`${m/60} h`;}
function dayKey(date){return `${date.getFullYear()}-${date.getMonth()+1}-${date.getDate()}`;}
function days(){return Array.from({length:7},(_,i)=>{const d=new Date();d.setHours(0,0,0,0);d.setDate(d.getDate()-6+i);return d;});}
function totals(){
  const dates=days(),keys=dates.map(dayKey);
  const amounts=keys.map(k=>state.sessions.filter(s=>dayKey(new Date(s.endedAt))===k).reduce((n,s)=>n+s.elapsedMs,0));
  amounts[6]+=elapsed();
  return {dates,keys,amounts,total:amounts.reduce((a,b)=>a+b,0)};
}

// Training: step up after two full deep sessions, step down after a scattered or abandoned one.
function suggestion(){
  const [last,previous]=state.sessions;if(!last)return null;
  const nearest=ms=>STEPS.reduce((best,s)=>Math.abs(s*60000-ms)<Math.abs(best*60000-ms)?s:best,STEPS[0]);
  const full=s=>s.elapsedMs>=s.targetMs*.95, step=nearest(last.targetMs), i=STEPS.indexOf(step);
  if(!STEPS.includes(last.targetMs/60000))return {minutes:last.targetMs/60000,reason:''};
  if(full(last)&&last.quality===3&&previous&&full(previous)&&previous.quality===3&&previous.targetMs===last.targetMs&&i<STEPS.length-1)
    return {minutes:STEPS[i+1],reason:`Sube a ${STEPS[i+1]} min: tus dos últimas de ${step} fueron profundas.`};
  if((last.elapsedMs<last.targetMs*.6||last.quality===1)&&i>0)
    return {minutes:STEPS[i-1],reason:`Consolida en ${STEPS[i-1]} min: la última se quedó corta.`};
  return {minutes:step,reason:''};
}

function sendNative(remaining,today){
  const a=state.active, worked=hm(elapsed()), clock=clockText(remaining);
  const status={
    text:a?(a.phase==='running'?clock:`Ⅱ ${clock}`):'◒',
    tooltip:a?`Quedan ${clock} · Llevas ${worked} · ${today}${a.phase==='paused'?' · En pausa':''}`:`Deep Work · ${today}`,
    running:a?.phase==='running',phase:a?.phase||'ready',remaining:clock,
    progress:a?Math.min(1,elapsed()/a.targetMs):0,objective:a?.objective||'Deep work',
    interruptions:a?.interruptions||0,audio:isPlaying(),worked,sound:state.settings.sound,volume:state.settings.volume,trackName:nativePlayback.trackName,tracks:nativePlayback.tracks,trackID:state.settings.trackID,audioError:Boolean(nativePlayback.error)
  };
  const serialized=JSON.stringify(status);
  if(native&&serialized!==lastNativeStatus){window.webkit.messageHandlers.status.postMessage(status);lastNativeStatus=serialized;}
}
function renderClock(){
  const a=state.active, remaining=a?Math.max(0,a.targetMs-elapsed()):state.settings.minutes*60000;
  if(!durationEditor){$('clock').textContent=clockText(remaining);$('clock').setAttribute('aria-label',a?'Tiempo restante':`Duración: ${state.settings.minutes} minutos. Pulsa para cambiar`);}
  const progress=a?elapsed()/a.targetMs:0;
  if(progress<lastProgress-.001){$('dial').classList.add('instant');void $('dial').offsetWidth;requestAnimationFrame(()=>$('dial').classList.remove('instant'));}
  lastProgress=progress;
  $('dial').style.setProperty('--p',String(progress));
  $('head').style.transform=`rotate(${progress*360}deg)`;
  const showEditHint=!a&&(durationEditor||clockHovered||clockFocused);
  $('dial-label').textContent=showEditHint?'editar':!a?'':a.phase==='paused'?'en pausa':a.phase==='review'?'hecho':'quedan';
  $('dial-label').classList.toggle('editable',!a||Boolean(durationEditor));
  const t=totals(), goal=state.settings.dailyGoalMin*60000, today=`Hoy ${hm(t.amounts[6])} de ${goalText()}`;
  $('today-text').replaceChildren('Hoy ',Object.assign(document.createElement('strong'),{textContent:hm(t.amounts[6])}),` de ${goalText()}`);
  $('today-bar').style.width=`${Math.min(100,t.amounts[6]/goal*100)}%`;
  sendNative(remaining,today);
  if(a?.phase==='running'&&remaining<=0) finish();
}
function render(){
  const a=state.active, active=Boolean(a);
  document.body.dataset.active=String(active);
  document.body.dataset.phase=a?.phase||'ready';
  if(a?.phase!=='running') wake();
  $('objective').value=active?a.objective:$('objective').value;
  $('objective').hidden=active&&!a.objective;
  $('objective').disabled=active;
  document.querySelector('.duration').hidden=active;
  $('clock').setAttribute('role',active?'timer':'button');$('clock').tabIndex=active?-1:0;
  if(!active&&!durationEditor){$('clock').textContent=clockText(state.settings.minutes*60000);$('clock').setAttribute('aria-label',`Duración: ${state.settings.minutes} minutos. Pulsa para cambiar`);}
  $('start').hidden=active;
  $('running-controls').hidden=!active;
  $('pause').textContent=a?.phase==='running'?'Pausar':'Continuar';
  $('distraction').disabled=a?.phase!=='running';
  $('distraction-count').textContent=a?.interruptions?String(a.interruptions):'';
  const hint=active?null:suggestion();
  document.querySelectorAll('[data-minutes]').forEach(b=>{
    const m=Number(b.dataset.minutes);
    b.setAttribute('aria-pressed',String(m===state.settings.minutes));
    b.dataset.suggested=String(Boolean(hint?.reason)&&hint.minutes===m);
  });
  $('suggestion').hidden=!hint?.reason;$('suggestion').textContent=hint?.reason||'';
  document.querySelectorAll('[data-sound]').forEach(b=>b.setAttribute('aria-checked',String(b.dataset.sound===state.settings.sound)));
  $('volume').value=state.settings.volume;$('volume').disabled=state.settings.sound==='silent';
  $('keep-sound').checked=!state.settings.pauseSound;
  recentObjectives();renderMusic();renderYouTube();
  renderSoundControl();
  renderClock();
  if(!$('progress-view').hidden) renderProgress();
}
function renderSoundControl(){
  const playing=isPlaying(), silent=state.settings.sound==='silent';
  $('sound-toggle').disabled=silent||state.active?.phase==='review';
  $('sound-toggle').setAttribute('aria-pressed',String(playing));
  $('sound-toggle').setAttribute('aria-label',playing?'Pausar sonido':'Reproducir sonido');
  $('sound-name').textContent=['music','youtube'].includes(state.settings.sound)?(nativePlayback.trackName||SOUND_NAMES[state.settings.sound]):SOUND_NAMES[state.settings.sound];
  $('sound-toggle').title=$('sound-name').textContent;
  $('sound-icon').setAttribute('d',playing?'M5 4h3v12H5ZM12 4h3v12h-3Z':'M7 4.5 15 10l-8 5.5Z');
}

function noiseBuffer(type){
  if(buffers[type])return buffers[type];
  const rate=audioContext.sampleRate, length=rate*10, fade=Math.floor(rate*.25), buffer=audioContext.createBuffer(1,length,rate), data=buffer.getChannelData(0), raw=new Float32Array(length+fade);
  let b0=0,b1=0,b2=0,b3=0,b4=0,b5=0,b6=0,last=0;
  for(let i=0;i<raw.length;i++){
    const w=Math.random()*2-1;
    if(type==='pink'){b0=.99886*b0+w*.0555179;b1=.99332*b1+w*.0750759;b2=.969*b2+w*.153852;b3=.8665*b3+w*.3104856;b4=.55*b4+w*.5329522;b5=-.7616*b5-w*.016898;raw[i]=b0+b1+b2+b3+b4+b5+b6+w*.5362;b6=w*.115926;}
    else if(type==='brown'){last=(last+.02*w)/1.02;raw[i]=last;}
    else raw[i]=w;
  }
  // Crossfade the loop seam and normalise loudness so every colour sits at the same volume.
  data.set(raw.subarray(0,length));
  // Continue the generated tail at the start, then blend into the original head.
  // The last-to-first sample step now follows the same filter as the rest of the signal.
  for(let i=0;i<fade;i++){const k=i/fade;data[i]=raw[length+i]*(1-k)+raw[i]*k;}
  let sum=0;for(let i=0;i<length;i++)sum+=data[i]*data[i];
  const scale=.18/Math.sqrt(sum/length);for(let i=0;i<length;i++)data[i]*=scale;
  return buffers[type]=buffer;
}
async function playSound(){
  if(nativeAudio){if(state.settings.sound==='silent'){stopSound();return;}pendingPlayback=true;requestAudio('play');renderSoundControl();renderClock();return;}
  if(['music','youtube'].includes(state.settings.sound)){notify('Este sonido está disponible en la app del Mac.');return;}
  if(state.settings.sound==='silent'){stopSound();return;}
  try {
    if(!audioContext){audioContext=new AudioContext();gain=audioContext.createGain();gain.connect(audioContext.destination);}
    if(!source){source=audioContext.createBufferSource();source.buffer=noiseBuffer(state.settings.sound);source.loop=true;source.connect(gain);source.start();}
    gain.gain.setValueAtTime(state.settings.volume/100,audioContext.currentTime);
    await audioContext.resume();$('audio-error').hidden=true;renderSoundControl();
  } catch {stopSound();$('audio-error').hidden=false;}
}
function stopSound(managedOnly=false){playAfterConnect=false;if(nativeAudio){pendingPlayback=false;nativePlayback.playing=false;requestAudio('pause',{managedOnly});renderSoundControl();renderClock();return;}if(source){source.stop();source.disconnect();source=null;}if(audioContext?.state==='running')audioContext.suspend();renderSoundControl();}
function toggleSound(){
  if(state.settings.sound==='silent'||state.active?.phase==='review')return;
  if(isPlaying()){if(state.active)state.active.audioPaused=true;stopSound();}
  else {if(state.active)state.active.audioPaused=false;playSound();}
  persist();renderSoundControl();renderClock();
}

function endBlock(now=Date.now()){const a=state.active;if(!a||a.phase!=='running')return;a.longestBlockMs=Math.max(a.longestBlockMs||0,Math.min(a.targetMs-a.blockBaseMs,Math.max(0,now-a.blockStartedAt)));a.elapsedMs=elapsed(now);a.since=null;}
function start(){
  if(state.active)return;
  if(durationEditor&&!finishDurationEdit(true))return;
  const objective=$('objective').value.trim();
  notify('');if(!nativeAudio)stopSound();
  state.active={id:crypto.randomUUID(),objective,targetMs:state.settings.minutes*60000,elapsedMs:0,since:Date.now(),startedAt:new Date().toISOString(),phase:'running',interruptions:0,longestBlockMs:0,blockStartedAt:Date.now(),blockBaseMs:0,audioPaused:false};
  persist();playSound();render();animateDial('enter');$('pause').focus();sleepSoon();
}
function pause(reason,at=Date.now()){
  const a=state.active,forced=reason==='sleep'||reason==='close';
  if(!a||a.phase!=='running'){if(forced)stopSound(true);return;}
  endBlock(at);a.phase='paused';
  if(state.settings.pauseSound||forced)stopSound(forced);persist();render();
  if(reason==='sleep')notify('Sesión pausada al suspender el Mac.');
  if(reason==='close')notify('Sesión pausada al cerrar la ventana.');
}
function resume(){const a=state.active;if(!a||a.phase!=='paused')return;a.phase='running';a.since=Date.now();a.blockStartedAt=Date.now();a.blockBaseMs=a.elapsedMs;notify('');persist();if(!a.audioPaused)playSound();render();sleepSoon();}
function distraction(){const a=state.active;if(a?.phase!=='running')return;a.interruptions++;persist();render();}
function finish(){
  const a=state.active;if(!a||a.phase==='review')return;
  endBlock();a.phase='review';stopSound();requestAudio('stop');persist();render();animateDial('done');showReview();
}
function animateDial(name){const d=$('dial');d.classList.remove('enter','done');void d.offsetWidth;d.classList.add(name);d.addEventListener('animationend',()=>d.classList.remove(name),{once:true});}
function showReview(){if($('review').open)return;const a=state.active;$('continue-working').hidden=a.elapsedMs>=a.targetMs;$('result').value=a.reviewDraft||'';$('review-time').textContent=`${recordFormat(a.elapsedMs)}${a.objective?` en «${a.objective}»`:' de deep work'}${a.interruptions?` · ${a.interruptions} ${a.interruptions===1?'distracción':'distracciones'}`:''}.`;$('review').showModal();$('result').focus();}
function continueWorking(){
  const a=state.active;if(!a||a.phase!=='review'||a.elapsedMs>=a.targetMs)return;
  a.reviewDraft=$('result').value;a.phase='paused';a.since=null;
  $('review').close();persist();render();$('pause').focus();
}
function discardReview(){
  const discarded={...state.active,reviewDraft:$('result').value};
  if(!state.active)return;
  state.active=null;persist();$('review').close();$('review-form').reset();render();$('objective').focus();
  offerUndo('Sesión descartada.',()=>{state.active=discarded;view('session');showReview();});
}
function deleteSession(session){
  const index=state.sessions.indexOf(session);if(index<0)return;
  if(session.calendarEvent||session.calendarPending){
    state.calendarDeletions.push(structuredClone(session));session.calendarPending=true;
  }
  state.sessions.splice(index,1);persist();render();syncCalendar();
  offerUndo('Sesión eliminada.',()=>{
    if(session.calendarPending)session.calendarRestore=true;
    state.sessions.splice(Math.min(index,state.sessions.length),0,session);
    $('progress-tab').focus();syncCalendar();
  });
}
function saveReview(quality){
  const a=state.active;if(!a||!quality)return;
  state.sessions.unshift({...a,endedAt:new Date().toISOString(),quality,result:$('result').value.trim(),...(state.settings.calendarEnabled?{calendarPending:true}: {})});
  state.active=null;
  const next=suggestion();if(next)state.settings.minutes=next.minutes;
  persist();$('review').close();$('review-form').reset();$('objective').value='';notify('Sesión guardada. Ahora, un descanso.');render();$('objective').focus();syncCalendar();
}

function renderProgress(){
  renderCalendar();
  const t=totals(), goal=state.settings.dailyGoalMin*60000, max=Math.max(goal*1.25,...t.amounts);
  $('week-total').textContent=hm(t.total);
  const hours=Math.floor(t.total/3600000);$('tally').replaceChildren();
  for(let g=0;g<Math.ceil(hours/5);g++){const group=document.createElement('span');const n=Math.min(5,hours-g*5);group.className='tally-group'+(n===5?' full':'');for(let i=0;i<Math.min(4,n);i++)group.append(document.createElement('i'));$('tally').append(group);}
  const met=t.amounts.filter(n=>n>=goal).length;
  $('goal-days').textContent=`Meta cumplida ${met} de 7 días`;
  $('goal-value').textContent=goalText();
  $('chart').replaceChildren();$('chart-labels').replaceChildren();
  const line=document.createElement('div');line.className='goal-line';line.textContent=goalText();line.style.bottom=`${goal/max*100}%`;$('chart').append(line);
  t.dates.forEach((date,i)=>{
    const day=document.createElement('div');day.className='chart-day'+(i===6?' today':'');
    const track=document.createElement('div');track.className='bar-track';
    const bar=document.createElement('div');bar.className='bar'+(t.amounts[i]?'':' zero');bar.style.height=`${Math.max(1.5,t.amounts[i]/max*100)}%`;
    const label=document.createElement('span');label.textContent=new Intl.DateTimeFormat('es',{weekday:'narrow'}).format(date);
    day.title=`${date.toLocaleDateString('es',{weekday:'long',day:'numeric'})}: ${hm(t.amounts[i])}`;day.setAttribute('aria-label',day.title);
    track.append(bar);day.append(track);$('chart').append(day);if(i===6)label.className='today';$('chart-labels').append(label);
  });
  $('history').replaceChildren();
  if(!state.sessions.length){const p=document.createElement('p');p.className='empty';p.textContent='Aquí aparecerán tus sesiones.';$('history').append(p);}
  state.sessions.slice(0,20).forEach(s=>{
    const row=document.createElement('div');row.className='history-row';
    const info=document.createElement('div'),title=document.createElement('strong'),meta=document.createElement('small'),duration=document.createElement('span');
    title.textContent=s.objective||'Deep work';
    meta.textContent=[new Date(s.endedAt).toLocaleDateString('es',{day:'numeric',month:'short'}),['','Dispersa','A ratos','Profunda'][s.quality],s.interruptions?`${s.interruptions} ${s.interruptions===1?'distracción':'distracciones'}`:''].filter(Boolean).join(' · ');
    info.append(title,meta);
    if(s.result){const result=document.createElement('small');result.textContent=s.result;info.append(result);}
    duration.className='session-time';duration.textContent=recordFormat(s.elapsedMs);
    const actions=document.createElement('div');actions.className='history-actions';
    const remove=document.createElement('button');remove.type='button';remove.className='delete-session';remove.textContent='Eliminar';remove.setAttribute('aria-label',`Eliminar sesión: ${s.objective||'Deep work'}`);
    remove.addEventListener('click',()=>{deleteSession(s);$('undo').focus();});
    actions.append(duration,remove);row.append(info,actions);$('history').append(row);
  });
}
function view(name){
  const progress=name==='progress';
  $('session-view').hidden=progress;$('progress-view').hidden=!progress;
  $('session-tab').setAttribute('aria-current',progress?'false':'page');$('progress-tab').setAttribute('aria-current',progress?'page':'false');
  render();
}

// While a session runs, only the objective and the clock stay on screen.
function sleepSoon(){clearTimeout(idleTimer);idleTimer=setTimeout(()=>{if(state.active?.phase==='running'&&!$('sound-menu').open&&$('progress-view').hidden)document.body.dataset.idle='true';},2500);}
function wake(){document.body.dataset.idle='false';sleepSoon();}
['mousemove','pointerdown','keydown'].forEach(type=>document.addEventListener(type,wake,{passive:true}));

$('session-form').addEventListener('submit',e=>{e.preventDefault();start();});
$('pause').addEventListener('click',()=>state.active?.phase==='running'?pause():resume());
$('distraction').addEventListener('click',distraction);
$('finish').addEventListener('click',finish);
$('review-form').addEventListener('submit',e=>{e.preventDefault();saveReview(Number(e.submitter?.value));});
$('review').addEventListener('cancel',e=>e.preventDefault());
$('discard').addEventListener('click',discardReview);
$('continue-working').addEventListener('click',continueWorking);
$('result').addEventListener('input',()=>{if(state.active?.phase==='review'){state.active.reviewDraft=$('result').value;persist();}});
function finishDurationEdit(save=true){
  if(!durationEditor)return true;
  const {input,previous}=durationEditor,value=input.value.trim(),minutes=Number(value),valid=/^\d+$/.test(value)&&Number.isInteger(minutes)&&minutes>=1&&minutes<=1440;
  durationEditor=null;
  if(save&&valid)state.settings.minutes=minutes;
  else if(save&&!valid)state.settings.minutes=previous;
  const clock=$('clock');clock.classList.remove('clock-editor');clock.replaceChildren(clockText(state.settings.minutes*60000));clock.setAttribute('role','button');clock.tabIndex=0;
  render();
  if(save&&valid){persist();notify('');}
  else if(save&&!valid){const message='Escribe entre 1 y 1440 minutos';notify(message);clearTimeout(durationErrorTimer);durationErrorTimer=setTimeout(()=>{if($('storage-status').textContent===message)notify('');},3500);}
  return !save||valid;
}
function editDuration(){
  if(state.active||durationEditor)return;
  const clock=$('clock'),editor=document.createElement('span'),input=document.createElement('input'),suffix=document.createElement('span');
  durationEditor={previous:state.settings.minutes,input};editor.className='clock-editor';input.type='text';input.inputMode='numeric';input.setAttribute('aria-label','Duración en minutos');input.value=String(state.settings.minutes);suffix.className='clock-suffix';suffix.textContent=':00';
  editor.append(input,suffix);clock.replaceChildren(editor);clock.classList.add('clock-editor');clock.setAttribute('role','group');
  input.addEventListener('keydown',e=>{
    e.stopPropagation();
    if(e.key==='Enter'){e.preventDefault();finishDurationEdit(true);}
    else if(e.key==='Escape'){e.preventDefault();finishDurationEdit(false);}
    else if(e.key==='ArrowUp'||e.key==='ArrowDown'){e.preventDefault();const step=e.shiftKey?5:1,base=/^\d+$/.test(input.value)?Number(input.value):durationEditor.previous;input.value=String(Math.max(1,Math.min(1440,base+(e.key==='ArrowUp'?step:-step))));input.select();}
  });
  input.addEventListener('blur',()=>finishDurationEdit(true));input.focus();input.select();
}
$('clock').addEventListener('click',editDuration);
$('clock').addEventListener('keydown',e=>{if(!state.active&&(e.key==='Enter'||e.key===' ')){e.preventDefault();editDuration();}});
$('clock').addEventListener('pointerenter',()=>{clockHovered=true;if(!state.active&&!durationEditor)$('dial-label').textContent='editar';});
$('clock').addEventListener('pointerleave',()=>{clockHovered=false;if(!clockFocused&&!state.active&&!durationEditor)$('dial-label').textContent='';});
$('clock').addEventListener('focus',()=>{clockFocused=true;if(!state.active&&!durationEditor)$('dial-label').textContent='editar';});
$('clock').addEventListener('blur',()=>{clockFocused=false;if(!clockHovered&&!state.active&&!durationEditor)$('dial-label').textContent='';});
document.addEventListener('keydown',e=>{if(durationEditor&&(e.metaKey||e.ctrlKey)&&e.key==='Enter'){e.preventDefault();e.stopImmediatePropagation();if(finishDurationEdit(true))start();}},true);
document.querySelectorAll('[data-minutes]').forEach(b=>b.addEventListener('click',()=>{
  if(state.active)return;
  state.settings.minutes=Number(b.dataset.minutes);persist();render();
}));
document.querySelectorAll('[data-sound]').forEach(b=>b.addEventListener('click',()=>chooseSound(b.dataset.sound)));
$('music-track').addEventListener('change',()=>selectTrack($('music-track').value));
$('previous-track').addEventListener('click',()=>changeTrack('previous'));
$('next-track').addEventListener('click',()=>changeTrack('next'));
$('connect-youtube').addEventListener('click',()=>{playAfterConnect=state.active?.phase==='running'&&!state.active.audioPaused;requestAudio('connect');});
$('youtube-previous').addEventListener('click',()=>changeTrack('previous'));
$('youtube-next').addEventListener('click',()=>changeTrack('next'));
$('import-music').addEventListener('click',()=>{requestAudio('import');});
$('keep-sound').addEventListener('change',()=>{state.settings.pauseSound=!$('keep-sound').checked;if(state.active?.phase==='paused'&&state.settings.pauseSound)stopSound();persist();});
$('volume').addEventListener('input',()=>{state.settings.volume=Number($('volume').value);if(nativeAudio)requestAudio('volume');else if(gain)gain.gain.setValueAtTime(state.settings.volume/100,audioContext.currentTime);persist();renderClock();});
$('sound-toggle').addEventListener('click',toggleSound);
document.addEventListener('click',e=>{if($('sound-menu').open&&!$('sound-menu').contains(e.target))$('sound-menu').open=false;});
$('goal-down').addEventListener('click',()=>{state.settings.dailyGoalMin=Math.max(30,state.settings.dailyGoalMin-30);persist();render();});
$('goal-up').addEventListener('click',()=>{state.settings.dailyGoalMin=Math.min(600,state.settings.dailyGoalMin+30);persist();render();});
$('calendar-enabled').addEventListener('change',enableCalendar);
$('calendar-choice').addEventListener('change',()=>{state.settings.calendarID=$('calendar-choice').value;persist();});
$('session-tab').addEventListener('click',()=>view('session'));$('progress-tab').addEventListener('click',()=>view('progress'));
document.addEventListener('keydown',e=>{
  if($('review').open||e.target===$('result')||e.repeat)return;
  if((e.metaKey||e.ctrlKey)&&e.key==='Enter'){e.preventDefault();view('session');if(state.active){state.active.phase==='running'?pause():resume();}else start();}
  else if(e.metaKey&&e.key.toLowerCase()==='d'&&state.active?.phase==='running'){e.preventDefault();distraction();}
  else if(e.metaKey&&e.key==='.'&&state.active){e.preventDefault();view('session');finish();}
});
window.addEventListener('pagehide',()=>pause('close'));
window.nativePause=(reason,at)=>pause(reason,at);

function tick(){renderClock();if(state.active?.phase==='running'&&Date.now()-lastCheckpoint>15000)checkpoint();}
function command(name){
  if(name.startsWith('music-track:')){state.settings.trackID=name.slice(12);chooseSound('music');if(!isPlaying())requestAudio('select',{trackID:state.settings.trackID});}
  if(name.startsWith('sound:'))chooseSound(name.slice(6));
  if(name.startsWith('track:'))selectTrack(name.slice(6));
  if(name==='next'||name==='previous')changeTrack(name);
  if(name.startsWith('volume:')){state.settings.volume=Math.max(0,Math.min(100,Number(name.slice(7))||0));$('volume').value=state.settings.volume;requestAudio('volume');persist();renderClock();}
  if(name==='toggle')state.active?.phase==='running'?pause():resume();
  if(name==='distraction')distraction();
  if(name==='finish')finish();
  if(name==='sound')toggleSound();
}
function exportText(){return JSON.stringify({version:1,exportedAt:new Date().toISOString(),sessions:state.sessions},null,2);}
setInterval(tick,250);
render();if(state.active?.phase==='review')showReview();
// Expose observable state for native commands and the verification scripts.
window.deepWork={get state(){return state;},get audio(){return nativeAudio?{...nativePlayback,state:nativePlayback.playing?'running':'suspended',volume:nativePlayback.volume/100}:{state:audioContext?.state||'none',playing:Boolean(source),volume:gain?.gain.value||0};},elapsed,checkpoint,tick,command,exportText,suggestion,audioStatus,musicImported,calendarResult,calendarRequest,syncCalendar,configureCalendar};
calendarStartup();
if(nativeAudio)requestAudio(state.settings.sound==='music'&&state.settings.trackID?'select':'status');

Object.assign(window, {isPlaying, requestAudio, audioStatus, renderMusic, renderYouTube, chooseSound, musicImported, selectTrack, changeTrack, calendarRequest, calendarResult, calendarNotice, renderCalendar, configureCalendar, syncCalendar, enableCalendar, calendarStartup, clearUndo, notify, offerUndo, recentObjectives, persist, elapsed, checkpoint, hm, recordFormat, goalText, clockText, dayKey, days, totals, suggestion, sendNative, renderClock, render, renderSoundControl, noiseBuffer, playSound, stopSound, toggleSound, endBlock, start, pause, resume, distraction, finish, animateDial, showReview, continueWorking, discardReview, deleteSession, saveReview, renderProgress, view, sleepSoon, wake, finishDurationEdit, editDuration, tick, command, exportText, $});
for (const [name, read] of Object.entries({state:()=>state,source:()=>source,audioContext:()=>audioContext})) Object.defineProperty(window,name,{configurable:true,get:read});
