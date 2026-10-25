const checks=[];
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
try{
  check('Explicit light choice survives process restart',deepWork.state.settings.appearance==='light'&&document.getElementById('appearance-choice').value==='light');
  check('Saved appearance restores the native window independently of system',!matchMedia('(prefers-color-scheme:dark)').matches&&getComputedStyle(document.documentElement).getPropertyValue('--bg').trim()==='#fafafa');
  check('Appearance preference does not lose history',deepWork.state.sessions.length===1&&!deepWork.state.active);
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
