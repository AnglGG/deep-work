const checks=[], $=id=>document.getElementById(id),wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:!!value});if(!value)throw Error(name);}
try {
 const compact=verificationDirectory.includes('-compact-'),surface=verificationDirectory.split('-').at(-1);
 window.webkit.messageHandlers.verifyLifecycle.postMessage(compact?'compact':'normal');await wait(100);
 document.querySelector('[data-sound=youtube]').click();await wait(100);
 $('sound-menu').open=true;
 deepWork.state.settings.youtubeLibrary=[];
 if(surface!=='empty') {
   $('youtube-url').value=Array.from({length:12},(_,i)=>'https://youtube.com/playlist?list=PL123456789'+i).join('\n');$('youtube-save').click();
   deepWork.state.settings.youtubeLibrary[0].title='Bandas sonoras para estudiar · Selección instrumental de cine';
 }
 deepWork.state.settings.youtubeURL='https://www.youtube.com/playlist?list=PL1234567890';
 if(surface==='error'){$('youtube-url').value='https://example.com/no-es-una-lista';$('youtube-save').click();}
 if(surface==='ordered'){$('youtube-shuffle').checked=false;$('youtube-shuffle').dispatchEvent(new Event('change'));}
 await wait(150);
 deepWork.state.settings.youtubeURL='https://www.youtube.com/playlist?list=PL1234567890';
 deepWork.audioStatus({engine:'youtube',playing:surface==='playing',connected:true,playlistURL:deepWork.state.settings.youtubeURL,
   playlistTitle:'Bandas sonoras para estudiar · Selección instrumental de cine',trackName:surface==='empty'?'':'The Theory of Everything — Jóhann Jóhannsson · Cambridge, 1963',error:'',playlistLoading:false,playlistError:''});
 if(surface==='editing'){document.querySelector('.youtube-item-actions summary').click();document.querySelector('[data-rename]').click();}
 await wait(120);
 const panel=document.querySelector('.sound-panel'),rect=panel.getBoundingClientRect();
 check('Requested viewport',innerWidth===(compact?420:560)&&innerHeight===(compact?520:660));
 check('Panel fits viewport without horizontal overflow',rect.top>=0&&rect.bottom<=innerHeight&&rect.right<=innerWidth&&rect.left>=0&&document.documentElement.scrollWidth<=innerWidth);
 check('Library stays bounded and scrolls internally',surface==='empty'||$('youtube-library').clientHeight<160&&$('youtube-library').scrollHeight>$('youtube-library').clientHeight);
 check('Empty state explains paste',$('youtube-empty').hidden===(surface!=='empty')&&$('youtube-url').getAttribute('aria-describedby').includes('youtube-empty'));
 check('Controls meet 28 px target',[...$('youtube-panel').querySelectorAll('button,label.youtube-shuffle')].filter(n=>n.getClientRects().length).every(n=>n.getBoundingClientRect().height>=28));
 check('Switch has native keyboard semantics',$('youtube-shuffle').type==='checkbox'&&$('youtube-shuffle').getAttribute('role')==='switch');
 check('Playing state identifies active item',surface!=='playing'||document.querySelector('[data-active=true] small').textContent.includes('Reproduciendo'));
 check('Pause state identifies active item',!['ordered','error'].includes(surface)||document.querySelector('[data-active=true] small').textContent.includes('En pausa'));
 check('Inline rename is accessible',surface!=='editing'||document.querySelector('.youtube-item input').getAttribute('aria-label')==='Nombre del elemento');
 check('Invalid batch reports rejected input',surface!=='error'||$('youtube-feedback').textContent.includes('no reconocida'));
 function luminance(color) {const rgb=color.match(/[\d.]+/g).slice(0,3).map(Number).map(v=>v/255).map(v=>v<=.04045?v/12.92:((v+.055)/1.055)**2.4);return rgb[0]*.2126+rgb[1]*.7152+rgb[2]*.0722;}
 const fore=luminance(getComputedStyle($('youtube-track')).color),back=luminance(getComputedStyle(panel).backgroundColor);
 check('Secondary text meets AA contrast',(Math.max(fore,back)+.05)/(Math.min(fore,back)+.05)>=4.5);
 const sheet=new CSSStyleSheet();sheet.replaceSync(verificationStylesheet.replaceAll(':focus-visible','[data-verification-focus]'));
 document.adoptedStyleSheets=[sheet];const target=$('youtube-url');target.dataset.verificationFocus='true';
 check('Keyboard focus has visible outline',getComputedStyle(target).outlineStyle==='solid');delete target.dataset.verificationFocus;
 return {passed:true,checks,theme:matchMedia('(prefers-color-scheme:dark)').matches?'dark':'light',size:[innerWidth,innerHeight],surface};
}catch(error){return {passed:false,checks,error:String(error),theme:matchMedia('(prefers-color-scheme:dark)').matches?'dark':'light'};}
