import {createSoundPlayer} from './sound/sound-player.js';
import {createSoundView} from './sound/sound-view.js';
import {createCalendarClient} from './calendar/calendar-client.js';
import {createCalendarView} from './calendar/calendar-view.js';
import * as session from './session/session.js';
import {createSessionActions} from './session/session-actions.js';
import {createSessionView} from './session/session-view.js';
import {createReviewView} from './session/review-view.js';
import {$} from './shared/dom.js';
import {createProgressView} from './progress/progress-view.js';
import * as progress from './progress/progress.js';
import {createStore} from './state/store.js';
import {createNativeBridge} from './shared/native-bridge.js';
import {hm, recordFormat, clockText} from './shared/format.js';
'use strict';

const bridge = createNativeBridge(window);
const native = bridge.has('store');
const STEPS = [25,45,60,90];
const {state, persist} = createStore({nativeState:window.__NATIVE_STATE__, storage:localStorage, bridge, notify});
let lastCheckpoint=Date.now();
const nativeAudio=bridge.has('audio');

// Calendar operations are serialized. Pending writes and deletion tombstones survive a crash.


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

window.addEventListener('storage-result',event=>{if(event.detail) notify('No se ha podido guardar. Mantén la app abierta.');});

function elapsed(at=Date.now()) { return session.elapsed(state.active,at); }
function checkpoint(){if(state.active?.phase==='running'){state.active.elapsedMs=elapsed();state.active.since=Date.now();}lastCheckpoint=Date.now();persist();}

// Training: step up after two full deep sessions, step down after a scattered or abandoned one.

function sendNative(remaining,today){
  const a=state.active, worked=hm(elapsed()), clock=clockText(remaining);
  const status={
    text:a?(a.phase==='running'?clock:`Ⅱ ${clock}`):'◒',
    tooltip:a?`Quedan ${clock} · Llevas ${worked} · ${today}${a.phase==='paused'?' · En pausa':''}`:`Deep Work · ${today}`,
    running:a?.phase==='running',phase:a?.phase||'ready',remaining:clock,
    progress:a?Math.min(1,elapsed()/a.targetMs):0,objective:a?.objective||'Deep work',
    interruptions:a?.interruptions||0,audio:isPlaying(),worked,sound:state.settings.sound,volume:state.settings.volume,trackName:soundPlayer.getPlayback().trackName,tracks:soundPlayer.getPlayback().tracks,trackID:state.settings.trackID,audioError:Boolean(soundPlayer.getPlayback().error)
  };
  const serialized=JSON.stringify(status);
  bridge.status(status);
}



function view(name){
  const progress=name==='progress';
  $('session-view').hidden=progress;$('progress-view').hidden=!progress;
  $('session-tab').setAttribute('aria-current',progress?'false':'page');$('progress-tab').setAttribute('aria-current',progress?'page':'false');
  render();
}

// While a session runs, only the objective and the clock stay on screen.
const soundView = createSoundView({state,getPlayback:()=>soundPlayer.getPlayback(),isPlaying:()=>isPlaying(),
  chooseSound:(...args)=>chooseSound(...args),selectTrack:(...args)=>selectTrack(...args),changeTrack:(...args)=>changeTrack(...args),
  connect:()=>soundPlayer.connect(),requestAudio:(...args)=>requestAudio(...args),stopSound:(...args)=>stopSound(...args),persist,
  changeVolume:()=>soundPlayer.changeVolume(),toggleSound:()=>toggleSound(),renderClock:()=>renderClock(),wake:()=>wake()});
const {renderMusic,renderYouTube,renderSoundControl,showAudioError,setAudioErrorHidden,showImported} = soundView;
const soundPlayer = createSoundPlayer({state,bridge,persist,notify,render:()=>render(),renderClock:()=>renderClock(),
  renderSoundControl,renderMusic,renderYouTube,showAudioError,setAudioErrorHidden,showImported});
const {isPlaying,requestAudio,audioStatus,chooseSound,musicImported,selectTrack,changeTrack,noiseBuffer,playSound,stopSound,toggleSound} = soundPlayer;
const {renderCalendar,calendarNotice,clearFailureNotice} = createCalendarView({state,getOptions:()=>calendarClient.getOptions()});
const calendarClient = createCalendarClient({state,bridge,persist,calendarNotice,renderCalendar,clearFailureNotice});
const {calendarRequest,calendarResult,configureCalendar,syncCalendar,calendarStartup} = calendarClient;
const enableCalendar = () => calendarClient.enableCalendar($('calendar-enabled').checked);
const {showReview} = createReviewView(state);
const sessionView = createSessionView({state,elapsed,totals,goalText,sendNative,
  renderSoundSettings:soundView.renderSettings,finish:(...args)=>finish(...args),suggestion,recentObjectives:(...args)=>recentObjectives(...args),
  renderMusic,renderYouTube,renderSoundControl,renderProgress:(...args)=>renderProgress(...args),persist,notify,
  start:(...args)=>start(...args),pause:(...args)=>pause(...args),resume:(...args)=>resume(...args),distraction:(...args)=>distraction(...args)});
const {renderClock,render,animateDial,finishDurationEdit,editDuration,sleepSoon,wake} = sessionView;
const {start,pause,resume,distraction,finish,endBlock,continueWorking,discardReview,saveReview} = createSessionActions({state,
  isEditing:sessionView.isEditing,finishDurationEdit,notify,nativeAudio,stopSound,persist,playSound,render,animateDial,
  sleepSoon,requestAudio,showReview,view,offerUndo,suggestion,syncCalendar});
sessionView.bindDuration();
soundView.bind();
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

function totals() { return progress.totals(state.sessions, elapsed(), Date.now()); }
function goalText() { return progress.goalText(state.settings); }
function suggestion() { return progress.suggestion(state.sessions); }
function exportText() { return progress.exportText(state.sessions, Date.now()); }
const dayKey = progress.dayKey;
const days = () => progress.days(Date.now());

const {renderProgress,deleteSession,recentObjectives} = createProgressView({state,totals,goalText,renderCalendar,persist,render,syncCalendar,offerUndo});
setInterval(tick,250);
render();if(state.active?.phase==='review')showReview();
// Expose observable state for native commands and the verification scripts.
window.deepWork={get state(){return state;},get audio(){return soundPlayer.audioSnapshot();},elapsed,checkpoint,tick,command,exportText,suggestion,audioStatus,musicImported,calendarResult,calendarRequest,syncCalendar,configureCalendar};
calendarStartup();
if(nativeAudio)requestAudio(state.settings.sound==='music'&&state.settings.trackID?'select':'status');

Object.assign(window, {isPlaying, requestAudio, audioStatus, renderMusic, renderYouTube, chooseSound, musicImported, selectTrack, changeTrack, calendarRequest, calendarResult, calendarNotice, renderCalendar, configureCalendar, syncCalendar, enableCalendar, calendarStartup, clearUndo, notify, offerUndo, recentObjectives, persist, elapsed, checkpoint, hm, recordFormat, goalText, clockText, totals, suggestion, sendNative, renderClock, render, renderSoundControl, noiseBuffer, playSound, stopSound, toggleSound, endBlock, start, pause, resume, distraction, finish, animateDial, showReview, continueWorking, discardReview, deleteSession, saveReview, renderProgress, view, sleepSoon, wake, finishDurationEdit, editDuration, tick, command, exportText, $});
for (const [name, read] of Object.entries({state:()=>state,source:()=>soundPlayer.source,audioContext:()=>soundPlayer.audioContext})) Object.defineProperty(window,name,{configurable:true,get:read});
