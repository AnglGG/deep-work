import { AudioActions } from '../shared/protocol.js';
import { $ } from '../shared/dom.js';
import { DEFAULT_YOUTUBE_URL, parseYouTubeList } from './youtube-list.js';

export function createYouTubeView({ state, getPlayback, requestAudio, persist, connect }) {
  let editing = false, submitted = false, targetURL = '', localError = '', dismissedError = '';
  function feedback(text) {
    const node = $('youtube-feedback');
    node.hidden = !text;
    if (node.textContent !== text) node.textContent = text;
  }
  function closeEditor() {
    editing = submitted = false;
    localError = '';
    render();
    $('youtube-change').focus();
  }
  function render() {
    const info = getPlayback(), yt = info.engine === 'youtube';
    const loading = yt && info.playlistLoading;
    const remoteError = info.playlistError === dismissedError ? '' : info.playlistError;
    $('youtube-panel').hidden = state.settings.sound !== 'youtube';
    if (submitted && !loading) {
      if (info.playlistURL === targetURL) { closeEditor(); return; }
      if (info.playlistError) submitted = false;
    }
    $('youtube-heading').hidden = editing;
    $('youtube-editor').hidden = !editing;
    $('youtube-editor').setAttribute('aria-busy', String(Boolean(loading)));
    $('youtube-url').disabled = $('youtube-save').disabled = Boolean(loading);
    $('youtube-url').setAttribute('aria-invalid', String(Boolean(localError || (editing && remoteError))));
    const list = yt && info.playlistTitle || 'Lista de YouTube';
    const track = yt && info.trackName || 'Sin pista en reproducción';
    for (const [id, text] of [['youtube-list-name', list], ['youtube-track', track]]) {
      $(id).textContent = text;
      $(id).title = text;
      $(id).setAttribute('aria-label', text);
    }
    $('youtube-shuffle').checked = state.settings.youtubeShuffleEnabled !== false;
    $('youtube-previous').disabled = $('youtube-next').disabled = !yt || !info.connected;
    $('youtube-default').hidden = editing || state.settings.youtubeURL === DEFAULT_YOUTUBE_URL;
    $('youtube-default').disabled = Boolean(loading);
    const progress = info.playing ? 'Comprobando la lista… La actual continúa.' : 'Comprobando la lista…';
    feedback(localError || (loading ? progress : remoteError || ''));
    const status = yt && info.error || (!info.connected ? 'Reproduce el sonido para escuchar la lista.' : '');
    if ($('youtube-status').textContent !== status) $('youtube-status').textContent = status;
    $('youtube-status').hidden = !status;
    $('connect-youtube').hidden = !yt || !info.error || info.error === 'Conectando con YouTube…' || (!info.webViewAlive && !info.loadAttempts);
  }
  function edit() {
    editing = true;
    localError = '';
    requestAudio(AudioActions.cancelPlaylist);
    $('youtube-url').value = state.settings.youtubeURL;
    render();
    $('youtube-url').focus();
    $('youtube-url').select();
  }
  function save(value = $('youtube-url').value) {
    const url = parseYouTubeList(value);
    if (!url) {
      localError = 'Pega un enlace de YouTube que incluya una lista.';
      render();
      $('youtube-url').focus();
      return;
    }
    localError = dismissedError = '';
    // The native reply owns completion, including the same-list no-op.
    targetURL = url;
    submitted = true;
    requestAudio(AudioActions.changePlaylist, { playlistURL: url });
    feedback(getPlayback().playing ? 'Comprobando la lista… La actual continúa.' : 'Comprobando la lista…');
    $('youtube-save').disabled = $('youtube-url').disabled = true;
    if (editing) $('youtube-cancel').focus();
  }
  function cancel() {
    requestAudio(AudioActions.cancelPlaylist);
    closeEditor();
  }
  function bind() {
    $('youtube-change').addEventListener('click', edit);
    $('youtube-save').addEventListener('click', () => save());
    $('youtube-cancel').addEventListener('click', cancel);
    $('youtube-url').addEventListener('input', () => {
      localError = '';
      dismissedError = getPlayback().playlistError || '';
      feedback('');
      $('youtube-url').setAttribute('aria-invalid', 'false');
    });
    $('youtube-editor').addEventListener('keydown', event => {
      if (event.key === 'Escape') { event.preventDefault(); event.stopPropagation(); cancel(); }
      if (event.key === 'Enter') { event.preventDefault(); event.stopPropagation(); if (!$('youtube-save').disabled) save(); }
    });
    $('youtube-default').addEventListener('click', () => save(DEFAULT_YOUTUBE_URL));
    $('youtube-shuffle').addEventListener('change', () => {
      state.settings.youtubeShuffleEnabled = $('youtube-shuffle').checked;
      requestAudio(AudioActions.shuffleMode);
      persist();
    });
    $('connect-youtube').addEventListener('click', connect);
  }
  return { render, bind };
}
