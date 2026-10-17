const {test} = require('node:test');
const assert = require('node:assert/strict');
const {characterize} = require('./legacy.cjs');
function soundContext() {
  const legacy=characterize(['chooseSound','audioStatus','isPlaying']);
  const calls=[];
  Object.assign(legacy,{SOUND_NAMES:{white:'White',pink:'Pink',music:'Music',silent:'Silent'},nativeAudio:true,pendingPlayback:null,nativePlayback:{playing:false},audioRequest:5,playAfterConnect:false,$:()=>({}),requestAudio:(action)=>calls.push(action),persist(){},render(){},renderSoundControl(){},renderMusic(){},renderYouTube(){},renderClock(){},stopSound:()=>calls.push('stop'),playSound:()=>calls.push('play')});
  legacy.state.settings.sound='white';
  return {legacy,calls};
}
test('sound selection ignores unknown/current values and restarts only playing or running sessions', () => {
  const {legacy,calls}=soundContext();
  legacy.chooseSound('missing');legacy.chooseSound('white');assert.deepEqual(calls,[]);
  legacy.chooseSound('pink');assert.deepEqual(calls,['stop','status']);
  calls.length=0;legacy.state.active={phase:'running',audioPaused:true};legacy.state.settings.trackID='track';
  legacy.chooseSound('music');assert.deepEqual(calls,['stop','status','select','play']);
  assert.equal(legacy.state.active.audioPaused,false);
  // rareza registrada: TECH-DEBT WEB-02, el mapa admite propiedades heredadas.
  legacy.chooseSound('toString');assert.equal(legacy.state.settings.sound,'toString');
});
test('stale audio replies are ignored; unsolicited replies and YouTube resume data are accepted', () => {
  const {legacy}=soundContext();
  legacy.audioStatus({requestId:4,playing:true});assert.equal(legacy.nativePlayback.playing,false);
  legacy.audioStatus({requestId:0,playing:true});assert.equal(legacy.isPlaying(),true);
  legacy.pendingPlayback=false;assert.equal(legacy.isPlaying(),false);
  legacy.audioStatus({engine:'youtube',playlistIndex:3,resumeTime:42,shuffle:{bag:['one']}});
  assert.equal(legacy.state.settings.youtubeIndex,3);
  assert.equal(legacy.state.settings.youtubeTime,42);
  assert.equal(legacy.state.settings.youtubeShuffle.bag[0],'one');
});
