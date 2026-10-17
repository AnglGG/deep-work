const checks=[];
function check(name,condition,details){checks.push({name,passed:Boolean(condition),...(details===undefined?{}:{details})});if(!condition)throw new Error(name);}
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const $=id=>document.getElementById(id);
try {
  // Set the gain before starting the session or invoking playSound through a UI control.
  state.settings.volume=0;$('volume').value='0';$('volume').dispatchEvent(new Event('input'));
  $('objective').value='Medición de ruido sin salida audible';$('start').click();
  const gainDeadline=Date.now()+4000;
  while(deepWork.audio.volume!==0&&Date.now()<gainDeadline)await wait(50);
  check('Session starts with zero gain',state.active?.phase==='running'&&deepWork.audio.volume===0);

  const metrics={};
  if(nativeAudio){
    for(const type of ['white','pink','brown']){
      document.querySelector(`[data-sound="${type}"]`).click();await wait(1250);
      const before=deepWork.audio.currentTime;await wait(1250);
      const info=deepWork.audio;metrics[type]=info;
      check(`${type}: native player runs with zero gain`,info.engine==='native'&&info.playing&&info.volume===0);
      check(`${type}: real playback position advances`,info.currentTime>before);
      check(`${type}: production loop lasts ten seconds`,Math.abs(info.duration-10)<.01&&info.numberOfLoops===-1);
    }
  }else{
  for(const type of ['white','pink','brown']){
    document.querySelector(`[data-sound="${type}"]`).click();
    await wait(100);
    const buffer=source?.buffer;
    check(`${type}: production source is looping and running`,Boolean(source&&source.loop&&audioContext?.state==='running'),{loop:source?.loop,context:audioContext?.state});
    const data=buffer.getChannelData(0),n=data.length,rate=buffer.sampleRate;
    let squares=0,diffSquares=0,nonFinite=0,peak=0,identical=true;
    for(let i=0;i<n;i++){
      const v=data[i];if(!Number.isFinite(v)){nonFinite++;continue;}
      squares+=v*v;peak=Math.max(peak,Math.abs(v));
      if(i){const d=v-data[i-1];diffSquares+=d*d;}
      if(i&&v!==data[0])identical=false;
    }
    const rms=Math.sqrt(squares/n),differenceRatio=(diffSquares/(n-1))/(rms*rms),seam=Math.abs(data[0]-data[n-1]);
    const internalDiffRms=Math.sqrt(diffSquares/(n-1));
    const item={sampleRate:rate,samples:n,durationSeconds:n/rate,rms,peak,nonFinite,clipped:peak>=1,differenceRatio,seamJump:seam,seamToDifferenceRms:seam/(internalDiffRms||1),identical};
    metrics[type]=item;
    check(`${type}: finite ten-second signal`,nonFinite===0&&Math.abs(item.durationSeconds-10)<1/rate,{durationSeconds:item.durationSeconds,nonFinite});
    check(`${type}: target RMS near 0.18`,Math.abs(rms-.18)<.002,{rms});
    check(`${type}: no clipping`,peak<1,{peak});
    check(`${type}: samples are not identical`,!identical);
    check(`${type}: loop seam is reasonably continuous`,item.seamToDifferenceRms<5,{seamJump:seam,seamToDifferenceRms:item.seamToDifferenceRms});
  }
  check('Difference energy follows brown < pink < white',metrics.brown.differenceRatio<metrics.pink.differenceRatio&&metrics.pink.differenceRatio<metrics.white.differenceRatio,{brown:metrics.brown.differenceRatio,pink:metrics.pink.differenceRatio,white:metrics.white.differenceRatio});

  }
  const before=deepWork.elapsed();$('sound-toggle').click();await wait(1150);
  check('Mute stops sound while session continues',!deepWork.audio.playing&&state.active?.phase==='running'&&deepWork.elapsed()-before>=1000,{sourcePlaying:Boolean(source),phase:state.active?.phase,elapsedDelta:deepWork.elapsed()-before});
  check('Muted audio context is suspended',deepWork.audio.state==='suspended',{context:deepWork.audio.state});
  return {passed:checks.every(c=>c.passed),checks,metrics,volumeSetting:state.settings.volume,sessionPhase:state.active?.phase};
}catch(error){return {passed:false,checks,error:String(error),metrics:typeof metrics==='undefined'?{}:metrics,volumeSetting:state?.settings?.volume,sessionPhase:state?.active?.phase};}
