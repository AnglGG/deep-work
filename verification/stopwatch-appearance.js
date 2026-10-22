const checks = [], $ = id => document.getElementById(id), wait = ms => new Promise(resolve => setTimeout(resolve, ms));
function check(name, value) { checks.push({name,passed:Boolean(value)}); }
try {
  const compact = verificationDirectory.includes('-compact-'), surface = verificationDirectory.split('-').at(-1);
  window.webkit.messageHandlers.verifyLifecycle.postMessage(compact ? 'compact' : 'normal'); await wait(120);
  deepWork.state.settings.sound = 'silent'; document.querySelector('button[data-mode="stopwatch"]').click();
  const ready = $('dial').getBoundingClientRect(), selector = $('session-mode').getBoundingClientRect();
  check('Selector sits between objective and dial without competing for space', selector.top >= $('objective').getBoundingClientRect().bottom && selector.bottom <= ready.top && parseFloat(getComputedStyle(document.querySelector('button[data-mode]')).fontSize) === 11);
  if (surface === 'running' || surface === 'hours' || surface === 'paused') {
    $('start').click(); const now = Date.now(); Date.now = () => now;
    deepWork.state.active.since = now;
    deepWork.state.active.elapsedMs = surface === 'hours' ? 8243000 : 125000; deepWork.tick();
    check('Clock and hourly points match the running state', $('clock').textContent === (surface === 'hours' ? '2:17:23' : '2:05') && $('hour-dots').childElementCount === (surface === 'hours' ? 2 : 0));
    check('Session keeps the same dial geometry', Math.abs($('dial').getBoundingClientRect().top - ready.top) < .5);
    check('Selector is hidden during a session while retaining its slot', getComputedStyle($('session-mode')).visibility === 'hidden' && $('session-mode').getBoundingClientRect().height === selector.height);
    if (surface === 'hours') {
      const dots = [...$('hour-dots').children].map(dot => dot.getBoundingClientRect()), clock = $('clock').getBoundingClientRect();
      check('Completed hours form one short centered row above the clock', dots.length === 2 && Math.abs(dots[0].top - dots[1].top) < .5 && Math.abs((dots[0].left + dots[1].right) / 2 - (ready.left + ready.width / 2)) < .5 && dots[0].bottom < clock.top && dots[1].left - dots[0].right > 0 && dots[1].right - dots[0].left < ready.width / 8);
      const path = $('dial').querySelector('path');
      deepWork.state.active.elapsedMs = 3599000; deepWork.tick();
      check('First lap reaches the end without completed-hour points', path && parseFloat(getComputedStyle(path).strokeDashoffset) < .001 && $('hour-dots').childElementCount === 0);
      deepWork.state.active.elapsedMs = 3600000; deepWork.tick();
      check('At exactly one hour the same path resets and one centered point appears', path && $('dial').querySelectorAll('path').length === 1 && parseFloat(getComputedStyle(path).strokeDashoffset) === 1 && $('hour-dots').childElementCount === 1 && $('hour-dots').firstElementChild.getAttribute('cx') === '120');
      deepWork.state.active.elapsedMs = 8243000; deepWork.tick();
    }
    if(surface==='paused'){$('pause').click();check('Pause preserves readable time and progress',$('dial-label').textContent==='en pausa · profundo'&&$('clock').textContent==='2:05');}
  } else {
    check('Ready stopwatch is empty and has no draggable head', $('clock').textContent === '0:00' && $('dial-label').textContent === 'sin límite' && getComputedStyle($('head')).opacity === '0');
  }
  const sheet = new CSSStyleSheet(); sheet.replaceSync(verificationStylesheet.replaceAll(':focus-visible','[data-verification-focus]')); document.adoptedStyleSheets = [sheet];
  if (surface === 'focus') {
    const button = document.querySelector('button[data-mode="stopwatch"]'), before = getComputedStyle(button).textDecorationLine; button.focus(); button.dataset.verificationFocus = 'true';
    const focus = getComputedStyle(button);
    check('Selector keyboard focus stays visible over tactile control',document.activeElement===button&&parseFloat(focus.outlineWidth)>=1&&focus.textDecorationLine==='none');
  }
  const arcs = [...$('dial').querySelectorAll('path')].filter(path => getComputedStyle(path).display !== 'none' && getComputedStyle(path).stroke !== 'none');
  check('Stopwatch renders one continuous SVG progress path without the masked gradient', arcs.length === 1 && arcs[0].getAttribute('pathLength') === '1' && getComputedStyle(arcs[0]).fill === 'none' && getComputedStyle(arcs[0]).stroke === 'rgb(221, 221, 221)' && getComputedStyle($('arc')).display === 'none');
  const expectedOffset = surface === 'hours' ? 2557 / 3600 : (surface === 'running' || surface === 'paused') ? 3475 / 3600 : 1;
  check('Progress covers only the current hourly lap', arcs.length === 1 && Math.abs(parseFloat(getComputedStyle(arcs[0]).strokeDashoffset) - expectedOffset) < .00001);
  if (surface === 'ready' || surface === 'focus') check('Selector is visible in preparation', getComputedStyle($('session-mode')).visibility === 'visible');
  const selected = getComputedStyle($('session-mode'),'::before');
  const selectionX = parseFloat(selected.left) + new DOMMatrix(selected.transform).m41;
  const activeMode = document.querySelector('button[data-mode="stopwatch"]');
  check('Sliding highlight aligns with the selected mode without changing hit targets', Math.abs(selectionX-activeMode.offsetLeft)<.5 && Math.abs(parseFloat(selected.width)-activeMode.offsetWidth)<.5);
  const clock = $('clock').getBoundingClientRect(), dial = $('dial').getBoundingClientRect();
  check('Long clock fits inside the ring in both supported sizes', clock.left > dial.left + 12 && clock.right < dial.right - 12);
  check('Controls and footer fit without overflow', $('session-form').getBoundingClientRect().top >= document.querySelector('header').getBoundingClientRect().bottom && (surface === 'running' || surface === 'hours' || surface === 'paused' ? $('running-controls') : $('start')).getBoundingClientRect().bottom <= $('status-bar').getBoundingClientRect().top && document.documentElement.scrollWidth <= innerWidth);
  const active = document.querySelector('button[data-mode="stopwatch"]'), inactive = document.querySelector('button[data-mode="timer"]');
  check('Mode hierarchy uses foreground and muted tokens', getComputedStyle(active).color === getComputedStyle(document.body).color && getComputedStyle(inactive).color === getComputedStyle(document.querySelector('nav button')).color);
  function luminance(color) { const c = color.match(/[\d.]+/g).slice(0,3).map(Number).map(n => n/255).map(n => n <= .04045 ? n/12.92 : ((n+.055)/1.055)**2.4); return c[0]*.2126+c[1]*.7152+c[2]*.0722; }
  const fore = luminance(getComputedStyle(inactive).color), back = luminance(getComputedStyle(document.body).backgroundColor), ratio = (Math.max(fore,back)+.05)/(Math.min(fore,back)+.05);
  check('Muted selector meets AA text contrast', ratio >= 4.5);
  check('Requested appearance and viewport are applied', innerWidth === (compact ? 420 : 560) && innerHeight === (compact ? 520 : 660));
  return {passed:checks.every(check => check.passed),checks,surface,contrast:ratio,theme:matchMedia('(prefers-color-scheme:dark)').matches?'dark':'light'};
} catch (error) { return {passed:false,checks,error:String(error)}; }
