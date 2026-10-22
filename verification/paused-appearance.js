const checks=[];
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
try {
  document.querySelector('[data-sound="silent"]').click();
  document.getElementById('start').click();
  document.getElementById('pause').click();await wait(350);
  const clock=getComputedStyle(document.getElementById('clock'));
  checks.push({name:'Paused clock remains opaque with an explicit state label',passed:(clock.opacity==='1'||document.getElementById('dial-object').dataset.available==='true')&&document.getElementById('dial-label').textContent==='en pausa · profundo'});
  return {passed:checks.every(c=>c.passed),checks,theme:matchMedia('(prefers-color-scheme:dark)').matches?'dark':'light'};
}catch(error){return {passed:false,checks,error:String(error)};}
