async () => {
  const w=ms=>new Promise(r=>setTimeout(r,ms));
  const V=new URLSearchParams(location.search).get('v');
  const type=async(sel,text)=>{const t=document.querySelector(sel);t.focus();for(const ch of text){t.value+=ch;t.dispatchEvent(new Event('input'));await w(40)}};
  await w(400); __open(); await w(900);
  if(V==='TA'){ await type('[data-k=title]','Entregar práctica 3 de Redes vie 10:00 p2 #uni4fechas'); await w(500);
    await type('[data-k=notes]','Subir el PDF y el código al campus'); await w(600);
    __switch('gc'); await w(1600); __switch('td',true); await w(1000);
    document.querySelector('.more').click(); await w(1000); }
  if(V==='TB'){ await type('[data-k=title]','Entregar práctica 3 de Redes'); await w(300);
    const d=document.querySelector('[data-k=date]'); d.value='2026-12-25'; d.dispatchEvent(new Event('input')); await w(300);
    const t=document.querySelector('[data-k=time]'); t.value='10:00'; t.dispatchEvent(new Event('input')); await w(300);
    let s=document.querySelector('select[data-k=priority]'); s.value='P2'; s.dispatchEvent(new Event('change')); await w(400);
    s=document.querySelector('select[data-k=project]'); s.value='Universidad 4º › Fechas fijas del curso'; s.dispatchEvent(new Event('change')); await w(400);
    await type('[data-k=notes]','Subir el PDF y el código al campus'); await w(400);
    const ti=document.querySelector('[data-k=title]'); ti.focus(); ti.value+='/'; ti.dispatchEvent(new Event('input')); await w(900);
    ti.dispatchEvent(new KeyboardEvent('keydown',{key:'e',bubbles:true})); await w(300); ti.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true})); await w(900);
    const sel=document.querySelector('.destmenu select'); sel.value='gc'; sel.dispatchEvent(new Event('change')); await w(1600);
    const sel2=document.querySelector('.destmenu select'); sel2.value='td'; sel2.dispatchEvent(new Event('change')); await w(1000); }
  if(V==='EB'){ await type('[data-k=title]','Estudiar Redes'); await w(300);
    for(const [k,v] of [['date','2026-12-22'],['start','17:00'],['end','18:00']]){const e=document.querySelector(`[data-k=${k}]`);e.value=v;e.dispatchEvent(new Event('input'));await w(300)}
    const ti=document.querySelector('[data-k=title]'); ti.focus(); ti.value+='/'; ti.dispatchEvent(new Event('input')); await w(900);
    ti.dispatchEvent(new KeyboardEvent('keydown',{key:'u',bubbles:true})); await w(300); ti.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true})); await w(700);
    await type('[data-k=location]','Laboratorio AC'); await w(500);
    const sel=document.querySelector('.destmenu select'); sel.value='no'; sel.dispatchEvent(new Event('change')); await w(1600);
    const sel2=document.querySelector('.destmenu select'); sel2.value='gc'; sel2.dispatchEvent(new Event('change')); await w(1000); }
  if(V==='EA'){ await type('[data-k=title]','Estudiar Redes mañana 17-18'); await w(500);
    document.querySelector('.more').click(); await w(900); await type('[data-k=location]','Laboratorio AC'); await w(500);
    __switch('no'); await w(1600); __switch('gc',true); await w(1000); }
  document.querySelector('[data-k=save]').click(); await w(1200);
  return {saved: window.__saved};
}
