import { AudioActions } from '../shared/protocol.js';
import { $ } from '../shared/dom.js';

export function createYouTubeView({ state, getPlayback, requestAudio, setShuffle, connect, library }) {
  let message = '', signature = '', renaming = '';
  function render() {
    const info = getPlayback(), yt = info.engine === 'youtube';
    $('youtube-panel').hidden = state.settings.sound !== 'youtube';
    $('youtube-library').setAttribute('aria-busy', String(Boolean(info.playlistLoading)));
    const items = state.settings.youtubeLibrary;
    const nextSignature = JSON.stringify([items, state.settings.youtubeURL, info.playing, info.playlistLoading]);
    if (signature !== nextSignature && !renaming) {
      signature = nextSignature;
      const focused = document.activeElement?.dataset;
      $('youtube-library').replaceChildren(...items.map(item => {
        const row = document.createElement('li');
        const active = item.url === state.settings.youtubeURL;
        row.className = 'youtube-item';
        row.dataset.active = String(active);
        const select = document.createElement('button');
        select.type = 'button'; select.className = 'youtube-select'; select.dataset.select = item.id;
        select.setAttribute('aria-pressed', String(active));
        const title = document.createElement('span'); title.textContent = item.title; title.title = item.title;
        const detail = document.createElement('small');
        detail.textContent = [item.type === 'list' ? 'Lista' : 'Vídeo', active ? info.playing ? 'Reproduciendo' : 'En pausa' : ''].filter(Boolean).join(' · ');
        select.append(title, detail);
        select.addEventListener('click', () => library.select(item.id));
        const rename = document.createElement('button'); rename.type = 'button'; rename.textContent = 'Renombrar';
        rename.dataset.rename = item.id; rename.setAttribute('aria-label', 'Renombrar ' + item.title);
        rename.addEventListener('click', () => edit(row, item));
        const remove = document.createElement('button'); remove.type = 'button'; remove.textContent = 'Eliminar';
        remove.dataset.remove = item.id; remove.setAttribute('aria-label', 'Eliminar ' + item.title);
        remove.addEventListener('click', () => { library.remove(item.id); $('youtube-url').focus(); });
        const actions = document.createElement('details'); actions.className = 'youtube-item-actions';
        const summary = document.createElement('summary'); summary.textContent = 'Más';
        summary.setAttribute('aria-label', 'Opciones de ' + item.title); summary.dataset.options = item.id;
        const options = document.createElement('div'); options.append(rename, remove);
        actions.append(summary, options);
        row.append(select, actions); return row;
      }));
      if (focused) for (const kind of ['select', 'options', 'rename', 'remove']) {
        if (focused[kind]) [...$('youtube-library').querySelectorAll('button,summary')].find(node => node.dataset[kind === 'rename' || kind === 'remove' ? 'options' : kind] === focused[kind])?.focus({ preventScroll: true });
      }
    }
    $('youtube-empty').hidden = items.length > 0;
    const track = yt && info.trackName || 'Elige un elemento y reproduce el sonido.';
    $('youtube-track').textContent = track; $('youtube-track').title = track;
    $('youtube-track').setAttribute('aria-label', track);
    $('youtube-shuffle').checked = state.settings.youtubeShuffleEnabled !== false;
    const single = items.find(item => item.url === state.settings.youtubeURL)?.type === 'video';
    $('youtube-previous').disabled = $('youtube-next').disabled = !yt || !info.connected || single;
    $('youtube-shuffle').disabled = single;
    const showPlayback = items.length > 0 || Boolean(yt && info.trackName);
    $('youtube-track').hidden = !showPlayback;
    $('youtube-controls').hidden = !showPlayback;
    $('youtube-shuffle').closest('label').hidden = !showPlayback;
    const feedback = info.playlistLoading ? 'Comprobando… La selección actual continúa.' : info.playlistError || message;
    if ($('youtube-feedback').textContent !== feedback) $('youtube-feedback').textContent = feedback;
    $('youtube-feedback').hidden = !feedback;
    const error = yt && info.error || '';
    if ($('youtube-status').textContent !== error) $('youtube-status').textContent = error;
    $('youtube-status').hidden = !error;
    $('youtube-cancel').hidden = !info.playlistLoading;
    $('connect-youtube').hidden = !yt || !error || error === 'Conectando con YouTube…';
  }
  function edit(row, item) {
    renaming = item.id;
    $('youtube-library').querySelectorAll('button').forEach(button => { button.disabled = true; });
    const input = document.createElement('input'); input.value = item.title; input.maxLength = 500;
    input.setAttribute('aria-label', 'Nombre del elemento'); input.required = true;
    const save = document.createElement('button'); save.type = 'button'; save.textContent = 'Guardar';
    const cancel = document.createElement('button'); cancel.type = 'button'; cancel.textContent = 'Cancelar';
    function finish(commit) {
      if (commit && !library.rename(item.id, input.value)) { input.setAttribute('aria-invalid', 'true'); input.focus(); return; }
      renaming = ''; signature = ''; render();
      [...$('youtube-library').querySelectorAll('[data-options]')].find(node => node.dataset.options === item.id)?.focus();
    }
    save.addEventListener('click', () => finish(true)); cancel.addEventListener('click', () => finish(false));
    row.replaceChildren(input, save, cancel);
    row.addEventListener('keydown', event => {
      if (event.key !== 'Escape' && !(event.key === 'Enter' && event.target === input)) return;
      event.preventDefault(); event.stopPropagation(); finish(event.key === 'Enter');
    });
    input.focus(); input.select();
  }
  function add() {
    message = library.add($('youtube-url').value);
    $('youtube-url').value = ''; render(); $('youtube-url').focus();
  }
  function bind() {
    $('youtube-save').addEventListener('click', add);
    $('youtube-url').addEventListener('keydown', event => {
      if (event.key === 'Enter' && !event.shiftKey) { event.preventDefault(); event.stopPropagation(); add(); }
    });
    $('youtube-cancel').addEventListener('click', () => requestAudio(AudioActions.cancelPlaylist));
    $('youtube-shuffle').addEventListener('change', () => setShuffle($('youtube-shuffle').checked));
    $('connect-youtube').addEventListener('click', connect);
  }
  return { render, bind };
}
