import {$} from '../shared/dom.js';
import {clockText,hm} from '../shared/format.js';
import {validDuration} from './session.js';
export function createSessionView({state,elapsed,totals,goalText,sendNative,finish,suggestion,recentObjectives,renderMusic,renderYouTube,renderSoundControl,renderProgress,persist,notify,start,pause,resume,distraction}) {
let lastProgress=0,idleTimer,durationEditor=null,durationErrorTimer,clockHovered=false,clockFocused=false;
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

function animateDial(name){const d=$('dial');d.classList.remove('enter','done');void d.offsetWidth;d.classList.add(name);d.addEventListener('animationend',()=>d.classList.remove(name),{once:true});}

function finishDurationEdit(save=true){
  if(!durationEditor)return true;
  const {input,previous}=durationEditor,value=input.value.trim(),minutes=Number(value),valid=validDuration(value);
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

function sleepSoon(){clearTimeout(idleTimer);idleTimer=setTimeout(()=>{if(state.active?.phase==='running'&&!$('sound-menu').open&&$('progress-view').hidden)document.body.dataset.idle='true';},2500);}

function wake(){document.body.dataset.idle='false';sleepSoon();}
function bindDuration() {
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

}

return {bindDuration,renderClock,render,animateDial,finishDurationEdit,editDuration,sleepSoon,wake,isEditing:()=>Boolean(durationEditor)};
}
