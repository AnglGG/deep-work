const checks=[], $=id=>document.getElementById(id),wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:!!value});if(!value)throw Error(name);}
try {
 const compact=verificationDirectory.includes('-compact-'),surface=verificationDirectory.split('-').at(-1);
 window.webkit.messageHandlers.verifyLifecycle.postMessage(compact?'compact':'normal');await wait(100);
 document.querySelector('[data-sound=youtube]').click();await wait(100);
 // Deterministic presentation fixture through the existing public status contract.
 deepWork.state.settings.youtubeURL='https://www.youtube.com/playlist?list=PL1234567890';

 $('sound-menu').open=true;
 if(surface==='editing'||surface==='error') {
   $('youtube-change').click();await wait(80);
   if(surface==='error'){$('youtube-url').value='https://example.com/no-es-una-lista';$('youtube-save').click();}
 }
 if(surface==='ordered'){$('youtube-shuffle').checked=false;$('youtube-shuffle').dispatchEvent(new Event('change'));}
 await wait(120);
 deepWork.state.settings.youtubeURL='https://www.youtube.com/playlist?list=PL1234567890';
 deepWork.audioStatus({engine:'youtube',playing:true,connected:true,playlistURL:deepWork.state.settings.youtubeURL,
   playlistTitle:'Bandas sonoras para estudiar · Selección instrumental de cine',trackName:'The Theory of Everything — Jóhann Jóhannsson · Cambridge, 1963',error:'',playlistLoading:false,playlistError:''});
 const panel=document.querySelector('.sound-panel'),rect=panel.getBoundingClientRect();
 check('Requested viewport',innerWidth===(compact?420:560)&&innerHeight===(compact?520:660));
 check('Panel fits without overflow',rect.top>=0&&rect.bottom<=innerHeight&&rect.right<=innerWidth&&rect.left>=0&&panel.scrollHeight===panel.clientHeight&&document.documentElement.scrollWidth<=innerWidth);
 check('Long playlist and track expose complete titles',$('youtube-list-name').title===$('youtube-list-name').getAttribute('aria-label')&&$('youtube-track').title===$('youtube-track').getAttribute('aria-label'));
 check('Controls meet 28 px target',[...$('youtube-panel').querySelectorAll('button,label.youtube-shuffle')].filter(n=>n.getClientRects().length).every(n=>n.getBoundingClientRect().height>=28));
 check('Switch has a label and native keyboard semantics',$('youtube-shuffle').type==='checkbox'&&$('youtube-shuffle').getAttribute('role')==='switch'&&document.querySelector('label[for=youtube-shuffle]'));
 check('Editing and error states match requested surface',$('youtube-editor').hidden===!['editing','error'].includes(surface)&&(surface!=='error'||$('youtube-url').getAttribute('aria-invalid')==='true'));
 check('Ordered state matches control',surface!=='ordered'||(!$('youtube-shuffle').checked&&getComputedStyle($('youtube-shuffle'),'::before').transform==='none'));
 check('Custom list retains default recovery', ['editing','error'].includes(surface)||!$('youtube-default').hidden);
 function luminance(color) {const rgb=color.match(/[\d.]+/g).slice(0,3).map(Number).map(v=>v/255).map(v=>v<=.04045?v/12.92:((v+.055)/1.055)**2.4);return rgb[0]*.2126+rgb[1]*.7152+rgb[2]*.0722;}
 const fore=luminance(getComputedStyle($('youtube-track')).color),back=luminance(getComputedStyle(panel).backgroundColor);
 const ratio=(Math.max(fore,back)+.05)/(Math.min(fore,back)+.05);
 check('Secondary playlist text meets AA contrast',ratio>=4.5);
 check('Titles truncate within the panel',getComputedStyle($('youtube-track')).textOverflow==='ellipsis'&&$('youtube-track').scrollWidth>$('youtube-track').clientWidth);
 const sheet=new CSSStyleSheet();sheet.replaceSync(verificationStylesheet.replaceAll(':focus-visible','[data-verification-focus]'));
 document.adoptedStyleSheets=[sheet];const target=$('youtube-editor').hidden?$('youtube-change'):$('youtube-url');target.dataset.verificationFocus='true';
 check('Keyboard focus has a visible outline',getComputedStyle(target).outlineStyle==='solid');
 delete target.dataset.verificationFocus;
 return {passed:true,checks,theme:matchMedia('(prefers-color-scheme:dark)').matches?'dark':'light',size:[innerWidth,innerHeight],surface};
}catch(error){return {passed:false,checks,error:String(error),theme:matchMedia('(prefers-color-scheme:dark)').matches?'dark':'light'};}
