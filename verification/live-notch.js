const checks=[];
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw new Error(name);}
try {
  state.settings.volume=0;
  document.getElementById('objective').value='Comprobación del notch en pantalla completa';
  document.getElementById('start').click();
  const end=Date.now()+55000;
  let sawPaused=false,sawResume=false,sawSoundOff=false,sawDistraction=false;
  while(Date.now()<end){
    sawPaused ||= state.active?.phase==='paused';
    sawResume ||= sawPaused&&state.active?.phase==='running';
    sawSoundOff ||= sawResume&&state.active?.audioPaused===true;
    sawDistraction ||= (state.active?.interruptions||0)>0;
    if(state.active?.phase==='review')break;
    await wait(100);
  }
  check('Native pause button reaches session state',sawPaused);
  check('Native continue button resumes session',sawResume);
  check('Native distraction button increments count',sawDistraction);
  check('Native sound button pauses only audio',sawSoundOff);
  check('Native finish button opens review',state.active?.phase==='review'&&document.getElementById('review').open);
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
