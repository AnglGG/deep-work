import { $ } from '../shared/dom.js';

// Rows keep their DOM identity across playback, metadata and library updates.
export function createYouTubeLibraryView({ state, library }) {
  const rows = new Map();
  let editing = null;

  function createRow(item) {
    const row = document.createElement('li'); row.className = 'youtube-item';
    const select = document.createElement('button');
    select.type = 'button'; select.className = 'youtube-select'; select.dataset.select = item.id;
    const title = document.createElement('span'), detail = document.createElement('small');
    select.append(title, detail);
    select.addEventListener('click', () => library.select(item.id));
    const rename = document.createElement('button');
    rename.type = 'button'; rename.textContent = 'Renombrar'; rename.dataset.rename = item.id;
    const remove = document.createElement('button');
    remove.type = 'button'; remove.textContent = 'Eliminar'; remove.dataset.remove = item.id;
    remove.addEventListener('click', () => { library.remove(item.id); $('youtube-url').focus(); });
    const actions = document.createElement('details'); actions.className = 'youtube-item-actions';
    const summary = document.createElement('summary'); summary.textContent = 'Más'; summary.dataset.options = item.id;
    const options = document.createElement('div'); options.append(rename, remove);
    actions.append(summary, options); row.append(select, actions);
    const entry = { item, row, select, title, detail, rename, remove, actions, summary };
    rename.addEventListener('click', () => edit(entry));
    return entry;
  }

  function render(info) {
    const container = $('youtube-library'), items = state.settings.youtubeLibrary;
    const ids = new Set(items.map(item => item.id));
    for (const [id, entry] of rows) if (!ids.has(id)) {
      if (editing === entry) editing = null;
      entry.row.remove(); rows.delete(id);
    }
    items.forEach((item, index) => {
      let entry = rows.get(item.id);
      if (!entry) { entry = createRow(item); rows.set(item.id, entry); }
      entry.item = item;
      // Insert only new/reordered rows; moving a focused row can also drop focus.
      if (container.children[index] !== entry.row) container.insertBefore(entry.row, container.children[index] || null);
      const active = item.url === state.settings.youtubeURL;
      entry.row.dataset.active = String(active);
      entry.select.setAttribute('aria-pressed', String(active));
      if (entry.title.textContent !== item.title) entry.title.textContent = item.title;
      entry.title.title = item.title;
      const detail = [item.type === 'list' ? 'Lista' : 'Vídeo', active ? info.playing ? 'Reproduciendo' : 'En pausa' : ''].filter(Boolean).join(' · ');
      if (entry.detail.textContent !== detail) entry.detail.textContent = detail;
      entry.rename.setAttribute('aria-label', 'Renombrar ' + item.title);
      entry.remove.setAttribute('aria-label', 'Eliminar ' + item.title);
      entry.summary.setAttribute('aria-label', 'Opciones de ' + item.title);
      for (const button of [entry.select, entry.rename, entry.remove]) button.disabled = Boolean(editing);
    });
  }

  function edit(entry) {
    if (editing) return;
    editing = entry;
    for (const other of rows.values()) for (const button of [other.select, other.rename, other.remove]) button.disabled = true;
    const input = document.createElement('input'); input.value = entry.item.title; input.maxLength = 500;
    input.setAttribute('aria-label', 'Nombre del elemento'); input.required = true;
    const error = document.createElement('p'); error.id = 'youtube-rename-error';
    error.className = 'music-credit'; error.setAttribute('role', 'alert'); error.hidden = true;
    input.setAttribute('aria-describedby', error.id);
    input.addEventListener('input', () => {
      if (input.value.trim()) { input.removeAttribute('aria-invalid'); error.hidden = true; error.textContent = ''; }
    });
    const save = document.createElement('button'); save.type = 'button'; save.textContent = 'Guardar';
    const cancel = document.createElement('button'); cancel.type = 'button'; cancel.textContent = 'Cancelar';
    function finish(commit) {
      if (commit && !library.rename(entry.item.id, input.value)) {
        input.setAttribute('aria-invalid', 'true'); error.textContent = 'Escribe un nombre para guardar.';
        error.hidden = false; input.focus(); return;
      }
      editing = null;
      entry.row.removeEventListener('keydown', keydown);
      entry.actions.open = false;
      entry.row.replaceChildren(entry.select, entry.actions);
      // Refresh row state without needing a player update to finish editing.
      for (const other of rows.values()) for (const button of [other.select, other.rename, other.remove]) button.disabled = false;
      entry.summary.focus({ preventScroll: true });
    }
    function keydown(event) {
      if (event.key !== 'Escape' && !(event.key === 'Enter' && event.target === input)) return;
      event.preventDefault(); event.stopPropagation(); finish(event.key === 'Enter');
    }
    save.addEventListener('click', () => finish(true)); cancel.addEventListener('click', () => finish(false));
    entry.row.replaceChildren(input, save, cancel, error);
    entry.row.addEventListener('keydown', keydown);
    input.focus(); input.select();
  }
  return { render };
}
