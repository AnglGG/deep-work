const checks=[],wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:!!value});if(!value)throw Error(name);}
async function until(test){const end=Date.now()+7000;while(!test()&&Date.now()<end)await wait(50);if(!test())throw Error('Timeout '+JSON.stringify(deepWork.audio));}
try{
 const expected=deepWork.state.settings.shuffleExpected,time=deepWork.state.settings.shuffleTime;
 check('Persisted permutation, cursor and history survive process restart',['bag','cursor','history','currentID','lastPlayedID','sessionID'].every(key=>JSON.stringify(deepWork.state.settings.youtubeShuffle[key])===JSON.stringify(expected[key])));
 deepWork.command('toggle');await until(()=>deepWork.audio.playing);
 check('Active session restores exact video and second after restart',deepWork.audio.videoID===expected.currentID&&deepWork.audio.currentTime>=time-.3&&deepWork.audio.shuffle.cursor===expected.cursor);
 const next=expected.bag[expected.cursor];deepWork.command('next');await until(()=>deepWork.audio.playing&&deepWork.audio.videoID===next);
 check('Next after restart uses persisted remaining order',true);
 window.nativePause('close');await wait(700);return {passed:true,checks,audio:deepWork.audio};
}catch(e){window.nativePause('close');return {passed:false,checks,error:String(e),audio:deepWork.audio};}
