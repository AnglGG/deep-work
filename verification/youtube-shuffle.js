const checks=[],wait=ms=>new Promise(r=>setTimeout(r,ms)),$=id=>document.getElementById(id);
const command=c=>deepWork.command(c);
const inject=s=>window.webkit.messageHandlers.verifyLifecycle.postMessage({youtubeStub:s});
async function until(test,ms=6000){const end=Date.now()+ms;while(!test()&&Date.now()<end)await wait(30);if(!test())throw Error('Timeout '+JSON.stringify(deepWork.audio));}
function check(name,value){checks.push({name,passed:!!value});if(!value)throw Error(name);}
async function next(){const old=deepWork.audio.videoID;command('next');await until(()=>deepWork.audio.playing&&deepWork.audio.videoID!==old);return deepWork.audio.videoID;}
async function finish(){command('finish');await until(()=>!$('start').hidden&&Boolean($('undo')));}
try{
 $('volume').value='0';$('volume').dispatchEvent(new Event('input'));
 document.querySelector('[data-sound="youtube"]').click();$('session-form').requestSubmit();
 await until(()=>deepWork.audio.playing);
 const first=deepWork.audio.videoID,seen=[first];
 check('First session starts from second zero',deepWork.audio.currentTime<1.5);
 // Preserve the randomly selected first ID in the representative integration bag.
 const representative=[first,...Array.from({length:91},(_,i)=>'stubvideo'+String(i).padStart(2,'0')).filter(id=>id!==first).slice(0,4)];
 inject('player.playlist='+JSON.stringify(representative)+';player.loadingDelay=0');
 // Full 91-ID permutations run against YouTubeQueue in native-policy.
 await until(()=>deepWork.audio.shuffle.bag.length===5);
 command('previous');await until(()=>deepWork.audio.playing&&deepWork.audio.currentTime<1);
 check('Previous without session history restarts current',deepWork.audio.videoID===first);
 await finish();$('session-form').requestSubmit();await until(()=>deepWork.audio.playing&&deepWork.audio.videoID!==first);
 seen.push(deepWork.audio.videoID);
 check('New session starts a different video at zero',deepWork.audio.currentTime<1.5);
 for(let i=2;i<5;i++)seen.push(await next());
 check('Native bridge consumes each of five playlist IDs once',new Set(seen).size===5&&deepWork.audio.shuffle.cursor===5);
 const last=seen.at(-1),cycle2=[await next()];
 check('Refill never starts with the last played video',cycle2[0]!==last&&deepWork.audio.shuffle.cursor===1);
 for(let i=1;i<5;i++)cycle2.push(await next());
 check('Native bridge refills a complete five-ID bag',new Set(cycle2).size===5&&seen.every(id=>cycle2.includes(id)));
 const previous=deepWork.audio.videoID,newID=await next();command('previous');await until(()=>deepWork.audio.playing&&deepWork.audio.videoID===previous);
 check('Previous returns to actual session history',deepWork.audio.videoID===previous&&newID!==previous);
 const cursor=deepWork.audio.shuffle.cursor;
 inject('player.seekTo(42,true)');await until(()=>deepWork.audio.currentTime>=42);
 command('toggle');await until(()=>!deepWork.audio.playing);await wait(600);
 const paused=deepWork.audio.currentTime,id=deepWork.audio.videoID;
 await wait(700);check('Pause freezes current video and second',deepWork.audio.videoID===id&&Math.abs(deepWork.audio.currentTime-paused)<.2);
 command('toggle');await until(()=>deepWork.audio.playing);
 check('Resume keeps video, second and bag cursor',deepWork.audio.videoID===id&&deepWork.audio.currentTime>=paused-.2&&deepWork.audio.shuffle.cursor===cursor);
 inject('player.end()');await until(()=>deepWork.audio.playing&&deepWork.audio.videoID!==id);
 check('Ended event advances through bag',true);
 for(const code of [100,101,150,2,5]){const before=deepWork.audio.videoID;inject('player.fail('+code+')');await until(()=>deepWork.audio.playing&&deepWork.audio.videoID!==before);check('Error '+code+' advances through bag',true);}
 await finish();command('sound');await until(()=>deepWork.audio.playing);
 const preview=deepWork.audio.videoID;
 $('session-form').requestSubmit();await until(()=>deepWork.audio.playing&&deepWork.audio.videoID!==preview);
 check('New session differs from last preview',deepWork.audio.currentTime<1.5);
 const before=deepWork.audio.shuffle,removed=before.bag.at(-1),newPlaylist=before.bag.filter(x=>x!==removed).reverse().concat('new-video');
 inject('player.playlist='+JSON.stringify(newPlaylist));await wait(800);
 const after=deepWork.audio.shuffle;
 check('Playlist change preserves surviving permutation order',JSON.stringify(after.bag.filter(x=>x!=='new-video'))===JSON.stringify(before.bag.filter(x=>x!==removed)));
 check('Playlist change removes old IDs and adds new IDs once',!after.bag.includes(removed)&&after.bag.filter(x=>x==='new-video').length===1);
 // Force the edge where Previous revisits the sole remaining ID from the prior cycle.
 inject('player.playlist=["stubvideo00","stubvideo01"]');
 await until(()=>deepWork.audio.playing&&deepWork.audio.shuffle.bag.length===2);
 if(deepWork.audio.shuffle.cursor!==1)await next();
 await next();await next();
 const smallFirst=deepWork.audio.videoID;
 command('previous');await until(()=>deepWork.audio.playing&&deepWork.audio.videoID!==smallFirst);
 const revisited=deepWork.audio.videoID;
 await finish();$('session-form').requestSubmit();await until(()=>deepWork.audio.playing&&deepWork.audio.videoID!==revisited);
 check('Session avoids sole remaining ID revisited through history',deepWork.audio.currentTime<1.5);
 // Restore canonical list for the next process, which uses a fresh stub.
 inject('player.playlist='+JSON.stringify(Array.from({length:91},(_,i)=>'stubvideo'+String(i).padStart(2,'0'))));await wait(800);
 inject('player.seekTo(42,true)');await until(()=>deepWork.audio.currentTime>=42);
 command('toggle');await until(()=>!deepWork.audio.playing);await wait(700);
 deepWork.state.settings.shuffleExpected=structuredClone(deepWork.audio.shuffle);
 deepWork.state.settings.shuffleTime=deepWork.audio.currentTime;
 deepWork.checkpoint();await wait(200);
 return {passed:true,checks,seen,cycle2,audio:deepWork.audio};
}catch(e){window.nativePause('close');return {passed:false,checks,error:String(e),audio:deepWork.audio};}
