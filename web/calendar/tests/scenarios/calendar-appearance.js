const checks=[],$=id=>document.getElementById(id),wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
try{
  window.webkit.messageHandlers.verifyLifecycle.postMessage(verificationDirectory.includes('compact')?'compact':'normal');
  await wait(150);{const target=$('progress-tab');if(target.hidden)$('session-tab').click();target.click();}$('history-options').querySelector('summary').click();await wait(80);$('calendar-enabled').click();await wait(200);
  $('calendar-enabled').scrollIntoView({block:'center'});
  check('Requested content size',innerWidth===(verificationDirectory.includes('compact')?420:560)&&innerHeight===(verificationDirectory.includes('compact')?520:660));
  check('No horizontal overflow',document.documentElement.scrollWidth<=innerWidth&&$('progress-view').scrollWidth<=$('progress-view').clientWidth);
  check('Toggle and label fit',$('calendar-enabled').getBoundingClientRect().right<=innerWidth);
  check('Calendar selector fits',$('calendar-choice').getBoundingClientRect().right<=innerWidth);
  check('Selector is usable',!$('calendar-choice').disabled&&$('calendar-choice').options.length===2);
  check('Control is labelled',$('calendar-enabled').labels[0].textContent==='Guardar en Calendario');
  const select=getComputedStyle($('calendar-choice')),radius=getComputedStyle(document.documentElement).getPropertyValue('--control-radius').trim();
  check('Selectors share radius without permanent borders',select.borderRadius===radius&&select.borderTopWidth==='0px');
  check('Calendar has a surface and visible chevron',select.backgroundColor!=='rgba(0, 0, 0, 0)'&&select.backgroundImage!=='none');
  $('calendar-choice').focus();
  check('Calendar accepts page focus',document.activeElement===$('calendar-choice'));
  // Hidden WKWebView keeps activeElement but suppresses focus pseudo-classes.
  // Exercise the shipping focus rule without activating a native window.
  const sheet=new CSSStyleSheet();sheet.replaceSync(verificationStylesheet.replaceAll(':focus-visible','[data-verification-focus]'));
  document.adoptedStyleSheets=[sheet];$('calendar-choice').dataset.verificationFocus='true';
  const focused=getComputedStyle($('calendar-choice'));
  check('Shipping focus rule draws an outline (hidden-window emulation)',focused.outlineStyle==='solid'&&parseFloat(focused.outlineWidth)>=1&&parseFloat(focused.outlineOffset)<0);
  $('calendar-tab').click();$('schedule-calendars').open=true;await wait(100);
  $('app-menu').open=true;
  const menu=$('app-menu').querySelector('.app-menu-panel'), visible=$('calendar-visible-choices');
  check('Visible calendars are labelled native controls',visible.querySelectorAll('input[type="checkbox"]').length===2&&[...visible.querySelectorAll('input')].every(input=>input.labels.length===1));
  check('Calendar menu fits the viewport',menu.getBoundingClientRect().left>=0&&menu.getBoundingClientRect().right<=innerWidth&&menu.scrollWidth<=menu.clientWidth);
  check('Sync state is discreet and available',$('calendar-sync-status').textContent.includes('Actualizado hace')&&$('calendar-sync-status').getAttribute('role')==='status');
  delete $('calendar-choice').dataset.verificationFocus;
  visible.querySelector('input').focus();
  visible.querySelector('input').dataset.verificationFocus='true';
  check('Visible calendars support keyboard focus',document.activeElement===visible.querySelector('input'));
  check('Shipping focus rule outlines visible-calendar controls',getComputedStyle(visible.querySelector('input')).outlineStyle==='solid');
  return {passed:true,checks,size:[innerWidth,innerHeight],theme:matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light'};
}catch(error){return {passed:false,checks,error:String(error)};}
