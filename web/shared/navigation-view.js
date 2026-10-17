import { $ } from './dom.js';
export function createNavigationView({ render }) {
  function view(name) {
    const progress = name === 'progress',
      restoreFocus = document.activeElement === $(progress ? 'progress-tab' : 'session-tab');
    $('session-view').hidden = progress;
    $('progress-view').hidden = !progress;
    $('session-tab').hidden = !progress;
    $('progress-tab').hidden = progress;
    $('session-tab').setAttribute('aria-current', progress ? 'false' : 'page');
    $('progress-tab').setAttribute('aria-current', progress ? 'page' : 'false');
    render();
    if (restoreFocus) $(progress ? 'session-tab' : 'progress-tab').focus({ preventScroll: true });
  }
  function bind() {
    $('session-tab').addEventListener('click', () => view('session'));
    $('progress-tab').addEventListener('click', () => view('progress'));
  }
  return { view, bind };
}
