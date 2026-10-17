import { $ } from '../shared/dom.js';
import { recordFormat } from '../shared/format.js';
export function createCompletionView({ offerUndo, notify, onExpire }) {
  let timer, saveNote;
  function clear() {
    clearTimeout(timer);
    $('note-form').hidden = true;
    saveNote = null;
  }
  function show(record, undo, updateNote) {
    clear();
    offerUndo(`Guardado · ${recordFormat(record.elapsedMs)}.`, undo, { persists: true });
    const add = document.createElement('button');
    add.id = 'add-note'; add.type = 'button'; add.textContent = 'Añadir nota';
    add.addEventListener('click', () => {
      saveNote = updateNote;
      $('result').value = record.result || '';
      $('note-form').hidden = false;
    });
    $('storage-status').append(add);
    timer = setTimeout(onExpire, 8000);
  }
  function bind() {
    $('note-form').addEventListener('submit', async event => {
      event.preventDefault();
      if (saveNote && await saveNote($('result').value)) {
        $('note-form').hidden = true;
        const add = $('add-note');
        if (add) add.textContent = 'Editar nota';
      }
    });
    $('cancel-note').addEventListener('click', () => { $('note-form').hidden = true; });
  }
  return { show, clear, bind };
}
