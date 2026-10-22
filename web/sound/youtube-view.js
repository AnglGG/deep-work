import { AudioActions } from '../shared/protocol.js';
import { $ } from '../shared/dom.js';
import { createYouTubeLibraryView } from './youtube-library-view.js';

export function createYouTubeView({ state, getPlayback, requestAudio, setShuffle, connect, library }) {
  let message = '';
  const libraryView = createYouTubeLibraryView({ state, library });
  function render() {
    const info = getPlayback(), yt = info.engine === 'youtube';
    $('youtube-panel').hidden = state.settings.sound !== 'youtube';
    $('youtube-library').setAttribute('aria-busy', String(Boolean(info.playlistLoading)));
    const items = state.settings.youtubeLibrary;
    libraryView.render(info);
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
