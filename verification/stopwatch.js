const checks = [], $ = id => document.getElementById(id), wait = ms => new Promise(resolve => setTimeout(resolve, ms));
function check(name, value) { checks.push({ name, passed: Boolean(value) }); if (!value) throw Error(name); }
const mode = value => document.querySelector(`button[data-mode="${value}"]`);
async function settled() { await wait(160); await deepWork.syncCalendar(); await wait(80); }
try {
  deepWork.state.settings.sound = 'silent';
  const originalTick = deepWork.tick;
  let nativeTicks = 0;
  deepWork.tick = (...args) => { nativeTicks++; return originalTick(...args); };
  await wait(1250);
  check('Runtime clock skips automatic ticks while ready', nativeTicks === 0);
  deepWork.tick();
  check('Manual public tick remains available while ready', nativeTicks === 1);
  check('Legacy state starts in timer mode', deepWork.state.settings.mode === 'timer');
  mode('stopwatch').focus(); mode('stopwatch').dispatchEvent(new KeyboardEvent('keydown', {key:'Enter',bubbles:true}));
  // Native button keyboard activation is covered by semantic buttons; invoke its activation in this hidden WKWebView.
  mode('stopwatch').click();
  check('Selector exposes accessible pressed state and persists mode', mode('stopwatch').getAttribute('aria-pressed') === 'true' && deepWork.state.settings.mode === 'stopwatch');
  check('Idle stopwatch starts at zero without duration affordances', $('clock').textContent === '0:00' && $('dial-label').textContent === 'sin límite' && $('dial').tabIndex === -1 && !$('dial').hasAttribute('aria-valuenow'));
  const minutes = deepWork.state.settings.minutes, dial = $('dial'), rect = dial.getBoundingClientRect();
  dial.dispatchEvent(new WheelEvent('wheel',{deltaY:80,bubbles:true,cancelable:true}));
  for (const key of ['ArrowUp','Home','End','Enter',' ']) dial.dispatchEvent(new KeyboardEvent('keydown',{key,bubbles:true,cancelable:true}));
  $('clock').dispatchEvent(new MouseEvent('dblclick',{bubbles:true}));
  dial.dispatchEvent(new PointerEvent('pointerdown',{pointerId:12,isPrimary:true,button:0,clientX:rect.right-8,clientY:rect.top+rect.height/2,bubbles:true}));
  dial.dispatchEvent(new PointerEvent('pointermove',{pointerId:12,clientX:rect.left+rect.width/2,clientY:rect.bottom-8,bubbles:true}));
  check('Idle stopwatch ignores wheel, keys, double click and drag', deepWork.state.settings.minutes === minutes && !$('clock').querySelector('input') && !dial.classList.contains('dragging') && dial.style.getPropertyValue('--p') === '0' && getComputedStyle($('head')).opacity === '0');
  mode('timer').click(); check('Returning to timer preserves duration and editing', $('dial').getAttribute('role') === 'slider' && deepWork.state.settings.minutes === minutes);
  mode('stopwatch').click(); $('start').click();
  check('Start locks both selector buttons', deepWork.state.active.mode === 'stopwatch' && mode('timer').disabled && mode('stopwatch').disabled);
  check('Running session hides the selector', getComputedStyle($('session-mode')).visibility === 'hidden');
  const runningTicks = nativeTicks;
  await wait(1250);
  check('Hidden running stopwatch receives the native clock', nativeTicks > runningTicks);
  const originalNow = Date.now, start = deepWork.state.active.since;
  Date.now = () => start + 65000; deepWork.tick();
  check('Running counts elapsed minutes rather than remaining', $('clock').textContent === '1:05' && deepWork.elapsed() === 65000);
  window.webkit.messageHandlers.verifyLifecycle.postMessage('notch:toggle'); await wait(100);
  // Native pause supplies host wall time, so freeze deterministically through the public web command for elapsed assertions.
  if (deepWork.state.active.phase === 'running') deepWork.command('toggle');
  await wait(200);
  const pausedTicks = nativeTicks;
  await wait(1250);
  check('Runtime clock skips automatic ticks while paused', nativeTicks === pausedTicks);
  deepWork.tick();
  check('Manual public tick remains available while paused', nativeTicks === pausedTicks + 1);
  const paused = deepWork.elapsed(); Date.now = () => start + 365000; deepWork.tick();
  check('Pause excludes elapsed time while keeping mode locked', deepWork.elapsed() === paused && mode('timer').disabled);
  check('Paused session keeps the selector hidden', getComputedStyle($('session-mode')).visibility === 'hidden');
  deepWork.command('toggle'); Date.now = () => start + 370000; deepWork.tick();
  check('Resume adds only the new running block', deepWork.elapsed() === paused + 5000);
  Date.now = originalNow;
  // Known effective duration exercises normal finish, totals, history and the real native Calendar fixture.
  deepWork.command('toggle'); deepWork.state.active.elapsedMs = 125000; deepWork.state.active.segments.forEach((seg, i, all) => seg.elapsedMs = i === all.length - 1 ? 125000 : 0); deepWork.tick();
  deepWork.state.settings.calendarEnabled = true; deepWork.state.settings.calendarID = 'google';
  $('finish').click(); await settled();
  const record = deepWork.state.sessions[0];
  check('Finish saves actual work with the standard record shape', !deepWork.state.active && record.elapsedMs === 125000 && record.mode === 'stopwatch' && !('quality' in record));
  check('Finishing restores the selector and its actions', getComputedStyle($('session-mode')).visibility === 'visible' && !mode('timer').disabled && !mode('stopwatch').disabled);
  const calendar = await deepWork.calendarRequest('inspect'), event = calendar.events[record.id];
  check('Calendar records actual effective minutes and no alarms', Object.values(calendar.events).some(e=>e.notes.includes('Sesión: 2,1')&&e.alarms.length===0&&e.end===record.segments.at(-1).end));
  $('progress-tab').click();
  check('Today, history, progress and export include stopwatch work', $('today-text').textContent.includes('2 min') && $('week-total').textContent.includes('2 min') && document.querySelector('.history-row') && JSON.parse(deepWork.exportText()).sessions[0].mode === 'stopwatch');
  $('session-tab').click(); $('undo').click(); await settled();
  check('Undo restores the same stopwatch paused with actual work', deepWork.state.active?.id === record.id && deepWork.state.active.phase === 'paused' && deepWork.elapsed() === 125000 && deepWork.state.active.mode === 'stopwatch');
  deepWork.tick = originalTick;
  deepWork.checkpoint(); await settled();
  return {passed:true,checks,expectedMenuBar:'Ⅱ 2:05',expectedClock:'2:05'};
} catch (error) { return {passed:false,checks,error:String(error)}; }
