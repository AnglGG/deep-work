async function closed(){const deadline=Date.now()+4000;while((!document.getElementById('undo')||document.getElementById('dial').getAttribute('role')!=='slider')&&Date.now()<deadline)await new Promise(r=>setTimeout(r,25));}
const checks=[];const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const $=id=>document.getElementById(id);
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw Error(name);}
function openEditor(){ $('clock').dispatchEvent(new MouseEvent('dblclick',{bubbles:true})); return $('clock').querySelector('input'); }
function enter(value){const input=openEditor();input.value=String(value);input.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));return input;}
try {
  $('volume').value='0';$('volume').dispatchEvent(new Event('input'));
  check('Ready face has no persistent editing instruction',$('dial-label').textContent==='');
  check('Ready clock is an accessible edit control', $('dial').getAttribute('role')==='slider'&&$('dial').tabIndex===0&&$('clock').getAttribute('aria-label')==='Duración: 45 minutos. Clic para escribir');
  $('dial').focus();$('dial').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));let input=$('clock').querySelector('input');check('Enter opens the clock editor from keyboard',$('clock').getAttribute('role')==='group'&&Boolean(input));input.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true,cancelable:true}));$('dial').focus();$('dial').dispatchEvent(new KeyboardEvent('keydown',{key:' ',bubbles:true,cancelable:true}));input=$('clock').querySelector('input');check('Space opens the clock editor from keyboard',$('clock').getAttribute('role')==='group'&&Boolean(input));input.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true,cancelable:true}));
  input=openEditor();
  check('Editor retains native selected minutes and fixed seconds beneath the segmented display',input.value==='45'&&input.inputMode==='numeric'&&input.selectionStart===0&&input.selectionEnd===2&&$('clock').textContent.includes(':00'));
  check('Segment editing hides the thin DOM editor without hiding the manufactured clock',getComputedStyle($('clock')).opacity==='0'&&$('dial-object').dataset.available==='true');
  const beforeEdit=$('dial-object').toDataURL();input.value='37';input.dispatchEvent(new Event('input',{bubbles:true}));
  check('Typing redraws the segmented face before committing',$('dial-object').toDataURL()!==beforeEdit&&deepWork.state.settings.minutes===45);
  input.value='37';input.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
  check('Custom duration state, clock and non-preset selection update',deepWork.state.settings.minutes===37&&$('clock').textContent==='37:00'&&![...document.querySelectorAll('[data-minutes]')].some(b=>b.getAttribute('aria-pressed')==='true'));
  input=openEditor();input.value='99';input.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true,cancelable:true}));
  check('Escape restores the previously saved duration',deepWork.state.settings.minutes===37&&$('clock').textContent==='37:00');
  input=openEditor();input.value='37';input.dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowUp',bubbles:true,cancelable:true}));
  check('Up changes one minute and Shift+Down changes five',input.value==='38'&&(input.dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowDown',shiftKey:true,bubbles:true,cancelable:true})),input.value==='33'));
  input.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true,cancelable:true}));
  for(const value of ['','0','-3','1.5','1441']){
    input=openEditor();input.value=value;input.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
    check('Invalid value restores 37 and announces range: '+JSON.stringify(value),deepWork.state.settings.minutes===37&&$('clock').textContent==='37:00'&&$('storage-status').textContent.includes('Escribe entre 1 y 1440 minutos'));
  }
  input=openEditor();input.value='1';input.dispatchEvent(new Event('blur'));
  check('One minute is accepted on blur',deepWork.state.settings.minutes===1);
  input=openEditor();input.value='1440';input.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
  check('1440 minutes is accepted and finite',deepWork.state.settings.minutes===1440&&$('clock').textContent==='1440:00');
  $('clock').dispatchEvent(new MouseEvent('dblclick',{bubbles:true}));$('clock').querySelector('input').value='45';$('clock').querySelector('input').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}));
  check('Timer exposes three quick presets and an explicit editor',document.querySelectorAll('[data-minutes]').length===3&&!$('duration-presets').hidden&&Boolean($('duration-edit')));
  input=openEditor();input.value='37';document.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',metaKey:true,bubbles:true,cancelable:true}));await wait(100);
  check('Command+Enter commits active edit before starting custom session',deepWork.state.settings.minutes===37&&deepWork.state.active?.phase==='running'&&deepWork.state.active.targetMs===37*60000);
  check('Clock cannot be edited during a session', $('dial').getAttribute('role')==='timer'&&$('dial').tabIndex===-1);
  $('pause').click();check('Clock stays locked while paused',$('dial').getAttribute('role')==='timer'&&$('dial').tabIndex===-1);$('pause').click();$('finish').click();await closed();check('Saved close unlocks the duration editor',$('dial').getAttribute('role')==='slider');
  $('objective').value='   ';$('session-form').requestSubmit();await wait(150);
  check('Real form starts a custom session with a blank objective',deepWork.state.active?.phase==='running'&&deepWork.state.active.targetMs===37*60000&&deepWork.state.active.objective==='');
  $('finish').click();
  await closed();check('Anonymous close saves without a rating',!deepWork.state.active&&!('quality' in deepWork.state.sessions[0]));
  check('Saving preserves custom duration for the next session',deepWork.state.settings.minutes===37&&!('suggestion' in deepWork));
  {const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}
  check('Anonymous history and export preserve the actual session',document.querySelector('.history-row strong').textContent==='Profundo'&&document.querySelector('.history-row .kind-correction').value==='deep'&&JSON.parse(deepWork.exportText()).sessions[0].objective===''&&JSON.parse(deepWork.exportText()).sessions[0].targetMs===37*60000);
  check('Anonymous sessions do not become objective suggestions',$('recent-objectives').options.length===0);
  {const target=$('session-tab');if(target.hidden)$('progress-tab').click();target.click();}$('clock').dispatchEvent(new MouseEvent('dblclick',{bubbles:true}));$('clock').querySelector('input').value='25';$('clock').querySelector('input').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}));
  check('Duration editor commits and persists 25 minutes',deepWork.state.settings.minutes===25&&$('clock').textContent==='25:00');
  enter(37);$('session-form').requestSubmit();await wait(100);$('pause').click();deepWork.checkpoint();await wait(100);
  return {passed:checks.every(c=>c.passed),checks};
}catch(error){return {passed:false,checks,error:String(error)};}
