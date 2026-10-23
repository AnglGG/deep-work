const checks = [], $ = id => document.getElementById(id), wait = ms => new Promise(resolve => setTimeout(resolve, ms));
function check(name, value) { checks.push({name,passed:Boolean(value)}); if (!value) throw Error(name); }
try {
  check('Paused stopwatch and selected mode survive a fresh process', deepWork.state.settings.mode === 'stopwatch' && deepWork.state.active?.mode === 'stopwatch' && deepWork.state.active.phase === 'paused' && deepWork.elapsed() === 125000 && $('clock').textContent === '2:05');
  check('Restored paused session keeps the selector locked', [...document.querySelectorAll('button[data-mode]')].every(button => button.disabled));
  await wait(300); check('Restart does not count paused absence', deepWork.elapsed() === 125000);
  $('pause').click(); await wait(100); window.webkit.messageHandlers.verifyLifecycle.postMessage('sleep'); await wait(160);
  const asleep = deepWork.elapsed(); await wait(120);
  check('Sleep pauses stopwatch at the native timestamp', deepWork.state.active.phase === 'paused' && deepWork.elapsed() === asleep && !deepWork.audio.playing);
  $('pause').click(); window.webkit.messageHandlers.verifyLifecycle.postMessage('close'); await wait(160);
  check('Window close preserves effective time paused', deepWork.state.active.phase === 'paused' && !deepWork.audio.playing);
  $('pause').click();
  deepWork.state.active.elapsedMs = 7200000; deepWork.state.active.since = Date.now() - 61000;
  deepWork.state.active.segments.forEach((segment, i, all) => segment.elapsedMs = i === all.length - 1 ? 7200000 : 0);
  // Persist one acknowledged checkpoint, then leave the process running.
  await deepWork.checkpoint();
  $('volume').dispatchEvent(new Event('input')); await wait(180);
  return {passed:true,checks};
} catch (error) { return {passed:false,checks,error:String(error)}; }
