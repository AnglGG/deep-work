const STEPS = [25,45,60,90];
export function dayKey(date){return `${date.getFullYear()}-${date.getMonth()+1}-${date.getDate()}`;}

export function days(now){return Array.from({length:7},(_,i)=>{const d=new Date(now);d.setHours(0,0,0,0);d.setDate(d.getDate()-6+i);return d;});}

export function totals(sessions, activeElapsed, now){
  const dates=days(now),keys=dates.map(dayKey);
  const amounts=keys.map(k=>sessions.filter(s=>dayKey(new Date(s.endedAt))===k).reduce((n,s)=>n+s.elapsedMs,0));
  amounts[6]+=activeElapsed;
  return {dates,keys,amounts,total:amounts.reduce((a,b)=>a+b,0)};
}

export function goalText(settings){const m=settings.dailyGoalMin;return m%60?`${Math.floor(m/60)} h ${m%60}`:`${m/60} h`;}

export function suggestion(sessions){
  const [last,previous]=sessions;if(!last)return null;
  const nearest=ms=>STEPS.reduce((best,s)=>Math.abs(s*60000-ms)<Math.abs(best*60000-ms)?s:best,STEPS[0]);
  const full=s=>s.elapsedMs>=s.targetMs*.95, step=nearest(last.targetMs), i=STEPS.indexOf(step);
  if(!STEPS.includes(last.targetMs/60000))return {minutes:last.targetMs/60000,reason:''};
  if(full(last)&&last.quality===3&&previous&&full(previous)&&previous.quality===3&&previous.targetMs===last.targetMs&&i<STEPS.length-1)
    return {minutes:STEPS[i+1],reason:`Sube a ${STEPS[i+1]} min: tus dos últimas de ${step} fueron profundas.`};
  if((last.elapsedMs<last.targetMs*.6||last.quality===1)&&i>0)
    return {minutes:STEPS[i-1],reason:`Consolida en ${STEPS[i-1]} min: la última se quedó corta.`};
  return {minutes:step,reason:''};
}

export function exportText(sessions, now){return JSON.stringify({version:1,exportedAt:new Date(now).toISOString(),sessions:sessions},null,2);}

export function recentObjectives(sessions) {
  return [...new Set(sessions.map(session => session.objective).filter(Boolean))].slice(0,8);
}
