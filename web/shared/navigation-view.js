import { $ } from './dom.js';
export function createNavigationView({ render }) {
  function view(name) {
    const progress = name === 'progress';
    $('session-view').hidden = progress;
    $('progress-view').hidden = !progress;
    $('session-tab').hidden = !progress;
    $('progress-tab').hidden = progress;
    $('session-tab').setAttribute('aria-current', progress ? 'false' : 'page');
    $('progress-tab').setAttribute('aria-current', progress ? 'page' : 'false');
    render();
  }
  function bind() {
    $('session-tab').addEventListener('click', () => view('session'));
    $('progress-tab').addEventListener('click', () => view('progress'));
  }
  return { view, bind };
}
