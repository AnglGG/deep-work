import { AudioActions } from '../shared/protocol.js';
import { $ } from '../shared/dom.js';
import { SOUND_NAMES } from './sound.js';
export function createSoundView({
  state,
  getPlayback,
  isPlaying,
  chooseSound,
  selectTrack,
  changeTrack,
  connect,
  requestAudio,
  stopSound,
  persist,
  changeVolume,
  toggleSound,
  renderClock,
  wake
}) {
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
    const nativePlayback = getPlayback();
    $('youtube-panel').hidden = state.settings.sound !== 'youtube';
    const yt = nativePlayback.engine === 'youtube';
    const text = yt
      ? nativePlayback.error ||
        (nativePlayback.connected
          ? nativePlayback.playing
            ? 'Reproduciendo tu lista.'
            : 'Pulsa Reproducir sonido para continuar.'
          : 'Pulsa Reproducir sonido para escuchar tu lista.')
      : 'Pulsa Reproducir sonido para escuchar tu lista.';
    if ($('youtube-status').textContent !== text) $('youtube-status').textContent = text;
    $('connect-youtube').textContent = 'Reintentar YouTube';
    $('youtube-previous').disabled = $('youtube-next').disabled = !yt || !nativePlayback.connected;
  }

  function renderSoundControl() {
    const nativePlayback = getPlayback();
    const playing = isPlaying(),
      silent = state.settings.sound === 'silent';
    $('sound-toggle').disabled = silent || state.active?.phase === 'review';
    $('sound-toggle').setAttribute('aria-pressed', String(playing));
    $('sound-toggle').setAttribute('aria-label', playing ? 'Pausar sonido' : 'Reproducir sonido');
    $('sound-name').textContent = ['music', 'youtube'].includes(state.settings.sound)
      ? nativePlayback.trackName || SOUND_NAMES[state.settings.sound]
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
    $('connect-youtube').addEventListener('click', connect);
    $('youtube-previous').addEventListener('click', () => changeTrack(AudioActions.previous));
    $('youtube-next').addEventListener('click', () => changeTrack(AudioActions.next));
    $('import-music').addEventListener('click', () => {
      requestAudio(AudioActions.import);
    });
    $('keep-sound').addEventListener('change', () => {
      state.settings.pauseSound = !$('keep-sound').checked;
      if (state.active?.phase === 'paused' && state.settings.pauseSound) stopSound();
      persist();
    });
    $('volume').addEventListener('input', () => {
      state.settings.volume = Number($('volume').value);
      changeVolume();
      persist();
      renderClock();
    });
    $('sound-toggle').addEventListener('click', toggleSound);
    document.addEventListener('click', (event) => {
      if ($('sound-menu').open && !$('sound-menu').contains(event.target))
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
