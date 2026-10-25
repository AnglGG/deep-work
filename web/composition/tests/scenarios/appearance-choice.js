const checks=[], $=id=>document.getElementById(id), wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
const dark=()=>matchMedia('(prefers-color-scheme:dark)').matches;
async function choose(value,expected){
  $('appearance-choice').value=value;
  $('appearance-choice').dispatchEvent(new Event('change',{bubbles:true}));
  const deadline=Date.now()+3000;
  while(dark()!==expected&&Date.now()<deadline)await wait(25);
  check(`${value} applies to native window and WebKit`,dark()===expected&&getComputedStyle(document.documentElement).getPropertyValue('--bg').trim()===(expected?'#111':'#fafafa'));
  check(`${value} updates the saved preference`,deepWork.state.settings.appearance===value);
}
try{
  const systemDark=dark();
  check('System is the existing default', $('appearance-choice').value==='system');
  check('Appearance has an accessible label',Boolean(document.querySelector('label[for=appearance-choice]')));
  const dial=$('dial').getBoundingClientRect();
  await choose('dark',true);await choose('light',false);await choose('system',systemDark);
  check('Changing appearance preserves the approved geometry',Math.abs($('dial').getBoundingClientRect().y-dial.y)<.5&&Math.abs($('dial').getBoundingClientRect().width-dial.width)<.5);
  document.querySelector('[data-sound="silent"]').click();$('start').click();
  const id=deepWork.state.active.id;
  await choose('dark',true);
  check('Appearance change keeps the session running',deepWork.state.active.id===id&&deepWork.state.active.phase==='running');
  $('pause').click();await choose('light',false);
  check('Appearance change keeps the session paused',deepWork.state.active.id===id&&deepWork.state.active.phase==='paused');
  $('finish').click();await wait(200);
  window.webkit.messageHandlers.verifyLifecycle.postMessage('compact');await wait(120);
  $('app-menu').open=true;
  const select=$('appearance-choice'),nav=$('progress-tab');
  select.focus();select.dispatchEvent(new FocusEvent('focusin',{bubbles:true}));
  check('Selector stays keyboard focusable and fits in compact header',document.activeElement===select&&select.getBoundingClientRect().right<=innerWidth&&select.getBoundingClientRect().left>=0&&document.documentElement.scrollWidth<=innerWidth);
  await wait(250);
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
