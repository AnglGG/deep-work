async () => { const w=ms=>new Promise(r=>setTimeout(r,ms)); await w(400); __open(); await w(1200);
 const b=document.getElementById('theme'); const r=b.getBoundingClientRect();
 b.dispatchEvent(new MouseEvent('click',{clientX:r.x+r.width/2,clientY:r.y+r.height/2,bubbles:true})); await w(2000);
 b.dispatchEvent(new MouseEvent('click',{clientX:r.x+r.width/2,clientY:r.y+r.height/2,bubbles:true})); await w(2000); return 'ok' }
