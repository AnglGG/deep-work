const checks=[], $=id=>document.getElementById(id), wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:!!value});if(!value)throw Error(name);}
const dial=$('dial'), minutes=()=>deepWork.state.settings.minutes;
function key(key,extra={}){dial.dispatchEvent(new KeyboardEvent('keydown',{key,bubbles:true,cancelable:true,...extra}));}
function pointer(type,angle,id=71){const r=dial.getBoundingClientRect(),a=angle*Math.PI/180,rad=r.width*112/240;
 dial.dispatchEvent(new PointerEvent(type,{pointerId:id,isPrimary:true,button:0,clientX:r.x+r.width/2+Math.sin(a)*rad,clientY:r.y+r.height/2-Math.cos(a)*rad,bubbles:true,cancelable:true}));}
function wheel(deltaY,extra={}){dial.dispatchEvent(new WheelEvent('wheel',{deltaY,bubbles:true,cancelable:true,...extra}));}
function edit(value){$('clock').dispatchEvent(new MouseEvent('dblclick',{bubbles:true}));const input=$('clock').querySelector('input');input.value=String(value);input.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));}
try {
 document.querySelector('[data-sound=silent]').click();
 const haptics=[],handler=window.webkit.messageHandlers.haptic,post=handler.postMessage.bind(handler);
 handler.postMessage=message=>{haptics.push(message);post(message);};
 check('Preparation exposes one focused slider with current duration',dial.getAttribute('role')==='slider'&&dial.tabIndex===0&&dial.getAttribute('aria-valuenow')==='45'&&$('clock').tabIndex===-1);
 check('Ready arc expresses minutes / 180',Number(dial.style.getPropertyValue('--p'))===.25);
 $('clock').click();check('Single click opens the integrated selected editor',document.activeElement===$('clock').querySelector('input'));document.activeElement.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
 pointer('pointerdown',90);pointer('pointermove',120);
 check('Drag updates value arc and thumb immediately',minutes()===60&&Math.abs(Number(dial.style.getPropertyValue('--p'))-1/3)<.001&&getComputedStyle($('head')).transitionDuration==='0s');
 check('Adjustment has a local end-time context without reflow',dial.classList.contains('adjusting')&&/^Terminas a las \d{2}:\d{2}$/.test($('dial-label').dataset.end));
 const count=haptics.length;pointer('pointermove',121);
 check('Same snapped value produces no extra haptic',minutes()===60&&haptics.length===count);
 check('Strong detent is sent once for sixty minutes',haptics.some(m=>m.kind==='detent'));
 pointer('pointerup',121);check('Release settles to the selected step and hides context',!dial.classList.contains('dragging')&&!dial.classList.contains('adjusting')&&Math.abs(Number(dial.style.getPropertyValue('--p'))-1/3)<.001);
 edit(1435);pointer('pointerdown',350);check('Grab preserves the exact long duration',minutes()===1435);pointer('pointermove',2);check('Crossing twelve clockwise stops at 1440',minutes()===1440);
 pointer('pointermove',20);check('Continuing beyond the stop never wraps',minutes()===1440);
 pointer('pointermove',10);check('Reversing at the upper stop responds immediately',minutes()===1435);pointer('pointerup',10);
 edit(5);pointer('pointerdown',12);pointer('pointermove',355);check('Crossing twelve anticlockwise stops at five',minutes()===5);pointer('pointercancel',355);
 check('Pointer cancellation releases the drag state',!dial.classList.contains('dragging'));
 const before=minutes();dial.dispatchEvent(new PointerEvent('pointerdown',{pointerId:75,button:0,isPrimary:true,clientX:0,clientY:0,bubbles:true}));
 check('The center and outside do not start a drag',minutes()===before&&!dial.classList.contains('dragging'));
 edit(45);
 for(let i=0;i<3;i++)wheel(-10);
 check('Small trackpad deltas accumulate without jumping',minutes()===45);wheel(-10);
 check('Accumulated wheel movement advances exactly five minutes',minutes()===50);wheel(-800);
 check('A large event advances at most one step',minutes()===55);
 wheel(-800,{ctrlKey:true});check('Zoom gestures do not adjust duration',minutes()===55);
 await wait(450);check('Wheel context fades after debounced save',!dial.classList.contains('adjusting'));
 dial.focus();key('ArrowRight');check('Right arrow adds five and keeps dial focus',minutes()===60&&document.activeElement===dial);
 key('ArrowUp',{shiftKey:true});check('Shift arrow makes a one minute adjustment',minutes()===61);
 key('ArrowLeft');key('ArrowDown',{shiftKey:true});check('Both reverse arrows work',minutes()===55);
 key('Home');check('Home reaches the minimum',minutes()===5);key('End');check('End reaches the maximum',minutes()===180);
 key('ArrowUp');check('Relative keyboard adjustment continues beyond three hours',minutes()===185);key('End');
 check('Slider ARIA follows the value',dial.getAttribute('aria-valuenow')==='180'&&dial.getAttribute('aria-valuetext')==='180 minutos'&&dial.getAttribute('aria-valuemin')==='1'&&dial.getAttribute('aria-valuemax')==='1440');
 key('Enter');check('Enter opens the existing selected editor',document.activeElement===$('clock').querySelector('input')&&dial.getAttribute('role')==='group');
 document.activeElement.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
 check('Escape returns focus to the dial',document.activeElement===dial);
 edit(240);check('Typing beyond the dial range fills the arc and exposes the exact accessible value',minutes()===240&&Number(dial.style.getPropertyValue('--p'))===1&&dial.getAttribute('aria-valuenow')==='240'&&dial.getAttribute('aria-valuemax')==='1440');
 pointer('pointerdown',180);pointer('pointerup',180);check('Grabbing a typed long duration never changes it',minutes()===240);
 edit(90);pointer('pointerdown',0);pointer('pointermove',44);const angle=()=>Number($('dial-object').dataset.angle);pointer('pointerup',44);await wait(40);pointer('pointerdown',44);const caught=angle();await wait(80);check('Regrab cancels settling at the displayed angle',Math.abs(angle()-caught)<.02&&minutes()===110);pointer('pointermove',44);check('Stationary pointer never snaps to the target',Math.abs(angle()-caught)<.02);pointer('pointermove',42);check('Reversal continues from the presentation angle',Math.abs(angle()-(caught-2))<.03);pointer('pointercancel',42);await wait(160);check('Release settles without changing duration',minutes()===110&&Math.abs(angle()-220)<.02);
 edit(37);check('Double click retains exact non-step durations',minutes()===37&&$('clock').textContent==='37:00');
 edit(1);check('Typed one minute remains within the exposed accessible range',minutes()===1&&dial.getAttribute('aria-valuemin')==='1');
 edit(45);key('Enter');document.activeElement.value='37';
 document.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',metaKey:true,bubbles:true,cancelable:true}));await wait(80);
 check('Command Enter commits editing and starts the exact session',deepWork.state.active?.targetMs===37*60000&&deepWork.state.active.phase==='running');
 const locked=minutes(),num=haptics.length;
 function attempt(){pointer('pointerdown',180);pointer('pointermove',270);pointer('pointerup',270);wheel(-100);key('ArrowUp');$('clock').dispatchEvent(new MouseEvent('dblclick',{bubbles:true}));}
 attempt();check('Running timer blocks all editing gestures and haptics',minutes()===locked&&!$('clock').querySelector('input')&&dial.getAttribute('role')==='timer'&&dial.tabIndex===-1&&haptics.length===num);
 $('pause').click();attempt();check('Paused timer stays locked',deepWork.state.active.phase==='paused'&&minutes()===locked&&!$('clock').querySelector('input'));
 $('pause').click();check('Continue preserves the same target',deepWork.state.active.phase==='running'&&deepWork.state.active.targetMs===37*60000);
 $('finish').click();for(let i=0;i<100&&dial.getAttribute('role')!=='slider';i++)await wait(25);
 check('Finish restores preparation and its focus',!deepWork.state.active&&dial.getAttribute('role')==='slider'&&document.activeElement===$('start'));
 edit(45);wheel(-40);await wait(450);
 check('Debounced wheel value is ready for restore',minutes()===50);
 const canvas=$('dial-object'),gl=canvas.getContext('webgl'),loss=gl.getExtension('WEBGL_lose_context');
 check('Native WebGL exposes context-loss recovery seam',Boolean(loss));loss.loseContext();await wait(100);
 check('Context loss restores the readable DOM clock',canvas.dataset.available==='false'&&!dial.classList.contains('rendered')&&Number(getComputedStyle($('clock')).opacity)>0&&$('clock').textContent==='50:00');
 $('clock').click();check('Exact editor still works without WebGL',Boolean($('clock').querySelector('input')));document.activeElement.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
 loss.restoreContext();for(let i=0;i<30&&canvas.dataset.available!=='true';i++)await wait(50);
 check('Context restoration redraws the same duration',canvas.dataset.available==='true'&&dial.classList.contains('rendered')&&minutes()===50&&Number(canvas.dataset.angle)===100);
 handler.postMessage=post;
 return {passed:true,checks,haptics};
}catch(error){return {passed:false,checks,error:String(error),minutes:minutes()};}
