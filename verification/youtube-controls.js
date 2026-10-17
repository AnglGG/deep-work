const checks=[], $=id=>document.getElementById(id), wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:!!value});if(!value)throw Error(name);}
async function until(test,ms=8000){const deadline=Date.now()+ms;while(!test()&&Date.now()<deadline)await wait(40);if(!test())throw Error('Timeout '+JSON.stringify(deepWork.audio));}
function key(node,key){node.dispatchEvent(new KeyboardEvent('keydown',{key,bubbles:true}));}
function change(url){$('youtube-change').click();$('youtube-url').value=url;key($('youtube-url'),'Enter');}
try {
 $('volume').value='0';$('volume').dispatchEvent(new Event('input'));
 document.querySelector('[data-sound=youtube]').click();await until(()=>deepWork.audio.engine==='youtube');
 $('sound-toggle').click();await until(()=>deepWork.audio.playing);
 $('sound-menu').open=true;
 check('Player supplies current track and no fabricated playlist name',$('youtube-track').textContent.startsWith('Banda sonora')&&$('youtube-list-name').textContent==='Lista de YouTube');
 const original=deepWork.state.settings.youtubeURL;
 check('Default action absent for default playlist',$('youtube-default').hidden);
 $('youtube-change').click();
 $('youtube-url').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',metaKey:true,bubbles:true}));
 await until(()=>$('youtube-editor').hidden);
 check('Same-list save closes without starting a work session',!deepWork.state.active&&document.activeElement===$('youtube-change'));

 change('https://evil.example/playlist?list=PL1234567890');
 check('Link editor receives page focus',document.activeElement===$('youtube-url'));
 check('Invalid URL has inline error and preserves playback',$('youtube-url').getAttribute('aria-invalid')==='true'&&deepWork.audio.playing&&deepWork.state.settings.youtubeURL===original);
 key($('youtube-url'),'Escape');
 check('Escape cancels and returns focus',$('youtube-editor').hidden&&document.activeElement===$('youtube-change'));
 const current=deepWork.audio.videoID, time=deepWork.audio.currentTime;
 $('youtube-shuffle').checked=false;$('youtube-shuffle').dispatchEvent(new Event('change'));await wait(100);
 check('Disabling shuffle is persistent and leaves song playing',deepWork.state.settings.youtubeShuffleEnabled===false&&deepWork.audio.videoID===current&&deepWork.audio.currentTime>=time&&deepWork.audio.playing);
 const index=deepWork.audio.playlistIndex;$('youtube-next').click();await until(()=>deepWork.audio.playing&&deepWork.audio.playlistIndex!==index);
 check('Ordered next follows original playlist index',deepWork.audio.playlistIndex===(index+1)%91);
 $('youtube-previous').click();await until(()=>deepWork.audio.playing&&deepWork.audio.playlistIndex===index);
 check('Ordered previous follows original playlist index',true);
 for(const id of ['PLprivate0000','PLempty00000','PLoffline000']) {
   const video=deepWork.audio.videoID, start=deepWork.audio.currentTime;
   change('https://youtube.com/playlist?list='+id);
   await until(()=>deepWork.audio.playlistLoading);
   check(id+' loading preserves the old player',deepWork.audio.playing&&deepWork.audio.videoID===video&&deepWork.state.settings.youtubeURL===original);
   await until(()=>!deepWork.audio.playlistLoading&&deepWork.audio.playlistError);
   check(id+' failure stays inline and preserves original song and URL',!$('youtube-editor').hidden&&!$('youtube-feedback').hidden&&deepWork.audio.playing&&deepWork.audio.videoID===video&&deepWork.audio.currentTime>start&&deepWork.state.settings.youtubeURL===original);
   key($('youtube-cancel'),'Escape');
 }
 change('https://youtube.com/playlist?list=PLoffline000');await until(()=>deepWork.audio.playlistLoading);
 key($('youtube-cancel'),'Escape');await until(()=>!deepWork.audio.playlistLoading);await wait(600);
 check('Cancelling an in-flight load preserves source and focus',deepWork.state.settings.youtubeURL===original&&deepWork.audio.playing&&document.activeElement===$('youtube-change'));
 change('https://youtu.be/video?list=PL1234567890&si=tracking');
 await until(()=>deepWork.state.settings.youtubeURL.endsWith('PL1234567890')&&!deepWork.audio.playlistLoading);
 check('Successful playable list commits a canonical URL',deepWork.audio.playing&&deepWork.state.settings.youtubeURL==='https://www.youtube.com/playlist?list=PL1234567890');
 check('Save returns focus and exposes default recovery',$('youtube-editor').hidden&&document.activeElement===$('youtube-change')&&!$('youtube-default').hidden);
 $('youtube-default').click();await until(()=>deepWork.state.settings.youtubeURL===original&&!deepWork.audio.playlistLoading);
 check('Default recovery commits only after loading',$('youtube-default').hidden&&deepWork.audio.playing);
 $('sound-toggle').click();await until(()=>!deepWork.audio.playing);
 change('https://youtube.com/watch?v=video&list=PL1234567890&si=x');
 await until(()=>deepWork.state.settings.youtubeURL.endsWith('PL1234567890')&&!deepWork.audio.playlistLoading);
 check('Changing a paused list stays paused',!deepWork.audio.playing);
 deepWork.checkpoint();await wait(200);return {passed:true,checks};
}catch(error){window.nativePause('close');return {passed:false,checks,error:String(error),audio:deepWork.audio};}
