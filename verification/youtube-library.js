// Fast DOM/editor feedback in the real hidden WKWebView, without playing media.
const checks = [], $ = id => document.getElementById(id);
function check(name, condition) { checks.push({ name, passed: Boolean(condition) }); if (!condition) throw Error(name); }
function key(node, value) {
  const event = new KeyboardEvent('keydown', { key: value, bubbles: true, cancelable: true });
  node.dispatchEvent(event); return event;
}
const id = 'video:dQw4w9WgXcQ';
const find = kind => [...document.querySelectorAll('[data-' + kind + ']')].find(node => node.dataset[kind] === id);
function status(playing, trackName = '') {
  deepWork.audioStatus({ engine: 'youtube', connected: true, playing, playlistLoading: false,
    playlistError: '', error: '', playlistURL: deepWork.state.settings.youtubeURL, trackName });
}
function add(text) { $('youtube-url').value = text; $('youtube-save').click(); }
function edit() { find('options').click(); find('rename').click(); return document.querySelector('.youtube-item input'); }
try {
  deepWork.state.settings.sound = 'youtube';
  deepWork.state.settings.youtubeLibrary = [];
  status(false); $('sound-menu').open = true;
  add('https://youtu.be/dQw4w9WgXcQ https://youtube.com/shorts/dQw4w9WgXcQ?si=x https://music.youtube.com/playlist?list=PL1234567890 invalid');
  check('Batch accepts sources and deduplicates Shorts with watch URLs', deepWork.state.settings.youtubeLibrary.length === 2 && $('youtube-feedback').textContent === '2 añadidas · 1 ya guardada · 1 no reconocida');
  deepWork.state.settings.youtubeURL = deepWork.state.settings.youtubeLibrary[0].url;
  status(false);
  const button = find('select'), row = button.closest('li'), options = find('options');
  options.click(); options.focus();
  status(true, 'Título actualizado');
  check('Playback and metadata retain row, open menu and keyboard focus', find('select') === button && button.closest('li') === row && options.parentElement.open && document.activeElement === options && button.textContent.includes('Título actualizado') && button.textContent.includes('Reproduciendo'));
  find('rename').click();
  let input = row.querySelector('input'); input.value = 'Mi borrador'; input.setSelectionRange(3, 6);
  status(false, 'Otro título remoto');
  check('Player updates preserve draft, selection and focus', row.querySelector('input') === input && input.value === 'Mi borrador' && input.selectionStart === 3 && input.selectionEnd === 6 && document.activeElement === input);
  input.value = ' '; key(input, 'Enter');
  check('Empty name retains and marks the editor', input.isConnected && input.getAttribute('aria-invalid') === 'true');
  input.value = 'Nombre guardado'; key(input, 'Enter');
  check('Enter saves once and returns focus to existing options', deepWork.state.settings.youtubeLibrary[0].title === 'Nombre guardado' && find('select') === button && !row.querySelector('input') && document.activeElement === options);
  input = edit(); input.value = 'No guardar';
  const cancel = [...row.querySelectorAll('button')].find(node => node.textContent === 'Cancelar');
  const enter = key(cancel, 'Enter');
  check('Enter on Cancel leaves native activation intact', !enter.defaultPrevented && input.isConnected && deepWork.state.settings.youtubeLibrary[0].title === 'Nombre guardado');
  cancel.click();
  check('Cancel discards without recreating the row', !row.querySelector('input') && deepWork.state.settings.youtubeLibrary[0].title === 'Nombre guardado' && document.activeElement === options);
  input = edit(); input.value = 'También descartado'; key(input, 'Escape');
  check('Repeated edit and Escape discard without stale handlers', !row.querySelector('input') && deepWork.state.settings.youtubeLibrary[0].title === 'Nombre guardado' && document.activeElement === options);
  const second = $('youtube-library').children[1];
  add('https://youtu.be/abcdefghijk');
  check('Adding preserves existing rows', find('select') === button && $('youtube-library').children[1] === second);
  options.click(); find('remove').click();
  check('Delete removes only the selected row', !row.isConnected && $('youtube-library').children[0] === second && document.activeElement === $('youtube-url'));
  $('undo').click();
  check('Undo restores order without rebuilding unaffected rows', $('youtube-library').children[1] === second && deepWork.state.settings.youtubeLibrary[0].title === 'Nombre guardado');
  const sheet = [...document.styleSheets].find(sheet => sheet.href?.endsWith('/sound/youtube-library.css'));
  check('Library stylesheet is loaded in the shipping document', Boolean(sheet));
  return { passed: true, checks };
} catch (error) { return { passed: false, checks, error: String(error) }; }
