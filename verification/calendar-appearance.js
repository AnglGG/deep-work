const checks=[],$=id=>document.getElementById(id),wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
try{
  window.webkit.messageHandlers.verifyLifecycle.postMessage(verificationDirectory.includes('compact')?'compact':'normal');
  await wait(150);$('progress-tab').click();$('calendar-enabled').click();await wait(200);
  $('calendar-enabled').scrollIntoView({block:'center'});
  check('Requested content size',innerWidth===(verificationDirectory.includes('compact')?420:560)&&innerHeight===(verificationDirectory.includes('compact')?520:660));
  check('No horizontal overflow',document.documentElement.scrollWidth<=innerWidth&&$('progress-view').scrollWidth<=$('progress-view').clientWidth);
  check('Toggle and label fit',$('calendar-enabled').getBoundingClientRect().right<=innerWidth);
  check('Calendar selector fits',$('calendar-choice').getBoundingClientRect().right<=innerWidth);
  check('Selector is usable',!$('calendar-choice').disabled&&$('calendar-choice').options.length===2);
  check('Control is labelled',$('calendar-enabled').labels[0].textContent==='Guardar en Calendario');
  return {passed:true,checks,size:[innerWidth,innerHeight],theme:matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light'};
}catch(error){return {passed:false,checks,error:String(error)};}
