const checks=[],wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,test){checks.push({name,passed:!!test});if(!test)throw Error(name);}
try{
 const index=deepWork.state.settings.youtubeIndex,time=deepWork.state.settings.youtubeTime;
 check('Saved index and second survive process restart',index>=0&&time>=42);
 deepWork.command('sound');
 const end=Date.now()+6000;while(!deepWork.audio.playing&&Date.now()<end)await wait(100);
 check('Restart resumes saved playlist position',deepWork.audio.playing&&deepWork.audio.playlistIndex===index&&deepWork.audio.currentTime>=time-.3);
 window.nativePause('close');await wait(700);
 return {passed:true,checks,audio:deepWork.audio};
}catch(e){return {passed:false,checks,error:String(e)};}
