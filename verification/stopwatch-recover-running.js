const checks = [], $ = id => document.getElementById(id), wait = ms => new Promise(resolve => setTimeout(resolve, ms));
function check(name, value) { checks.push({name,passed:Boolean(value)}); if (!value) throw Error(name); }
try {
  check('Unexpected exit recovers running stopwatch using its persisted timestamp', deepWork.state.active?.phase === 'running' && deepWork.elapsed() >= 7261000 && deepWork.elapsed() < 7320000);
  const originalNow = Date.now, active = deepWork.state.active;
  Date.now = () => active.since + (43200000 - active.elapsedMs) + 25000;
  deepWork.tick(); await wait(200); Date.now = originalNow;
  check('Twelve-hour cap saves exactly twelve hours without waiting', !deepWork.state.active && deepWork.state.sessions[0].elapsedMs === 43200000 && deepWork.state.sessions[0].mode === 'stopwatch');
  const count = deepWork.state.sessions.length; deepWork.tick(); deepWork.command('finish'); await wait(100);
  check('Repeated completion does not duplicate the twelve-hour record', deepWork.state.sessions.length === count);
  await deepWork.syncCalendar(); await wait(100);
  const event = (await deepWork.calendarRequest('inspect')).events[deepWork.state.sessions[0].id];
  check('Safety completion uses the normal calendar pipeline', event && event.notes.includes('Minutos efectivos: 720,0') && event.alarms.length === 0);
  $('start').click(); deepWork.command('toggle'); deepWork.state.active.elapsedMs = 7501000; deepWork.tick(); await wait(100);
  check('Long stopwatch displays hours and completed-hour dots', $('clock').textContent === '2:05:01' && $('hour-dots').childElementCount === 2);
  return {passed:true,checks,expectedMenuBar:'Ⅱ 2:05:01',expectedClock:'2:05:01'};
} catch (error) { return {passed:false,checks,error:String(error)}; }
