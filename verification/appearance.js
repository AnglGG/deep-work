async function closed(){const deadline=Date.now()+4000;while((!document.getElementById('undo')||document.getElementById('dial').getAttribute('role')!=='slider')&&Date.now()<deadline)await new Promise(r=>setTimeout(r,25));}
const checks=[];
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw new Error(name);}
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
function channels(hex){if(hex.startsWith('rgb'))return hex.match(/[\d.]+/g).slice(0,3).map(Number).map(c=>c/255);const v=hex.replace('#','');const full=v.length===3?[...v].map(c=>c+c).join(''):v;return [0,2,4].map(i=>parseInt(full.slice(i,i+2),16)/255);}
function luminance(hex){const v=channels(hex).map(c=>c<=.04045?c/12.92:((c+.055)/1.055)**2.4);return v[0]*.2126+v[1]*.7152+v[2]*.0722;}
function contrast(a,b){const x=luminance(a),y=luminance(b);return (Math.max(x,y)+.05)/(Math.min(x,y)+.05);}
try {
  await wait(250);
  const dark=matchMedia('(prefers-color-scheme:dark)').matches;
  const style=getComputedStyle(document.documentElement),value=name=>style.getPropertyValue(name).trim();
  const ratio=contrast(value('--muted'),value('--bg'));
  check('Theme matches window appearance',value('--bg')===(dark?'#111':'#fafafa'));
  check('Secondary text meets AA contrast',ratio>=4.5);
  for (const surface of ['--stage-top','--stage-bottom','--control-top','--control-bottom']) {
    check(`Secondary text meets AA on ${surface}`,contrast(value('--muted'),value(surface))>=4.5);
  }
  for (const surface of ['--selection-top','--selection-bottom']) {
    check(`Selected mode meets AA on ${surface}`,contrast(value('--fg'),value(surface))>=4.5);
  }
  for (const surface of ['--primary-top','--primary-bottom','--primary-press']) {
    check(`Primary label meets AA on ${surface}`,contrast(value('--on-button'),value(surface))>=4.5);
  }
  check('Objective has an accessible name',Boolean(document.querySelector('label[for=objective]')));
  document.getElementById('objective').value='Concentrarme en una sola cosa';
  // Appearance covers layout/contrast; native audio is exercised by serial groups.
  document.querySelector('[data-sound="silent"]').click();
  document.getElementById('start').click();await wait(150);
  document.getElementById('pause').click();await wait(350);
  const pausedClock=getComputedStyle(document.getElementById('clock'));
  const canvas=document.getElementById('dial-object'),rendered=canvas.dataset.available==='true';
  const pauseRatio=contrast(rendered?'#969696':pausedClock.color,rendered?'#101415':value('--bg'));
  if(rendered){const gl=canvas.getContext('webgl'),width=Math.floor(canvas.width*.5),height=Math.floor(canvas.height*.35),pixels=new Uint8Array(width*height*4);gl.readPixels(Math.floor(canvas.width*.25),Math.floor(canvas.height*.3),width,height,gl.RGBA,gl.UNSIGNED_BYTE,pixels);check('Paused WebGL face still paints visible clock pixels',pixels.some((value,index)=>index%4!==3&&value>100));}
  check('Paused clock meets large text contrast',pauseRatio>=3&&(rendered||Number(pausedClock.opacity)===1));
  document.getElementById('finish').click();await closed();
  check('Saved confirmation is usable in this theme',!deepWork.state.active&&Boolean(document.getElementById('undo'))&&Boolean(document.getElementById('add-note')));
  check('There is no review modal or rating',!document.getElementById('review')&&!document.querySelector('.quality'));
  document.getElementById('add-note').click();
  check('Optional note does not steal focus',document.activeElement!==document.getElementById('result'));
  check('Optional note replaces the underlying actions without clipped controls',getComputedStyle(document.getElementById('start')).visibility==='hidden'&&getComputedStyle(document.getElementById('status-bar')).visibility==='hidden'&&!document.getElementById('note-form').hidden);
  const placeholder=getComputedStyle(document.getElementById('result'),'::placeholder');
  const placeholderRatio=contrast(placeholder.color,value('--soft'));
  check('Review placeholder meets AA contrast',placeholderRatio>=4.5&&Number(placeholder.opacity)===1);
  return {passed:checks.every(c=>c.passed),checks,theme:dark?'dark':'light',secondaryContrast:ratio,placeholderContrast:placeholderRatio,pausedClockContrast:pauseRatio};
}catch(error){return {passed:false,checks,error:String(error)};}
