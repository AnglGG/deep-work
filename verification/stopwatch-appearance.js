const checks = [], $ = id => document.getElementById(id), wait = ms => new Promise(resolve => setTimeout(resolve, ms));
function check(name, value) { checks.push({name,passed:Boolean(value)}); if (!value) throw Error(name); }
try {
  const compact = verificationDirectory.includes('-compact-'), surface = verificationDirectory.split('-').at(-1);
  window.webkit.messageHandlers.verifyLifecycle.postMessage(compact ? 'compact' : 'normal'); await wait(120);
  deepWork.state.settings.sound = 'silent'; document.querySelector('button[data-mode="stopwatch"]').click();
  const ready = $('dial').getBoundingClientRect(), selector = $('session-mode').getBoundingClientRect();
  check('Selector sits between objective and dial without competing for space', selector.top >= $('objective').getBoundingClientRect().bottom && selector.bottom <= ready.top && parseFloat(getComputedStyle(document.querySelector('button[data-mode]')).fontSize) === 11);
  if (surface === 'running' || surface === 'hours') {
    $('start').click(); const now = Date.now(); Date.now = () => now;
    deepWork.state.active.since = now;
    deepWork.state.active.elapsedMs = surface === 'hours' ? 8243000 : 125000; deepWork.tick();
    check('Clock and hourly points match the running state', $('clock').textContent === (surface === 'hours' ? '2:17:23' : '2:05') && $('hour-dots').childElementCount === (surface === 'hours' ? 2 : 0));
    check('Session keeps the same dial geometry', Math.abs($('dial').getBoundingClientRect().top - ready.top) < .5);
  } else {
    check('Ready stopwatch is empty and has no draggable head', $('clock').textContent === '0:00' && $('dial-label').textContent === 'sin límite' && getComputedStyle($('head')).opacity === '0');
  }
  const sheet = new CSSStyleSheet(); sheet.replaceSync(verificationStylesheet.replaceAll(':focus-visible','[data-verification-focus]')); document.adoptedStyleSheets = [sheet];
  if (surface === 'focus') {
    const button = document.querySelector('button[data-mode="stopwatch"]'); button.focus(); button.dataset.verificationFocus = 'true';
    check('Selector keyboard focus uses visible monochrome outline', document.activeElement === button && getComputedStyle(button).outlineStyle === 'solid' && parseFloat(getComputedStyle(button).outlineWidth) >= 1);
  }
  const clock = $('clock').getBoundingClientRect(), dial = $('dial').getBoundingClientRect();
  check('Long clock fits inside the ring in both supported sizes', clock.left > dial.left + 12 && clock.right < dial.right - 12);
  check('Controls and footer fit without overflow', $('session-form').getBoundingClientRect().top >= 48 && (surface === 'running' || surface === 'hours' ? $('running-controls') : $('start')).getBoundingClientRect().bottom <= $('status-bar').getBoundingClientRect().top && document.documentElement.scrollWidth <= innerWidth);
  const active = document.querySelector('button[data-mode="stopwatch"]'), inactive = document.querySelector('button[data-mode="timer"]');
  check('Mode hierarchy uses foreground and muted tokens', getComputedStyle(active).color === getComputedStyle($('clock')).color && getComputedStyle(inactive).color === getComputedStyle($('dial-label')).color);
  function luminance(color) { const c = color.match(/[\d.]+/g).slice(0,3).map(Number).map(n => n/255).map(n => n <= .04045 ? n/12.92 : ((n+.055)/1.055)**2.4); return c[0]*.2126+c[1]*.7152+c[2]*.0722; }
  const fore = luminance(getComputedStyle(inactive).color), back = luminance(getComputedStyle(document.body).backgroundColor), ratio = (Math.max(fore,back)+.05)/(Math.min(fore,back)+.05);
  check('Muted selector meets AA text contrast', ratio >= 4.5);
  check('Requested appearance and viewport are applied', innerWidth === (compact ? 420 : 560) && innerHeight === (compact ? 520 : 660));
  return {passed:true,checks,surface,contrast:ratio,theme:matchMedia('(prefers-color-scheme:dark)').matches?'dark':'light'};
} catch (error) { return {passed:false,checks,error:String(error)}; }
