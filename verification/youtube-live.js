// Network opt-in only: --youtube-live-test. Never loaded by verify.sh.
const checks=[],sessions=[],wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:!!value});if(!value)throw Error(name);}
async function until(test){const timeout=Date.now()+65000;while(!test()&&Date.now()<timeout)await wait(200);if(!test())throw Error('Timeout '+JSON.stringify(deepWork.audio));}
try{
 const volume=document.getElementById('volume');volume.value='0';volume.dispatchEvent(new Event('input'));
 document.querySelector('[data-sound="youtube"]').click();
 for(let i=0;i<2;i++){
  document.getElementById('session-form').requestSubmit();
  await until(()=>deepWork.audio.playing&&(i===0||deepWork.audio.videoID!==sessions[0].videoID));
  check('Session '+(i+1)+' reaches playing at zero',deepWork.audio.playing&&deepWork.audio.currentTime<3);
  check('Session '+(i+1)+' zero volume without muting',deepWork.audio.volume===0&&deepWork.audio.muted===false);
  const begin=Date.now(),start=deepWork.audio.currentTime,videoID=deepWork.audio.videoID,samples=[];
  while(Date.now()-begin<20000){samples.push({elapsed:(Date.now()-begin)/1000,...deepWork.audio});await wait(1000);}
  const withinTwenty=samples.filter(s=>s.elapsed<=20).at(-1),end=deepWork.audio.currentTime;
  sessions.push({videoID,startTime:start,endTime:end,advance:end-start,wallSeconds:(Date.now()-begin)/1000,withinTwenty,samples});
  check('Session '+(i+1)+' advances ten seconds within twenty',withinTwenty&&withinTwenty.currentTime-start>=10);
  check('Session '+(i+1)+' stays on chosen video while hidden',deepWork.audio.playing&&deepWork.audio.visibility==='hidden'&&deepWork.audio.videoID===videoID);
  deepWork.command('finish');await until(()=>!deepWork.audio.playing);
  document.querySelector('#review-form button[value="3"]').click();
 }
 check('Two new sessions start on different video IDs',sessions[0].videoID!==sessions[1].videoID);
 window.nativePause('close');await wait(700);return {passed:true,checks,sessions,audio:deepWork.audio};
}catch(e){window.nativePause('close');await wait(700);return {passed:false,checks,sessions,error:String(e),audio:deepWork.audio};}
