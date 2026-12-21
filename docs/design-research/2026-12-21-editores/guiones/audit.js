async () => {
  const w=ms=>new Promise(r=>setTimeout(r,ms));
  const parse=c=>{const m=c.match(/[\d.]+/g).map(Number);return {r:m[0],g:m[1],b:m[2],a:m.length>3?m[3]:1}};
  const lin=v=>{v/=255;return v<=0.04045?v/12.92:Math.pow((v+0.055)/1.055,2.4)};
  const L=c=>0.2126*lin(c.r)+0.7152*lin(c.g)+0.0722*lin(c.b);
  const blend=(f,b)=>({r:f.r*f.a+b.r*(1-f.a),g:f.g*f.a+b.g*(1-f.a),b:f.b*f.a+b.b*(1-f.a),a:1});
  const bgOf=el=>{const stack=[];let e=el;while(e){const c=parse(getComputedStyle(e).backgroundColor);if(c.a>0)stack.push(c);if(c.a>=1)break;e=e.parentElement}
    let base=stack.pop()||parse(getComputedStyle(document.body).backgroundColor); if(base.a<1) base=blend(base,parse(getComputedStyle(document.body).backgroundColor)); while(stack.length) base=blend(stack.pop(),base); return base};
  const V=new URLSearchParams(location.search).get('v'); const isTask=V[0]==='T';
  const out={};
  for(const theme of ['light','dark']){
    document.documentElement.dataset.theme=theme; __open(); await w(700);
    // fill something lossy, open secondary, switch to a lossy destination so the warning shows
    const t=document.querySelector('[data-k=title]'); t.value=isTask?'Prueba vie 10:00 p2 #budky':'Prueba mañana 17-18'; t.dispatchEvent(new Event('input')); await w(100);
    if(V[1]==='A') document.querySelector('.more')?.click(); await w(500);
    __switch(isTask?'gc':'no'); await w(700);
    const fails=[]; let n=0;
    for(const el of document.querySelectorAll('#wrap *')){
      const own=[...el.childNodes].some(x=>x.nodeType===3&&x.textContent.trim()); const ph=el.placeholder||'';
      if((!own&&!ph)||el.offsetParent===null) continue; const cs=getComputedStyle(el);
      const usePh=ph&&!el.value; const bg=bgOf(el); const fg=blend(parse(usePh?getComputedStyle(el,'::placeholder').color:cs.color),bg);
      const r=(Math.max(L(fg),L(bg))+.05)/(Math.min(L(fg),L(bg))+.05); const size=parseFloat(cs.fontSize), bold=+cs.fontWeight>=600;
      const need=(size>=24||(size>=18.66&&bold))?3:4.5; n++; if(r<need) fails.push(`${(usePh?ph:el.textContent).trim().slice(0,30)} ${r.toFixed(2)}<${need}`)
    }
    // keyboard: every visible control is focusable and has an accessible name
    const ctrls=[...document.querySelectorAll('#wrap button,#wrap input,#wrap select,#wrap textarea,#wrap [tabindex]')].filter(e=>e.offsetParent!==null);
    const unnamed=ctrls.filter(e=>!(e.getAttribute('aria-label')||e.textContent.trim()||e.placeholder||e.closest('label')?.textContent.trim())).length;
    const radios=ctrls.filter(e=>e.getAttribute('role')==='radio'); const tabbable=ctrls.filter(e=>e.tabIndex>=0);
    out[theme]={contrastChecked:n,contrastFails:fails,controls:ctrls.length,tabbable:tabbable.length,rovingRadios:radios.length,unnamed};
    document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true})); window.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape'})); await w(300);
    out[theme].escCloses=document.getElementById('wrap').style.visibility==='hidden'||!document.body.classList.contains('focus');
    __switch(isTask?'td':'gc'); await w(300);
  }
  return out;
}
