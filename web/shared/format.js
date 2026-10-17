
export function hm(ms){const m=Math.floor(ms/60000);return m>=60?`${Math.floor(m/60)} h${m%60?' '+String(m%60).padStart(2,'0'):''}`:`${m} min`;}

export function recordFormat(ms){return ms<60000?`${Math.max(0,Math.round(ms/1000))} s`:hm(ms);}

export function clockText(ms){const seconds=Math.max(0,Math.ceil(ms/1000));return `${String(Math.floor(seconds/60)).padStart(2,'0')}:${String(seconds%60).padStart(2,'0')}`;}
