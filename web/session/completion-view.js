import { kindSelect } from '../shared/work-kind-view.js';
import { $ } from '../shared/dom.js';
import { recordFormat } from '../shared/format.js';
export function createCompletionView({ offerUndo, onExpire, changeKind }) {
  let timer, saveNote;
  function clear() {
    clearTimeout(timer);
    $('note-form').hidden = true;
    saveNote = null;
  }
  function show(record, undo, updateNote) {
    clear();
    offerUndo(`Guardado · ${recordFormat(record.elapsedMs)}`, undo, { persists: true });
    const add = document.createElement('button');
    add.id = 'add-note'; add.type = 'button'; add.textContent = 'Editar sesión';
    add.addEventListener('click', () => {
      saveNote = updateNote;
      $('completion-kind').replaceChildren(kindSelect(record.kind, 'Tipo de la sesión guardada', kind => changeKind(record.id, kind)));

      $('result').value = record.result || '';
      $('note-form').hidden = false;
    });
    $('storage-status').append(add);
    timer = setTimeout(onExpire, 8000);
  }
  function closeNote() {
    const restoreFocus = $('note-form').contains(document.activeElement);
    $('note-form').hidden = true;
    if (restoreFocus) ($('add-note') || ($('session-view').hidden ? $('session-tab') : $('start'))).focus({ preventScroll: true });
  }
  function bind() {
    $('note-form').addEventListener('submit', async event => {
      event.preventDefault();
      if (saveNote && await saveNote($('result').value)) {
        closeNote();
        const add = $('add-note');
        if (add) add.textContent = 'Editar sesión';
      }
    });
    $('cancel-note').addEventListener('click', closeNote);
  }
  return { show, clear, bind };
}
