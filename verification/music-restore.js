const checks=[];const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw Error(name);}
try {
  await wait(300);
  const id=deepWork.state.settings.trackID;
  check('Imported track survives restart with its selection',id.startsWith('local:')&&deepWork.audio.tracks.some(t=>t.id===id)&&deepWork.audio.trackID===id);
  check('Restored session and music are paused',deepWork.state.active.phase==='paused'&&!deepWork.audio.playing);
  window.webkit.messageHandlers.verifyLifecycle.postMessage('notch:sound');await wait(1250);
  check('Notch plays the copied music after original is removed',deepWork.audio.playing&&deepWork.audio.trackID===id&&deepWork.audio.currentTime>0);
  window.webkit.messageHandlers.verifyLifecycle.postMessage('notch:sound');await wait(150);
  check('Native pause still works after restoring imported music',!deepWork.audio.playing&&deepWork.state.active.phase==='paused');
  return {passed:checks.every(c=>c.passed),checks,audio:deepWork.audio};
}catch(error){return {passed:false,checks,error:String(error),audio:deepWork.audio};}
