const checks=[],$=id=>document.getElementById(id),wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:!!value});if(!value)throw Error(name);}
try {
 const compact=verificationDirectory.includes('-compact-'),surface=verificationDirectory.split('-').at(-1);
 window.webkit.messageHandlers.verifyLifecycle.postMessage(compact?'compact':'normal');await wait(120);
 const dial=$('dial'),rect=dial.getBoundingClientRect();
 check('Requested viewport',innerWidth===(compact?420:560)&&innerHeight===(compact?520:660));
 check('Dial and controls fit without overflow',rect.left>=0&&rect.right<=innerWidth&&$('start').getBoundingClientRect().bottom+8<=$('sound-toggle').getBoundingClientRect().top&&document.documentElement.scrollWidth<=innerWidth);
 check('Ready manufactured clock uses its clean glass face',Number(dial.style.getPropertyValue('--p'))===.25&&getComputedStyle($('head')).opacity==='0'&&$('dial-object').dataset.available==='true');
 const sheet=new CSSStyleSheet();sheet.replaceSync(verificationStylesheet.replaceAll(':focus-visible','[data-verification-focus]'));document.adoptedStyleSheets=[sheet];
 if(surface==='focus') {const track=dial.querySelector('.track'),before=getComputedStyle(track).stroke;dial.focus();dial.dataset.verificationFocus='true';const focused=getComputedStyle(track).stroke,halo=getComputedStyle(dial.querySelector('.head circle')).strokeWidth;check('Keyboard focus is visibly marked on the ring',document.activeElement===dial&&focused!==before&&parseFloat(getComputedStyle(dial).outlineWidth)>0);}
 if(surface==='dragging') {
   const pointer=(type,angle)=>{const a=angle*Math.PI/180,r=rect.width*112/240;dial.dispatchEvent(new PointerEvent(type,{pointerId:81,isPrimary:true,button:0,clientX:rect.x+rect.width/2+Math.sin(a)*r,clientY:rect.y+rect.height/2-Math.cos(a)*r,bubbles:true,cancelable:true}));};
   pointer('pointerdown',90);pointer('pointermove',121);
   check('Dragging exposes end time and instant physical tracking',dial.classList.contains('dragging')&&dial.classList.contains('adjusting')&&$('dial-label').dataset.end.startsWith('Terminas a las ')&&getComputedStyle($('head')).transitionDuration==='0s');
   check('Dragging preserves geometry',Math.abs(dial.getBoundingClientRect().top-rect.top)<.5&&Math.abs(dial.getBoundingClientRect().width-rect.width)<.5);
 }
 if(surface==='long'||surface==='editing'){ $('clock').click();const input=$('clock').querySelector('input');input.value='1440';input.dispatchEvent(new Event('input',{bubbles:true}));if(surface==='long')input.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}));else { input.setSelectionRange(2,2);input.dispatchEvent(new Event('select')); }check('Four-digit minutes fit in the glass',$('clock').getBoundingClientRect().left>rect.left+12&&$('clock').getBoundingClientRect().right<rect.right-12); }
 function luminance(color){const c=color.match(/[\d.]+/g).slice(0,3).map(Number).map(n=>n/255).map(n=>n<=.04045?n/12.92:((n+.055)/1.055)**2.4);return c[0]*.2126+c[1]*.7152+c[2]*.0722;}
 const fore=luminance(getComputedStyle($('dial-label'),'::after').color),back=luminance('rgb(16, 20, 21)'),ratio=(Math.max(fore,back)+.05)/(Math.min(fore,back)+.05);
 check('End time secondary text meets AA contrast',ratio>=4.5);
 check('Clock uses tabular numerals',getComputedStyle($('clock')).fontVariantNumeric==='tabular-nums');
 check('Verification disables all dial animation',getComputedStyle($('arc')).transitionDuration==='0s');
 return {passed:true,checks,theme:matchMedia('(prefers-color-scheme:dark)').matches?'dark':'light',size:[innerWidth,innerHeight],surface,contrast:ratio};
}catch(error){return {passed:false,checks,error:String(error)};}
