const checks=[];
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const $=id=>document.getElementById(id);
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw Error(name);}
async function until(condition){const deadline=Date.now()+5000;while(!condition()&&Date.now()<deadline)await wait(50);}
function notch(command){window.webkit.messageHandlers.verifyLifecycle.postMessage('notch:'+command);}
try {
  await until(()=>deepWork.audio.tracks?.length>=2);
  check('Two real music recordings are available offline',deepWork.audio.tracks.length>=2&&deepWork.audio.tracks.every(t=>t.title&&t.license));
  $('volume').value='0';$('volume').dispatchEvent(new Event('input'));
  document.querySelector('[data-sound="music"]').click();await wait(100);
  check('Music selection alone does not autoplay',!deepWork.audio.playing&&!$('music-library').hidden);
  $('objective').value='Escribir con música sin YouTube';$('start').click();
  await until(()=>deepWork.audio.playing);await wait(1300);
  const first=deepWork.audio.trackID, before=deepWork.audio.currentTime;
  check('Music starts through native player at zero gain',deepWork.audio.engine==='native'&&deepWork.audio.playing&&deepWork.audio.volume===0&&before>0);
  notch('sound');await until(()=>!deepWork.audio.playing);const paused=deepWork.audio.currentTime;
  await wait(1200);
  check('Native notch pauses music and preserves position',!deepWork.audio.playing&&Math.abs(deepWork.audio.currentTime-paused)<.05&&deepWork.state.active.phase==='running');
  check('Paused music control describes resume',$('sound-toggle').getAttribute('aria-label')==='Reproducir sonido');
  notch('sound');await until(()=>deepWork.audio.playing);await wait(1200);
  check('Native notch resumes music without rewinding',deepWork.audio.currentTime>paused+.1&&deepWork.state.active.phase==='running');
  notch('next');await until(()=>deepWork.audio.trackID!==first);
  check('Native notch switches track without stopping work',deepWork.audio.trackID!==first&&deepWork.audio.playing&&deepWork.state.active.phase==='running');
  notch('previous');await until(()=>deepWork.audio.trackID===first);
  check('Previous track returns to selected recording',deepWork.audio.trackID===first&&deepWork.audio.playing);
  notch('sound');await until(()=>!deepWork.audio.playing);
  notch('volume:7');await until(()=>Math.abs(deepWork.audio.volume-.07)<.001);
  check('Notch volume reaches native player',Math.abs(deepWork.audio.volume-.07)<.001&&deepWork.state.settings.volume===7);
  const silenceAtSeven={...deepWork.audio};
  check('Logical volume seven keeps native output gain zero',silenceAtSeven.outputMuted===true&&silenceAtSeven.outputGain===0&&Math.abs(silenceAtSeven.volume-.07)<.001);
  notch('volume:0');await wait(100);
  notch('toggle');await until(()=>deepWork.state.active.phase==='paused'&&!deepWork.audio.playing);
  const sessionTime=deepWork.elapsed();notch('sound');await until(()=>deepWork.audio.playing);await wait(1200);
  check('Sound can play while timer remains paused',deepWork.audio.playing&&deepWork.elapsed()===sessionTime);
  notch('sound');await until(()=>!deepWork.audio.playing);
  const second=deepWork.audio.tracks.find(t=>t.id!==first).id;
  notch('music-track:'+second);await until(()=>deepWork.audio.trackID===second);
  check('Choosing a track while paused preserves silence',!deepWork.audio.playing&&deepWork.state.settings.trackID===second);
  notch('sound:white');await wait(100);notch('sound');await until(()=>deepWork.audio.playing);
  check('Notch changes from music to generated noise',deepWork.state.settings.sound==='white'&&deepWork.audio.playing);
  // Paired rapid taps must not queue two starts while waiting for native confirmation.
  deepWork.command('sound');deepWork.command('sound');await wait(200);
  check('Rapid sound toggles settle in the expected state',deepWork.audio.playing);
  deepWork.command('sound');await wait(150);
  window.webkit.messageHandlers.verifyLifecycle.postMessage({action:'importAudio',paths:[verificationDirectory+'/personal.wav',verificationDirectory+'/invalid.mp3']});
  await until(()=>deepWork.audio.tracks.length>=3&&deepWork.state.settings.sound==='music'&&deepWork.state.settings.trackID.startsWith('local:')&&deepWork.audio.trackID===deepWork.state.settings.trackID);
  check('Import copies a playable file and rejects an invalid file',deepWork.audio.tracks.length===3&&deepWork.state.settings.sound==='music'&&deepWork.state.settings.trackID.startsWith('local:'));
  check('Import during paused session does not autoplay',!deepWork.audio.playing);
  $('sound-menu').open=true;window.webkit.messageHandlers.verifyLifecycle.postMessage('compact');await wait(200);
  check('Music panel fits compact viewport',document.documentElement.scrollWidth<=innerWidth&&document.querySelector('.sound-panel').getBoundingClientRect().top>=0);
  deepWork.checkpoint();await wait(100);
  return {passed:checks.every(c=>c.passed),checks,audio:deepWork.audio,silenceAtSeven};
}catch(error){return {passed:false,checks,error:String(error),audio:deepWork.audio};}
