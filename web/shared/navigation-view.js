import { $ } from './dom.js';
export function createNavigationView({ render, onCalendar = () => {} }) {
  let current = 'session';
  function view(name) {
    if (!['session','progress','calendar'].includes(name)) return;
    current = name;
    for (const surface of ['session','progress','calendar']) {
      $(surface+'-view').hidden = surface !== name;
      $(surface+'-tab').hidden = false;
      $(surface+'-tab').setAttribute('aria-current', surface === name ? 'page' : 'false');
    }
    document.body.dataset.view = name;
    if (name === 'calendar') onCalendar();
    render();
  }
  function updateSession(snapshot) {
    const active = snapshot.active;
    $('session-mini').hidden = !active || current === 'session';
    if (!active) return;
    const seconds = Math.max(0, Math.ceil((active.mode === 'stopwatch' ? snapshot.elapsed : snapshot.remaining)/1000));
    $('session-mini-time').textContent = `${Math.floor(seconds/60)}:${String(seconds%60).padStart(2,'0')}`;
    $('session-mini-title').textContent = `${active.phase === 'paused' ? 'En pausa · ' : ''}${active.objective || 'Sesión activa'}`;
  }
  function bind() {
    document.body.dataset.view = current;
    for (const name of ['session','progress','calendar']) $(name+'-tab').addEventListener('click', () => view(name));
    $('session-mini').addEventListener('click', () => { view('session'); $('pause').focus({preventScroll:true}); });
    document.addEventListener('keydown', event => {
      if ((event.metaKey || event.ctrlKey) && ['1','2','3'].includes(event.key)) {
        event.preventDefault(); view(['session','progress','calendar'][Number(event.key)-1]);
      }
    });
  }
  return { view, bind, updateSession };
}
