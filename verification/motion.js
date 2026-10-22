const checks=[];
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw new Error(name);}
try {
  // Exercise the shipping stylesheet, without the blanket animation override used for screenshots.
  document.documentElement.classList.remove('verify');
  // WKWebView treats file:// stylesheet CSSOM access as cross-origin. Adopt an identical
  // native-supplied copy to inspect and emulate its media rule without relaxing app CSP.
  const sheet=new CSSStyleSheet();sheet.replaceSync(verificationStylesheet.replaceAll(':active','[data-verification-press]'));
  document.adoptedStyleSheets=[sheet];
  const media=[...sheet.cssRules].filter(r=>r instanceof CSSMediaRule&&r.conditionText.includes('prefers-reduced-motion'));
  check('Reduced motion stylesheet is present',media.length>0);
  const original=media.map(r=>r.media.mediaText);
  media.forEach(r=>r.media.mediaText='not all');
  const dial=document.getElementById('dial'),style=()=>getComputedStyle(dial);
  check('Preparation settles within 200 ms',getComputedStyle(document.querySelector('.head')).transitionDuration==='0.2s, 0.15s'&&getComputedStyle(document.querySelector('.head')).transitionTimingFunction.startsWith('cubic-bezier(0.2, 0.85, 0.25, 1)'));
  animateDial('enter');
  check('Session entrance has a bounded animation',style().animationName==='dial-in'&&style().animationDuration==='0.6s');
  animateDial('done');
  check('Session completion has no bounce or scale animation',style().animationName==='none'&&style().transform==='none');
  // Mode changes must be checked with real transitions, not screenshot overrides.
  const modePath=document.querySelector('.stopwatch-arc');
  const transitionSamples=[];
  for (let cycle=0;cycle<2;cycle++) {
    document.querySelector('[data-mode="timer"]').click();
    getComputedStyle(modePath).strokeDashoffset;
    await new Promise(resolve=>setTimeout(resolve,40));
    document.querySelector('[data-mode="stopwatch"]').click();
    for (const delay of [0,40,160]) {
      if(delay)await new Promise(resolve=>setTimeout(resolve,delay));
      const paint=getComputedStyle(modePath);
      transitionSamples.push({cycle,delay,offset:parseFloat(paint.strokeDashoffset)});
    }
  }
  check('Switching to an idle stopwatch never draws a shrinking timer arc: '+JSON.stringify(transitionSamples),transitionSamples.every(sample=>sample.offset===1));
  document.querySelector('[data-mode="timer"]').click();
  // Emulate the preference by activating the actual media rule. No OS settings change.
  media.forEach(r=>r.media.mediaText='all');
  check('Reduced motion removes scale and blur animations',style().animationName==='none'&&style().transform==='none'&&style().filter==='none');
  const arc=getComputedStyle(document.querySelector('.arc')),head=getComputedStyle(document.querySelector('.head'));
  check('Reduced motion keeps only short opacity changes on the dial',arc.transitionProperty==='opacity'&&head.transitionProperty==='opacity'&&arc.transitionDuration==='0.15s');
  check('Reduced motion disables linear progress movement',getComputedStyle(document.querySelector('.progress-line span')).transitionDuration==='0s');
  const stopwatchArc=getComputedStyle(document.querySelector('.stopwatch-arc'));
  check('Reduced motion disables stopwatch lap movement',stopwatchArc.transitionProperty==='opacity'&&stopwatchArc.transitionDuration==='0.15s');
  check('Reduced motion keeps short control fades',getComputedStyle(document.querySelector('.controls')).transitionProperty==='opacity'&&getComputedStyle(document.querySelector('.controls')).transitionDuration==='0.15s');
  const start=document.getElementById('start');
  start.dataset.verificationPress='true';
  check('Reduced motion removes button compression even while held',getComputedStyle(start).transform==='none'&&getComputedStyle(start).transitionDuration==='0s');
  check('Reduced motion makes mode selection immediate',getComputedStyle(document.getElementById('session-mode'),'::before').transitionDuration==='0s');
  delete start.dataset.verificationPress;
  check('YouTube buttons respect reduced motion',getComputedStyle(document.getElementById('youtube-change')).transitionDuration==='0s');
  check('YouTube switch respects reduced motion',getComputedStyle(document.getElementById('youtube-shuffle'),'::before').transitionDuration==='0s');
  media.forEach((r,i)=>r.media.mediaText=original[i]);
  document.documentElement.classList.add('verify');
  document.querySelector('[data-sound="silent"]').click();
  document.getElementById('start').click();
  const pauseButton=document.getElementById('pause'),finishButton=document.getElementById('finish');
  const bounds=()=>[pauseButton,finishButton].map(button=>{const r=button.getBoundingClientRect();return [r.x,r.y,r.width,r.height];});
  const runningBounds=JSON.stringify(bounds());
  pauseButton.click();
  check('Pause shows its real action without moving either session control',pauseButton.textContent==='Continuar'&&JSON.stringify(bounds())===runningBounds);
  pauseButton.click();
  check('Resume restores the action without a layout jump',pauseButton.textContent==='Pausar'&&JSON.stringify(bounds())===runningBounds);
  const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
  for (const id of ['pause','progress-tab','sound-menu']) {
    const control=id==='sound-menu' ? document.querySelector('#sound-menu summary') : document.getElementById(id);
    // Focus only the page; never activate the host window or send global input.
    control.focus();control.dispatchEvent(new FocusEvent('focusin',{bubbles:true}));
    await wait(2800);
    check(`${id}: focused controls stay awake`,document.activeElement===control&&document.body.dataset.idle==='false');
    control.blur();control.dispatchEvent(new FocusEvent('focusout',{bubbles:true}));
  }
  await wait(2800);
  check('Leaving controls reschedules automatic dimming',document.body.dataset.idle==='true');
  const pause=document.getElementById('pause');
  pause.focus();pause.dispatchEvent(new FocusEvent('focusin',{bubbles:true}));
  check('Focus wakes already dimmed controls',document.body.dataset.idle==='false');
  return {passed:checks.every(c=>c.passed),checks,preference:'shipping media rule emulated; system unchanged'};
}catch(error){return {passed:false,checks,error:String(error)};}
