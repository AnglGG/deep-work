const checks=[],wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:!!value});if(!value)throw Error(name);}
try {
 check('Custom playlist and ordered mode survive process restart',deepWork.state.settings.youtubeURL==='https://www.youtube.com/playlist?list=PL1234567890'&&deepWork.state.settings.youtubeShuffleEnabled===false);
 check('Library and renamed video survive process restart',deepWork.state.settings.youtubeLibrary.some(item=>item.id==='video:dQw4w9WgXcQ'&&item.title==='Mi canción'));
 deepWork.command('sound');const end=Date.now()+6000;while(!deepWork.audio.playing&&Date.now()<end)await wait(50);
 check('Restored native player uses the saved custom playlist and mode',deepWork.audio.playing&&deepWork.audio.playlistURL===deepWork.state.settings.youtubeURL&&deepWork.audio.youtubeShuffleEnabled===false);
 window.nativePause('close');return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
