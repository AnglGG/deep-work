const checks=[], $=id=>document.getElementById(id), wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:!!value});if(!value)throw Error(name);}
async function until(test,ms=8000){const deadline=Date.now()+ms;while(!test()&&Date.now()<deadline)await wait(40);if(!test())throw Error('Timeout '+JSON.stringify(deepWork.audio));}
function key(node,key){node.dispatchEvent(new KeyboardEvent('keydown',{key,bubbles:true}));}
function add(url){$('youtube-url').value=url;key($('youtube-url'),'Enter');}
function select(id){[...document.querySelectorAll('[data-select]')].find(n=>n.dataset.select===id).click();}
try {
 $('volume').value='0';$('volume').dispatchEvent(new Event('input'));
 document.querySelector('[data-sound=youtube]').click();await until(()=>deepWork.audio.engine==='youtube');
 $('sound-toggle').click();await until(()=>deepWork.audio.playing);$('sound-menu').open=true;
 const original=deepWork.state.settings.youtubeURL;
 add('https://youtu.be/dQw4w9WgXcQ https://music.youtube.com/playlist?list=PL1234567890\nhttps://youtube.com/watch?v=dQw4w9WgXcQ invalid');
 check('Batch paste saves video and whole list with brief duplicate/invalid feedback',deepWork.state.settings.youtubeLibrary.length===3&&$('youtube-feedback').textContent==='2 añadidas · 1 ya guardada · 1 no reconocida');
 check('Saving never interrupts the current player',deepWork.state.settings.youtubeURL===original&&deepWork.audio.playing);
 const rename=[...document.querySelectorAll('[data-rename]')].find(n=>n.dataset.rename==='video:dQw4w9WgXcQ');rename.closest('details').querySelector('summary').click();rename.click();
 const name=document.querySelector('.youtube-item input');
 check('One inline edit at a time leaves other library actions disabled',[...document.querySelectorAll('[data-select],[data-rename],[data-remove]')].every(node=>node.disabled));
 name.value=' ';key(name,'Enter');check('Empty rename retains editor with linked correction text',name.isConnected&&name.getAttribute('aria-invalid')==='true'&&name.getAttribute('aria-describedby')==='youtube-rename-error'&&!$('youtube-rename-error').hidden&&$('youtube-rename-error').textContent==='Escribe un nombre para guardar.');
 name.value='Mi canción';name.dispatchEvent(new Event('input'));check('Valid draft clears stale validation state',!name.hasAttribute('aria-invalid')&&$('youtube-rename-error').hidden);key(name,'Enter');
 check('Inline rename persists and returns focus',deepWork.state.settings.youtubeLibrary[1].title==='Mi canción'&&document.activeElement.dataset.options==='video:dQw4w9WgXcQ');
 const editAgain=[...document.querySelectorAll('[data-rename]')].find(n=>n.dataset.rename==='video:dQw4w9WgXcQ');editAgain.closest('details').querySelector('summary').click();editAgain.click();
 document.querySelector('.youtube-item input').value='Borrador cancelado';
 const cancel=[...document.querySelectorAll('.youtube-item button')].find(n=>n.textContent==='Cancelar');
 const cancelEnter=new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true});cancel.dispatchEvent(cancelEnter);
 check('Enter on Cancel preserves native activation and never saves',!cancelEnter.defaultPrevented&&deepWork.state.settings.youtubeLibrary[1].title==='Mi canción');
 cancel.click();check('Cancel activation discards the draft and returns focus',!document.querySelector('.youtube-item input')&&deepWork.state.settings.youtubeLibrary[1].title==='Mi canción'&&document.activeElement.dataset.options==='video:dQw4w9WgXcQ');
 add('https://youtube.com/shorts/dQw4w9WgXcQ?si=xyz');
 check('Pasted Short deduplicates against saved watch URL',deepWork.state.settings.youtubeLibrary.length===3&&$('youtube-feedback').textContent==='1 ya guardada');
 const options=[...document.querySelectorAll('[data-options]')].find(n=>n.dataset.options==='video:dQw4w9WgXcQ');
 options.click();key(options,'Escape');check('Escape closes item options and restores its trigger',!options.closest('details').open&&document.activeElement===options&&$('sound-menu').open);
 key($('youtube-url'),'Escape');check('Escape closes sound panel and returns focus to its trigger',!$('sound-menu').open&&document.activeElement===$('sound-menu').querySelector('summary'));
 $('sound-menu').open=true;
 const remove=[...document.querySelectorAll('[data-remove]')].find(n=>n.dataset.remove==='video:dQw4w9WgXcQ');remove.closest('details').querySelector('summary').click();remove.click();
 check('Delete removes and offers undo',deepWork.state.settings.youtubeLibrary.length===2&&Boolean($('undo')));
 $('undo').click();check('Undo restores the original position and title',deepWork.state.settings.youtubeLibrary[1].title==='Mi canción');
 select('video:dQw4w9WgXcQ');await until(()=>deepWork.state.settings.youtubeURL.includes('v=dQw4w9WgXcQ')&&!deepWork.audio.playlistLoading);
 check('Single video commits through native player and preserves playing',deepWork.audio.playing&&deepWork.audio.videoID==='dQw4w9WgXcQ'&&$('youtube-next').disabled&&$('youtube-shuffle').disabled);
 $('sound-toggle').click();await until(()=>!deepWork.audio.playing);
 select('list:PL1234567890');await until(()=>deepWork.state.settings.youtubeURL.endsWith('PL1234567890')&&!deepWork.audio.playlistLoading);
 check('Selecting a whole list while paused stays paused',!deepWork.audio.playing&&!$('youtube-shuffle').disabled);
 $('sound-toggle').click();await until(()=>deepWork.audio.playing);
 $('youtube-shuffle').checked=false;$('youtube-shuffle').dispatchEvent(new Event('change'));await wait(100);
 const index=deepWork.audio.playlistIndex;$('youtube-next').click();await until(()=>deepWork.audio.playing&&deepWork.audio.playlistIndex!==index);
 check('Ordered next follows original list',deepWork.audio.playlistIndex===(index+1)%91);
 $('youtube-previous').click();await until(()=>deepWork.audio.playing&&deepWork.audio.playlistIndex===index);
 for(const id of ['PLprivate0000','PLempty00000','PLoffline000']) {
   add('https://youtube.com/playlist?list='+id);
   const video=deepWork.audio.videoID,start=deepWork.audio.currentTime;
   select('list:'+id);await until(()=>deepWork.audio.playlistLoading);
   check(id+' loading preserves old playback',deepWork.audio.playing&&deepWork.audio.videoID===video);
   await until(()=>!deepWork.audio.playlistLoading&&deepWork.audio.playlistError);
   check(id+' failure stays inline and preserves source',!$('youtube-feedback').hidden&&deepWork.audio.playing&&deepWork.audio.videoID===video&&deepWork.audio.currentTime>start&&deepWork.state.settings.youtubeURL.endsWith('PL1234567890'));
 }
 select('list:PLoffline000');await until(()=>deepWork.audio.playlistLoading);$('youtube-cancel').click();await until(()=>!deepWork.audio.playlistLoading);
 check('Cancel pending selection preserves source',deepWork.state.settings.youtubeURL.endsWith('PL1234567890')&&deepWork.audio.playing);
 $('sound-toggle').click();await until(()=>!deepWork.audio.playing);
 deepWork.checkpoint();await wait(200);return {passed:true,checks};
}catch(error){window.nativePause('close');return {passed:false,checks,error:String(error),audio:deepWork.audio};}
