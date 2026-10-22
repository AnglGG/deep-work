import { AudioActions } from '../shared/protocol.js';
import { $ } from '../shared/dom.js';
import { createYouTubeView } from './youtube-view.js';
import { SOUND_NAMES } from './sound.js';
export function createSoundView({
  state,
  library,
  getPlayback,
  isPlaying,
  chooseSound,
  selectTrack,
  changeTrack,
  connect,
  requestAudio,
  setVolume,
  setPauseSound,
  setShuffle,
  toggleSound,
  wake
}) {
  const youtube = createYouTubeView({ state, getPlayback, requestAudio, setShuffle, connect, library });
  function renderMusic() {
    const nativePlayback = getPlayback();
    const tracks = nativePlayback.tracks || [],
      select = $('music-track');
    if (!select) return;
    const signature = JSON.stringify(tracks.map((track) => [track.id, track.title]));
    if (select.dataset.tracks !== signature) {
      select.replaceChildren(
        ...tracks.map((track) =>
          Object.assign(document.createElement('option'), {
            value: track.id,
            textContent: track.title
          })
        )
      );
      select.dataset.tracks = signature;
    }
    select.value = state.settings.trackID || nativePlayback.trackID || tracks[0]?.id || '';
    $('music-library').hidden = state.settings.sound !== 'music';
    select.disabled = !tracks.length;
    $('previous-track').disabled = $('next-track').disabled = tracks.length < 2;
    $('music-empty').hidden = tracks.length > 0;
    const selected = tracks.find((track) => track.id === select.value);
    $('music-credit').textContent = selected
      ? [selected.artist, selected.license].filter(Boolean).join(' · ')
      : '';
  }

  function renderYouTube() {
    youtube.render();
  }

  function renderSoundControl() {
    const nativePlayback = getPlayback();
    const playing = isPlaying(),
      silent = state.settings.sound === 'silent';
    $('sound-toggle').disabled = state.active?.phase === 'review';
    $('sound-toggle').setAttribute('aria-pressed', String(playing));
    $('sound-toggle').setAttribute('aria-label', silent ? 'Elegir música' : playing ? 'Pausar sonido' : 'Reproducir sonido');
    $('sound-name').textContent = ['silent', 'music', 'youtube'].includes(state.settings.sound)
      ? 'Música'
      : SOUND_NAMES[state.settings.sound];
    $('sound-toggle').title = $('sound-name').textContent;
    $('sound-icon').setAttribute(
      'd',
      playing ? 'M5 4h3v12H5ZM12 4h3v12h-3Z' : 'M7 4.5 15 10l-8 5.5Z'
    );
  }
  function showAudioError(info) {
    $('audio-error').hidden = !info.error || state.settings.sound === 'youtube';
    $('audio-error').textContent = info.error || '';
  }
  function setAudioErrorHidden(hidden) {
    $('audio-error').hidden = hidden;
  }
  function showImported() {
    $('sound-menu').open = true;
    wake();
  }
  function renderSettings() {
    document
      .querySelectorAll('[data-sound]')
      .forEach((button) => {
        const selected = button.dataset.sound === state.settings.sound;
        button.setAttribute('aria-checked', String(selected));
        button.tabIndex = selected ? 0 : -1;
      });
    $('volume').value = state.settings.volume;
    $('volume').disabled = state.settings.sound === 'silent';
    $('keep-sound').checked = !state.settings.pauseSound;
  }

  function bind() {
    document
      .querySelectorAll('[data-sound]')
      .forEach((button, index, buttons) => {
        button.addEventListener('click', () => chooseSound(button.dataset.sound));
        button.addEventListener('keydown', (event) => {
          let next;
          if (event.key === 'Home') next = 0;
          else if (event.key === 'End') next = buttons.length - 1;
          else if (['ArrowRight', 'ArrowDown'].includes(event.key)) next = (index + 1) % buttons.length;
          else if (['ArrowLeft', 'ArrowUp'].includes(event.key)) next = (index - 1 + buttons.length) % buttons.length;
          else return;
          event.preventDefault();
          buttons[next].focus();
          chooseSound(buttons[next].dataset.sound);
        });
      });
    $('music-track').addEventListener('change', () => selectTrack($('music-track').value));
    $('previous-track').addEventListener('click', () => changeTrack(AudioActions.previous));
    $('next-track').addEventListener('click', () => changeTrack(AudioActions.next));
    youtube.bind();
    $('youtube-previous').addEventListener('click', () => changeTrack(AudioActions.previous));
    $('youtube-next').addEventListener('click', () => changeTrack(AudioActions.next));
    $('import-music').addEventListener('click', () => {
      requestAudio(AudioActions.import);
    });
    $('keep-sound').addEventListener('change', () => {
      setPauseSound(!$('keep-sound').checked);
    });
    $('volume').addEventListener('input', () => {
      setVolume(Number($('volume').value));
    });
    $('sound-toggle').addEventListener('click', () => {
      if (state.settings.sound === 'silent') { $('sound-menu').open = true; return; }
      toggleSound();
    });
    $('sound-menu').addEventListener('keydown', event => {
      if (event.key !== 'Escape') return;
      event.preventDefault(); event.stopPropagation();
      const submenu = event.target.closest('.youtube-item-actions[open]');
      if (submenu) { submenu.open = false; submenu.querySelector('summary').focus(); }
      else { $('sound-menu').open = false; $('sound-menu').querySelector('summary').focus(); }
    });
    document.addEventListener('click', (event) => {
      if ($('sound-menu').open && !event.composedPath().some(node => node.classList?.contains('sound')))
        $('sound-menu').open = false;
    });
  }
  return {
    renderMusic,
    renderYouTube,
    renderSoundControl,
    showAudioError,
    setAudioErrorHidden,
    showImported,
    renderSettings,
    bind
  };
}
