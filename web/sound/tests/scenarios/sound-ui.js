const checks=[], $=id=>document.getElementById(id);
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
try {
  $('sound-menu').open=true;
  const radio=document.querySelector('[data-sound=silent]');radio.click();radio.focus();
  check('Source is selected and keyboard reachable',radio.getAttribute('aria-checked')==='true'&&radio.tabIndex===0&&document.activeElement===radio);
  radio.dispatchEvent(new KeyboardEvent('keydown',{key:'Home',bubbles:true,cancelable:true}));
  const first=document.querySelector('[data-sound]');
  check('Home moves to first source',document.activeElement===first&&first.getAttribute('aria-checked')==='true');
  first.dispatchEvent(new KeyboardEvent('keydown',{key:'End',bubbles:true,cancelable:true}));
  check('End returns to silent source',document.activeElement===radio&&radio.getAttribute('aria-checked')==='true');
  const volume=$('volume');volume.value='17';volume.dispatchEvent(new Event('input'));
  check('Volume preference changes without starting playback',deepWork.state.settings.volume===17&&!deepWork.audio.playing);
  const keep=$('keep-sound');const previous=keep.checked;keep.click();
  check('Pause preference reflects its real toggle',keep.checked!==previous&&deepWork.state.settings.pauseSound===!keep.checked);
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
